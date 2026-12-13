import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/errors/app_exception.dart';

import '../features/messages/domain/connect_repository_contract.dart';
import '../features/messages/domain/live_chat_polling_policy.dart';
import '../features/economy/domain/economy_repository_contract.dart';
import '../features/economy/data/pending_live_gift_store.dart';
import '../core/theme/app_tokens.dart';
import '../services/auth_service.dart';
import '../screens/coin_wallet_screen.dart';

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
  bool _rateLimitedPolling = false;
  bool _connectionIssue = false;
  int _networkFailures = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pendingGiftRestore = _restorePendingGift();
    _load();
    _startChatPolling();
  }

  Duration get _connectionRetryInterval => Duration(
        seconds: _networkFailures == 1
            ? 12
            : _networkFailures == 2
                ? 24
                : 30,
      );

  void _startChatPolling({
    Duration interval = LiveChatPollingPolicy.normalInterval,
  }) {
    _pollTimer?.cancel();
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(
      interval,
      (_) => unawaited(_load()),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_load());
      _startChatPolling(
        interval: _rateLimitedPolling
            ? LiveChatPollingPolicy.rateLimitedInterval
            : (_networkFailures > 0
                ? _connectionRetryInterval
                : LiveChatPollingPolicy.normalInterval),
      );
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
      final recovering = _networkFailures > 0 || _connectionIssue || _rateLimitedPolling;
      _networkFailures = 0;
      setState(() {
        _messages = rawMessages.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
        _gifts = rawGifts.whereType<Map>().map((row) => Map<String, dynamic>.from(row)).toList();
        _hostUserId = int.tryParse('${result['host_user_id'] ?? ''}');
        _loading = false;
        _connectionIssue = false;
      });
      if (_rateLimitedPolling) _rateLimitedPolling = false;
      if (recovering) _startChatPolling();
      if (wasAtBottom && _scroll.hasClients) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) {
            _scroll.jumpTo(_scroll.position.maxScrollExtent);
          }
        });
      }
    } catch (error) {
      if (error is AppException && error.statusCode == 429) {
        _rateLimitedPolling = true;
        _startChatPolling(
          interval: LiveChatPollingPolicy.rateLimitedInterval,
        );
      } else {
        if (_networkFailures < 3) _networkFailures++;
        if (mounted) setState(() => _connectionIssue = true);
        _startChatPolling(interval: _connectionRetryInterval);
      }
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
      if (_networkFailures < 3) _networkFailures++;
      if (mounted) setState(() => _connectionIssue = true);
      _startChatPolling(interval: _connectionRetryInterval);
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

      final gifts = await widget.economyRepository.getLiveGiftCatalog();
      if (!mounted) return;
      if (gifts.isEmpty) {
        throw StateError('Şu anda gönderilebilecek hediye bulunmuyor.');
      }

      final selection = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        backgroundColor: const Color(0xFF10231F),
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) {
          var selectedGiftKey = gifts.first['key']?.toString() ?? '';
          var selectedCategory = 'all';
          var quantity = 1;
          final categories = <Map<String, String>>[
            {'key': 'all', 'label': 'Tümü'},
            {'key': 'popular', 'label': 'Popüler'},
            {'key': 'basic', 'label': 'Temel'},
            {'key': 'premium', 'label': 'Premium'},
            {'key': 'special', 'label': 'Özel'},
            {'key': 'legendary', 'label': 'Efsanevi'},
          ];

          return StatefulBuilder(
            builder: (context, setSheetState) {
              final filteredGifts = gifts.where((gift) {
                return selectedCategory == 'all' ||
                    gift['category']?.toString() == selectedCategory;
              }).toList(growable: false);
              final selectedGift = gifts.firstWhere(
                (gift) => gift['key']?.toString() == selectedGiftKey,
                orElse: () => gifts.first,
              );
              final unitPrice =
                  int.tryParse('${selectedGift['coin_price'] ?? 0}') ?? 0;
              final totalPrice = unitPrice * quantity;
              final balance = AuthService.currentUser?.coins ?? 0;
              final canAfford = totalPrice > 0 && balance >= totalPrice;

              return SafeArea(
                child: SizedBox(
                  height: MediaQuery.of(context).size.height * .76,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 2, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'CANLI HEDİYELERİ',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: .8,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: .08),
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Text(
                                '🪙 $balance',
                                style: const TextStyle(
                                  color: BenTokens.gold,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            TextButton.icon(
                              onPressed: () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => CoinWalletScreen(
                                      economyRepository: widget.economyRepository,
                                    ),
                                  ),
                                );
                                if (context.mounted) setSheetState(() {});
                              },
                              style: TextButton.styleFrom(
                                foregroundColor: BenTokens.cyan,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 5,
                                ),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: const Icon(Icons.add_circle_outline_rounded, size: 15),
                              label: const Text(
                                'YÜKLE',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: Row(
                            children: [
                              for (final category in categories)
                                Padding(
                                  padding: const EdgeInsets.only(right: 7),
                                  child: ChoiceChip(
                                    label: Text(category['label']!),
                                    selected:
                                        selectedCategory == category['key'],
                                    onSelected: (_) {
                                      setSheetState(() {
                                        selectedCategory = category['key']!;
                                        if (!gifts.any((gift) =>
                                            gift['key']?.toString() ==
                                                selectedGiftKey &&
                                            (selectedCategory == 'all' ||
                                                gift['category']?.toString() ==
                                                    selectedCategory))) {
                                          final next = gifts.firstWhere(
                                            (gift) =>
                                                selectedCategory == 'all' ||
                                                gift['category']?.toString() ==
                                                    selectedCategory,
                                            orElse: () => gifts.first,
                                          );
                                          selectedGiftKey =
                                              next['key']?.toString() ?? '';
                                        }
                                      });
                                    },
                                    selectedColor: BenTokens.cyan
                                        .withValues(alpha: .22),
                                    backgroundColor:
                                        Colors.white.withValues(alpha: .06),
                                    labelStyle: TextStyle(
                                      color: selectedCategory == category['key']
                                          ? BenTokens.cyan
                                          : Colors.white70,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 11,
                                    ),
                                    side: BorderSide(
                                      color: selectedCategory == category['key']
                                          ? BenTokens.cyan
                                          : Colors.white12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: GridView.builder(
                            itemCount: filteredGifts.length,
                            gridDelegate:
                                const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 9,
                              mainAxisSpacing: 9,
                              childAspectRatio: .92,
                            ),
                            itemBuilder: (context, index) {
                              final gift = filteredGifts[index];
                              final key = gift['key']?.toString() ?? '';
                              final selected = key == selectedGiftKey;
                              final price =
                                  int.tryParse('${gift['coin_price'] ?? 0}') ??
                                      0;
                              return Material(
                                color: selected
                                    ? BenTokens.cyan.withValues(alpha: .16)
                                    : Colors.white.withValues(alpha: .055),
                                borderRadius: BorderRadius.circular(15),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(15),
                                  onTap: () => setSheetState(() {
                                    selectedGiftKey = key;
                                  }),
                                  child: Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(15),
                                      border: Border.all(
                                        color: selected
                                            ? BenTokens.cyan
                                            : Colors.white12,
                                        width: selected ? 1.4 : .8,
                                      ),
                                    ),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        Text(
                                          gift['emoji']?.toString() ?? '🎁',
                                          style: const TextStyle(fontSize: 29),
                                        ),
                                        const SizedBox(height: 5),
                                        Text(
                                          gift['name']?.toString() ?? 'Hediye',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 11,
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          '$price jeton',
                                          style: const TextStyle(
                                            color: BenTokens.gold,
                                            fontSize: 10,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const Divider(color: Colors.white12, height: 18),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Gönderim adedi',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              onPressed: quantity <= 1
                                  ? null
                                  : () => setSheetState(() => quantity--),
                              icon: const Icon(Icons.remove_rounded, size: 17),
                            ),
                            SizedBox(
                              width: 34,
                              child: Text(
                                '$quantity',
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                            IconButton.filledTonal(
                              visualDensity: VisualDensity.compact,
                              onPressed: quantity >= 99 ||
                                      totalPrice + unitPrice > 100000
                                  ? null
                                  : () => setSheetState(() => quantity++),
                              icon: const Icon(Icons.add_rounded, size: 17),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            const Expanded(
                              child: Text(
                                'Toplam tutar',
                                style: TextStyle(
                                  color: Colors.white70,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                            Text(
                              '$totalPrice jeton',
                              style: const TextStyle(
                                color: BenTokens.gold,
                                fontSize: 16,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        FilledButton.icon(
                          onPressed: canAfford
                              ? () => Navigator.of(context).pop({
                                    'gift_key': selectedGiftKey,
                                    'quantity': quantity,
                                  })
                              : null,
                          icon: const Icon(Icons.card_giftcard_rounded),
                          label: Text(
                            canAfford
                                ? 'HEDİYE GÖNDER'
                                : 'JETON BAKİYESİ YETERSİZ',
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: BenTokens.cyan,
                            foregroundColor: const Color(0xFF071311),
                            disabledBackgroundColor: Colors.white12,
                            disabledForegroundColor: Colors.white38,
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            textStyle: const TextStyle(
                              fontWeight: FontWeight.w900,
                              letterSpacing: .4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      );
      if (selection == null || !mounted) return;
      final giftKey = selection['gift_key']?.toString() ?? '';
      final quantity = int.tryParse('${selection['quantity'] ?? 1}') ?? 1;
      if (giftKey.isEmpty || quantity < 1 || quantity > 99) {
        throw StateError('Hediye seçimi geçersiz.');
      }
      final pendingPayloadKey = '$giftKey:$quantity';
      final isLegacySingleGiftRequest =
          quantity == 1 && _pendingGiftKey == giftKey;
      if (_pendingGiftKey != null &&
          _pendingGiftKey != pendingPayloadKey &&
          !isLegacySingleGiftRequest) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Önceki hediyenin sonucu belirsiz. Çift ücret alınmaması için aynı hediye ve adetle tekrar dene.',
            ),
          ),
        );
        return;
      }

      final requestId = _pendingGiftKey == pendingPayloadKey &&
              _pendingGiftRequestId != null
          ? _pendingGiftRequestId!
          : _newGiftRequestId();
      _pendingGiftKey = pendingPayloadKey;
      _pendingGiftRequestId = requestId;
      _pendingGiftAccountId = accountId;
      await _persistPendingGift();

      final receipt = await widget.economyRepository.sendLiveGift(
        liveId: widget.liveId,
        giftKey: giftKey,
        quantity: quantity,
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
          SnackBar(
            content: Text(
              quantity > 1
                  ? '$quantity adet hediye canlı yayına gönderildi.'
                  : 'Hediyen canlı yayına gönderildi.',
            ),
          ),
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

  String _giftName(String? key) => switch (key) {
        'rose' => 'Gül',
        'heart' => 'Kalp',
        'star' => 'Yıldız',
        'coffee' => 'Kahve',
        'crown' => 'Taç',
        'diamond' => 'Elmas',
        'rocket' => 'Roket',
        'fireworks' => 'Havai Fişek',
        'galaxy' => 'Galaksi',
        _ => 'Hediye',
      };

  String _giftEmoji(String? key) => switch (key) {
        'rose' => '🌹',
        'heart' => '💗',
        'star' => '⭐',
        'coffee' => '☕',
        'crown' => '👑',
        'diamond' => '💎',
        'rocket' => '🚀',
        'fireworks' => '🎆',
        'galaxy' => '🌌',
        _ => '🎁',
      };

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
              if (_connectionIssue || _rateLimitedPolling)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    _connectionIssue ? 'BAĞLANTI…' : 'YAVAŞLATILDI',
                    style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 8,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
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
                            '🎁 ${gift['username'] ?? 'BEN'} • ${_giftEmoji(gift['gift_key']?.toString())} ${_giftName(gift['gift_key']?.toString())}${(int.tryParse('${gift['quantity'] ?? 1}') ?? 1) > 1 ? ' x${gift['quantity']}' : ''} (${gift['amount'] ?? 0} jeton)',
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
