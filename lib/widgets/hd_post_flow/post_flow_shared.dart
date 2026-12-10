import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// Bold screen title used across the HD post flow steps.
class PostFlowTitle extends StatelessWidget {
  const PostFlowTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: Theme.of(context).textTheme.displaySmall?.copyWith(fontSize: 32, height: 1.04),
    );
  }
}

/// Secondary prose paragraph paired with [PostFlowTitle].
class PostFlowBody extends StatelessWidget {
  const PostFlowBody(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(fontSize: 15, height: 1.45, fontWeight: FontWeight.w500, color: context.appPalette.secondaryText),
    );
  }
}

/// Pinned bottom action stack for flow step screens.
class PostFlowBottomBar extends StatelessWidget {
  const PostFlowBottomBar({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm, top: AppSpacing.sm),
      child: Column(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}

/// Shared vertical layout for status, prompt, and outcome steps in the HD
/// post flow: optional top bar, leading icon/indicator, title, body, optional
/// detail widget, and optional bottom action buttons.
class PostFlowStatusView extends StatelessWidget {
  const PostFlowStatusView({
    super.key,
    this.topBar,
    required this.leading,
    required this.title,
    required this.body,
    this.extra,
    this.extraSpacing = AppSpacing.sm,
    this.topFlex = 3,
    this.bottomFlex = 4,
    this.bottomActions = const [],
  });

  final Widget? topBar;
  final Widget leading;
  final String title;
  final String body;
  final Widget? extra;
  final double extraSpacing;
  final int topFlex;
  final int bottomFlex;
  final List<Widget> bottomActions;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ?topBar,
        Spacer(flex: topFlex),
        leading,
        const SizedBox(height: AppSpacing.lg),
        PostFlowTitle(title),
        const SizedBox(height: AppSpacing.sm),
        PostFlowBody(body),
        if (extra != null) ...[
          SizedBox(height: extraSpacing),
          extra!,
        ],
        Spacer(flex: bottomFlex),
        if (bottomActions.isNotEmpty) PostFlowBottomBar(children: bottomActions),
      ],
    );
  }
}
