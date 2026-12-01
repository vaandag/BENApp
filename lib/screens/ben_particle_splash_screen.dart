import 'package:flutter/material.dart';

/// Tek açılış görünümü: oturum hazırlanırken bar dolar, hazır olunca tamamlanır.
class BENParticleSplashScreen extends StatefulWidget {
  const BENParticleSplashScreen({
    super.key,
    required this.isReady,
    required this.onFinished,
  });

  final bool isReady;
  final VoidCallback onFinished;

  @override
  State<BENParticleSplashScreen> createState() => _BENParticleSplashScreenState();
}

class _BENParticleSplashScreenState extends State<BENParticleSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _loadingController;
  late final AnimationController _finishController;
  bool _finishing = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _loadingController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
    )..forward();
    _finishController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    if (widget.isReady) _finishWhenReady();
  }

  @override
  void didUpdateWidget(covariant BENParticleSplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.isReady && widget.isReady) _finishWhenReady();
  }

  Future<void> _finishWhenReady() async {
    if (_finishing || _finished) return;
    _finishing = true;
    if (_loadingController.status != AnimationStatus.completed) {
      await _loadingController.forward();
    }
    if (!mounted) return;
    await _finishController.forward();
    if (!mounted || _finished) return;
    _finished = true;
    widget.onFinished();
  }

  @override
  void dispose() {
    _loadingController.dispose();
    _finishController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF07110F),
      body: SafeArea(
        child: Center(
          child: AnimatedBuilder(
            animation: Listenable.merge([_loadingController, _finishController]),
            builder: (context, _) {
              // Oturum hazırlanırken bar %92'ye kadar dolar; son bölüm hazır olunca tamamlanır.
              final progress = (_loadingController.value * .92) +
                  (_finishController.value * .08);
              final opacity = Curves.easeOut.transform(
                (_loadingController.value * 2.2).clamp(0.0, 1.0),
              );
              return Opacity(
                opacity: opacity,
                child: SizedBox(
                  width: 196,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'BEN APP.',
                        key: ValueKey('ben-startup-label'),
                        textAlign: TextAlign.left,
                        style: TextStyle(
                          color: Color(0xFF35D6C0),
                          fontSize: 10,
                          height: 1,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 1.5,
                        ),
                      ),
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
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: FractionallySizedBox(
                                    key: const ValueKey('ben-loading-progress'),
                                    widthFactor: progress.clamp(0.0, 1.0),
                                    child: const DecoratedBox(
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [Color(0xFF35D6C0), Color(0xFFE4C879)],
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
