"""Modular helper resolving which `Client` records a user may access.

Rule (single source of truth):
1. Superusers, `admin`, and `manager_global` have global access to all clients.
2. If the user has one or more `assigned_clients` explicitly linked, ONLY those
   clients are returned (`source = "explicit"`).
3. Otherwise, if the user belongs to an `agency`, inherit all clients linked to
   that agency (`source = "agency"`).
4. Otherwise, no clients (`source = "none"`).
"""

from __future__ import annotations

from django.db.models import Q, QuerySet

from .models import Client, User


def resolve_accessible_clients(user: User) -> tuple[QuerySet[Client], str]:
    base_qs = Client.objects.select_related("agency").prefetch_related(
        "agencies", "agencies__country"
    )
    if not user or not user.is_authenticated:
        return base_qs.none(), "none"

    if user.is_superuser or user.role in {
        User.Role.ADMIN,
        User.Role.MANAGER_GLOBAL,
    }:
        return base_qs.distinct(), "global"

    if user.assigned_clients.exists():
        return (
            base_qs.filter(assigned_users__id=user.id).distinct(),
            "explicit",
        )

    if user.agency_id:
        return (
            base_qs.filter(
                Q(agencies__id=user.agency_id) | Q(agency_id=user.agency_id)
            ).distinct(),
            "agency",
        )

    return base_qs.none(), "none"

