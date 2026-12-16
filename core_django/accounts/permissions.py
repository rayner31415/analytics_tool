from rest_framework import permissions

from .models import User


class IsAdminOrReadOnly(permissions.BasePermission):
    """Only Admin users can create, update, or delete objects; others have read-only access."""

    def has_permission(self, request, view):
        if not request.user or not request.user.is_authenticated:
            return False
        if request.method in permissions.SAFE_METHODS:
            return True
        return request.user.is_superuser or request.user.role == User.Role.ADMIN


class CanManageUsers(permissions.BasePermission):
    """
    - Only Admin can create, update, or delete users.
    - Authenticated users can view their own profile (`/me/`) or read users
      within their own agency (or all users for Admin / Manager Global).
    """

    def has_permission(self, request, view):
        if not request.user or not request.user.is_authenticated:
            return False
        if view.action == "me":
            return True
        if request.method in permissions.SAFE_METHODS:
            return True
        return request.user.is_superuser or request.user.role == User.Role.ADMIN

    def has_object_permission(self, request, view, obj):
        if request.user.is_superuser or request.user.role == User.Role.ADMIN:
            return True
        if request.method not in permissions.SAFE_METHODS:
            return False
        if obj.id == request.user.id:
            return True
        if request.user.role == User.Role.MANAGER_GLOBAL:
            return True
        return (
            request.user.agency_id is not None
            and obj.agency_id == request.user.agency_id
        )


# Perfis autorizados a criar, editar e excluir dashboards.
# Para alterar os acessos, basta editar este conjunto.
DASHBOARD_EDITOR_ROLES = {
    User.Role.ADMIN,
    User.Role.MANAGER_GLOBAL,
    User.Role.MANAGER_CLIENT,
    User.Role.BI,
}


class CanEditDashboards(permissions.BasePermission):
    """Allows read access to authenticated users and write access only to authorized roles."""

    def has_permission(self, request, view):
        if not request.user or not request.user.is_authenticated:
            return False
        if request.method in permissions.SAFE_METHODS:
            return True
        return (
            request.user.is_superuser
            or request.user.role in DASHBOARD_EDITOR_ROLES
        )
