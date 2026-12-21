import 'package:flutter/material.dart';

import '../../brand.dart';
import '../../api/api_models.dart';
import '../../hd/hd_gate.dart';
import '../../services/backend.dart';
import '../../theme/app_theme.dart';
import '../hd_widgets.dart';

/// Reusable card banner for announcements, offline warnings, or status alerts.
class HomeBanner extends StatelessWidget {
  const HomeBanner({
    super.key,
    required this.text,
    this.onClose,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final VoidCallback? onClose;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return HdCard(
      padding: const EdgeInsets.fromLTRB(AppSpacing.lg, AppSpacing.md, AppSpacing.sm, AppSpacing.md),
      child: Row(
        children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.4))),
          if (actionLabel != null) TextButton(onPressed: onAction, child: Text(actionLabel!)),
          if (onClose != null)
            IconButton(
              onPressed: onClose,
              icon: Icon(Icons.close, size: 18, color: context.appPalette.secondaryText),
              tooltip: 'Dismiss',
            ),
        ],
      ),
    );
  }
}

/// Computes and builds the active list of banners for HomeScreen based on backend state.
class HomeBanners extends StatelessWidget {
  const HomeBanners({
    super.key,
    required this.backend,
    required this.dismissedAnnouncement,
    required this.onDismissAnnouncement,
  });

  final HdBackend backend;
  final String? dismissedAnnouncement;
  final ValueChanged<String> onDismissAnnouncement;

  @override
  Widget build(BuildContext context) {
    final banners = <Widget>[];
    final config = backend.config;

    final announcement = config?.announcement;
    if (announcement != null && announcement.isNotEmpty && announcement != dismissedAnnouncement) {
      banners.add(HomeBanner(
        text: announcement,
        onClose: () => onDismissAnnouncement(announcement),
      ));
    }

    if (backend.status == BackendStatus.offline) {
      banners.add(HomeBanner(
        text: "Can't reach $kAppName right now. Check your connection and try again.",
        actionLabel: 'Retry',
        onAction: backend.start,
      ));
    } else if (config?.maintenanceMode ?? false) {
      banners.add(const HomeBanner(
        text: "HD posting is paused for maintenance. We'll be back soon.",
      ));
    } else if (config != null && (!config.serverHdEnabled || backend.quota?.next == QuotaNext.unavailable)) {
      banners.add(const HomeBanner(
        text: "HD posting isn't available in your region yet.",
      ));
    } else if (backend.linked && !backend.windowOpen) {
      banners.add(HomeBanner(
        text: 'Your WhatsApp connection paused. Send us one message to keep posting in HD.',
        actionLabel: 'Reconnect',
        onAction: () async {
          final link = backend.reconnectLink;
          if (link != null) await HdGate.openExternal(link);
        },
      ));
    } else if (backend.linked) {
      final left = backend.session.user?.windowRemaining ?? Duration.zero;
      if (left > Duration.zero && left < const Duration(hours: 2)) {
        banners.add(HomeBanner(
          text: 'Your WhatsApp connection pauses in ${formatWindow(left)}. Reconnect now to keep posting.',
          actionLabel: 'Reconnect',
          onAction: () async {
            final link = backend.reconnectLink;
            if (link != null) await HdGate.openExternal(link);
          },
        ));
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final b in banners) ...[
          const SizedBox(height: AppSpacing.lg),
          b,
        ],
      ],
    );
  }
}
