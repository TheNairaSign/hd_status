import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Shown while a picked/gallery file is being made local (cloud downloads
/// can take a moment).
class CheckingFileDialog extends StatelessWidget {
  const CheckingFileDialog({super.key});

  /// Helper to show the checking file dialog modally.
  static void show(BuildContext context) {
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const CheckingFileDialog(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final palette = context.appPalette;
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(width: 40, height: 40, child: CircularProgressIndicator(strokeWidth: 3)),
              const SizedBox(height: 20),
              Text(
                'Getting your file…',
                style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              Text(
                'Large files can take a little longer',
                style: textTheme.bodySmall?.copyWith(color: palette.secondaryText),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
