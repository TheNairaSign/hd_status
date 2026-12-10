import 'package:flutter/material.dart';

import '../../api/api_config.dart';
import '../../hd/hd_post_flow_controller.dart';
import 'connect_step_view.dart';
import 'connected_step_view.dart';
import 'outcome_step_views.dart';
import 'preparing_step_view.dart';
import 'ready_step_view.dart';
import 'sending_step_view.dart';
import 'unlock_step_views.dart';
import 'waiting_step_view.dart';

/// Maps the current [HdPostPhase] of [controller] to its step widget.
class HdPostFlowBody extends StatelessWidget {
  const HdPostFlowBody({
    super.key,
    required this.controller,
    required this.onPostAnother,
  });

  final HdPostFlowController controller;
  final VoidCallback onPostAnother;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return switch (c.phase) {
      HdPostPhase.preparing => PreparingStepView(
          thumbPath: c.thumbPath,
          isVideo: c.current.isVideo,
          asIs: c.canUploadCurrentUnchanged,
          limitMb: c.limitMb,
          clipPrefix: c.clipPrefix,
          duration: c.current.duration,
          stage: c.stage,
          prepareProgress: c.prepareProgress,
          shrinking: c.shrinking,
          onCancel: c.cancel,
        ),
      HdPostPhase.connect => ConnectStepView(
          reconnecting: c.reconnecting,
          message: c.connectMessage,
          ready: c.connectReady,
          useDevRoutes: ApiConfig.devRoutes,
          onBack: c.cancel,
          onOpenWhatsApp: c.openWhatsApp,
          onDevConnect: c.devConnect,
        ),
      HdPostPhase.waiting => WaitingStepView(
          waitFailed: c.waitFailed,
          polling: c.polling,
          secondsLeft: c.pollSecondsLeft,
          lastPoll: c.lastPoll,
          useDevRoutes: ApiConfig.devRoutes,
          onRetryConnect: c.returnToConnect,
          onOpenWhatsApp: c.openWhatsApp,
          onCheckAgain: c.startPolling,
        ),
      HdPostPhase.connected => ConnectedStepView(
          phone: c.phone,
          windowRemaining: c.windowRemaining,
          multi: c.multi,
          onContinue: () => c.resolve(true),
        ),
      HdPostPhase.unlock => UnlockStepView(
          multi: c.multi,
          clipNumber: c.index + 1,
          sentCount: c.sentCount,
          totalCount: c.totalCount,
          canWatchAd: c.canWatchAd,
          onBack: () => c.resolve(false),
          onWatchAd: c.watchAd,
          onGoPro: c.goProFromUnlock,
          onDismiss: () => c.resolve(false),
        ),
      HdPostPhase.unlocking => const UnlockingStepView(),
      HdPostPhase.rewardPending => RewardPendingStepView(
          rechecking: c.rechecking,
          onRecheck: c.recheckReward,
          onStop: () => c.resolve(false),
        ),
      HdPostPhase.sending => SendingStepView(
          sendStep: c.sendStep,
          clipPrefix: c.clipPrefix,
          phone: c.optionalPhone,
          thumbPath: c.thumbPath,
          isVideo: c.current.isVideo,
          duration: c.current.duration,
          uploadSent: c.uploadSent,
          uploadTotal: c.uploadTotal,
          showPreparedStep: c.showPreparedStep,
          onCancel: c.cancel,
        ),
      HdPostPhase.ready => ReadyStepView(
          multi: c.multi,
          isVideo: c.current.isVideo,
          sentCount: c.sentCount,
          totalCount: c.totalCount,
          thumbPath: c.thumbPath,
          onOpenChat: c.openChat,
          onPostAnother: onPostAnother,
          deliveryConfirmed: c.deliveryConfirmed,
        ),
      HdPostPhase.failed => FailedStepView(
          multi: c.multi,
          clipNumber: c.index + 1,
          message: c.failMessage,
          sentCount: c.sentCount,
          totalCount: c.totalCount,
          onRetry: () => c.resolve(true),
          onClose: onPostAnother,
        ),
      HdPostPhase.limit => DailyLimitStepView(
          isPro: c.isPro,
          sentCount: c.sentCount,
          totalCount: c.totalCount,
          onGoPro: c.goProFromLimit,
          onClose: onPostAnother,
        ),
      HdPostPhase.unavailable => UnavailableStepView(onClose: onPostAnother),
    };
  }
}
