import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/brand/trueres_logo.dart';

/// The start screen shown while the app gets going (reading first-run state,
/// reaching the server). It continues the native launch screen: the same
/// 160 dp TrueRes wordmark, in the same place, on the same ink, then the
/// tagline fades in under it. [busy] adds a slim progress line at the bottom when the wait
/// is on the network.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key, this.busy = false});

  final bool busy;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light.copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: kBrandInk,
      ),
      child: Scaffold(
        backgroundColor: kBrandInk,
        body: Stack(
          children: [
            // Centred exactly like the native splash, so the hand-off doesn't jump.
            const Center(child: TrueResLogo.bare(size: 160)),
            // A fixed distance below the ring on every screen height.
            Center(
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOut,
                builder: (context, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(offset: Offset(0, 8 * (1 - t)), child: child),
                ),
                child: const Padding(
                  padding: EdgeInsets.only(top: 224),
                  child: Text(
                    'HD Status for WhatsApp',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: Color(0xFFA3A3AD)),
                  ),
                ),
              ),
            ),
            if (busy)
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(96, 0, 96, 32),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(2)),
                      child: LinearProgressIndicator(
                        minHeight: 3,
                        color: kBrandCoral,
                        backgroundColor: Color(0xFF2C2C32),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
