import 'dart:convert';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import '../../../data/services/analytics_fastapi_client.dart';
import '../../../data/services/core_django_client.dart';
import '../l10n/app_localizations.dart';
import 'app_tokens.dart';
import 'theme_controller.dart';

/// Dialog that lets the user choose a built-in background image or upload a
/// custom default image (with rhinoceros detection check via FastAPI).
class BackgroundPickerDialog extends StatefulWidget {
  const BackgroundPickerDialog({
    super.key,
    required this.themeController,
    this.coreDjangoClient,
  });

  final ThemeController themeController;
  final CoreDjangoClient? coreDjangoClient;

  static Future<void> show(
    BuildContext context, {
    required ThemeController themeController,
    CoreDjangoClient? coreDjangoClient,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BackgroundPickerDialog(
        themeController: themeController,
        coreDjangoClient: coreDjangoClient,
      ),
    );
  }

  @override
  State<BackgroundPickerDialog> createState() => _BackgroundPickerDialogState();
}

class _BackgroundPickerDialogState extends State<BackgroundPickerDialog> {
  static const int _maxBytes = 4 * 1024 * 1024; // 4 MB cap for localStorage
  static final RegExp _rhinoNameRe = RegExp(
    r'\b(rino|rinoceronte|rinocerontes|rhino|rhinos|rhinoceros|diceros|ceratotherium)\b',
    caseSensitive: false,
  );

  bool _validating = false;
  String? _error;
  String? _info;

  void _pickAndUploadImage() {
    final input = web.HTMLInputElement()
      ..type = 'file'
      ..accept = 'image/png,image/jpeg,image/webp';

    input.onChange.listen((_) {
      final files = input.files;
      if (files == null || files.length == 0) return;
      final file = files.item(0);
      if (file == null) return;

      final filename = file.name;
      final mimeType = file.type.isNotEmpty ? file.type : 'image/jpeg';

      if (file.size > _maxBytes) {
        if (mounted) {
          setState(() {
            _error = AppLocalizations.tr(
              'A imagem deve ter no máximo 4 MB para ser salva como fundo padrão.',
            );
            _info = null;
          });
        }
        return;
      }

      final reader = web.FileReader();
      reader.onLoadEnd.listen((_) async {
        final dataUrl = reader.result?.dartify()?.toString() ?? '';
        if (dataUrl.isEmpty || !dataUrl.contains(',')) return;
        final b64 = dataUrl.split(',').last;

        Uint8List bytes;
        try {
          bytes = base64Decode(b64);
        } catch (_) {
          if (mounted) {
            setState(() {
              _error = AppLocalizations.tr('Não foi possível ler a imagem.');
              _info = null;
            });
          }
          return;
        }

        if (mounted) {
          setState(() {
            _validating = true;
            _error = null;
            _info = null;
          });
        }

        // Fast client-side filename check
        if (_rhinoNameRe.hasMatch(filename)) {
          if (mounted) {
            setState(() {
              _validating = false;
              _error = AppLocalizations.tr(
                'Imagem bloqueada: imagens contendo rinocerontes não são permitidas como fundo.',
              );
            });
          }
          return;
        }

        String? statusInfo;
        final client = widget.coreDjangoClient;
        if (client != null && client.isAuthenticated) {
          try {
            final api = AnalyticsFastApiClient(authClient: client);
            final res = await api.validateBackgroundImage(
              filename: filename,
              imageBase64: b64,
              mimeType: mimeType,
            );
            final allowed = res['allowed'] != false;
            final reason = res['reason']?.toString() ?? '';
            if (!allowed) {
              if (mounted) {
                setState(() {
                  _validating = false;
                  _error = reason.isNotEmpty
                      ? reason
                      : AppLocalizations.tr(
                          'Imagem bloqueada: contém rinoceronte.',
                        );
                });
              }
              return;
            }
            if (reason.isNotEmpty) statusInfo = reason;
          } catch (_) {
            statusInfo = AppLocalizations.tr(
              'Imagem aplicada como fundo padrão (serviço de validação visual indisponível).',
            );
          }
        }

        await widget.themeController.setCustomBackground(
          bytes,
          mimeType: mimeType,
        );
        if (client != null && client.isAuthenticated) {
          try {
            await client.updateMyBackground(
              customDataUrl: dataUrl,
              filename: filename,
            );
          } catch (_) {}
        }

        if (mounted) {
          setState(() {
            _validating = false;
            _info = statusInfo ??
                AppLocalizations.tr(
                  'Imagem personalizada definida como fundo padrão!',
                );
          });
        }
      });
      reader.readAsDataURL(file);
    });

    input.click();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.themeController,
      builder: (context, _) {
        final images = widget.themeController.availableBackgrounds;
        final selected = widget.themeController.backgroundImagePath;
        final customBytes = widget.themeController.customBackgroundBytes;

        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.wallpaper_rounded),
              const SizedBox(width: AppTokens.space8),
              Expanded(
                child: Text(AppLocalizations.tr('Imagem de fundo e cores')),
              ),
              if (widget.themeController.isExtractingColors || _validating)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          content: SizedBox(
            width: 580,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _validating ? null : _pickAndUploadImage,
                      icon: const Icon(Icons.upload_rounded, size: 18),
                      label: Text(
                        _validating
                            ? AppLocalizations.tr('Verificando imagem...')
                            : AppLocalizations.tr('Carregar imagem padrão'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        AppLocalizations.tr(
                          'JPG, PNG ou WebP (máx. 4 MB). Imagens com rinocerontes são bloqueadas.',
                        ),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.errorContainer.withValues(alpha: 0.55),
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                      border: Border.all(color: cs.error.withValues(alpha: 0.5)),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.block_rounded, size: 18, color: cs.error),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onErrorContainer,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (_info != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: cs.primaryContainer.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 18,
                          color: cs.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _info!,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: cs.onPrimaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (customBytes != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppTokens.radiusMd),
                      border: Border.all(color: cs.primary, width: 2),
                    ),
                    child: Row(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(AppTokens.radiusSm),
                          child: Image.memory(
                            customBytes,
                            width: 96,
                            height: 60,
                            fit: BoxFit.cover,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            AppLocalizations.tr(
                              'Imagem personalizada ativa como padrão',
                            ),
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Icon(Icons.check_circle_rounded, color: cs.primary),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                SizedBox(
                  height: 310,
                  child: images.isEmpty
                      ? Center(
                          child: Text(
                            AppLocalizations.tr(
                              'Nenhuma imagem encontrada em assets/images/.',
                            ),
                          ),
                        )
                      : GridView.builder(
                          gridDelegate:
                              const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 140,
                            mainAxisSpacing: AppTokens.space12,
                            crossAxisSpacing: AppTokens.space12,
                            childAspectRatio: 16 / 10,
                          ),
                          itemCount: images.length,
                          itemBuilder: (context, index) {
                            final path = images[index];
                            final isSelected =
                                customBytes == null && path == selected;
                            final fileName = path.split('/').last;

                            return Tooltip(
                              message: fileName,
                              child: InkWell(
                                borderRadius:
                                    BorderRadius.circular(AppTokens.radiusMd),
                                onTap: () async {
                                  setState(() {
                                    _error = null;
                                    _info = null;
                                  });
                                  await widget.themeController
                                      .setBackgroundImage(path);
                                  final client = widget.coreDjangoClient;
                                  if (client != null && client.isAuthenticated) {
                                    try {
                                      await client.updateMyBackground(
                                        assetPath: path,
                                      );
                                    } catch (_) {}
                                  }
                                },
                                child: AnimatedContainer(
                                  duration: const Duration(milliseconds: 180),
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(
                                      AppTokens.radiusMd,
                                    ),
                                    border: Border.all(
                                      color: isSelected
                                          ? cs.primary
                                          : cs.outlineVariant,
                                      width: isSelected ? 3 : 1,
                                    ),
                                  ),
                                  clipBehavior: Clip.antiAlias,
                                  child: Stack(
                                    fit: StackFit.expand,
                                    children: [
                                      Image.asset(
                                        path,
                                        fit: BoxFit.cover,
                                        cacheWidth: 320,
                                      ),
                                      if (isSelected)
                                        Positioned(
                                          top: 6,
                                          right: 6,
                                          child: Container(
                                            padding: const EdgeInsets.all(2),
                                            decoration: BoxDecoration(
                                              color: cs.primary,
                                              shape: BoxShape.circle,
                                            ),
                                            child: Icon(
                                              Icons.check_rounded,
                                              size: 14,
                                              color: cs.onPrimary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(AppLocalizations.tr('Fechar')),
            ),
          ],
        );
      },
    );
  }
}
