from .models import AuditLog


class AuditLogMiddleware:
    """Automatically records API requests made by users."""

    def __init__(self, get_response):
        self.get_response = get_response

    def __call__(self, request):
        response = self.get_response(request)

        if request.path.startswith("/api/") and not (
            request.path.startswith("/api/audit/") and request.method == "GET"
        ):
            user = getattr(request, "user", None)
            is_auth = bool(user and user.is_authenticated)
            AuditLog.objects.create(
                user=user if is_auth else None,
                user_email=user.email if is_auth else "anonymous",
                method=request.method,
                path=request.path[:512],
                status_code=response.status_code,
                ip_address=request.META.get("REMOTE_ADDR", "")[:64],
            )

        return response

