import 'package:flutter/material.dart';

import '../hd/hd_gate.dart';
import '../hd/hd_media.dart';
import '../hd/hd_prefetch.dart';
import '../hd/hd_post_flow_controller.dart';
import '../theme/app_theme.dart';
import '../widgets/hd_post_flow/hd_post_flow_widgets.dart';

export '../widgets/hd_post_flow/waiting_step_view.dart' show waitFailureCopy;

/// The whole HD post, for one item or a run of Status clips:
///
///   Preparing → (Connect → Waiting → Connected) → (Unlock) → Sending → Ready
///
/// Media is prepared before connecting (the 2.0 designs: "Your HD post is
/// prepared. One step left before we send it."), and every server rule is
/// re-checked at send time — the POST /v1/send error codes (spec §1) map
/// back onto these phases, so a window that closes mid-flow, a used-up
/// allowance or a region switch-off all land somewhere the user can act.
class HdPostFlowScreen extends StatefulWidget {
  const HdPostFlowScreen({super.key, required this.sources, this.prefetch});

  final List<HdPostSource> sources;

  /// Post confirm's background prepare/upload for the first item, if any.
  final HdPrefetch? prefetch;

  @override
  State<HdPostFlowScreen> createState() => _HdPostFlowScreenState();
}

class _HdPostFlowScreenState extends State<HdPostFlowScreen> with WidgetsBindingObserver {
  late final HdPostFlowController _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = HdPostFlowController(
      sources: widget.sources,
      prefetch: widget.prefetch,
      onRequestPaywall: () async => mounted && await HdGate.paywall(context),
      onMessage: (message) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
      },
      onCloseFlow: () {
        if (mounted) Navigator.of(context).pop();
      },
      onRestartRemaining: (remaining) {
        if (!mounted) return;
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => HdPostFlowScreen(sources: remaining)),
        );
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _controller.start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _controller.onAppResumed();
  }

  void _postAnother() => Navigator.of(context).popUntil((r) => r.isFirst);

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) => PopScope(
        canPop: _controller.canPop,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) {
            _controller.markPopped();
          } else {
            _controller.cancel();
          }
        },
        child: Scaffold(
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.screenPadding),
              child: HdPostFlowBody(controller: _controller, onPostAnother: _postAnother),
            ),
          ),
        ),
      ),
    );
  }
}
