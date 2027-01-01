import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../features/messages/domain/connect_repository_contract.dart';
import '../features/messages/domain/live_peer_recovery_policy.dart';
import '../features/messages/domain/live_studio_lifecycle_policy.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../core/theme/app_tokens.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_page_scaffold.dart';
import '../widgets/live_chat_panel.dart';

class LiveStudioScreen extends StatefulWidget {
  final ConnectRepositoryContract connect;
  final EconomyRepositoryContract economy;
  const LiveStudioScreen({super.key, required this.connect, required this.economy});
  @override
  State<LiveStudioScreen> createState() => _LiveStudioScreenState();
}

class _LiveStudioScreenState extends State<LiveStudioScreen> with WidgetsBindingObserver {
  ConnectRepositoryContract get _connect => widget.connect;
  final RTCVideoRenderer _renderer = RTCVideoRenderer();
  bool _rendererInitialized = false;
  final String _peerId = _randomId();
  final Map<String, RTCPeerConnection> _peers = <String, RTCPeerConnection>{};
  final Map<String, List<RTCIceCandidate>> _pendingCandidates = <String, List<RTCIceCandidate>>{};
  final Map<String, List<Map<String, dynamic>>> _pendingOutboundCandidates = <String, List<Map<String, dynamic>>>{};
  final Set<String> _remoteDescriptionReady = <String>{};
  final Set<String> _connectedPeers = <String>{};
  final Set<int> _processedSignalIds = <int>{};
  final Map<String, DateTime> _peerRetryAfter = <String, DateTime>{};
  final Map<String, Timer> _peerDisconnectTimers = <String, Timer>{};

  MediaStream? _localStream;
  Timer? _pollTimer;
  Timer? _heartbeatTimer;
  Timer? _earningsTimer;
  int? _liveId;
  bool _starting = true;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;
  bool get _isForeground =>
      LiveStudioLifecyclePolicy.shouldRunForegroundWork(_lifecycleState);
  bool _live = false;
  bool _busy = false;
  String _status = 'Kamera hazırlanıyor…';
  String _title = 'BEN CANLI';
  int _viewerCount = 0;
  int _connectedViewerCount = 0;
  bool _polling = false;
  bool _heartbeatInFlight = false;
  int _pollFailures = 0;
  bool _stopping = false;
  bool _earningsLoading = false;
  int _giftCount = 0;
  int _totalGiftCoins = 0;
  int _pendingGiftCoins = 0;
  int _settledGiftCoins = 0;
  int _legacyGiftCoins = 0;
  bool _turnAvailable = false;
  List<Map<String, dynamic>> _iceServers = <Map<String, dynamic>>[
    <String, dynamic>{'urls': <String>['stun:stun.l.google.com:19302', 'stun:stun.cloudflare.com:3478']},
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycleState = WidgetsBinding.instance.lifecycleState ??
        AppLifecycleState.resumed;
    _boot();
    if (_isForeground) unawaited(_loadCreatorEarnings());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _lifecycleState = state;

    if (!LiveStudioLifecyclePolicy.shouldRunForegroundWork(state)) {
      // Keep the host lease timer alive where the OS permits it, but pause
      // foreground-only signaling and earnings traffic while the app is hidden.
      _pollTimer?.cancel();
      _pollTimer = null;
      _earningsTimer?.cancel();
      _earningsTimer = null;
      return;
    }

    if (!_live) return;
    _startHostPolling();
    _startEarningsPolling();
    unawaited(_heartbeat());
    unawaited(_pollSignalsAndPeers());
  }

  Future<void> _loadCreatorEarnings() async {
    if (_earningsLoading || !_isForeground) return;
    _earningsLoading = true;
    try {
      final result = await widget.economy.getCreatorEarnings(limit: 10);
      if (!mounted || !_isForeground) return;
      setState(() {
        _giftCount = _readEarningsInt(result, 'gift_count');
        _totalGiftCoins = _readEarningsInt(result, 'total_gift_coins');
        _pendingGiftCoins = _readEarningsInt(result, 'pending_gift_coins');
        _settledGiftCoins = _readEarningsInt(result, 'settled_gift_coins');
        _legacyGiftCoins = _readEarningsInt(result, 'legacy_gift_coins');
      });
    } catch (_) {
      // Creator earnings are supplementary to streaming; retain last good values.
    } finally {
      _earningsLoading = false;
    }
  }

  int _readEarningsInt(Map<String, dynamic> result, String key) =>
      int.tryParse('${result[key] ?? ''}') ?? 0;

  Future<void> _showCreatorEarnings() async {
    await _loadCreatorEarnings();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: const Color(0xFF10231F),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'YAYINCI HEDİYE KAZANÇLARI',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w900,
                  letterSpacing: .6,
                ),
              ),
              const SizedBox(height: 16),
              _earningsMetric('Toplam hediye jetonu', _totalGiftCoins),
              _earningsMetric('Bekleyen hediye jetonu', _pendingGiftCoins),
              _earningsMetric('Tamamlanan hediye jetonu', _settledGiftCoins),
              _earningsMetric('Eski dönem hediyeleri', _legacyGiftCoins),
              const SizedBox(height: 8),
              Text(
                '$_giftCount hediye kaydı',
                style: const TextStyle(color: Colors.white60, fontSize: 11),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: .06),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: BenTokens.gold.withValues(alpha: .28)),
                ),
                child: const Text(
                  'Bu tutarlar hediye jetonudur; nakit bakiye veya çekilebilir para değildir. Para çekme özelliği henüz aktif değil.',
                  style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _earningsMetric(String label, int value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(color: Colors.white70, fontSize: 12)),
            ),
            Text(
              '🪙 $value',
              style: const TextStyle(color: BenTokens.gold, fontWeight: FontWeight.w900, fontSize: 13),
            ),
          ],
        ),
      );

  Future<void> _boot() async {
    if (!mounted || _localStream != null) return;
    if (!_starting) setState(() => _starting = true);
    MediaStream? stream;
    try {
      if (!_rendererInitialized) {
        await _renderer.initialize();
        _rendererInitialized = true;
      }
      if (!mounted) return;

      stream = await navigator.mediaDevices.getUserMedia({
        'audio': true,
        'video': {'facingMode': 'user'},
      });
      if (!mounted) {
        for (final track in stream.getTracks()) {
          await track.stop();
        }
        await stream.dispose();
        return;
      }

      _localStream = stream;
      _renderer.srcObject = stream;
      setState(() => _status = 'Yayın için hazır');
    } catch (error) {
      if (mounted) {
        setState(() => _status = 'Kamera/mikrofon açılamadı: $error');
      }
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _loadIceServers() async {
    try {
      final result = await _connect.getLiveIceServers();
      if (result['ice_servers'] is! List) return;
      final servers = (result['ice_servers'] as List)
          .whereType<Map>()
          .map((server) => Map<String, dynamic>.from(server))
          .toList();
      if (servers.isEmpty) return;
      _iceServers = servers;
      _turnAvailable = result['turn_available'] == true;
    } catch (_) {
      // Keep public STUN fallback when optional TURN configuration is absent.
      _turnAvailable = false;
    }
  }

  Future<void> _startLive() async {
    if (!mounted || !_isForeground || _localStream == null || _live || _busy || _starting) {
      return;
    }
    setState(() {
      _busy = true;
      _status = 'CANLI başlatılıyor…';
    });
    try {
      await _loadIceServers();
      if (!mounted) return;
      final result = await _connect.startLiveSession(
        title: _title.trim().isEmpty ? 'BEN CANLI' : _title.trim(),
        hostPeerId: _peerId,
      );
      final id = int.tryParse('${result['id'] ?? ''}');
      if (id == null) {
        throw const FormatException('Canlı yayın kimliği alınamadı.');
      }
      if (!mounted) {
        try {
          await _connect.stopLiveSession(id);
        } catch (_) {}
        return;
      }
      _liveId = id;
      _live = true;
      _status = 'CANLI • bağlantılar bekleniyor';
      _startHostPolling();
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 12), (_) => _heartbeat());
      _startEarningsPolling();
      unawaited(_heartbeat());
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) {
        setState(() { _status = 'CANLI açılamadı.'; _busy = false; });
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    if (mounted) setState(() => _busy = false);
  }

  void _startEarningsPolling() {
    _earningsTimer?.cancel();
    if (!mounted || !_isForeground || !_live) {
      _earningsTimer = null;
      return;
    }
    _earningsTimer = Timer.periodic(
      const Duration(seconds: 20),
      (_) => unawaited(_loadCreatorEarnings()),
    );
  }

  bool _isActiveLive(int liveId) =>
      mounted && _isForeground && _live && _liveId == liveId;

  Duration get _hostRetryInterval => Duration(
        seconds: _pollFailures == 1
            ? 2
            : _pollFailures == 2
                ? 5
                : 10,
      );

  void _startHostPolling({Duration? interval}) {
    _pollTimer?.cancel();
    if (!mounted || !_isForeground || !_live) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(
      interval ?? (_pollFailures > 0 ? _hostRetryInterval : const Duration(milliseconds: 1100)),
      (_) => _pollSignalsAndPeers(),
    );
  }

  Future<void> _pollSignalsAndPeers() async {
    final liveId = _liveId;
    if (!_live || !_isForeground || liveId == null || !mounted || _polling) return;
    _polling = true;
    try {
      final peerResult = await _connect.getLivePeers(liveId);
      if (!_isActiveLive(liveId)) return;
      final rawPeers = peerResult['peers'] is List
          ? peerResult['peers'] as List
          : const [];
      final ids = <String>{};
      for (final item in rawPeers) {
        if (!_isActiveLive(liveId)) return;
        if (item is! Map) continue;
        final id = item['peer_id']?.toString();
        if (id == null || id.isEmpty) continue;
        ids.add(id);
        if (!_peers.containsKey(id)) {
          final retryAfter = _peerRetryAfter[id];
          if (retryAfter == null || !retryAfter.isAfter(DateTime.now())) {
            await _createHostPeer(id);
            if (!_isActiveLive(liveId)) return;
          }
        }
      }
      _viewerCount = ids.length;
      for (final id in ids) {
        await _flushOutboundCandidates(liveId, id);
        if (!_isActiveLive(liveId)) return;
      }
      final stale = _peers.keys.where((id) => !ids.contains(id)).toList();
      for (final id in stale) {
        await _closePeer(id);
        _peerRetryAfter.remove(id);
        if (!_isActiveLive(liveId)) return;
      }

      final signals = await _connect.getLiveSignals(
        liveId,
        peerId: _peerId,
      );
      if (!_isActiveLive(liveId)) return;
      final list = signals['signals'] is List
          ? signals['signals'] as List
          : const [];
      final acknowledgements = <int>[];
      for (final item in list) {
        if (!_isActiveLive(liveId)) return;
        if (item is! Map) continue;
        final signalId = int.tryParse('${item['id'] ?? ''}');
        if (signalId == null || signalId <= 0) continue;
        if (_processedSignalIds.contains(signalId)) {
          acknowledgements.add(signalId);
          continue;
        }

        final fromPeer = item['from_peer']?.toString();
        final kind = item['kind']?.toString();
        final payload = item['payload'];
        if (fromPeer == null || fromPeer.isEmpty || payload is! Map) {
          _processedSignalIds.add(signalId);
          acknowledgements.add(signalId);
          continue;
        }

        final pc = _peers[fromPeer];
        if (kind == 'answer') {
          if (pc == null) continue;
          await pc.setRemoteDescription(
            RTCSessionDescription(
              payload['sdp']?.toString(),
              payload['type']?.toString(),
            ),
          );
          if (!_isActiveLive(liveId) ||
              !identical(_peers[fromPeer], pc)) {
            return;
          }
          _remoteDescriptionReady.add(fromPeer);
          await _flushPending(fromPeer, pc);
        } else if (kind == 'candidate') {
          if (pc == null) continue;
          final candidate = RTCIceCandidate(
            payload['candidate']?.toString(),
            payload['sdpMid']?.toString(),
            int.tryParse('${payload['sdpMLineIndex'] ?? ''}'),
          );
          if (!_remoteDescriptionReady.contains(fromPeer)) {
            _pendingCandidates.putIfAbsent(fromPeer, () => []).add(candidate);
          } else {
            try {
              await pc.addCandidate(candidate);
            } catch (_) {
              _pendingCandidates.putIfAbsent(fromPeer, () => []).add(candidate);
            }
          }
        }
        // Unknown signal types are discarded deliberately so one malformed
        // row cannot block the rest of a peer's queue.
        _processedSignalIds.add(signalId);
        acknowledgements.add(signalId);
      }

      if (acknowledgements.isNotEmpty) {
        try {
          await _connect.ackLiveSignals(
            liveId,
            peerId: _peerId,
            signalIds: acknowledgements,
          );
          _processedSignalIds.removeAll(acknowledgements);
        } catch (_) {
          // The next poll receives the same rows; processed IDs are not applied
          // twice and will be acknowledged again when the API is reachable.
        }
      }
      final recovering = _pollFailures > 0;
      _pollFailures = 0;
      if (recovering) _startHostPolling();
      if (mounted) {
        setState(() {
          _connectedViewerCount = _connectedPeers.length;
          _status = _turnAvailable
              ? 'CANLI • $_connectedViewerCount bağlı / $_viewerCount izleyici'
              : 'CANLI • TURN yok; bazı ağlarda bağlantı kısıtlanabilir';
        });
      }
    } catch (_) {
      if (_pollFailures < 3) _pollFailures++;
      _startHostPolling(interval: _hostRetryInterval);
      if (mounted && _live) {
        setState(() => _status = 'Bağlantı yenileniyor…');
      }
    } finally {
      _polling = false;
    }
  }

  Future<void> _createHostPeer(String viewerPeer) async {
    final liveId = _liveId;
    final local = _localStream;
    if (liveId == null ||
        local == null ||
        !_isActiveLive(liveId) ||
        _peers.containsKey(viewerPeer)) {
      return;
    }

    try {
      final nextPc = await createPeerConnection({
        'iceServers': _iceServers,
        'sdpSemantics': 'unified-plan',
      });
      if (!_isActiveLive(liveId) || _peers.containsKey(viewerPeer)) {
        try {
          await nextPc.close();
        } catch (_) {}
        try {
          await nextPc.dispose();
        } catch (_) {}
        return;
      }
      _peers[viewerPeer] = nextPc;
      _pendingCandidates[viewerPeer] = <RTCIceCandidate>[];

      nextPc.onConnectionState = (state) {
        if (!mounted || !identical(_peers[viewerPeer], nextPc)) return;
        final action = LivePeerRecoveryPolicy.classify(state);

        switch (action) {
          case LivePeerRecoveryAction.connected:
            _peerDisconnectTimers.remove(viewerPeer)?.cancel();
            _connectedPeers.add(viewerPeer);
            break;
          case LivePeerRecoveryAction.waitForRecovery:
            _connectedPeers.remove(viewerPeer);
            _peerDisconnectTimers.putIfAbsent(
              viewerPeer,
              () => Timer(
                LivePeerRecoveryPolicy.disconnectGracePeriod,
                () {
                  _peerDisconnectTimers.remove(viewerPeer);
                  if (!mounted ||
                      !_live ||
                      !identical(_peers[viewerPeer], nextPc)) {
                    return;
                  }
                  _peerRetryAfter[viewerPeer] =
                      DateTime.now().add(LivePeerRecoveryPolicy.retryDelay);
                  unawaited(_closePeer(viewerPeer));
                },
              ),
            );
            break;
          case LivePeerRecoveryAction.reconnect:
            _connectedPeers.remove(viewerPeer);
            _peerRetryAfter[viewerPeer] =
                DateTime.now().add(LivePeerRecoveryPolicy.retryDelay);
            unawaited(_closePeer(viewerPeer));
            break;
          case LivePeerRecoveryAction.unchanged:
            break;
        }

        if (mounted) {
          setState(() {
            _connectedViewerCount = _connectedPeers.length;
            if (action == LivePeerRecoveryAction.waitForRecovery) {
              _status = 'İzleyici bağlantısı yeniden kuruluyor…';
            } else if (action == LivePeerRecoveryAction.reconnect) {
              _status = 'Bir izleyici bağlantısı yenilenecek.';
            }
          });
        }
      };

      nextPc.onIceCandidate = (candidate) {
        if (!_isActiveLive(liveId) ||
            !identical(_peers[viewerPeer], nextPc) ||
            candidate.candidate == null ||
            candidate.candidate!.isEmpty) {
          return;
        }
        final payload = candidate.toMap();
        unawaited(_sendSignal(liveId, viewerPeer, 'candidate', payload).then((sent) {
          if (!sent &&
              _isActiveLive(liveId) &&
              identical(_peers[viewerPeer], nextPc)) {
            _pendingOutboundCandidates
                .putIfAbsent(viewerPeer, () => <Map<String, dynamic>>[])
                .add(payload);
          }
        }));
      };

      for (final track in local.getTracks()) {
        await nextPc.addTrack(track, local);
        if (!_isActiveLive(liveId) ||
            !identical(_peers[viewerPeer], nextPc)) {
          return;
        }
      }
      final offer = await nextPc.createOffer({
        'offerToReceiveAudio': false,
        'offerToReceiveVideo': false,
      });
      await nextPc.setLocalDescription(offer);
      if (!_isActiveLive(liveId) ||
          !identical(_peers[viewerPeer], nextPc)) {
        return;
      }
      final sent = await _sendSignal(
        liveId,
        viewerPeer,
        'offer',
        (await nextPc.getLocalDescription())?.toMap() ?? offer.toMap(),
      );
      if (!sent) {
        throw StateError('Canlı bağlantı teklifi sunucuya gönderilemedi.');
      }
      _peerRetryAfter.remove(viewerPeer);
    } catch (_) {
      await _closePeer(viewerPeer);
      _peerRetryAfter[viewerPeer] =
          DateTime.now().add(const Duration(seconds: 6));
      if (mounted && _live) {
        setState(() {
          _connectedViewerCount = _connectedPeers.length;
          _status = 'İzleyici bağlantısı kurulamadı; tekrar denenecek.';
        });
      }
    }
  }

  Future<bool> _sendSignal(
    int liveId,
    String toPeer,
    String kind,
    Map<String, dynamic> payload,
  ) async {
    if (!_isActiveLive(liveId)) return false;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        await _connect.sendLiveSignal(
          liveId,
          fromPeer: _peerId,
          toPeer: toPeer,
          kind: kind,
          payload: payload,
        );
        return true;
      } catch (_) {
        if (attempt == 0) {
          await Future<void>.delayed(const Duration(milliseconds: 350));
        }
      }
    }
    return false;
  }

  Future<void> _flushPending(String peerId, RTCPeerConnection pc) async {
    final queue = _pendingCandidates.remove(peerId) ?? const <RTCIceCandidate>[];
    for (final candidate in queue) { try { await pc.addCandidate(candidate); } catch (_) {} }
    _pendingCandidates[peerId] = <RTCIceCandidate>[];
  }

  Future<void> _flushOutboundCandidates(int liveId, String peerId) async {
    final queue = _pendingOutboundCandidates[peerId];
    if (queue == null || queue.isEmpty || !_isActiveLive(liveId)) return;
    final delivered = <Map<String, dynamic>>[];
    for (final payload in List<Map<String, dynamic>>.of(queue)) {
      final sent = await _sendSignal(liveId, peerId, 'candidate', payload);
      if (!sent) break;
      delivered.add(payload);
      if (!_isActiveLive(liveId) || !_peers.containsKey(peerId)) break;
    }
    queue.removeWhere(delivered.contains);
    if (queue.isEmpty) _pendingOutboundCandidates.remove(peerId);
  }


  Future<void> _heartbeat() async {
    final id = _liveId;
    if (!_live || id == null || _heartbeatInFlight ||
        !LiveStudioLifecyclePolicy.shouldMaintainHostLease(_lifecycleState)) return;
    _heartbeatInFlight = true;
    try {
      await _connect.heartbeatLiveSession(id, peerId: _peerId);
    } catch (_) {
      if (mounted && _isActiveLive(id)) {
        setState(() => _status = 'Sunucu bağlantısı yenileniyor…');
      }
    } finally {
      _heartbeatInFlight = false;
    }
  }

  Future<void> _stopLive({bool closeScreen = true}) async {
    if (_stopping) return;
    _stopping = true;
    final id = _liveId;
    if (mounted) {
      setState(() {
        _live = false;
        _status = 'Yayın sonlandırılıyor…';
      });
    } else {
      _live = false;
    }
    _pollTimer?.cancel();
    _heartbeatTimer?.cancel();
    _earningsTimer?.cancel();

    if (id != null) {
      try {
        await _connect.stopLiveSession(id);
      } catch (_) {
        // The server's host heartbeat expiry remains the cleanup fallback.
      }
    }
    unawaited(_loadCreatorEarnings());
    for (final peerId in _peers.keys.toList()) {
      await _closePeer(peerId);
    }
    _liveId = null;
    _processedSignalIds.clear();
    _pendingOutboundCandidates.clear();
    _pollFailures = 0;
    _stopping = false;
    if (closeScreen && mounted) Navigator.pop(context);
  }

  Future<void> _closePeer(String id) async {
    _peerDisconnectTimers.remove(id)?.cancel();
    final pc = _peers.remove(id);
    if (pc != null) { try { await pc.close(); } catch (_) {} try { await pc.dispose(); } catch (_) {} }
    _pendingCandidates.remove(id);
    _pendingOutboundCandidates.remove(id);
    _remoteDescriptionReady.remove(id);
    final wasConnected = _connectedPeers.remove(id);
    if (wasConnected && mounted) {
      setState(() => _connectedViewerCount = _connectedPeers.length);
    }
  }

  Future<void> _stopLiveOnDispose(int liveId) async {
    try {
      await _connect.stopLiveSession(liveId);
    } catch (_) {
      // The server expires an abandoned room after its host heartbeat grace period.
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final activeLiveId = _live ? _liveId : null;
    if (activeLiveId != null) {
      unawaited(_stopLiveOnDispose(activeLiveId));
    }
    _pollTimer?.cancel();
    _heartbeatTimer?.cancel();
    _earningsTimer?.cancel();
    for (final timer in _peerDisconnectTimers.values) { timer.cancel(); }
    _peerDisconnectTimers.clear();
    _pendingOutboundCandidates.clear();
    for (final pc in _peers.values) { pc.close(); pc.dispose(); }
    for (final track in _localStream?.getTracks() ?? const <MediaStreamTrack>[]) { track.stop(); }
    _localStream?.dispose();
    _renderer.srcObject = null;
    _renderer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_busy && !_live,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Yayın başlatılırken veya yayındayken önce işlemi tamamla.'),
            ),
          );
        }
      },
      child: BENPageScaffold(
        backgroundColor: Colors.black,
        bottomNavigationBar: BENSecondaryBottomNav(
          onSelect: (index) async {
            if (_busy) return;
            if (_live) await _stopLive(closeScreen: false);
            if (!mounted) return;
            Navigator.of(context).popUntil((route) => route.isFirst);
            BENNavigationBridge.select(index);
          },
          onCreate: () async {
            if (_busy) return;
            if (_live) await _stopLive(closeScreen: false);
            if (!mounted) return;
            Navigator.of(context).popUntil((route) => route.isFirst);
            BENNavigationBridge.openComposer();
          },
        ),
      body: SizedBox.expand(
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            Positioned.fill(
              child: _starting || _localStream == null
                  ? const Center(
                      child: CircularProgressIndicator(color: BenTokens.cyan),
                    )
                  : SizedBox.expand(
                      child: RTCVideoView(
                        _renderer,
                        objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        mirror: true,
                      ),
                    ),
            ),
            Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Colors.black.withValues(alpha: .52),
                        Colors.transparent,
                        Colors.black.withValues(alpha: .86),
                      ],
                      stops: const [0, .42, 1],
                    ),
                  ),
                ),
              ),
            ),
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: (_live || _busy)
                            ? null
                            : () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded, color: Colors.white),
                      ),
                      Expanded(
                        child: Text(
                          _live
                              ? 'CANLI • $_connectedViewerCount bağlı / $_viewerCount izleyici'
                              : 'CANLI STÜDYO',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _showCreatorEarnings,
                        style: TextButton.styleFrom(
                          foregroundColor: BenTokens.gold,
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.card_giftcard_rounded, size: 16),
                        label: Text(
                          _earningsLoading && _giftCount == 0
                              ? 'Kazanç'
                              : '$_pendingGiftCoins',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w900),
                        ),
                      ),
                      if (_live)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                          decoration: BoxDecoration(
                            color: Colors.redAccent.withValues(alpha: .90),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            'YAYINDA',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            if (!_live && !_starting)
              Positioned(
                left: 18,
                right: 18,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(0, 0, 0, 12),
                  child: _StartPanel(
                    title: _title,
                    status: _status,
                    busy: _busy,
                    cameraReady: _localStream != null,
                    onTitle: (v) => setState(() => _title = v),
                    onRetryMedia: _boot,
                    onStart: _startLive,
                  ),
                ),
              ),
            if (_live && _liveId != null)
              Positioned(
                left: 14,
                right: 14,
                bottom: 78,
                height: 190,
                child: LiveChatPanel(liveId: _liveId!, connectRepository: widget.connect, economyRepository: widget.economy),
              ),
            if (_live)
              Positioned(
                left: 16,
                right: 16,
                bottom: 0,
                child: SafeArea(
                  top: false,
                  minimum: const EdgeInsets.fromLTRB(0, 0, 0, 12),
                  child: FilledButton.icon(
                    onPressed: _stopLive,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.redAccent,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('YAYINI BİTİR'),
                  ),
                ),
              ),
            Positioned(
              left: 18,
              top: 86,
              child: SafeArea(
                top: false,
                child: Text(
                  _status,
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: .78),
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }

  static String _randomId() => '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${math.Random().nextInt(1 << 30).toRadixString(36)}';
}

class _StartPanel extends StatefulWidget {
  final String title;
  final String status;
  final bool busy;
  final bool cameraReady;
  final ValueChanged<String> onTitle;
  final VoidCallback onRetryMedia;
  final VoidCallback onStart;
  const _StartPanel({
    required this.title,
    required this.status,
    required this.busy,
    required this.cameraReady,
    required this.onTitle,
    required this.onRetryMedia,
    required this.onStart,
  });

  @override
  State<_StartPanel> createState() => _StartPanelState();
}

class _StartPanelState extends State<_StartPanel> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.title);
  }

  @override
  void didUpdateWidget(covariant _StartPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.title != oldWidget.title && widget.title != _controller.text) {
      _controller.value = _controller.value.copyWith(text: widget.title, selection: TextSelection.collapsed(offset: widget.title.length));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
        decoration: BoxDecoration(color: BenTokens.panel.withValues(alpha: .91), borderRadius: BorderRadius.circular(26), border: Border.all(color: BenTokens.cyan.withValues(alpha: .24))),
        child: Column(children: [
          TextField(controller: _controller, onChanged: widget.onTitle, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800), textInputAction: TextInputAction.done, decoration: const InputDecoration(labelText: 'Yayın başlığı', labelStyle: TextStyle(color: Colors.white70), hintText: 'BEN CANLI', hintStyle: TextStyle(color: Colors.white38), border: InputBorder.none)),
          Text(widget.status, style: TextStyle(color: Colors.white.withValues(alpha: .56), fontSize: 10, fontWeight: FontWeight.w700)),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: widget.busy
                  ? null
                  : widget.cameraReady
                      ? widget.onStart
                      : widget.onRetryMedia,
              style: FilledButton.styleFrom(
                backgroundColor: BenTokens.cyan,
                foregroundColor: BenTokens.ink,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: Icon(
                widget.cameraReady
                    ? Icons.wifi_tethering_rounded
                    : Icons.videocam_rounded,
              ),
              label: Text(
                widget.busy
                    ? 'Açılıyor…'
                    : widget.cameraReady
                        ? 'CANLI YAYINI BAŞLAT'
                        : 'KAMERA VE MİKROFONU TEKRAR DENE',
              ),
            ),
          ),
        ]),
      );
}
