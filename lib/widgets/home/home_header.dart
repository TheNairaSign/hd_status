import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../screens/paywall_screen.dart';
import '../../screens/settings_screen.dart';
import '../../theme/app_theme.dart';

/// Top header bar for HomeScreen showing the TrueRes name, Pro status/button,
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
        // The name with the logo's pixel step: a small coral square on the
        // baseline after it.
        Text.rich(
          TextSpan(
            text: kAppName,
            children: [
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Container(
                  width: 24 * 0.19,
                  height: 24 * 0.19,
                  margin: const EdgeInsets.only(left: 24 * 0.08),
                  decoration: BoxDecoration(
                    color: primary,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ],
          ),
          semanticsLabel: kAppName,
          style: TextStyle(
            fontFamily: AppFonts.display,
            fontWeight: FontWeight.w800,
            fontSize: 24,
            letterSpacing: -0.5,
            color: Theme.of(context).colorScheme.onSurface,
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
