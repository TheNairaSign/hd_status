import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../brand.dart';
import '../api/api_client.dart';
import '../api/api_models.dart';
import '../hd/hd_gate.dart';
import '../services/backend.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_widgets.dart';
import '../widgets/primary_button.dart';

Future<void> _openLink(String text, String? href, String title) async {
  if (href != null) await HdGate.openExternal(href);
}

/// FAQ (spec §7.1): grouped by category, answers rendered as Markdown.
class FaqScreen extends StatefulWidget {
  const FaqScreen({super.key});

  @override
  State<FaqScreen> createState() => _FaqScreenState();
}

class _FaqScreenState extends State<FaqScreen> {
  late Future<List<FaqItem>> _items = HdBackend.instance.api.faq();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const HdTitleBar(title: 'FAQ'),
      body: FutureBuilder<List<FaqItem>>(
        future: _items,
        builder: (context, snap) {
          if (snap.hasError) {
            return _ErrorRetry(
              message: snap.error is ApiException ? (snap.error as ApiException).message : "Couldn't load the FAQ.",
              onRetry: () => setState(() => _items = HdBackend.instance.api.faq()),
            );
          }
          final items = snap.data;
          if (items == null) return const Center(child: CircularProgressIndicator());

          final byCategory = <String, List<FaqItem>>{};
          for (final item in items) {
            byCategory.putIfAbsent(item.category, () => []).add(item);
          }
          return ListView(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            children: [
              for (final entry in byCategory.entries) ...[
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.xs),
                  child: Eyebrow(entry.key),
                ),
                for (final item in entry.value)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    child: HdCard(
                      padding: EdgeInsets.zero,
                      child: Theme(
                        // No divider lines when a question opens.
                        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                        child: ExpansionTile(
                          tilePadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                          childrenPadding: const EdgeInsets.fromLTRB(AppSpacing.lg, 0, AppSpacing.lg, AppSpacing.lg),
                          expandedCrossAxisAlignment: CrossAxisAlignment.start,
                          title: Text(item.question, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                          children: [
                            MarkdownBody(data: item.answer, onTapLink: _openLink),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

/// A policy page (spec §7.2) for reading from Settings.
class ContentPageScreen extends StatefulWidget {
  const ContentPageScreen({super.key, required this.slug});

  final String slug;

  @override
  State<ContentPageScreen> createState() => _ContentPageScreenState();
}

class _ContentPageScreenState extends State<ContentPageScreen> {
  late Future<ContentPage> _page = HdBackend.instance.api.page(widget.slug);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ContentPage>(
      future: _page,
      builder: (context, snap) {
        final page = snap.data;
        return Scaffold(
          appBar: HdTitleBar(title: page?.title ?? ''),
          body: snap.hasError
              ? _ErrorRetry(
                  message: "Couldn't load this page.",
                  onRetry: () => setState(() => _page = HdBackend.instance.api.page(widget.slug)),
                )
              : page == null
                  ? const Center(child: CircularProgressIndicator())
                  : Markdown(
                      data: page.body,
                      onTapLink: _openLink,
                      padding: const EdgeInsets.all(AppSpacing.screenPadding),
                    ),
        );
      },
    );
  }
}

/// Policy update gate (spec §7.2): shown on launch for each page whose
/// current version the user hasn't accepted. Pops `true` once accepted.
class PolicyUpdateScreen extends StatefulWidget {
  const PolicyUpdateScreen({super.key, required this.page});

  final ContentPage page;

  @override
  State<PolicyUpdateScreen> createState() => _PolicyUpdateScreenState();
}

class _PolicyUpdateScreenState extends State<PolicyUpdateScreen> {
  bool _busy = false;

  Future<void> _accept() async {
    setState(() => _busy = true);
    try {
      await HdBackend.instance.acceptPolicy(widget.page);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final first = widget.page.acceptedVersion == null || widget.page.acceptedVersion == 0;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.screenPadding, AppSpacing.xl, AppSpacing.screenPadding, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Eyebrow(first ? 'Before you start' : 'Policy update'),
                    const SizedBox(height: AppSpacing.sm),
                    Text(
                      first ? widget.page.title : 'We updated our ${widget.page.title}',
                      style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 28),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Markdown(
                  data: widget.page.body,
                  onTapLink: _openLink,
                  padding: const EdgeInsets.all(AppSpacing.screenPadding),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(AppSpacing.screenPadding),
                child: PrimaryButton(label: _busy ? 'One moment…' : 'I agree', onPressed: _busy ? null : _accept),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Blocking screen when this build is below config.app.minVersionAndroid.
class ForceUpdateScreen extends StatelessWidget {
  const ForceUpdateScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Spacer(flex: 3),
                Icon(Icons.system_update_rounded, size: 44, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: AppSpacing.lg),
                Text('Update $kAppName',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontSize: 28)),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  "This version can't send HD posts any more. Update from Google Play to keep posting.",
                  style: TextStyle(fontSize: 14, height: 1.45, color: context.appPalette.secondaryText),
                ),
                const Spacer(flex: 4),
                PrimaryButton(
                  label: 'Update',
                  onPressed: () => HdGate.openExternal('market://details?id=com.example.hd_status'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Recent HD posts (spec §4.6, last 20).
class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends State<HistoryScreen> {
  late Future<List<SendJob>> _jobs = HdBackend.instance.api.sends();

  String _status(SendJob j) => switch (j.status) {
        SendStatus.processing => 'Preparing',
        SendStatus.accepted => 'Sending',
        SendStatus.sent => 'Sent to your chat',
        SendStatus.delivered => 'Delivered',
        SendStatus.read => 'Delivered',
        SendStatus.failed => j.refunded ? 'Failed · not counted' : 'Failed',
        SendStatus.unknown => '—',
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const HdTitleBar(title: 'Recent HD posts'),
      body: FutureBuilder<List<SendJob>>(
        future: _jobs,
        builder: (context, snap) {
          if (snap.hasError) {
            return _ErrorRetry(
              message: "Couldn't load your posts.",
              onRetry: () => setState(() => _jobs = HdBackend.instance.api.sends()),
            );
          }
          final jobs = snap.data;
          if (jobs == null) return const Center(child: CircularProgressIndicator());
          if (jobs.isEmpty) {
            return Center(child: Text('No HD posts yet', style: TextStyle(color: context.appPalette.secondaryText)));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(AppSpacing.screenPadding),
            itemCount: jobs.length,
            separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
            itemBuilder: (context, i) {
              final j = jobs[i];
              final at = j.createdAt;
              return ListTile(
                tileColor: Theme.of(context).colorScheme.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  side: BorderSide(color: context.appPalette.border),
                ),
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: context.appPalette.media, borderRadius: BorderRadius.circular(12)),
                  child: Icon(j.kind == 'video' ? Icons.movie_outlined : Icons.image_outlined, size: 20),
                ),
                title: Text(_status(j), style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: at == null
                    ? null
                    : Text(
                        '${at.day}/${at.month} ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}',
                        style: monoStyle(context, size: 12),
                      ),
              );
            },
          );
        },
      ),
    );
  }
}

class _ErrorRetry extends StatelessWidget {
  const _ErrorRetry({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: TextStyle(color: context.appPalette.secondaryText)),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
