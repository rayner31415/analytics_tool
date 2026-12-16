import 'dart:convert';

import 'package:flutter/material.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/dynamic_form/dynamic_form.dart';
import '../../../core/widgets/dynamic_form/dynamic_form_field.dart';
import '../../../core/widgets/dynamic_form/dynamic_stepper_form.dart';

import '../../../core/l10n/app_localizations.dart';
/// Example screen showcasing [DynamicForm] and [DynamicStepperForm].
class FormsDemoView extends StatefulWidget {
  const FormsDemoView({super.key});

  @override
  State<FormsDemoView> createState() => _FormsDemoViewState();
}

class _FormsDemoViewState extends State<FormsDemoView> {
  bool _showStepper = false;
  Map<String, Object?>? _lastSubmitted;

  List<DynamicFieldSchema> get _singleFormFields => [
    DynamicFieldSchema(
      name: 'name',
      label: AppLocalizations.tr('Nome completo'),
      hint: 'Ex: Ana Silva',
      type: DynamicFieldType.text,
      required: true,
      minLength: 3,
      prefixIcon: Icons.person_outline,
    ),
    DynamicFieldSchema(
      name: 'email',
      label: AppLocalizations.tr('E-mail corporativo'),
      hint: 'nome@empresa.com',
      type: DynamicFieldType.email,
      required: true,
      prefixIcon: Icons.email_outlined,
    ),
    DynamicFieldSchema(
      name: 'password',
      label: AppLocalizations.tr('Senha'),
      type: DynamicFieldType.password,
      required: true,
      minLength: 6,
      helperText: AppLocalizations.tr('Mínimo de 6 caracteres'),
      prefixIcon: Icons.lock_outline,
    ),
    DynamicFieldSchema(
      name: 'age',
      label: AppLocalizations.tr('Idade'),
      type: DynamicFieldType.number,
      required: true,
      minValue: 18,
      maxValue: 120,
      prefixIcon: Icons.numbers_outlined,
    ),
    DynamicFieldSchema(
      name: 'role',
      label: AppLocalizations.tr('Perfil de acesso'),
      type: DynamicFieldType.select,
      required: true,
      prefixIcon: Icons.badge_outlined,
      options: [
        DynamicSelectOption(value: 'admin', label: AppLocalizations.tr('Administrador')),
        DynamicSelectOption(value: 'analyst', label: AppLocalizations.tr('Analista de Dados')),
        DynamicSelectOption(value: 'viewer', label: AppLocalizations.tr('Visualizador')),
      ],
    ),
    DynamicFieldSchema(
      name: 'modules',
      label: AppLocalizations.tr('Módulos habilitados'),
      type: DynamicFieldType.multiSelect,
      required: true,
      options: [
        DynamicSelectOption(value: 'dashboard', label: AppLocalizations.tr('Dashboard')),
        DynamicSelectOption(value: 'sql_editor', label: AppLocalizations.tr('SQL Editor')),
        DynamicSelectOption(value: 'exports', label: AppLocalizations.tr('Exportações')),
        DynamicSelectOption(value: 'billing', label: AppLocalizations.tr('Faturamento')),
      ],
    ),
    DynamicFieldSchema(
      name: 'startDate',
      label: AppLocalizations.tr('Data de início'),
      type: DynamicFieldType.date,
      required: true,
    ),
    DynamicFieldSchema(
      name: 'bio',
      label: AppLocalizations.tr('Observações'),
      type: DynamicFieldType.multiline,
      hint: 'Detalhes adicionais sobre o usuário...',
    ),
    DynamicFieldSchema(
      name: 'notifications',
      label: AppLocalizations.tr('Receber alertas por e-mail'),
      type: DynamicFieldType.switchField,
      initialValue: true,
    ),
    DynamicFieldSchema(
      name: 'terms',
      label: AppLocalizations.tr('Aceito os termos de uso'),
      type: DynamicFieldType.checkbox,
      required: true,
    ),
  ];

  List<DynamicFormStep> get _stepperSteps => [
    DynamicFormStep(
      title: AppLocalizations.tr('Dados Pessoais'),
      subtitle: AppLocalizations.tr('Identificação e contato'),
      fields: [
        DynamicFieldSchema(
          name: 'name',
          label: AppLocalizations.tr('Nome completo'),
          type: DynamicFieldType.text,
          required: true,
          minLength: 3,
          prefixIcon: Icons.person_outline,
        ),
        DynamicFieldSchema(
          name: 'email',
          label: AppLocalizations.tr('E-mail'),
          type: DynamicFieldType.email,
          required: true,
          prefixIcon: Icons.email_outlined,
        ),
        DynamicFieldSchema(
          name: 'password',
          label: AppLocalizations.tr('Senha'),
          type: DynamicFieldType.password,
          required: true,
          minLength: 6,
          prefixIcon: Icons.lock_outline,
        ),
      ],
    ),
    DynamicFormStep(
      title: AppLocalizations.tr('Permissões'),
      subtitle: AppLocalizations.tr('Perfil e módulos'),
      fields: [
        DynamicFieldSchema(
          name: 'role',
          label: AppLocalizations.tr('Perfil'),
          type: DynamicFieldType.select,
          required: true,
          options: [
            DynamicSelectOption(value: 'admin', label: AppLocalizations.tr('Administrador')),
            DynamicSelectOption(value: 'analyst', label: AppLocalizations.tr('Analista')),
            DynamicSelectOption(value: 'viewer', label: AppLocalizations.tr('Visualizador')),
          ],
        ),
        DynamicFieldSchema(
          name: 'modules',
          label: AppLocalizations.tr('Módulos'),
          type: DynamicFieldType.multiSelect,
          required: true,
          options: [
            DynamicSelectOption(value: 'dashboard', label: AppLocalizations.tr('Dashboard')),
            DynamicSelectOption(value: 'sql_editor', label: AppLocalizations.tr('SQL Editor')),
            DynamicSelectOption(value: 'exports', label: AppLocalizations.tr('Exportações')),
          ],
        ),
      ],
    ),
    DynamicFormStep(
      title: AppLocalizations.tr('Confirmação'),
      subtitle: AppLocalizations.tr('Vigência e aceite'),
      fields: [
        DynamicFieldSchema(
          name: 'startDate',
          label: AppLocalizations.tr('Data de início'),
          type: DynamicFieldType.date,
          required: true,
        ),
        DynamicFieldSchema(
          name: 'notifications',
          label: AppLocalizations.tr('Ativar notificações'),
          type: DynamicFieldType.switchField,
          initialValue: true,
        ),
        DynamicFieldSchema(
          name: 'terms',
          label: AppLocalizations.tr('Confirmo os dados informados'),
          type: DynamicFieldType.checkbox,
          required: true,
        ),
      ],
    ),
  ];

  void _handleSubmitted(Map<String, Object?> values) {
    setState(() => _lastSubmitted = values);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(AppLocalizations.tr('Formulário validado e enviado!'))),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return SingleChildScrollView(
      padding: AppTokens.pagePaddingWide,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Formulários Dinâmicos'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    const SizedBox(height: AppTokens.space4),
                    Text(
                      AppLocalizations.tr('Exemplo de DynamicForm e DynamicStepperForm com validações.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.list_alt_rounded),
                    label: Text(AppLocalizations.tr('Formulário')),
                  ),
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.linear_scale_rounded),
                    label: Text('Stepper'),
                  ),
                ],
                selected: {_showStepper},
                onSelectionChanged: (selection) {
                  setState(() {
                    _showStepper = selection.first;
                    _lastSubmitted = null;
                  });
                },
              ),
            ],
          ),
          const SizedBox(height: AppTokens.space16),
          Card(
            child: Padding(
              padding: AppTokens.cardPadding,
              child: _showStepper
                  ? DynamicStepperForm(
                      steps: _stepperSteps,
                      onCompleted: _handleSubmitted,
                    )
                  : DynamicForm(
                      fields: _singleFormFields,
                      submitLabel: 'Validar e Enviar',
                      onSubmit: _handleSubmitted,
                    ),
            ),
          ),
          if (_lastSubmitted != null) ...[
            const SizedBox(height: AppTokens.space16),
            Card(
              child: Padding(
                padding: AppTokens.cardPadding,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppLocalizations.tr('Dados enviados'),
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: AppTokens.space8),
                    SelectableText(
                      const JsonEncoder.withIndent('  ').convert(
                        _lastSubmitted!.map(
                          (k, v) => MapEntry(
                            k,
                            v is DateTime ? v.toIso8601String() : v,
                          ),
                        ),
                      ),
                      style: const TextStyle(fontFamily: 'monospace'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

