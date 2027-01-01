import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/world/domain/world_map_events_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../services/trust_safety_actions.dart';

/// Compact event-scoped group chat. The API independently verifies that the
/// viewer is the organizer or has an active "going" RSVP.
class WorldEventChatSheet extends StatefulWidget {
  const WorldEventChatSheet({
    super.key,
    required this.eventId,
    required this.eventTitle,
    required this.currentUserId,
    required this.repository,
    required this.trustRepository,
  });

  final int eventId;
  final String eventTitle;
  final int currentUserId;
  final WorldMapEventsRepositoryContract repository;
  final TrustRepositoryContract trustRepository;

  @override
  State<WorldEventChatSheet> createState() => _WorldEventChatSheetState();
}

class _WorldEventChatSheetState extends State<WorldEventChatSheet>
    with WidgetsBindingObserver {
  final _messageController = TextEditingController();
  final _focusNode = FocusNode(debugLabel: 'ben-world-event-chat');
  Timer? _pollTimer;
  List<Map<String, dynamic>> _messages = const [];
  bool _loading = true;
  bool _refreshing = false;
  bool _sending = false;
  bool _foreground = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(_load());
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    if (!_foreground) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      if (mounted && _foreground && !_refreshing) unawaited(_load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      _startPolling();
      if (!_refreshing) unawaited(_load());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _load() async {
    if (_refreshing || widget.eventId <= 0) return;
    _refreshing = true;
    try {
      final messages = await widget.repository.listWorldEventChatMessages(
        widget.eventId,
        limit: 50,
      );
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _loading = false;
        _error = null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _messages.isEmpty
            ? 'Etkinlik sohbeti şu anda açılamıyor. Katılım durumunu kontrol et.'
            : 'Bağlantı yenilenemedi. Önceki mesajlar gösteriliyor.';
      });
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    final body = _messageController.text.trim();
    if (body.isEmpty) return;
    if (body.runes.length > 2000) {
      setState(() => _error = 'Mesaj en fazla 2000 karakter olabilir.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.repository.sendWorldEventChatMessage(
        eventId: widget.eventId,
        body: body,
      );
      if (!mounted) return;
      _messageController.clear();
      await _load();
      if (mounted) _focusNode.requestFocus();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error =
            'Mesaj gönderilemedi. Etkinliğe katılımının devam ettiğini kontrol et.';
      });
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _timeLabel(dynamic value) {
    final raw = value?.toString().trim() ?? '';
    if (raw.isEmpty) return '';
    final normalized = raw.replaceFirst(' ', 'T');
    final hasOffset = normalized.endsWith('Z') ||
        RegExp(r'[+-][0-9]{2}:[0-9]{2}$').hasMatch(normalized) ||
        RegExp(r'[+-][0-9]{4}$').hasMatch(normalized);
    final parsed = DateTime.tryParse(
      hasOffset ? normalized : '${normalized}Z',
    );
    if (parsed == null) return '';
    final local = parsed.toLocal();
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _messageController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: keyboardInset),
        child: Container(
          height: MediaQuery.sizeOf(context).height * .78,
          decoration: BoxDecoration(
            color: BenTokens.night,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
            border: Border(
              top: BorderSide(
                color: BenTokens.cyan.withValues(alpha: .33),
              ),
            ),
          ),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 13, 12, 13),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: BenTokens.cyan.withValues(alpha: .13),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.forum_rounded,
                        color: BenTokens.cyan,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'BEN WORLD / ETKİNLİK SOHBETİ',
                            style: TextStyle(
                              color: BenTokens.cyan,
                              fontSize: 9,
                              letterSpacing: .65,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 3),
                          Text(
                            widget.eventTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: BenTokens.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Yenile',
                      onPressed: _refreshing ? null : _load,
                      icon: const Icon(
                        Icons.refresh_rounded,
                        color: BenTokens.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: BenTokens.line),
              Expanded(
                child: _loading
                    ? const Center(
                        child: CircularProgressIndicator(
                          color: BenTokens.cyan,
                          strokeWidth: 2,
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: _load,
                        color: BenTokens.cyan,
                        backgroundColor: BenTokens.panel,
                        child: _messages.isEmpty
                            ? ListView(
                                physics: const AlwaysScrollableScrollPhysics(),
                                padding: const EdgeInsets.all(24),
                                children: const [
                                  SizedBox(height: 72),
                                  Icon(
                                    Icons.forum_outlined,
                                    color: BenTokens.cyan,
                                    size: 34,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    'Sohbeti başlat',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: BenTokens.white,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w900,
                                    ),
                                  ),
                                  SizedBox(height: 5),
                                  Text(
                                    'Etkinliğe katılacak kişilerle burada buluşma ayrıntılarını konuşabilirsiniz.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: BenTokens.muted,
                                      height: 1.4,
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              )
                            : ListView.builder(
                                reverse: true,
                                padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                                itemCount: _messages.length,
                                itemBuilder: (context, reverseIndex) {
                                  final item = _messages[
                                      _messages.length - reverseIndex - 1];
                                  return _messageBubble(item);
                                },
                              ),
                      ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: BenTokens.gold,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
              const Divider(height: 1, color: BenTokens.line),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        focusNode: _focusNode,
                        minLines: 1,
                        maxLines: 4,
                        maxLength: 2000,
                        textCapitalization: TextCapitalization.sentences,
                        style: const TextStyle(
                          color: BenTokens.white,
                          fontSize: 12,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Etkinlik grubuna mesaj yaz…',
                          hintStyle: const TextStyle(
                            color: BenTokens.muted,
                            fontSize: 11,
                          ),
                          counterText: '',
                          filled: true,
                          fillColor: BenTokens.panel2,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide.none,
                          ),
                        ),
                        onSubmitted: (_) => _send(),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      height: 44,
                      width: 44,
                      child: FilledButton(
                        onPressed: _sending ? null : _send,
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          backgroundColor: BenTokens.cyan,
                          foregroundColor: BenTokens.night,
                          shape: const CircleBorder(),
                        ),
                        child: _sending
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  color: BenTokens.night,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.send_rounded, size: 18),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }


  Future<void> _reportMessage(Map<String, dynamic> message) async {
    final messageId = int.tryParse(message['id']?.toString() ?? '') ?? 0;
    if (messageId <= 0) return;
    await TrustSafetyActions.report(
      context,
      targetType: 'world_event_chat_message',
      targetId: messageId,
      repository: widget.trustRepository,
    );
  }

  Widget _messageBubble(Map<String, dynamic> message) {
    final senderId =
        int.tryParse(message['user_id']?.toString() ?? '') ?? 0;
    final isMine = senderId == widget.currentUserId;
    final username = message['username']?.toString().trim() ?? 'BEN üyesi';
    final messageId = int.tryParse(message['id']?.toString() ?? '') ?? 0;
    final body = message['body']?.toString() ?? '';
    final time = _timeLabel(message['created_at']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Align(
        alignment: isMine ? Alignment.centerRight : Alignment.centerLeft,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: MediaQuery.sizeOf(context).width * .76,
          ),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 9, 12, 8),
            decoration: BoxDecoration(
              color: isMine ? BenTokens.messageOutgoingSurface : BenTokens.panel,
              borderRadius: BorderRadius.only(
                topLeft: const Radius.circular(16),
                topRight: const Radius.circular(16),
                bottomLeft: Radius.circular(isMine ? 16 : 5),
                bottomRight: Radius.circular(isMine ? 5 : 16),
              ),
              border: Border.all(
                color: isMine
                    ? BenTokens.cyan.withValues(alpha: .22)
                    : BenTokens.line,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!isMine) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '@$username',
                          style: const TextStyle(
                            color: BenTokens.cyan,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                      if (messageId > 0)
                        PopupMenuButton<String>(
                          tooltip: 'Mesaj seçenekleri',
                          padding: EdgeInsets.zero,
                          iconSize: 16,
                          icon: const Icon(
                            Icons.more_horiz_rounded,
                            color: BenTokens.muted,
                          ),
                          itemBuilder: (context) => const [
                            PopupMenuItem<String>(
                              value: 'report',
                              child: Text('Şikâyet et'),
                            ),
                          ],
                          onSelected: (value) {
                            if (value == 'report') {
                              unawaited(_reportMessage(message));
                            }
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                Text(
                  body,
                  style: const TextStyle(
                    color: BenTokens.white,
                    fontSize: 11,
                    height: 1.38,
                  ),
                ),
                if (time.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      time,
                      style: const TextStyle(
                        color: BenTokens.muted,
                        fontSize: 8,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
