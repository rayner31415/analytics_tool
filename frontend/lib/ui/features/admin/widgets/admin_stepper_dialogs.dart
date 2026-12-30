import 'package:flutter/material.dart';

import '../../../../data/services/core_django_client.dart';
import '../../../core/l10n/app_localizations.dart';
import '../../../core/widgets/dynamic_form/dynamic_form.dart';
import '../../../core/widgets/dynamic_form/dynamic_form_field.dart';
import '../../../core/widgets/dynamic_form/dynamic_stepper_form.dart';
import '../../../core/messaging/app_messaging.dart';

List<int> _parseIntList(Object? raw) {
  if (raw is! List) return const [];
  return raw
      .map((e) => int.tryParse('$e'))
      .whereType<int>()
      .toList();
}

List<String> _toStringIds(Object? raw) {
  if (raw is! List) return const [];
  return raw.map((e) => '$e').toList();
}

/// Shows a 2-step [DynamicStepperForm] dialog to create or edit a multi-agency Client.
Future<bool> showClientStepperDialog(
  BuildContext context, {
  required CoreDjangoClient client,
  required List<Map<String, Object?>> agencies,
  required List<String> availableTables,
  Map<String, Object?>? existing,
}) async {
  final isEdit = existing != null;
  final existingId = existing?['id'] as int?;
  final initialAgencyIds = _toStringIds(existing?['agencies']);
  if (initialAgencyIds.isEmpty && existing?['agency'] != null) {
    initialAgencyIds.add('${existing!['agency']}');
  }

  final initialValues = <String, Object?>{
    if (isEdit) 'name': existing['name'],
    if (isEdit) 'code': existing['code'],
    if (isEdit) 'is_active': existing['is_active'] ?? true,
    'agencies': initialAgencyIds,
    'allowed_tables': _toStringIds(existing?['allowed_tables']),
  };

  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => _StepperDialogShell(
      title: isEdit ? 'Editar Cliente' : 'Novo Cliente',
      subtitle: 'Configure os dados cadastrais e associe uma ou mais agências.',
      icon: Icons.business_center_rounded,
      child: DynamicStepperForm(
        type: StepperType.horizontal,
        initialValues: initialValues,
        finishLabel: isEdit ? 'Salvar Alterações' : 'Criar Cliente',
        steps: [
          DynamicFormStep(
            title: 'Identificação',
            subtitle: 'Nome e código',
            fields: [
              DynamicFieldSchema(
                name: 'name',
                label: AppLocalizations.tr('Nome do Cliente'),
                prefixIcon: Icons.badge_outlined,
                required: true,
              ),
              DynamicFieldSchema(
                name: 'code',
                label: AppLocalizations.tr('Código'),
                prefixIcon: Icons.tag_rounded,
                required: true,
              ),
              if (isEdit)
                DynamicFieldSchema(
                  name: 'is_active',
                  label: AppLocalizations.tr('Ativo'),
                  type: DynamicFieldType.switchField,
                ),
            ],
          ),
          DynamicFormStep(
            title: 'Agências',
            subtitle: 'Vínculo multi-agência',
            fields: [
              DynamicFieldSchema(
                name: 'agencies',
                label: 'Agências vinculadas a este cliente',
                helperText:
                    'Usuários das agências selecionadas terão acesso a este cliente.',
                type: DynamicFieldType.multiSelect,
                options: agencies
                    .map(
                      (a) => DynamicSelectOption(
                        value: '${a['id']}',
                        label: '${a['name']} (${a['country_name'] ?? ''})',
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          DynamicFormStep(
            title: 'Tabelas',
            subtitle: 'Acesso a dados',
            fields: [
              DynamicFieldSchema(
                name: 'allowed_tables',
                label: 'Tabelas permitidas para este cliente (Nível 2)',
                helperText:
                    'Hierarquia Agência → Cliente → Usuário. Se vazio, herda as tabelas da agência.',
                type: DynamicFieldType.multiSelect,
                options: availableTables
                    .map((t) => DynamicSelectOption(value: t, label: t))
                    .toList(),
              ),
            ],
          ),
        ],
        onCompleted: (values) async {
          try {
            final agencyIds = _parseIntList(values['agencies']);
            final allowedTables = _toStringIds(values['allowed_tables']);
            if (isEdit && existingId != null) {
              await client.updateClient(existingId, {
                'name': values['name'],
                'code': values['code'],
                'agencies': agencyIds,
                'allowed_tables': allowedTables,
                'is_active': values['is_active'] ?? true,
              });
            } else {
              await client.createClient(
                name: '${values['name']}',
                code: '${values['code']}',
                agencyIds: agencyIds,
                allowedTables: allowedTables,
              );
            }
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop(true);
          } catch (e) {
            if (dialogCtx.mounted) {
              ScaffoldMessenger.of(dialogCtx).showSnackBar(
                SnackBar(content: Text('Erro ao salvar cliente: ${AppMessaging.extractMessage(e)}')),
              );
            }
          }
        },
      ),
    ),
  );
  return saved == true;
}

/// Shows a 3-step [DynamicStepperForm] dialog to create or edit an Agency,
/// assign multiple Clients (N:N), and assign Users to that Agency.
Future<bool> showAgencyStepperDialog(
  BuildContext context, {
  required CoreDjangoClient client,
  required List<Map<String, Object?>> countries,
  required List<Map<String, Object?>> clients,
  required List<Map<String, Object?>> users,
  required List<String> availableTables,
  Map<String, Object?>? existing,
}) async {
  final isEdit = existing != null;
  final existingId = existing?['id'] as int?;

  final initialClientIds = _toStringIds(existing?['clients']);
  final initialUserIds = existingId == null
      ? <String>[]
      : users
          .where((u) => u['agency'] == existingId)
          .map((u) => '${u['id']}')
          .toList();

  final initialValues = <String, Object?>{
    if (isEdit) 'name': existing['name'],
    if (isEdit) 'code': existing['code'],
    if (isEdit) 'country': existing['country']?.toString(),
    if (isEdit) 'is_active': existing['is_active'] ?? true,
    'clients': initialClientIds,
    'users': initialUserIds,
    'allowed_tables': _toStringIds(existing?['allowed_tables']),
  };

  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => _StepperDialogShell(
      title: isEdit ? 'Editar Agência' : 'Nova Agência',
      subtitle: 'Defina país, clientes atendidos e equipe vinculada à agência.',
      icon: Icons.apartment_rounded,
      child: DynamicStepperForm(
        type: StepperType.horizontal,
        initialValues: initialValues,
        finishLabel: isEdit ? 'Salvar Agência' : 'Criar Agência',
        steps: [
          DynamicFormStep(
            title: 'Dados',
            subtitle: 'Identificação e país',
            fields: [
              DynamicFieldSchema(
                name: 'name',
                label: AppLocalizations.tr('Nome da Agência'),
                prefixIcon: Icons.apartment_outlined,
                required: true,
              ),
              DynamicFieldSchema(
                name: 'code',
                label: AppLocalizations.tr('Código'),
                prefixIcon: Icons.tag_rounded,
                required: true,
              ),
              DynamicFieldSchema(
                name: 'country',
                label: AppLocalizations.tr('País'),
                type: DynamicFieldType.select,
                required: true,
                options: countries
                    .map(
                      (c) => DynamicSelectOption(
                        value: '${c['id']}',
                        label: '${c['name']} (${c['code']})',
                      ),
                    )
                    .toList(),
              ),
              if (isEdit)
                DynamicFieldSchema(
                  name: 'is_active',
                  label: AppLocalizations.tr('Ativo'),
                  type: DynamicFieldType.switchField,
                ),
            ],
          ),
          DynamicFormStep(
            title: 'Clientes',
            subtitle: 'Multi-cliente',
            fields: [
              DynamicFieldSchema(
                name: 'clients',
                label: 'Clientes vinculados à agência',
                helperText: 'Uma agência pode atender vários clientes.',
                type: DynamicFieldType.multiSelect,
                options: clients
                    .map(
                      (c) => DynamicSelectOption(
                        value: '${c['id']}',
                        label: '${c['name']} (${c['code']})',
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          DynamicFormStep(
            title: 'Usuários',
            subtitle: 'Equipe da agência',
            fields: [
              DynamicFieldSchema(
                name: 'users',
                label: 'Usuários pertencentes a esta agência',
                helperText:
                    'Estes usuários verão apenas os clientes vinculados à agência.',
                type: DynamicFieldType.multiSelect,
                options: users
                    .map(
                      (u) => DynamicSelectOption(
                        value: '${u['id']}',
                        label: '${u['email']} (${u['role']})',
                      ),
                    )
                    .toList(),
              ),
            ],
          ),
          DynamicFormStep(
            title: 'Tabelas',
            subtitle: 'Teto da agência',
            fields: [
              DynamicFieldSchema(
                name: 'allowed_tables',
                label: 'Tabelas permitidas para esta agência (Nível 1)',
                helperText:
                    'Define o conjunto base de tabelas acessíveis aos clientes, usuários e LLM desta agência.',
                type: DynamicFieldType.multiSelect,
                options: availableTables
                    .map((t) => DynamicSelectOption(value: t, label: t))
                    .toList(),
              ),
            ],
          ),
        ],
        onCompleted: (values) async {
          try {
            final clientIds = _parseIntList(values['clients']);
            final userIds = _parseIntList(values['users']);
            final allowedTables = _toStringIds(values['allowed_tables']);
            int? agencyId = existingId;
            if (isEdit && existingId != null) {
              await client.updateAgency(existingId, {
                'name': values['name'],
                'code': values['code'],
                'country': int.parse('${values['country']}'),
                'clients': clientIds,
                'allowed_tables': allowedTables,
                'is_active': values['is_active'] ?? true,
              });
            } else {
              final created = await client.createAgency(
                name: '${values['name']}',
                code: '${values['code']}',
                countryId: int.parse('${values['country']}'),
                clientIds: clientIds,
                allowedTables: allowedTables,
              );
              agencyId = (created['id'] as num?)?.toInt();
            }
            if (agencyId != null) {
              await client.assignAgencyUsers(agencyId, userIds);
            }
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop(true);
          } catch (e) {
            if (dialogCtx.mounted) {
              ScaffoldMessenger.of(dialogCtx).showSnackBar(
                SnackBar(content: Text('Erro ao salvar agência: ${AppMessaging.extractMessage(e)}')),
              );
            }
          }
        },
      ),
    ),
  );
  return saved == true;
}

/// Shows a 3-step [DynamicStepperForm] dialog to create or edit a User,
/// assign Role + Agency, and grant access to Reports and Dashboards.
Future<bool> showUserStepperDialog(
  BuildContext context, {
  required CoreDjangoClient client,
  required List<Map<String, Object?>> countries,
  required List<Map<String, Object?>> agencies,
  required List<Map<String, Object?>> reports,
  required List<Map<String, Object?>> dashboards,
  required List<String> availableTables,
  Map<String, Object?>? existing,
}) async {
  final isEdit = existing != null;
  final existingId = existing?['id'] as int?;

  final initialValues = <String, Object?>{
    if (isEdit) 'username': existing['username'],
    if (isEdit) 'email': existing['email'],
    if (isEdit) 'first_name': existing['first_name'] ?? '',
    if (isEdit) 'last_name': existing['last_name'] ?? '',
    'role': isEdit ? (existing['role'] ?? 'analyst') : 'analyst',
    if (isEdit && existing['country'] != null)
      'country': '${existing['country']}',
    if (isEdit && existing['agency'] != null) 'agency': '${existing['agency']}',
    'is_active': isEdit ? (existing['is_active'] ?? true) : true,
    'report_ids': _toStringIds(existing?['shared_report_ids']),
    'dashboard_ids': _toStringIds(existing?['shared_dashboard_ids']),
    'allowed_tables': _toStringIds(existing?['allowed_tables']),
    'can_edit_shared': false,
  };

  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => _StepperDialogShell(
      title: isEdit ? 'Editar Usuário & Acessos' : 'Novo Usuário',
      subtitle:
          'Configure credenciais, agência e acessos a relatórios e dashboards.',
      icon: Icons.manage_accounts_rounded,
      child: DynamicStepperForm(
        type: StepperType.horizontal,
        initialValues: initialValues,
        finishLabel: isEdit ? 'Salvar Usuário' : 'Criar Usuário',
        steps: [
          DynamicFormStep(
            title: 'Perfil',
            subtitle: 'Credenciais',
            fields: [
              DynamicFieldSchema(
                name: 'username',
                label: AppLocalizations.tr('Username'),
                prefixIcon: Icons.person_outline_rounded,
                required: true,
              ),
              DynamicFieldSchema(
                name: 'email',
                label: AppLocalizations.tr('E-mail'),
                type: DynamicFieldType.email,
                prefixIcon: Icons.email_outlined,
                required: true,
              ),
              DynamicFieldSchema(
                name: 'password',
                label: isEdit
                    ? 'Nova Senha (opcional)'
                    : 'Senha (mín. 6 caracteres)',
                type: DynamicFieldType.password,
                prefixIcon: Icons.lock_outline_rounded,
                required: !isEdit,
                minLength: 6,
              ),
            ],
          ),
          DynamicFormStep(
            title: 'Agência & Papel',
            subtitle: 'Escopo RBAC',
            fields: [
              DynamicFieldSchema(
                name: 'role',
                label: AppLocalizations.tr('Perfil (RBAC)'),
                type: DynamicFieldType.select,
                required: true,
                options: const [
                  DynamicSelectOption(value: 'admin', label: 'Admin'),
                  DynamicSelectOption(
                    value: 'manager_global',
                    label: 'Manager Global',
                  ),
                  DynamicSelectOption(
                    value: 'manager_client',
                    label: 'Manager Client',
                  ),
                  DynamicSelectOption(value: 'analyst', label: 'Analista'),
                  DynamicSelectOption(value: 'bi', label: 'BI'),
                  DynamicSelectOption(
                    value: 'data_scientist',
                    label: 'Data Scientist',
                  ),
                ],
              ),
              DynamicFieldSchema(
                name: 'agency',
                label: 'Agência (define clientes visíveis)',
                type: DynamicFieldType.select,
                options: agencies
                    .map(
                      (a) => DynamicSelectOption(
                        value: '${a['id']}',
                        label: '${a['name']}',
                      ),
                    )
                    .toList(),
              ),
              DynamicFieldSchema(
                name: 'country',
                label: AppLocalizations.tr('País'),
                type: DynamicFieldType.select,
                options: countries
                    .map(
                      (c) => DynamicSelectOption(
                        value: '${c['id']}',
                        label: '${c['name']}',
                      ),
                    )
                    .toList(),
              ),
              if (isEdit)
                DynamicFieldSchema(
                  name: 'is_active',
                  label: AppLocalizations.tr('Ativo'),
                  type: DynamicFieldType.switchField,
                ),
            ],
          ),
          DynamicFormStep(
            title: 'Acessos',
            subtitle: 'Relatórios e Dashboards',
            fields: [
              DynamicFieldSchema(
                name: 'report_ids',
                label: 'Relatórios liberados',
                type: DynamicFieldType.multiSelect,
                options: reports
                    .map(
                      (r) => DynamicSelectOption(
                        value: '${r['id']}',
                        label: '${r['title']}',
                      ),
                    )
                    .toList(),
              ),
              DynamicFieldSchema(
                name: 'dashboard_ids',
                label: 'Dashboards liberados',
                type: DynamicFieldType.multiSelect,
                options: dashboards
                    .map(
                      (d) => DynamicSelectOption(
                        value: '${d['id']}',
                        label: '${d['title']}',
                      ),
                    )
                    .toList(),
              ),
              DynamicFieldSchema(
                name: 'allowed_tables',
                label: 'Tabelas permitidas para este usuário (Nível 3)',
                helperText:
                    'Restringe ainda mais o acesso (Data Lake, Visual IA e LLM). Se vazio, herda da Agência/Clientes.',
                type: DynamicFieldType.multiSelect,
                options: availableTables
                    .map((t) => DynamicSelectOption(value: t, label: t))
                    .toList(),
              ),
              const DynamicFieldSchema(
                name: 'can_edit_shared',
                label: 'Permitir edição nos itens compartilhados',
                type: DynamicFieldType.switchField,
              ),
            ],
          ),
        ],
        onCompleted: (values) async {
          try {
            final payload = <String, Object?>{
              'username': values['username'],
              'email': values['email'],
              'role': values['role'] ?? 'analyst',
              'is_active': values['is_active'] ?? true,
              'agency': (values['agency'] is String &&
                      (values['agency'] as String).isNotEmpty)
                  ? int.parse(values['agency'] as String)
                  : null,
              'country': (values['country'] is String &&
                      (values['country'] as String).isNotEmpty)
                  ? int.parse(values['country'] as String)
                  : null,
              'allowed_tables': _toStringIds(values['allowed_tables']),
            };
            final pwd = (values['password'] as String?)?.trim() ?? '';
            if (pwd.isNotEmpty) payload['password'] = pwd;

            int? targetUserId = existingId;
            if (isEdit && existingId != null) {
              await client.updateUser(existingId, payload);
            } else {
              final created = await client.createUser(payload);
              targetUserId = (created['id'] as num?)?.toInt();
            }

            if (targetUserId != null) {
              await client.updateUserAccess(
                targetUserId,
                reportIds: _parseIntList(values['report_ids']),
                dashboardIds: _parseIntList(values['dashboard_ids']),
                allowedTables: _toStringIds(values['allowed_tables']),
                canEdit: values['can_edit_shared'] == true,
              );
            }
            if (dialogCtx.mounted) Navigator.of(dialogCtx).pop(true);
          } catch (e) {
            if (dialogCtx.mounted) {
              ScaffoldMessenger.of(dialogCtx).showSnackBar(
                SnackBar(content: Text('Erro ao salvar usuário: ${AppMessaging.extractMessage(e)}')),
              );
            }
          }
        },
      ),
    ),
  );
  return saved == true;
}

/// Clean dialog for Country CRUD.
Future<bool> showCountryFormDialog(
  BuildContext context, {
  required CoreDjangoClient client,
  Map<String, Object?>? existing,
}) async {
  final isEdit = existing != null;
  final existingId = existing?['id'] as int?;
  final saved = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Text(isEdit ? 'Editar País' : 'Novo País'),
      content: SizedBox(
        width: 400,
        child: DynamicForm(
          initialValues: isEdit
              ? {
                  'name': existing['name'],
                  'code': existing['code'],
                  'is_active': existing['is_active'] ?? true,
                }
              : const {},
          fields: [
            DynamicFieldSchema(
              name: 'name',
              label: AppLocalizations.tr('Nome'),
              required: true,
            ),
            DynamicFieldSchema(
              name: 'code',
              label: AppLocalizations.tr('Código (ex: BR, US)'),
              required: true,
            ),
            if (isEdit)
              DynamicFieldSchema(
                name: 'is_active',
                label: AppLocalizations.tr('Ativo'),
                type: DynamicFieldType.switchField,
              ),
          ],
          submitLabel: isEdit ? 'Salvar' : 'Criar País',
          onSubmit: (values) async {
            try {
              if (isEdit && existingId != null) {
                await client.updateCountry(existingId, {
                  'name': values['name'],
                  'code': values['code'],
                  'is_active': values['is_active'] ?? true,
                });
              } else {
                await client.createCountry(
                  name: '${values['name']}',
                  code: '${values['code']}',
                );
              }
              if (dialogCtx.mounted) Navigator.of(dialogCtx).pop(true);
            } catch (e) {
              if (dialogCtx.mounted) {
                ScaffoldMessenger.of(dialogCtx).showSnackBar(
                  SnackBar(content: Text('Erro ao salvar país: ${AppMessaging.extractMessage(e)}')),
                );
              }
            }
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogCtx).pop(false),
          child: Text(AppLocalizations.tr('Cancelar')),
        ),
      ],
    ),
  );
  return saved == true;
}

class _StepperDialogShell extends StatelessWidget {
  const _StepperDialogShell({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Dialog(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: SizedBox(
        width: 680,
        height: 580,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 14, 14),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.45),
                  ),
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: scheme.primary),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          subtitle,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Expanded(child: child),
          ],
        ),
      ),
    );
  }
}

