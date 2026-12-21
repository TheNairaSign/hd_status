import 'package:flutter/material.dart';

import '../widgets/brand/trueres_logo.dart';
import '../services/backend.dart';
import '../services/onboarding_service.dart';
import '../theme/app_theme.dart';
import '../widgets/primary_button.dart';

/// S01 Welcome — 2-slide skippable onboarding flow replicating the UX guide design.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key, required this.onDone});

  /// Called after Welcome is dismissed (skipped or completed) so the caller
  /// can move on to Home.
  final VoidCallback onDone;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  final _onboarding = OnboardingService();
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _dismissing = false;
  String? _code;

  /// Promoter/referral code typed before linking (spec §3.2: sent with
  /// POST /v1/link/start). Held locally until the first connect.
  Future<void> _haveACode() async {
    final controller = TextEditingController(text: _code);
    final code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Have a code?'),
        content: TextField(
          controller: controller,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(hintText: 'e.g. HDS-TOLU'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Save')),
        ],
      ),
    );
    if (code == null) return;
    await HdBackend.instance.setPendingReferralCode(code);
    if (mounted) setState(() => _code = code.isEmpty ? null : code.toUpperCase());
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _dismiss() async {
    if (_dismissing) return;
    setState(() => _dismissing = true);
    await _onboarding.markWelcomeSeen();
    widget.onDone();
  }

  void _nextPage() {
    if (_currentPage < 1) {
      _pageController.animateToPage(
        1,
        duration: const Duration(milliseconds: 350),
        curve: Curves.easeInOutCubic,
      );
    } else {
      _dismiss();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appPalette;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            // Top bar: the TrueRes lockup and Skip.
            Padding(
              padding: const EdgeInsets.only(
                left: AppSpacing.screenPadding,
                right: AppSpacing.screenPadding,
                top: AppSpacing.sm,
              ),
              child: Row(
                children: [
                  const TrueResLockup(logoSize: 30, fontSize: 18),
                  const Spacer(),
                  TextButton(
                  onPressed: _dismiss,
                  style: TextButton.styleFrom(
                    foregroundColor: palette.secondaryText,
                    minimumSize: const Size(48, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    textStyle: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  child: const Text('Skip'),
                  ),
                ],
              ),
            ),

            // PageView containing Onboarding Slides
            Expanded(
              child: PageView(
                controller: _pageController,
                onPageChanged: (index) {
                  setState(() => _currentPage = index);
                },
                children: [
                  _buildPageOne(context, isDark),
                  _buildPageTwo(context, isDark),
                ],
              ),
            ),

            // Bottom Control Section: Progress Indicators & CTA Button
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.screenPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Page Progress Indicator Bars
                  Row(
                    children: [
                      GestureDetector(
                        onTap: () {
                          _pageController.animateToPage(
                            0,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          width: _currentPage == 0 ? 28 : 18,
                          height: 4,
                          decoration: BoxDecoration(
                            color: _currentPage == 0
                                ? palette.ink
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.2)
                                    : palette.border),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () {
                          _pageController.animateToPage(
                            1,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut,
                          );
                        },
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 250),
                          width: _currentPage == 1 ? 28 : 18,
                          height: 4,
                          decoration: BoxDecoration(
                            color: _currentPage == 1
                                ? palette.ink
                                : (isDark
                                    ? Colors.white.withValues(alpha: 0.2)
                                    : palette.border),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),

                  // Main Action Button
                  PrimaryButton(
                    label: _currentPage == 0 ? 'Next' : 'Get started',
                    onPressed: _nextPage,
                  ),
                  Center(
                    child: TextButton(
                      onPressed: _haveACode,
                      child: Text(_code == null ? 'Have a code?' : 'Code $_code will be applied'),
                    ),
                  ),
                  const SizedBox(height: 4),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Slide 1: Prepare clearer Status uploads
  Widget _buildPageOne(BuildContext context, bool isDark) {
    final palette = context.appPalette;

    return Column(
      children: [
        // Flexible Hero Visual Area (Photo Stack + Pill Badge)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildStackedHeroCards(),
                    const SizedBox(height: 20),
                    _buildBadge(context, isDark, 'Sent to your own WhatsApp chat'),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Text Content
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screenPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: Text(
                  'HD posts through your own WhatsApp chat',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontSize: 34,
                        height: 1.04,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'We prepare your photo or video and send it to your chat with $kChatName. Forward it to post it to Status.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: palette.secondaryText,
                      fontSize: 15,
                      height: 1.4,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Your file passes through our servers and is deleted once WhatsApp has it. No password needed.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText.withValues(alpha: 0.75),
                      fontSize: 13,
                    ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }

  // Slide 2: Split long videos automatically
  Widget _buildPageTwo(BuildContext context, bool isDark) {
    final palette = context.appPalette;

    return Column(
      children: [
        // Flexible Hero Visual Area (Video Split Graphic + Pill Badge)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _buildVideoSplitHeroCard(context, isDark),
                    const SizedBox(height: 20),
                    _buildBadge(context, isDark, 'Status-length clips'),
                  ],
                ),
              ),
            ),
          ),
        ),

        // Text Content
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.screenPadding,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Text(
                  'Split long videos automatically',
                  style: Theme.of(context).textTheme.displaySmall?.copyWith(
                        fontSize: 34,
                        height: 1.04,
                        color: Theme.of(context).colorScheme.onSurface,
                      ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Long videos become Status clips of up to 1:30, each sent to your chat in HD.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: palette.secondaryText,
                      fontSize: 15,
                      height: 1.4,
                    ),
              ),
              const SizedBox(height: 8),
              Text(
                'Forward them in order to post them to Status.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: palette.secondaryText.withValues(alpha: 0.75),
                      fontSize: 13,
                    ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ),
      ],
    );
  }

  /// Slide 1 graphic: a chat bubble from HD Status holding an HD photo,
  /// with a "Forward → My status" chip.
  Widget _buildStackedHeroCards() {
    return Builder(builder: (context) {
      final palette = context.appPalette;
      final scheme = Theme.of(context).colorScheme;
      return SizedBox(
        width: 280,
        height: 230,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: 0,
              top: 0,
              child: Container(
                width: 230,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(6),
                    topRight: Radius.circular(24),
                    bottomLeft: Radius.circular(24),
                    bottomRight: Radius.circular(24),
                  ),
                  border: Border.all(color: palette.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                      child: Text(kChatName,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: palette.secondaryText)),
                    ),
                    Container(
                      height: 150,
                      decoration: BoxDecoration(color: palette.media, borderRadius: BorderRadius.circular(16)),
                      alignment: Alignment.topRight,
                      padding: const EdgeInsets.all(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: palette.ink, borderRadius: BorderRadius.circular(8)),
                        child: Text('HD',
                            style: TextStyle(
                                fontFamily: AppFonts.display,
                                fontSize: 13,
                                fontWeight: FontWeight.w800,
                                color: palette.onInk)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(color: scheme.primary, borderRadius: BorderRadius.circular(16)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.forward_rounded, size: 18, color: scheme.onPrimary),
                    const SizedBox(width: 6),
                    Text('My status',
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800, color: scheme.onPrimary)),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    });
  }

  /// Slide 2 graphic: one long video bar cut into Status-length clips.
  Widget _buildVideoSplitHeroCard(BuildContext context, bool isDark) {
    final palette = context.appPalette;
    final scheme = Theme.of(context).colorScheme;
    Widget clip(String label, String length, {required bool first}) => Expanded(
          child: Container(
            height: 120,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: first ? scheme.primary : palette.media,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label,
                    style: TextStyle(
                        fontFamily: AppFonts.display,
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: first ? scheme.onPrimary : scheme.onSurface)),
                const Spacer(),
                Text(length,
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: first ? scheme.onPrimary : palette.secondaryText)),
              ],
            ),
          ),
        );
    return SizedBox(
      width: 280,
      height: 220,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            height: 44,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: palette.border),
            ),
            child: Row(
              children: [
                Icon(Icons.movie_outlined, size: 18, color: palette.secondaryText),
                const SizedBox(width: 8),
                const Text('Your video', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800)),
                const Spacer(),
                Text('4:12', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: palette.secondaryText)),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              clip('1', '1:30', first: true),
              clip('2', '1:30', first: false),
              clip('3', '1:12', first: false),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBadge(BuildContext context, bool isDark, String label) {
    final palette = context.appPalette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: palette.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.check_rounded, size: 15, color: palette.success),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}
