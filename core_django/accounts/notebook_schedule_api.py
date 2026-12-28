"""Modular DRF API for NotebookSchedule and NotebookScheduleRun.

Provides:
- User/admin CRUD endpoints (`/api/notebook-schedules/`)
- Toggle active state (`/api/notebook-schedules/<id>/toggle/`)
- Execution history (`/api/notebook-schedules/<id>/runs/` and `/runs_all/`)
- Internal FastAPI scheduler endpoints signed with HMAC-SHA256 derived from
  `settings.SECRET_KEY` (no user JWT stored on disk):
  - `GET  /api/notebook-schedules/due/`       (returns active due schedules + live cells)
  - `GET  /api/notebook-schedules/<id>/bundle/` (returns schedule + live cells for run_now)
  - `POST /api/notebook-schedules/<id>/record_run/` (persists run + writes AuditLog)
"""

from __future__ import annotations

from datetime import datetime, timedelta, timezone as dt_timezone
import hashlib
import hmac

from django.conf import settings
from django.db.models import Q
from django.utils import timezone
from django.utils.dateparse import parse_datetime
from rest_framework import permissions, serializers, status, viewsets
from rest_framework.decorators import action
from rest_framework.response import Response

from .models import AuditLog, NotebookDocument, NotebookSchedule, NotebookScheduleRun

_INTERNAL_HEADER = "X-Internal-Service-Key"
_INTERNAL_SALT = b"notebook-scheduler-v1"


def compute_internal_service_key() -> str:
    secret = (settings.SECRET_KEY or "").encode("utf-8")
    return hmac.new(secret, _INTERNAL_SALT, hashlib.sha256).hexdigest()


class IsInternalScheduler(permissions.BasePermission):
    """Allows requests bearing the HMAC-SHA256 key derived from SECRET_KEY."""

    def has_permission(self, request, view) -> bool:
        provided = request.headers.get(_INTERNAL_HEADER, "")
        if not provided:
            return False
        expected = compute_internal_service_key()
        return hmac.compare_digest(provided, expected)


def _compute_next_run(
    schedule_type: str,
    frequency_minutes: int,
    time_of_day: str | None = None,
    from_dt: datetime | None = None,
) -> datetime:
    now = from_dt or timezone.now()
    if now.tzinfo is None:
        now = now.replace(tzinfo=dt_timezone.utc)
    if schedule_type == "daily" and time_of_day:
        try:
            parts = str(time_of_day).strip().split(":")
            hour = max(0, min(23, int(parts[0])))
            minute = max(0, min(59, int(parts[1]) if len(parts) > 1 else 0))
            candidate = now.replace(hour=hour, minute=minute, second=0, microsecond=0)
            if candidate <= now:
                candidate = candidate + timedelta(days=1)
            return candidate
        except Exception:
            pass
    freq = max(1, int(frequency_minutes or 60))
    return now + timedelta(minutes=freq)


def _extract_cells(notebook: NotebookDocument) -> list[dict]:
    content = notebook.content if isinstance(notebook.content, dict) else {}
    raw_cells = content.get("cells") or []
    out = []
    for c in raw_cells:
        if not isinstance(c, dict):
            continue
        src = c.get("source", "")
        if isinstance(src, list):
            src = "".join(str(x) for x in src)
        out.append(
            {
                "cell_type": str(c.get("cell_type") or "code"),
                "source": str(src),
            }
        )
    return out


def _bundle_schedule(schedule: NotebookSchedule) -> dict:
    nb = schedule.notebook
    owner = schedule.owner
    allowed_tables = None
    if hasattr(owner, "get_effective_allowed_tables"):
        try:
            tables = owner.get_effective_allowed_tables()
            allowed_tables = sorted(tables) if tables is not None else None
        except Exception:
            allowed_tables = None
    return {
        "id": schedule.id,
        "name": schedule.name,
        "notebook_id": schedule.notebook_id,
        "notebook_title": nb.title,
        "kernel": nb.kernel,
        "cells": _extract_cells(nb),
        "schedule_type": schedule.schedule_type,
        "frequency_minutes": schedule.frequency_minutes,
        "time_of_day": schedule.time_of_day,
        "timeout_seconds": schedule.timeout_seconds,
        "is_active": schedule.is_active,
        "owner_user_id": owner.id,
        "owner_username": owner.username,
        "owner_email": owner.email,
        "owner_role": getattr(owner, "role", "viewer"),
        "owner_allowed_tables": allowed_tables,
        "next_run_at": schedule.next_run_at.isoformat() if schedule.next_run_at else None,
    }


def _log_audit(
    user,
    event_type: str,
    details: str,
    status_code: int,
    path: str,
    method: str = "POST",
) -> None:
    AuditLog.objects.create(
        user=user,
        user_email=getattr(user, "email", "") or "",
        method=method,
        path=path[:512],
        event_type=event_type[:48],
        details=str(details)[:2000],
        status_code=int(status_code),
        ip_address="scheduler",
    )


class NotebookScheduleSerializer(serializers.ModelSerializer):
    notebook_title = serializers.CharField(source="notebook.title", read_only=True)
    kernel = serializers.CharField(source="notebook.kernel", read_only=True)
    owner_username = serializers.CharField(source="owner.username", read_only=True)
    owner_email = serializers.CharField(source="owner.email", read_only=True)

    class Meta:
        model = NotebookSchedule
        fields = [
            "id",
            "name",
            "notebook",
            "notebook_title",
            "kernel",
            "schedule_type",
            "frequency_minutes",
            "time_of_day",
            "timeout_seconds",
            "is_active",
            "owner",
            "owner_username",
            "owner_email",
            "next_run_at",
            "last_run_at",
            "last_status",
            "last_duration_ms",
            "last_error",
            "created_at",
            "updated_at",
        ]
        read_only_fields = [
            "owner",
            "next_run_at",
            "last_run_at",
            "last_status",
            "last_duration_ms",
            "last_error",
            "created_at",
            "updated_at",
        ]

    def validate_frequency_minutes(self, value: int) -> int:
        return max(1, min(10080, int(value)))

    def validate_timeout_seconds(self, value: int) -> int:
        return max(5, min(180, int(value)))


class NotebookScheduleRunSerializer(serializers.ModelSerializer):
    schedule_name = serializers.CharField(source="schedule.name", read_only=True)
    notebook_id = serializers.IntegerField(source="schedule.notebook_id", read_only=True)
    notebook_title = serializers.CharField(source="schedule.notebook.title", read_only=True)
    kernel = serializers.CharField(source="schedule.notebook.kernel", read_only=True)
    owner_user_id = serializers.IntegerField(source="schedule.owner_id", read_only=True)
    owner_username = serializers.CharField(source="schedule.owner.username", read_only=True)

    class Meta:
        model = NotebookScheduleRun
        fields = [
            "id",
            "schedule",
            "schedule_name",
            "notebook_id",
            "notebook_title",
            "kernel",
            "owner_user_id",
            "owner_username",
            "trigger",
            "status",
            "cells_total",
            "cells_ok",
            "cells_error",
            "duration_ms",
            "error_summary",
            "started_at",
            "finished_at",
        ]


class NotebookScheduleViewSet(viewsets.ModelViewSet):
    serializer_class = NotebookScheduleSerializer
    permission_classes = [permissions.IsAuthenticated]

    def _is_global(self, user) -> bool:
        return getattr(user, "role", "") in {"admin", "manager_global"} or user.is_superuser

    def get_queryset(self):
        qs = NotebookSchedule.objects.select_related("notebook", "owner")
        user = self.request.user
        if not self._is_global(user):
            qs = qs.filter(owner=user)
        nb_id = self.request.query_params.get("notebook_id")
        if nb_id:
            qs = qs.filter(notebook_id=nb_id)
        return qs

    def perform_create(self, serializer):
        nb = serializer.validated_data["notebook"]
        user = self.request.user
        if not self._is_global(user) and nb.user_id != user.id:
            raise serializers.ValidationError(
                {"notebook": "Sem permissão para agendar este notebook."}
            )
        is_active = serializer.validated_data.get("is_active", True)
        next_run = (
            _compute_next_run(
                serializer.validated_data.get("schedule_type", "interval"),
                serializer.validated_data.get("frequency_minutes", 60),
                serializer.validated_data.get("time_of_day"),
            )
            if is_active
            else None
        )
        instance = serializer.save(owner=user, next_run_at=next_run)
        _log_audit(
            user,
            "notebook_exec",
            (
                f"[SCHED:CREATE | nb={instance.notebook_id} | sched={instance.id}] "
                f"'{instance.name}' ({instance.schedule_type}, "
                f"freq={instance.frequency_minutes}m, hora={instance.time_of_day or '-'})"
            ),
            201,
            "/api/notebooks/schedules",
            "POST",
        )

    def perform_update(self, serializer):
        instance = serializer.save()
        instance.next_run_at = (
            _compute_next_run(
                instance.schedule_type,
                instance.frequency_minutes,
                instance.time_of_day,
            )
            if instance.is_active
            else None
        )
        instance.save(update_fields=["next_run_at", "updated_at"])
        _log_audit(
            self.request.user,
            "notebook_exec",
            f"[SCHED:UPDATE | sched={instance.id} | nb={instance.notebook_id}] '{instance.name}' atualizado.",
            200,
            f"/api/notebooks/schedules/{instance.id}",
            "PUT",
        )

    def perform_destroy(self, instance):
        sid = instance.id
        nid = instance.notebook_id
        name = instance.name
        super().perform_destroy(instance)
        _log_audit(
            self.request.user,
            "notebook_exec",
            f"[SCHED:DELETE | sched={sid} | nb={nid}] '{name}' removido.",
            200,
            f"/api/notebooks/schedules/{sid}",
            "DELETE",
        )

    @action(detail=True, methods=["post"])
    def toggle(self, request, pk=None):
        schedule = self.get_object()
        schedule.is_active = not schedule.is_active
        schedule.next_run_at = (
            _compute_next_run(
                schedule.schedule_type,
                schedule.frequency_minutes,
                schedule.time_of_day,
            )
            if schedule.is_active
            else None
        )
        schedule.save(update_fields=["is_active", "next_run_at", "updated_at"])
        _log_audit(
            request.user,
            "notebook_exec",
            f"[SCHED:TOGGLE | sched={schedule.id} | nb={schedule.notebook_id}] is_active={schedule.is_active}",
            200,
            f"/api/notebooks/schedules/{schedule.id}/toggle",
            "POST",
        )
        return Response(self.get_serializer(schedule).data)

    @action(detail=True, methods=["get"])
    def runs(self, request, pk=None):
        schedule = self.get_object()
        limit = max(1, min(200, int(request.query_params.get("limit", 50))))
        qs = schedule.runs.select_related("schedule", "schedule__notebook", "schedule__owner")[:limit]
        return Response({"runs": NotebookScheduleRunSerializer(qs, many=True).data})

    @action(detail=False, methods=["get"])
    def runs_all(self, request):
        limit = max(1, min(200, int(request.query_params.get("limit", 50))))
        qs = NotebookScheduleRun.objects.select_related(
            "schedule", "schedule__notebook", "schedule__owner"
        )
        if not self._is_global(request.user):
            qs = qs.filter(schedule__owner=request.user)
        return Response({"runs": NotebookScheduleRunSerializer(qs[:limit], many=True).data})

    @action(
        detail=False,
        methods=["get"],
        permission_classes=[IsInternalScheduler],
    )
    def due(self, request):
        now = timezone.now()
        qs = NotebookSchedule.objects.select_related("notebook", "owner").filter(
            Q(is_active=True) & Q(next_run_at__isnull=False) & Q(next_run_at__lte=now)
        )
        return Response({"schedules": [_bundle_schedule(s) for s in qs]})

    @action(
        detail=True,
        methods=["get"],
        permission_classes=[IsInternalScheduler],
    )
    def bundle(self, request, pk=None):
        try:
            schedule = NotebookSchedule.objects.select_related("notebook", "owner").get(pk=pk)
        except NotebookSchedule.DoesNotExist:
            return Response({"detail": "Agendamento não encontrado."}, status=status.HTTP_404_NOT_FOUND)
        return Response(_bundle_schedule(schedule))

    @action(
        detail=True,
        methods=["post"],
        permission_classes=[IsInternalScheduler],
    )
    def record_run(self, request, pk=None):
        try:
            schedule = NotebookSchedule.objects.select_related("notebook", "owner").get(pk=pk)
        except NotebookSchedule.DoesNotExist:
            return Response({"detail": "Agendamento não encontrado."}, status=status.HTTP_404_NOT_FOUND)

        data = request.data or {}
        now = timezone.now()
        started_at = parse_datetime(str(data.get("started_at") or "")) or now
        finished_at = parse_datetime(str(data.get("finished_at") or "")) or now
        run_status = str(data.get("status") or "error")
        trigger = str(data.get("trigger") or "scheduled")
        duration_ms = float(data.get("duration_ms") or 0.0)
        cells_total = int(data.get("cells_total") or 0)
        cells_ok = int(data.get("cells_ok") or 0)
        cells_error = int(data.get("cells_error") or 0)
        error_summary = str(data.get("error_summary") or "")[:2000]

        run = NotebookScheduleRun.objects.create(
            schedule=schedule,
            trigger=trigger,
            status=run_status,
            cells_total=cells_total,
            cells_ok=cells_ok,
            cells_error=cells_error,
            duration_ms=duration_ms,
            error_summary=error_summary,
            started_at=started_at,
            finished_at=finished_at,
        )

        schedule.last_run_at = finished_at
        schedule.last_status = run_status
        schedule.last_duration_ms = duration_ms
        schedule.last_error = error_summary
        schedule.next_run_at = (
            _compute_next_run(
                schedule.schedule_type,
                schedule.frequency_minutes,
                schedule.time_of_day,
                finished_at,
            )
            if schedule.is_active
            else None
        )
        schedule.save(
            update_fields=[
                "last_run_at",
                "last_status",
                "last_duration_ms",
                "last_error",
                "next_run_at",
                "updated_at",
            ]
        )

        run_path = f"/api/notebooks/schedules/{schedule.id}/run"
        for ev in data.get("audit_events") or []:
            _log_audit(
                schedule.owner,
                str(ev.get("event_type") or "notebook_query"),
                str(ev.get("details") or ""),
                int(ev.get("status_code") or 200),
                run_path,
                "POST",
            )

        summary_event_type = (
            "malicious_notebook"
            if run_status == "blocked"
            else ("notebook_error" if run_status == "error" else "notebook_exec")
        )
        summary_code = 403 if run_status == "blocked" else (500 if run_status == "error" else 200)
        details = (
            f"[SCHED:{trigger.upper()} | {schedule.notebook.kernel.upper()} | "
            f"sched={schedule.id} | name={schedule.name} | nb={schedule.notebook_id}] "
            f"status={run_status} cells={cells_ok}/{cells_total} dur={duration_ms}ms"
        )
        if error_summary:
            details += f" | ERR: {error_summary}"
        _log_audit(schedule.owner, summary_event_type, details, summary_code, run_path, "POST")

        payload = NotebookScheduleRunSerializer(run).data
        payload["audit_forwarded"] = True
        return Response(payload, status=status.HTTP_201_CREATED)

