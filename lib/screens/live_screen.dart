import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/messages/domain/connect_repository_contract.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import 'live_studio_screen.dart';
import 'live_viewer_screen.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_page_scaffold.dart';

class LiveScreen extends StatefulWidget {
  final ConnectRepositoryContract connect;
  final EconomyRepositoryContract economy;
  final TrustRepositoryContract trustRepository;
  const LiveScreen({super.key, required this.connect, required this.economy, required this.trustRepository});
  @override
  State<LiveScreen> createState() => _LiveScreenState();
}

class _LiveScreenState extends State<LiveScreen> with WidgetsBindingObserver {
  ConnectRepositoryContract get _connect => widget.connect;
  bool _loading = true;
  bool _refreshing = false;
  bool _isForeground = false;
  Timer? _pollTimer;
  String? _error;
  List<dynamic> _lives = const [];

  @override
  void initState() {
    super.initState();
    _isForeground = WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_loadLives());
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (!_isForeground) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && _isForeground && !_refreshing) {
        unawaited(_loadLives(silent: true));
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      _startPolling();
      if (!_refreshing) unawaited(_loadLives(silent: true));
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _loadLives({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final lives = await _connect.listLiveSessions();
      if (!mounted) return;
      setState(() {
        _lives = lives;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        // A temporary refresh failure must not blank a previously visible room.
        if (_lives.isEmpty) _error = error.toString();
        _loading = false;
      });
    } finally {
      _refreshing = false;
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _openStudio() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => LiveStudioScreen(connect: widget.connect, economy: widget.economy)));
    if (mounted) unawaited(_loadLives(silent: true));
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return BENPageScaffold(
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _loadLives,
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 10),
                sliver: SliverToBoxAdapter(
                  child: Row(children: [
                    const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('CANLI', style: TextStyle(fontSize: 30, fontWeight: FontWeight.w900)), SizedBox(height: 3), Text('BEN dünyasında şu anda yaşananlar', style: TextStyle(fontSize: 13))])),
                    FilledButton.icon(onPressed: _openStudio, icon: const Icon(Icons.videocam_rounded), label: const Text('CANLI AÇ'), style: FilledButton.styleFrom(backgroundColor: BenTokens.cyan, foregroundColor: BenTokens.ink)),
                  ]),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                sliver: _loading
                    ? const SliverToBoxAdapter(child: Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())))
                    : _error != null && _lives.isEmpty
                        ? SliverToBoxAdapter(
                            child: Container(
                              padding: const EdgeInsets.all(24),
                              decoration: BoxDecoration(
                                color: dark ? BenTokens.panel : Colors.white,
                                borderRadius: BorderRadius.circular(26),
                                border: Border.all(
                                  color: BenTokens.danger.withValues(alpha: .24),
                                ),
                              ),
                              child: Column(
                                children: [
                                  const Icon(Icons.cloud_off_rounded,
                                      size: 40, color: BenTokens.danger),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Canlı yayınlar yüklenemedi',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                  const SizedBox(height: 14),
                                  OutlinedButton.icon(
                                    onPressed: _loadLives,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: const Text('Tekrar dene'),
                                  ),
                                ],
                              ),
                            ),
                          )
                        : _lives.isEmpty
                            ? SliverToBoxAdapter(child: Container(padding: const EdgeInsets.all(28), decoration: BoxDecoration(color: dark ? BenTokens.panel : Colors.white, borderRadius: BorderRadius.circular(26), border: Border.all(color: BenTokens.cyan.withValues(alpha: .14))), child: const Column(children: [Icon(Icons.radio_rounded, size: 42), SizedBox(height: 12), Text('Şu an canlı yayın yok', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)), SizedBox(height: 6), Text('İlk canlı yayınını kameranla başlatabilirsin.', textAlign: TextAlign.center)])))
                            : SliverList.builder(
                            itemCount: _lives.length,
                            itemBuilder: (context, index) {
                              final live = _lives[index] is Map ? _lives[index] as Map : const {};
                              final id = int.tryParse('${live['id'] ?? ''}');
                              return Card(
                                margin: const EdgeInsets.only(bottom: 12),
                                child: ListTile(
                                  onTap: id == null ? null : () => Navigator.push(context, MaterialPageRoute(builder: (_) => LiveViewerScreen(liveId: id, connect: widget.connect, economy: widget.economy, trustRepository: widget.trustRepository))),
                                  leading: Stack(alignment: Alignment.bottomRight, children: [const CircleAvatar(child: Icon(Icons.videocam_rounded)), Container(width: 10, height: 10, decoration: BoxDecoration(color: BenTokens.success, shape: BoxShape.circle, border: Border.all(color: Theme.of(context).colorScheme.surface, width: 2)))]),
                                  title: Text(live['title']?.toString() ?? 'CANLI'),
                                  subtitle: Text('${live['username'] ?? 'BEN'} • ${live['viewers'] ?? 0} izleyici'),
                                  trailing: const Icon(Icons.chevron_right_rounded),
                                ),
                              );
                            },
                          ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
