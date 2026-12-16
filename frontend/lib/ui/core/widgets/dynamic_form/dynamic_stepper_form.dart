import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import '../../theme/app_tokens.dart';
import 'dynamic_form.dart';
import 'dynamic_form_field.dart';

/// Definition of a single step inside [DynamicStepperForm].
@immutable
class DynamicFormStep {
  const DynamicFormStep({
    required this.title,
    this.subtitle,
    required this.fields,
  });

  final String title;
  final String? subtitle;
  final List<DynamicFieldSchema> fields;
}

/// Multi-step wizard form that validates each [DynamicFormStep] before
/// advancing and aggregates all values on completion.
class DynamicStepperForm extends StatefulWidget {
  const DynamicStepperForm({
    super.key,
    required this.steps,
    required this.onCompleted,
    this.initialValues = const {},
    this.type = StepperType.vertical,
    this.nextLabel = 'Próximo',
    this.backLabel = 'Voltar',
    this.finishLabel = 'Concluir',
  });

  final List<DynamicFormStep> steps;
  final ValueChanged<Map<String, Object?>> onCompleted;
  final Map<String, Object?> initialValues;
  final StepperType type;
  final String nextLabel;
  final String backLabel;
  final String finishLabel;

  @override
  State<DynamicStepperForm> createState() => _DynamicStepperFormState();
}

class _DynamicStepperFormState extends State<DynamicStepperForm> {
  int _currentStep = 0;
  late final List<GlobalKey<DynamicFormState>> _stepKeys;
  late final Map<String, Object?> _aggregatedValues;

  @override
  void initState() {
    super.initState();
    _stepKeys = List.generate(
      widget.steps.length,
      (_) => GlobalKey<DynamicFormState>(),
    );
    _aggregatedValues = Map<String, Object?>.from(widget.initialValues);
  }

  void _onStepContinue() {
    final currentState = _stepKeys[_currentStep].currentState;
    if (currentState == null || !currentState.validate()) {
      return;
    }

    _aggregatedValues.addAll(currentState.values);

    if (_currentStep < widget.steps.length - 1) {
      setState(() => _currentStep++);
    } else {
      widget.onCompleted(Map<String, Object?>.unmodifiable(_aggregatedValues));
    }
  }

  void _onStepCancel() {
    if (_currentStep > 0) {
      setState(() => _currentStep--);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.steps.isEmpty) {
      return const SizedBox.shrink();
    }

    return Stepper(
      type: widget.type,
      currentStep: _currentStep,
      onStepContinue: _onStepContinue,
      onStepCancel: _onStepCancel,
      onStepTapped: (index) {
        if (index < _currentStep) {
          setState(() => _currentStep = index);
        } else if (index > _currentStep) {
          final currentState = _stepKeys[_currentStep].currentState;
          if (currentState != null && currentState.validate()) {
            _aggregatedValues.addAll(currentState.values);
            setState(() => _currentStep = index);
          }
        }
      },
      controlsBuilder: (context, details) {
        final isLast = _currentStep == widget.steps.length - 1;
        return Padding(
          padding: const EdgeInsets.only(top: AppTokens.space12),
          child: Row(
            children: [
              FilledButton(
                onPressed: details.onStepContinue,
                child: Text(
                  context.t(isLast ? widget.finishLabel : widget.nextLabel),
                ),
              ),
              if (_currentStep > 0) ...[
                const SizedBox(width: AppTokens.space8),
                TextButton(
                  onPressed: details.onStepCancel,
                  child: Text(context.t(widget.backLabel)),
                ),
              ],
            ],
          ),
        );
      },
      steps: [
        for (var i = 0; i < widget.steps.length; i++)
          Step(
            title: Text(context.t(widget.steps[i].title)),
            subtitle: widget.steps[i].subtitle != null
                ? Text(context.t(widget.steps[i].subtitle!))
                : null,
            isActive: i <= _currentStep,
            state: i < _currentStep ? StepState.complete : StepState.indexed,
            content: DynamicForm(
              key: _stepKeys[i],
              fields: widget.steps[i].fields,
              initialValues: _aggregatedValues,
              onChanged: (values) => _aggregatedValues.addAll(values),
            ),
          ),
      ],
    );
  }
}
