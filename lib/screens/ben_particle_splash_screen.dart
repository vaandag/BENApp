import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// Full-screen brand handoff after the short native platform splash.
class BENParticleSplashScreen extends StatefulWidget {
  const BENParticleSplashScreen({super.key, required this.onFinished});

  final VoidCallback onFinished;

  @override
  State<BENParticleSplashScreen> createState() =>
      _BENParticleSplashScreenState();
}

class _BENParticleSplashScreenState extends State<BENParticleSplashScreen>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 1900);

  late final AnimationController _controller;
  late final Animation<double> _fade;
  late final Animation<double> _scale;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: _duration)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_finished) {
          _finished = true;
          widget.onFinished();
        }
      })
      ..forward();

    _fade = CurvedAnimation(parent: _controller, curve: Curves.easeOut);
    _scale = Tween<double>(begin: .92, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final compact = size.height < 700;
    final logoWidth = math.min(size.width * .57, compact ? 210.0 : 250.0);
    final barWidth = math.min(size.width * .72, 360.0);

    return Scaffold(
      backgroundColor: const Color(0xFF07110F),
      body: Stack(
        fit: StackFit.expand,
        children: [
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(
                center: Alignment(0, -.12),
                radius: .92,
                colors: [
                  Color(0xFF17352E),
                  Color(0xFF0B1916),
                  Color(0xFF050908),
                ],
                stops: [0, .48, 1],
              ),
            ),
          ),
          SafeArea(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => Opacity(
                opacity: _fade.value,
                child: Transform.scale(
                  scale: _scale.value,
                  child: Column(
                    children: [
                      const Spacer(flex: 3),
                      Image.asset(
                        'assets/branding/ben_master_logo.png',
                        width: logoWidth,
                        height: compact ? 205 : 245,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                        semanticLabel: 'BEN konum logosu',
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'BEN',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 43,
                          height: 1,
                          letterSpacing: 4.2,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'İNSAN  •  ZAMAN  •  YER  •  ANI',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: BenTokens.cyan.withValues(alpha: .82),
                          fontSize: 9.5,
                          letterSpacing: 2.0,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Spacer(flex: 3),
                      SizedBox(
                        width: barWidth,
                        child: Column(
                          children: [
                            Semantics(
                              label: 'BEN yükleniyor',
                              value: '${(_controller.value * 100).round()}%',
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(99),
                                child: SizedBox(
                                  height: 4,
                                  child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    const ColoredBox(
                                      color: Color(0xFF26332F),
                                    ),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: FractionallySizedBox(
                                        widthFactor: _controller.value,
                                        child: const DecoratedBox(
                                          decoration: BoxDecoration(
                                            gradient: LinearGradient(
                                              colors: [
                                                BenTokens.cyan,
                                                BenTokens.gold,
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              _controller.value >= .98
                                  ? 'Hazır'
                                  : 'Anıların dünyası hazırlanıyor',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 11,
                                letterSpacing: .55,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(height: compact ? 22 : 38),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
