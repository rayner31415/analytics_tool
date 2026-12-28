import 'package:flutter/foundation.dart';

/// Centralized, easily configurable RBAC access policy for the frontend.
///
/// Supports dynamic multi-profile access resolved by `core_django`
/// (`/api/access-profiles/my_access/`).
abstract final class AccessPolicy {
  /// Incremented whenever effective profile access changes so the sidebar
  /// and views rebuild immediately without requiring logout.
  static final ValueNotifier<int> accessRevision = ValueNotifier<int>(0);

  /// Roles allowed to create, edit, and delete dashboards when no profiles override.
  static const Set<String> dashboardEditorRoles = {
    'admin',
    'manager_global',
    'manager_client',
    'bi',
  };

  static Set<String>? _allowedModules;
  static Map<String, bool> _permissions = const {};
  static List<String> _profileNames = const [];
  static bool _hasProfiles = false;
  static bool _accessLoaded = false;

  static Set<String>? get allowedModules => _allowedModules;
  static Map<String, bool> get permissions => _permissions;
  static List<String> get profileNames => _profileNames;
  static bool get hasProfiles => _hasProfiles;
  static bool get accessLoaded => _accessLoaded;

  /// Updates the cached effective access returned by `/api/access-profiles/my_access/`.
  static void applyEffectiveAccess(Map<String, dynamic> payload) {
    _hasProfiles = payload['has_profiles'] == true;
    _accessLoaded = true;
    final rawMods = payload['allowed_modules'];
    if (rawMods is List) {
      _allowedModules = rawMods.map((e) => e.toString().trim()).toSet();
    } else {
      _allowedModules = null;
    }
    final rawPerms = payload['permissions'];
    if (rawPerms is Map) {
      _permissions = rawPerms.map((k, v) => MapEntry(k.toString(), v == true));
    } else {
      _permissions = const {};
    }
    final rawNames = payload['profile_names'];
    if (rawNames is List) {
      _profileNames = rawNames.map((e) => e.toString()).toList();
    } else {
      _profileNames = const [];
    }
    accessRevision.value++;
  }

  /// Clears cached profile access (call on logout).
  static void clearEffectiveAccess() {
    _allowedModules = null;
    _permissions = const {};
    _profileNames = const [];
    _hasProfiles = false;
    _accessLoaded = false;
    accessRevision.value++;
  }

  /// True when a non-admin user has been loaded and has zero active profiles.
  static bool needsProfileAssignment(String role) =>
      role != 'admin' && _accessLoaded && !_hasProfiles;

  static bool canAccessPath(String path, String role) {
    if (role == 'admin') return true;
    if (!_accessLoaded) return false;
    if (!_hasProfiles) return false;
    final mods = _allowedModules;
    if (mods == null) return true;
    return mods.contains('*') || mods.contains(path);
  }

  static bool hasPermission(String key, String role) {
    if (role == 'admin') return true;
    if (!_hasProfiles) return false;
    return _permissions[key] == true;
  }

  static bool canEditDashboards(String role) {
    if (role == 'admin') return true;
    if (_hasProfiles) return _permissions['can_edit_dashboards'] == true;
    return dashboardEditorRoles.contains(role);
  }
}
