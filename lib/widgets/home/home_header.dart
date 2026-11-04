import 'package:flutter/material.dart';

import '../../screens/paywall_screen.dart';
import '../../screens/settings_screen.dart';
import '../../theme/app_theme.dart';
import '../app_icon.dart';

/// Top header bar for HomeScreen showing the app icon, title, Pro status/button,
/// and Settings icon button.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.isPro,
    this.onPaywallClosed,
    this.onOpenSettings,
  });

  final bool isPro;
  final VoidCallback? onPaywallClosed;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final primary = Theme.of(context).colorScheme.primary;

    return Row(
      children: [
        const AppIcon(size: 28),
        const SizedBox(width: 10),
        Text(
          'HD Status',
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 17,
              ),
        ),
        const Spacer(),
        if (isPro)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: primary.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              'Pro',
              style: TextStyle(fontWeight: FontWeight.w700, color: primary),
            ),
          )
        else
          OutlinedButton(
            onPressed: () async {
              await PaywallScreen.show(context);
              onPaywallClosed?.call();
            },
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: palette.border),
              minimumSize: const Size(0, 36),
            ),
            child: const Text('Go Pro'),
          ),
        const SizedBox(width: AppSpacing.sm),
        IconButton.outlined(
          tooltip: 'Settings',
          onPressed: onOpenSettings ??
              () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const SettingsScreen()),
                  ),
          icon: const Icon(Icons.more_horiz_rounded),
          style: IconButton.styleFrom(side: BorderSide(color: palette.border)),
        ),
      ],
    );
  }
}
