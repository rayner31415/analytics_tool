/// Centralized, easily configurable role-based access policy for the frontend.
abstract final class AccessPolicy {
  /// Roles allowed to create, edit, and delete dashboards.
  static const Set<String> dashboardEditorRoles = {
    'admin',
    'manager_global',
    'manager_client',
    'bi',
  };

  static bool canEditDashboards(String role) =>
      dashboardEditorRoles.contains(role);
}

