import 'package:flutter/material.dart';

/// Single BEN loading screen shown while the app restores its session.
class BENParticleSplashScreen extends StatefulWidget {
  const BENParticleSplashScreen({super.key, required this.onFinished});
  final VoidCallback onFinished;
  @override
  State<BENParticleSplashScreen> createState() => _BENParticleSplashScreenState();
}

class _BENParticleSplashScreenState extends State<BENParticleSplashScreen> with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  bool _finished = false;
  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: const Duration(milliseconds: 1700))
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && !_finished) { _finished = true; widget.onFinished(); }
      })..forward();
  }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07110F),
      body: SafeArea(
        child: Center(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, _) {
              final progress = Curves.easeInOutCubic.transform(_controller.value);
              return Opacity(
                opacity: Curves.easeOut.transform((_controller.value * 2.2).clamp(0.0, 1.0)),
                child: SizedBox(
                  width: 196,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text('BEN APP.', key: ValueKey('ben-startup-label'), textAlign: TextAlign.left,
                        style: TextStyle(color: Color(0xFF35D6C0), fontSize: 10, height: 1, fontWeight: FontWeight.w900, letterSpacing: 1.5)),
                      const SizedBox(height: 9),
                      Semantics(
                        label: 'BEN yükleniyor',
                        value: '${(progress * 100).round()}%',
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(99),
                          child: SizedBox(
                            key: const ValueKey('ben-loading-track'),
                            height: 3,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                const ColoredBox(color: Color(0xFF263A35)),
                                Align(alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(widthFactor: progress,
                                    child: const DecoratedBox(decoration: BoxDecoration(
                                      gradient: LinearGradient(colors: [Color(0xFF35D6C0), Color(0xFFE4C879)]),
                                    )),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}