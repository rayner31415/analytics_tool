import 'package:flutter/material.dart';

import '../../../../app/router/app_routes.dart';

enum RepositoryNodeType {
  folder('folder', 'Pasta', Icons.folder_rounded),
  sqlQuery('sql_query', 'Consulta SQL', Icons.code_rounded),
  visualAi('visual_ai', 'Visualização IA', Icons.auto_awesome_rounded),
  report('report', 'Relatório', Icons.collections_bookmark_rounded),
  dashboard('dashboard', 'Dashboard', Icons.view_quilt_rounded),
  workspace('workspace', 'Workspace', Icons.apartment_rounded),
  inflation('inflation', 'Análise de Inflação', Icons.trending_up_rounded),
  statistical('statistical', 'Análise Estatística', Icons.functions_rounded),
  methodology('methodology', 'Metodologia', Icons.menu_book_rounded),
  notebook('notebook', 'Notebook (.ipynb)', Icons.science_rounded);

  const RepositoryNodeType(this.apiValue, this.label, this.icon);

  final String apiValue;
  final String label;
  final IconData icon;

  static RepositoryNodeType fromApiValue(String? value) {
    return RepositoryNodeType.values.firstWhere(
      (e) => e.apiValue == value,
      orElse: () => RepositoryNodeType.folder,
    );
  }

  Color accentColor(ColorScheme scheme) {
    return switch (this) {
      RepositoryNodeType.folder => const Color(0xFF4BA3C7),
      RepositoryNodeType.sqlQuery => const Color(0xFF6366F1),
      RepositoryNodeType.visualAi => const Color(0xFFEC4899),
      RepositoryNodeType.report => const Color(0xFFF59E0B),
      RepositoryNodeType.dashboard => const Color(0xFF10B981),
      RepositoryNodeType.workspace => const Color(0xFF8B5CF6),
      RepositoryNodeType.inflation => const Color(0xFFEF4444),
      RepositoryNodeType.statistical => const Color(0xFF0EA5E9),
      RepositoryNodeType.methodology => const Color(0xFF14B8A6),
      RepositoryNodeType.notebook => const Color(0xFFA855F7),
    };
  }
}

class RepositoryAncestor {
  const RepositoryAncestor({required this.id, required this.name});

  final int id;
  final String name;

  factory RepositoryAncestor.fromJson(Map<String, Object?> json) {
    return RepositoryAncestor(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
    );
  }
}

class RepositoryOwner {
  const RepositoryOwner({
    required this.id,
    required this.username,
    required this.email,
    required this.role,
  });

  final int id;
  final String username;
  final String email;
  final String role;

  String get displayName => email.isNotEmpty ? email : username;

  factory RepositoryOwner.fromJson(Map<String, Object?> json) {
    return RepositoryOwner(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: (json['username'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      role: (json['role'] ?? '').toString(),
    );
  }
}

class AvailableRepositoryResource {
  const AvailableRepositoryResource({
    required this.nodeType,
    required this.resourceId,
    required this.name,
    required this.description,
    required this.ownerId,
    required this.metadata,
  });

  final RepositoryNodeType nodeType;
  final String resourceId;
  final String name;
  final String description;
  final int? ownerId;
  final Map<String, Object?> metadata;

  factory AvailableRepositoryResource.fromJson(Map<String, Object?> json) {
    return AvailableRepositoryResource(
      nodeType: RepositoryNodeType.fromApiValue(json['node_type']?.toString()),
      resourceId: (json['resource_id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      description: (json['description'] ?? '').toString(),
      ownerId: (json['owner_id'] as num?)?.toInt(),
      metadata: (json['metadata'] is Map)
          ? (json['metadata'] as Map).cast<String, Object?>()
          : const {},
    );
  }
}

class RepositoryNode {
  const RepositoryNode({
    required this.id,
    required this.ownerId,
    required this.ownerEmail,
    required this.ownerUsername,
    required this.parentId,
    required this.depth,
    required this.numchild,
    required this.name,
    required this.nodeType,
    required this.description,
    required this.icon,
    required this.color,
    required this.resourceId,
    required this.metadata,
    required this.ancestors,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int ownerId;
  final String ownerEmail;
  final String ownerUsername;
  final int? parentId;
  final int depth;
  final int numchild;
  final String name;
  final RepositoryNodeType nodeType;
  final String description;
  final String icon;
  final String color;
  final String resourceId;
  final Map<String, Object?> metadata;
  final List<RepositoryAncestor> ancestors;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isFolder => nodeType == RepositoryNodeType.folder;

  String get ownerLabel => ownerEmail.isNotEmpty ? ownerEmail : ownerUsername;

  String get fullPath {
    final parts = [...ancestors.map((a) => a.name), name];
    return '/${parts.join('/')}';
  }

  String? targetRoute() {
    return switch (nodeType) {
      RepositoryNodeType.folder => null,
      RepositoryNodeType.sqlQuery => AppRoutes.analyticsExplorer,
      RepositoryNodeType.visualAi => AppRoutes.visualAnalytics,
      RepositoryNodeType.report => AppRoutes.reportBuilder,
      RepositoryNodeType.dashboard => resourceId.isNotEmpty
          ? '${AppRoutes.dashboardView}?id=$resourceId'
          : AppRoutes.dashboardsList,
      RepositoryNodeType.workspace => AppRoutes.accounts,
      RepositoryNodeType.inflation => AppRoutes.inflationBuilder,
      RepositoryNodeType.statistical => AppRoutes.statisticalLab,
      RepositoryNodeType.methodology => AppRoutes.statisticalLab,
      RepositoryNodeType.notebook => AppRoutes.notebooks,
    };
  }

  factory RepositoryNode.fromJson(Map<String, Object?> json) {
    final rawAncestors = json['ancestors'] as List? ?? const [];
    return RepositoryNode(
      id: (json['id'] as num?)?.toInt() ?? 0,
      ownerId: (json['owner'] as num?)?.toInt() ?? 0,
      ownerEmail: (json['owner_email'] ?? '').toString(),
      ownerUsername: (json['owner_username'] ?? '').toString(),
      parentId: (json['parent_id'] as num?)?.toInt(),
      depth: (json['depth'] as num?)?.toInt() ?? 1,
      numchild: (json['numchild'] as num?)?.toInt() ?? 0,
      name: (json['name'] ?? '').toString(),
      nodeType: RepositoryNodeType.fromApiValue(json['node_type']?.toString()),
      description: (json['description'] ?? '').toString(),
      icon: (json['icon'] ?? '').toString(),
      color: (json['color'] ?? '').toString(),
      resourceId: (json['resource_id'] ?? '').toString(),
      metadata: (json['metadata'] is Map)
          ? (json['metadata'] as Map).cast<String, Object?>()
          : const {},
      ancestors: rawAncestors
          .whereType<Map>()
          .map((e) => RepositoryAncestor.fromJson(e.cast<String, Object?>()))
          .toList(),
      createdAt: DateTime.tryParse((json['created_at'] ?? '').toString()),
      updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
    );
  }
}

