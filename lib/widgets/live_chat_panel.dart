import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/errors/app_exception.dart';

import '../features/messages/domain/connect_repository_contract.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../features/economy/data/pending_live_gift_store.dart';
import '../core/theme/app_tokens.dart';
import '../services/auth_service.dart';

class LiveChatPanel extends StatefulWidget {
  final int liveId;
  final ConnectRepositoryContract connectRepository;
  final EconomyRepositoryContract economyRepository;

  const LiveChatPanel({
    super.key,
    required this.liveId,
    required this.connectRepository,
    required this.economyRepository,
  });

  @override
  State<LiveChatPanel> createState() => _LiveChatPanelState();
}

class _LiveChatPanelState extends State<LiveChatPanel>
    with WidgetsBindingObserver {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();
  Timer? _pollTimer;
  List<Map<String, dynamic>> _messages = const [];
  List<Map<String, dynamic>> _gifts = const [];
  int? _hostUserId;
  bool _loading = true;
  bool _sending = false;
  bool _giftBusy = false;
  String? _pendingGiftKey;
  String? _pendingGiftRequestId;
  int? _pendingGiftAccountId;
  final PendingLiveGiftStore _pendingGiftStore = PendingLiveGiftStore();
  Future<void>? _pendingGiftRestore;
  bool _polling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pendingGiftRestore = _restorePendingGift();
    _load();
    _startChatPolling();
  }

  void _startChatPolling() {
    _pollTimer?.cancel();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(
      const Duration(seconds: 2),
      (_) => unawaited(_load()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_load());
      _startChatPolling();
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _load() async {
    if (_polling || !mounted) return;
    _polling = true;
    final wasAtBottom = !_scroll.hasClients ||
        (_scroll.position.maxScrollExtent - _scroll.position.pixels) < 42;
    try {
      final result = await widget.connectRepository.getLiveChat(widget.liveId);
      if (!mounted) return;
      final rawMessages = result['messages'] is List ? result['messages'] as List : const [];
      final rawGifts = result['gifts'] is List ? result['gifts'] as List : const [];
      setState(() {
        _messages = rawMessages.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
        _gifts = rawGifts.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
        _hostUserId = int.tryParse('${result['host_user_id'] ?? ''}');
        _loading = false;
      });
      if (wasAtBottom && _scroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (_) {
      if (mounted && _loading) setState(() => _loading = false);
    } finally {
      _polling = false;
    }
  }

  Future<void> _send() async {
    final body = _input.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.connectRepository.sendLiveChatMessage(
        liveId: widget.liveId,
        body: body,
      );
      _input.clear();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum gönderilemedi: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  int? get _currentAccountId => AuthService.currentUser?.id;

  Future<void> _restorePendingGift() async {
    final userId = _currentAccountId;
    if (userId == null || userId <= 0) return;
    final pending = await _pendingGiftStore.read(
      userId: userId,
      liveId: widget.liveId,
    );
    if (!mounted || pending == null) return;
    _pendingGiftAccountId = userId;
    _pendingGiftKey = pending.giftKey;
    _pendingGiftRequestId = pending.requestId;
  }

  Future<void> _persistPendingGift() async {
    final userId = _currentAccountId;
    if (userId == null || userId <= 0) {
      throw StateError('Hediye göndermek için giriş yapmalısın.');
    }
    await _pendingGiftStore.save(
      userId: userId,
      liveId: widget.liveId,
      giftKey: _pendingGiftKey ?? '',
      requestId: _pendingGiftRequestId ?? '',
    );
    _pendingGiftAccountId = userId;
  }

  Future<void> _clearPendingGift() async {
    final userId = _pendingGiftAccountId ?? _currentAccountId;
    _pendingGiftKey = null;
    _pendingGiftRequestId = null;
    _pendingGiftAccountId = null;
    if (userId == null || userId <= 0) return;
    try {
      await _pendingGiftStore.clear(
        userId: userId,
        liveId: widget.liveId,
      );
    } catch (_) {
      // A stale marker is safe: server idempotency returns the original receipt.
    }
  }

  Future<void> _chooseGift() async {
    if (_giftBusy) return;
    setState(() => _giftBusy = true);
    try {
      await (_pendingGiftRestore ?? Future<void>.value());
      if (!mounted) return;
      final accountId = _currentAccountId;
      if (accountId == null || accountId <= 0) {
        throw StateError('Hediye göndermek için giriş yapmalısın.');
      }
      if (_pendingGiftAccountId != null &&
          _pendingGiftAccountId != accountId) {
        throw StateError(
          'Bekleyen hediye isteği önceki hesaba ait. Güvenli tekrar için o hesapla devam et.',
        );
      }

      final giftKey = await showModalBottomSheet<String>(
        context: context,
        backgroundColor: const Color(0xFF10231F),
        showDragHandle: true,
        builder: (sheetContext) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Text('CANLI HEDİYESİ', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, letterSpacing: 1)),
                ),
                const SizedBox(height: 12),
                _giftChoice(sheetContext, 'rose', '🌹', 'Gül', '10 coin'),
                _giftChoice(sheetContext, 'star', '⭐', 'Yıldız', '25 coin'),
                _giftChoice(sheetContext, 'diamond', '💎', 'Elmas', '100 coin'),
              ],
            ),
          ),
        ),
      );
      if (giftKey == null || !mounted) return;
      if (_pendingGiftKey != null && _pendingGiftKey != giftKey) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Önceki hediyenin sonucu belirsiz. Çift ücret alınmaması için aynı hediyeyi tekrar seç.',
            ),
          ),
        );
        return;
      }

      final requestId = _pendingGiftKey == giftKey &&
              _pendingGiftRequestId != null
          ? _pendingGiftRequestId!
          : _newGiftRequestId();
      _pendingGiftKey = giftKey;
      _pendingGiftRequestId = requestId;
      _pendingGiftAccountId = accountId;
      await _persistPendingGift();

      final receipt = await widget.economyRepository.sendLiveGift(
        liveId: widget.liveId,
        giftKey: giftKey,
        idempotencyKey: requestId,
      );
      final senderBalance = int.tryParse('${receipt['sender_balance'] ?? ''}');
      final currentUser = AuthService.currentUser;
      if (senderBalance != null && senderBalance >= 0 && currentUser != null) {
        AuthService.currentUser = BenUser.fromJson({
          ...currentUser.toJson(),
          'coins': senderBalance,
        });
        try {
          await AuthService.persistCurrentUser();
        } catch (_) {
          // The confirmed server balance remains authoritative for the session.
        }
      }
      await _clearPendingGift();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hediyen canlı yayına gönderildi.')),
        );
      }
    } catch (error) {
      final statusCode = error is AppException ? error.statusCode : null;
      final definitiveClientRejection = statusCode != null &&
          statusCode >= 400 &&
          statusCode < 500 &&
          statusCode != 408 &&
          statusCode != 429;
      if (definitiveClientRejection) {
        // The server rejected the request before committing the gift. A new
        // selection may safely use a fresh request key.
        await _clearPendingGift();
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Hediye gönderilemedi: $error')),
        );
      }
    } finally {
      if (mounted) setState(() => _giftBusy = false);
    }
  }

  String _newGiftRequestId() {
    final timestamp = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final random = math.Random().nextInt(1 << 32).toRadixString(36);
    return 'live-gift-${widget.liveId}-$timestamp-$random';
  }

  Widget _giftChoice(BuildContext context, String key, String emoji, String name, String price) {
    return ListTile(
      leading: Text(emoji, style: const TextStyle(fontSize: 25)),
      title: Text(name, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
      subtitle: Text(price, style: const TextStyle(color: Colors.white60)),
      trailing: const Icon(Icons.chevron_right_rounded, color: BenTokens.cyan),
      onTap: () => Navigator.pop(context, key),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canGift = _hostUserId != null && _hostUserId != AuthService.currentUser?.id;
    return Container(
      padding: const EdgeInsets.fromLTRB(11, 9, 11, 9),
      decoration: BoxDecoration(
        color: const Color(0xE9091716),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .24)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(Icons.forum_outlined, color: BenTokens.cyan, size: 16),
              const SizedBox(width: 7),
              const Expanded(
                child: Text('CANLI SOHBET', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1)),
              ),
              Text('${_messages.length}', style: const TextStyle(color: Colors.white54, fontSize: 10)),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: _loading
                ? const Center(child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: BenTokens.cyan)))
                : ListView(
                    controller: _scroll,
                    children: [
                      for (final gift in _gifts)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            '🎁 ${gift['username'] ?? 'BEN'} • ${gift['gift_key'] == 'rose' ? 'Gül' : gift['gift_key'] == 'star' ? 'Yıldız' : 'Elmas'} (${gift['amount'] ?? 0} coin)',
                            style: const TextStyle(color: BenTokens.gold, fontSize: 10, fontWeight: FontWeight.w800),
                          ),
                        ),
                      for (final message in _messages)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: RichText(
                            text: TextSpan(
                              children: [
                                TextSpan(
                                  text: '${message['username'] ?? 'BEN'}  ',
                                  style: const TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900),
                                ),
                                TextSpan(
                                  text: '${message['body'] ?? ''}',
                                  style: const TextStyle(color: Colors.white, fontSize: 10, height: 1.25),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (_messages.isEmpty && _gifts.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 20),
                          child: Text('Sohbeti başlat. İlk yorumu sen yaz.', style: TextStyle(color: Colors.white54, fontSize: 10)),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 7),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _input,
                  minLines: 1,
                  maxLines: 2,
                  maxLength: 300,
                  style: const TextStyle(color: Colors.white, fontSize: 11),
                  decoration: InputDecoration(
                    counterText: '',
                    hintText: 'Yorum yaz…',
                    hintStyle: const TextStyle(color: Colors.white54, fontSize: 10),
                    isDense: true,
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: .07),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(13), borderSide: BorderSide.none),
                  ),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 5),
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send_rounded, color: BenTokens.cyan, size: 19),
              ),
              if (canGift)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: _giftBusy ? null : _chooseGift,
                  icon: _giftBusy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: BenTokens.gold,
                          ),
                        )
                      : const Icon(
                          Icons.card_giftcard_rounded,
                          color: BenTokens.gold,
                          size: 20,
                        ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
