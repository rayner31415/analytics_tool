import 'package:flutter/material.dart';

import 'app_tokens.dart';
import 'theme_controller.dart';

import '../l10n/app_localizations.dart';
/// Dialog that displays all available images from `assets/images/` and lets
/// the user pick one as the shell background, updating the app's dynamic theme.
class BackgroundPickerDialog extends StatelessWidget {
  const BackgroundPickerDialog({
    super.key,
    required this.themeController,
  });

  final ThemeController themeController;

  static Future<void> show(
    BuildContext context, {
    required ThemeController themeController,
  }) {
    return showDialog<void>(
      context: context,
      builder: (_) => BackgroundPickerDialog(themeController: themeController),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ListenableBuilder(
      listenable: themeController,
      builder: (context, _) {
        final images = themeController.availableBackgrounds;
        final selected = themeController.backgroundImagePath;

        return AlertDialog(
          title: Row(
            children: [
              const Icon(Icons.wallpaper_rounded),
              const SizedBox(width: AppTokens.space8),
              Expanded(child: Text(AppLocalizations.tr('Imagem de fundo e cores'))),
              if (themeController.isExtractingColors)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          content: SizedBox(
            width: 560,
            height: 400,
            child: images.isEmpty
                ? Center(
                    child: Text(AppLocalizations.tr('Nenhuma imagem encontrada em assets/images/.')),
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
                      final isSelected = path == selected;
                      final fileName = path.split('/').last;

                      return Tooltip(
                        message: fileName,
                        child: InkWell(
                          borderRadius:
                              BorderRadius.circular(AppTokens.radiusMd),
                          onTap: () => themeController.setBackgroundImage(path),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 180),
                            decoration: BoxDecoration(
                              borderRadius:
                                  BorderRadius.circular(AppTokens.radiusMd),
                              border: Border.all(
                                color: isSelected
                                    ? theme.colorScheme.primary
                                    : theme.colorScheme.outlineVariant,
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
                                        color: theme.colorScheme.primary,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.check_rounded,
                                        size: 14,
                                        color: theme.colorScheme.onPrimary,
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

