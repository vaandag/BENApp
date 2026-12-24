import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/input/utf8_byte_limit_formatter.dart';

import '../../../widgets/ben_cosmic_backdrop.dart';
import '../../../widgets/ben_brand_header.dart';
import '../../../widgets/ben_surface.dart';
import '../domain/connect_repository_contract.dart';
import '../../media/domain/media_repository_contract.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../models/memory.dart';
import '../../../services/auth_service.dart';
import '../../../widgets/ben_button.dart';

class MessagesScreen extends StatefulWidget {
  final Memory? memoryToShare;
  final ConnectRepositoryContract repository;
  final MediaRepositoryContract mediaRepository;
  final int? initialUserId;
  final FocusNode? searchFocusNode;
  final bool showSectionHeader;

  const MessagesScreen({
    super.key,
    this.memoryToShare,
    required this.repository,
    required this.mediaRepository,
    this.initialUserId,
    this.searchFocusNode,
    this.showSectionHeader = true,
  });

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

bool _messageIsRead(dynamic value) =>
    value == true || value == 1 || value == '1' || value == 'true';

class _Chat {
  final int id;
  final String name, avatarUrl, preview, time;
  final int unread;

  const _Chat(
    this.id,
    this.name,
    this.avatarUrl,
    this.preview,
    this.time,
    this.unread,
  );

  String get initials => name.trim().isEmpty
      ? 'B'
      : name
          .trim()
          .split(RegExp(r'\s+'))
          .map((e) => e[0])
          .take(2)
          .join()
          .toUpperCase();
}

class _MessagesScreenState extends State<MessagesScreen>
    with WidgetsBindingObserver {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final ConnectRepositoryContract _repository;

  List<_Chat> _chats = [];
  List<_Chat> _people = [];

  String _query = '';
  bool _loading = true;
  bool _refreshing = false;
  bool _searchingPeople = false;
  Timer? _inboxPollTimer;
  Timer? _peopleSearchDebounce;
  int _peopleSearchGeneration = 0;
  bool _chatIsOpen = false;
  bool _connectionIssue = false;
  int _inboxPollFailures = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository;
    _isForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _load().then((_) {
      if (widget.initialUserId != null) _openInitialConversation();
    });
    _startInboxPolling();
  }

  bool _isForeground = false;

  FocusNode get _effectiveSearchFocus =>
      widget.searchFocusNode ?? _searchFocus;

  void _pauseInboxPolling() {
    _chatIsOpen = true;
    _inboxPollTimer?.cancel();
    _inboxPollTimer = null;
  }

  void _resumeInboxPolling() {
    _chatIsOpen = false;
    _startInboxPolling();
    if (mounted && _isForeground) unawaited(_load());
  }

  Duration get _inboxRetryInterval => Duration(
        seconds: _inboxPollFailures == 1
            ? 24
            : _inboxPollFailures == 2
                ? 36
                : 60,
      );

  void _startInboxPolling({Duration? interval}) {
    _inboxPollTimer?.cancel();
    if (!_isForeground || _chatIsOpen) {
      _inboxPollTimer = null;
      return;
    }
    _inboxPollTimer = Timer.periodic(interval ?? (_inboxPollFailures > 0 ? _inboxRetryInterval : const Duration(seconds: 12)), (_) {
      if (!mounted || !_isForeground || _query.trim().isNotEmpty || _refreshing) {
        return;
      }
      unawaited(_load());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      _startInboxPolling();
      if (_query.trim().isEmpty && !_refreshing) unawaited(_load());
    } else {
      _inboxPollTimer?.cancel();
      _inboxPollTimer = null;
    }
  }

  Future<void> _load() async {
    if (_refreshing) return;
    final uid = AuthService.currentUser?.id;

    if (uid == null) {
      if (mounted) {
        setState(() => _loading = false);
      }
      return;
    }

    _refreshing = true;
    try {
      final list = await _repository.listConversations(userId: uid);

      final chats = list
          .whereType<Map>()
          .map(
            (m) => _Chat(
              int.tryParse('${m['id']}') ?? 0,
              '${m['username'] ?? 'BEN kullanıcısı'}',
              '${m['avatar_url'] ?? ''}',
              '${m['preview'] ?? ''}',
              _time('${m['created_at'] ?? ''}'),
              int.tryParse('${m['unread_count'] ?? ''}') ??
                  (!_messageIsRead(m['is_read']) &&
                          int.tryParse('${m['sender_id'] ?? 0}') != uid
                      ? 1
                      : 0),
            ),
          )
          .where((c) => c.id > 0)
          .toList();

      final recovering = _inboxPollFailures > 0 || _connectionIssue;
      _inboxPollFailures = 0;
      if (mounted) {
        setState(() {
          _chats = chats;
          _connectionIssue = false;
        });
      }
      if (recovering) _startInboxPolling();
    } catch (_) {
      // Preserve the previously loaded conversation list during brief outages.
      if (_inboxPollFailures < 3) _inboxPollFailures++;
      if (mounted) setState(() => _connectionIssue = true);
      _startInboxPolling(interval: _inboxRetryInterval);
    } finally {
      _refreshing = false;
      if (mounted && _loading) {
        setState(() => _loading = false);
      }
    }
  }

  bool _initialConversationOpened = false;

  Future<void> _openInitialConversation() async {
    if (_initialConversationOpened || !mounted) return;
    final userId = widget.initialUserId;
    if (userId == null || userId <= 0) return;

    _Chat? chat;
    for (final item in _chats) {
      if (item.id == userId) {
        chat = item;
        break;
      }
    }

    if (chat == null) {
      try {
        final result = await _repository.getUser(userId);
        chat = _Chat(
          userId,
          '${result['username'] ?? 'BEN kullanıcısı'}',
          '${result['avatar_url'] ?? ''}',
          '',
          '',
          0,
        );
      } catch (_) {
        // The user may have been deleted or blocked after the message arrived.
        if (mounted) {
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              const SnackBar(
                content: Text('Bu konuşmaya artık erişilemiyor.'),
              ),
            );
        }
      }
    }

    if (!mounted || chat == null) return;
    _initialConversationOpened = true;
    _pauseInboxPolling();
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => _ChatScreen(
          chat: chat!,
          repository: _repository,
          mediaRepository: widget.mediaRepository,
        ),
      ),
    );
    if (mounted) _resumeInboxPolling();
  }

  Future<void> _searchPeople(String value) async {
    final query = value.trim();
    _peopleSearchDebounce?.cancel();
    final generation = ++_peopleSearchGeneration;

    if (!mounted) return;
    setState(() {
      _query = query;
      _searchingPeople = query.isNotEmpty;
      if (query.isEmpty) _people = [];
    });

    if (query.isEmpty) return;

    _peopleSearchDebounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final list = await _repository.searchUsers(query);

        final uid = AuthService.currentUser?.id;

        final people = list
            .whereType<Map>()
            .map(
              (m) => _Chat(
                int.tryParse('${m['id']}') ?? 0,
                '${m['username'] ?? ''}',
                '${m['avatar_url'] ?? ''}',
                '',
                '',
                0,
              ),
            )
            .where((chat) => chat.id > 0 && chat.id != uid)
            .toList();

        if (!mounted || generation != _peopleSearchGeneration) return;
        setState(() {
          _people = people;
          _searchingPeople = false;
        });
      } catch (_) {
        if (!mounted || generation != _peopleSearchGeneration) return;
        setState(() {
          _people = [];
          _searchingPeople = false;
        });
      }
    });
  }

  String _time(String raw) {
    final d = DateTime.tryParse(raw)?.toLocal();

    if (d == null) {
      return '';
    }

    final n = DateTime.now();

    return d.year == n.year &&
            d.month == n.month &&
            d.day == n.day
        ? '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}'
        : '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _inboxPollTimer?.cancel();
    _peopleSearchDebounce?.cancel();
    _peopleSearchGeneration++;
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final list = _query.isEmpty ? _chats : _people;

    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      children: [
        Positioned.fill(child: BenCosmicBackdrop(dark: dark)),
        RefreshIndicator(
          onRefresh: _load,
          child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          if (widget.showSectionHeader)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const BENBrandHeader(),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Mesajlar',
                          style: TextStyle(
                            fontSize: 18,
                            height: 1.12,
                            letterSpacing: -.25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: 3),
                        Text(
                          'Konuşmaların ve yeni bağlantıların',
                          style: TextStyle(
                            color: BenTokens.muted,
                            fontSize: 10,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _RoundAction(
                    onTap: () => _effectiveSearchFocus.requestFocus(),
                  ),
                ],
              ),
            ),
          ),
          if (_connectionIssue)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                child: Row(
                  children: [
                    const Icon(Icons.sync_rounded, size: 14, color: BenTokens.cyan),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        'Bağlantı yenileniyor. Mevcut konuşmaların korunuyor.',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .68),
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(18, 8, 18, 14),
              child: TextField(
                controller: _search,
                focusNode: _effectiveSearchFocus,
                onChanged: _searchPeople,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search_rounded),
                  hintText: 'Kişi ara...',
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          onPressed: () {
                            _peopleSearchDebounce?.cancel();
                            _peopleSearchGeneration++;
                            _search.clear();
                            setState(() {
                              _query = '';
                              _people = [];
                              _searchingPeople = false;
                            });
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
          ),
          if (_loading || (_query.isNotEmpty && _searchingPeople))
            const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: CircularProgressIndicator(),
              ),
            )
          else if (list.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: _MessagesEmptyState(
                icon: _query.isEmpty ? Icons.forum_outlined : Icons.person_search_rounded,
                title: _query.isEmpty
                    ? (_connectionIssue ? 'Bağlantı bekleniyor' : 'Henüz bir konuşman yok')
                    : 'Kişi bulunamadı',
                description: _query.isEmpty
                    ? (_connectionIssue
                        ? 'Bağlantı sağlandığında konuşmaların otomatik yenilenecek.'
                        : 'Bir kişiyi arayarak ilk BEN konuşmanı başlatabilirsin.')
                    : '“$_query” aramasıyla eşleşen bir kullanıcı bulamadık. Başka bir isim deneyebilirsin.',
                actionLabel: _query.isEmpty ? 'Kişi bul' : 'Aramayı temizle',
                onAction: () {
                  if (_query.isEmpty) {
                    _effectiveSearchFocus.requestFocus();
                  } else {
                    _peopleSearchDebounce?.cancel();
                    _peopleSearchGeneration++;
                    _search.clear();
                    setState(() {
                      _query = '';
                      _people = [];
                      _searchingPeople = false;
                    });
                  }
                },
              ),
            )
          else
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 110),
              sliver: SliverList.builder(
                itemCount: list.length,
                itemBuilder: (_, i) => _ChatTile(
                  chat: list[i],
                  mediaRepository: widget.mediaRepository,
                  onTap: () async {
                    _pauseInboxPolling();
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => _ChatScreen(
                          chat: list[i],
                          repository: _repository,
                          mediaRepository: widget.mediaRepository,
                          sharedText: widget.memoryToShare == null
                              ? null
                              : _shareText(widget.memoryToShare!),
                        ),
                      ),
                    );

                    if (mounted) _resumeInboxPolling();
                  },
                ),
              ),
            ),
          ],
          ),
        ),
      ],
    );
  }

  String _shareText(Memory m) {
    return 'BEN anısı: ${m.title ?? m.text ?? 'Bir anı'}';
  }
}

class _MessagesEmptyState extends StatelessWidget {
  const _MessagesEmptyState({
    required this.icon,
    required this.title,
    required this.description,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String title;
  final String description;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(34, 24, 34, 70),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    BenTokens.cyan.withValues(alpha: .18),
                    BenTokens.panel2,
                  ],
                ),
                border: Border.all(
                  color: BenTokens.cyan.withValues(alpha: .24),
                ),
                boxShadow: [
                  BoxShadow(
                    color: BenTokens.cyan.withValues(alpha: .08),
                    blurRadius: 22,
                    spreadRadius: 2,
                  ),
                ],
              ),
              child: Icon(icon, color: BenTokens.cyan, size: 31),
            ),
            const SizedBox(height: 20),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: BenTokens.white,
                fontSize: 18,
                height: 1.15,
                fontWeight: FontWeight.w900,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              description,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: BenTokens.muted,
                fontSize: 12,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 18),
            TextButton.icon(
              onPressed: onAction,
              icon: const Icon(Icons.arrow_forward_rounded, size: 16),
              label: Text(actionLabel),
              style: TextButton.styleFrom(
                foregroundColor: BenTokens.cyan,
                textStyle: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  final VoidCallback onTap;

  const _RoundAction({
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    return Material(
      color: Theme.of(c).colorScheme.surface,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: const SizedBox(
          width: 46,
          height: 46,
          child: Icon(
            Icons.edit_rounded,
            size: 21,
          ),
        ),
      ),
    );
  }
}

class _ChatTile extends StatelessWidget {
  final _Chat chat;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  const _ChatTile({
    required this.chat,
    required this.mediaRepository,
    required this.onTap,
  });

  @override
  Widget build(BuildContext c) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: BenSurface(
        glass: true,
        padding: EdgeInsets.zero,
        radius: BorderRadius.circular(18),
        child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 8,
        vertical: 7,
      ),
      leading: _Avatar(chat: chat, mediaRepository: mediaRepository),
      title: Text(
        chat.name,
        style: const TextStyle(
          fontWeight: FontWeight.w900,
        ),
      ),
      subtitle: Text(
        chat.preview.isEmpty ? 'Yeni konuşma' : chat.preview,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (chat.time.isNotEmpty)
            Text(
              chat.time,
              style: TextStyle(
                fontSize: 11,
                color: Theme.of(c)
                    .colorScheme
                    .onSurface
                    .withValues(alpha: .45),
              ),
            ),
          if (chat.unread > 0)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                constraints: const BoxConstraints(minWidth: 21, minHeight: 21),
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [BenTokens.cyanBright, BenTokens.cyan],
                  ),
                  borderRadius: BorderRadius.circular(99),
                  boxShadow: [
                    BoxShadow(
                      color: BenTokens.cyan.withValues(alpha: .18),
                      blurRadius: 9,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Center(
                  child: Text(
                    chat.unread > 99 ? '99+' : '${chat.unread}',
                    style: const TextStyle(
                      color: BenTokens.ink,
                      fontSize: 10,
                      height: 1.2,
                      fontWeight: FontWeight.w900,
                    ),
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
}

class _Avatar extends StatelessWidget {
  final _Chat chat;
  final MediaRepositoryContract mediaRepository;
  final double size;

  const _Avatar({
    required this.chat,
    required this.mediaRepository,
    this.size = 52,
  });

  @override
  Widget build(BuildContext c) {
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            BenTokens.cyanBright,
            BenTokens.cyan,
          ],
        ),
      ),
      child: _avatarImage(),
    );
  }

  Widget _avatarImage() {
    if (chat.avatarUrl.trim().isEmpty) return _i();
    try {
      final request = mediaRepository.resolveProtectedMedia(chat.avatarUrl);
      return Image.network(
        request.uri.toString(),
        headers: request.headers,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => _i(),
      );
    } catch (_) {
      return _i();
    }
  }

  Widget _i() {
    return Container(
      color: BenTokens.panel2,
      alignment: Alignment.center,
      child: Text(
        chat.initials,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w900,
        ),
      ),
    );
  }
}

class _Message {
  final int id;
  String text;
  final bool mine;
  bool read;
  bool deleted;

  _Message(
    this.id,
    this.text, {
    required this.mine,
    this.read = false,
    this.deleted = false,
  });
}

class _ChatScreen extends StatefulWidget {
  final _Chat chat;
  final ConnectRepositoryContract repository;
  final MediaRepositoryContract mediaRepository;
  final String? sharedText;

  const _ChatScreen({
    required this.chat,
    required this.repository,
    required this.mediaRepository,
    this.sharedText,
  });

  @override
  State<_ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<_ChatScreen>
    with WidgetsBindingObserver {
  final _controller = TextEditingController();
  late final ConnectRepositoryContract _repository;
  final ScrollController _scrollController = ScrollController();
  Timer? _pollTimer;
  static const int _messagePageSize = 50;
  static const double _olderMessageThreshold = 120;

  List<_Message> _messages = [];
  bool _loadingOlder = false;
  bool _hasOlderMessages = false;
  bool _loading = true;
  bool _sending = false;
  bool _polling = false;
  bool _isForeground = false;
  bool _connectionIssue = false;
  int _pollFailures = 0;

  @override
  void initState() {
    super.initState();
    _repository = widget.repository;
    _isForeground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _scrollController.addListener(_handleMessageScroll);
    _load();
    _startPolling();
  }

  Duration get _threadRetryInterval => Duration(
        seconds: _pollFailures == 1
            ? 10
            : _pollFailures == 2
                ? 20
                : 30,
      );

  void _startPolling({Duration? interval}) {
    _pollTimer?.cancel();
    if (!_isForeground) {
      _pollTimer = null;
      return;
    }
    _pollTimer = Timer.periodic(
      interval ?? (_pollFailures > 0 ? _threadRetryInterval : const Duration(seconds: 5)),
      (_) => _pollMessages(),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    _isForeground = state == AppLifecycleState.resumed;
    if (_isForeground) {
      _startPolling();
      unawaited(_pollMessages());
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _pollMessages() async {
    final uid = AuthService.currentUser?.id;
    if (!mounted ||
        !_isForeground ||
        _loading ||
        _sending ||
        _polling ||
        uid == null) {
      return;
    }
    final wasAtLatest = !_scrollController.hasClients ||
        (_scrollController.position.maxScrollExtent -
                _scrollController.position.pixels) <=
            64;
    _polling = true;

    try {
      final rows = await _repository.listMessages(
        widget.chat.id,
        limit: _messagePageSize,
      );
      final loaded = _decodeMessageRows(rows, uid);

      if (!mounted || !_isForeground) return;
      final hasUnreadIncoming = loaded.any(
        (message) => !message.mine && !message.read,
      );
      final merged = _mergeMessagePages(_messages, loaded);
      var changed = merged.length != _messages.length;
      if (!changed) {
        for (var i = 0; i < merged.length; i++) {
          final incoming = merged[i];
          final current = _messages[i];
          if (incoming.id != current.id ||
              incoming.text != current.text ||
              incoming.read != current.read ||
              incoming.deleted != current.deleted) {
            changed = true;
            break;
          }
        }
      }
      final recovering = _pollFailures > 0 || _connectionIssue;
      _pollFailures = 0;
      if (changed || _connectionIssue) {
        setState(() {
          _messages = merged;
          _connectionIssue = false;
        });
        if (changed && wasAtLatest) _scrollToLatest();
      }

      if (recovering) _startPolling();

      if (hasUnreadIncoming && mounted && _isForeground) {
        await _repository.markConversationRead(widget.chat.id);
      }
    } catch (_) {
      // Keep the last messages visible and slow down retries while the network recovers.
      if (_pollFailures < 3) _pollFailures++;
      if (mounted && !_connectionIssue) {
        setState(() => _connectionIssue = true);
      }
      _startPolling(interval: _threadRetryInterval);
    } finally {
      _polling = false;
    }
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    });
  }

  List<_Message> _decodeMessageRows(
    List<Map<String, dynamic>> rows,
    int userId,
  ) {
    return rows
        .map((row) {
          final sender = int.tryParse('${row['sender_id']}') ?? 0;
          return _Message(
            int.tryParse('${row['id']}') ?? 0,
            '${row['body'] ?? ''}',
            mine: sender == userId,
            read: _messageIsRead(row['is_read']),
            deleted: row['deleted_at'] != null,
          );
        })
        .where((message) => message.id > 0 && message.text.isNotEmpty)
        .toList();
  }

  List<_Message> _mergeMessagePages(
    Iterable<_Message> current,
    Iterable<_Message> incoming,
  ) {
    final byId = <int, _Message>{
      for (final message in current) message.id: message,
    };
    for (final message in incoming) {
      byId[message.id] = message;
    }
    final merged = byId.values.toList()
      ..sort((a, b) => a.id.compareTo(b.id));
    return merged;
  }

  void _handleMessageScroll() {
    if (!_scrollController.hasClients ||
        !_isForeground ||
        _loading ||
        _loadingOlder ||
        !_hasOlderMessages) {
      return;
    }
    if (_scrollController.position.pixels <= _olderMessageThreshold) {
      unawaited(_loadOlderMessages());
    }
  }

  Future<void> _loadOlderMessages() async {
    if (!mounted ||
        !_isForeground ||
        _loading ||
        _loadingOlder ||
        !_hasOlderMessages ||
        _messages.isEmpty) {
      return;
    }

    final beforeId = _messages.first.id;
    if (beforeId <= 0) return;
    setState(() => _loadingOlder = true);

    try {
      final rows = await _repository.listMessages(
        widget.chat.id,
        beforeId: beforeId,
        limit: _messagePageSize,
      );
      if (!mounted || !_isForeground) return;

      final currentUserId = AuthService.currentUser?.id;
      if (currentUserId == null) return;
      final older = _decodeMessageRows(rows, currentUserId)
          .where((message) => message.id < beforeId)
          .toList();
      final existingIds = _messages.map((message) => message.id).toSet();
      final additions = older
          .where((message) => !existingIds.contains(message.id))
          .toList()
        ..sort((a, b) => a.id.compareTo(b.id));

      if (additions.isEmpty) {
        setState(() => _hasOlderMessages = false);
        return;
      }

      final previousOffset = _scrollController.hasClients
          ? _scrollController.position.pixels
          : 0.0;
      final previousMaxExtent = _scrollController.hasClients
          ? _scrollController.position.maxScrollExtent
          : 0.0;

      setState(() {
        _messages.insertAll(0, additions);
        _hasOlderMessages = rows.length >= _messagePageSize;
      });

      // Keep the currently visible message anchored after prepending a page.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollController.hasClients) return;
        final position = _scrollController.position;
        final addedExtent = position.maxScrollExtent - previousMaxExtent;
        final target = (previousOffset + addedExtent)
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble();
        _scrollController.jumpTo(target);
      });
    } catch (_) {
      if (mounted) setState(() => _connectionIssue = true);
    } finally {
      if (mounted) setState(() => _loadingOlder = false);
    }
  }

  Future<void> _load() async {
    final uid = AuthService.currentUser?.id;

    if (uid == null) {
      return;
    }

    try {
      final list = await _repository.listMessages(
        widget.chat.id,
        limit: _messagePageSize,
      );
      final loaded = _decodeMessageRows(list, uid);

      if (mounted) {
        setState(() {
          _messages = loaded;
          _hasOlderMessages = list.length >= _messagePageSize;
        });
      }

      if (mounted && _isForeground) {
        await _repository.markConversationRead(widget.chat.id);
      }
    } catch (_) {
      if (_pollFailures < 3) _pollFailures++;
      if (mounted) setState(() => _connectionIssue = true);
      _startPolling(interval: _threadRetryInterval);
    }

    if (mounted) {
      setState(() => _loading = false);
      _scrollToLatest();
    }

    if (widget.sharedText != null &&
        widget.sharedText!.isNotEmpty &&
        mounted) {
      _controller.text = widget.sharedText!;
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    final uid = AuthService.currentUser?.id;

    if (text.isEmpty || uid == null || _sending) {
      return;
    }

    setState(() => _sending = true);

    try {
      final id = await _repository.sendMessage(
        receiverId: widget.chat.id,
        body: text,
      );

      if (mounted) {
        setState(() {
          _messages.add(
            _Message(
              id,
              text,
              mine: true,
            ),
          );
        });

        _controller.clear();
        _scrollToLatest();
      }
    } catch (e) {
      if (_pollFailures < 3) _pollFailures++;
      if (mounted) setState(() => _connectionIssue = true);
      _startPolling(interval: _threadRetryInterval);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().replaceFirst(
                    'ApiException: ',
                    '',
                  ),
            ),
          ),
        );
      }
    }

    if (mounted) {
      setState(() => _sending = false);
    }
  }

  Future<void> _edit(_Message m) async {
    final c = TextEditingController(text: m.text);

    await showDialog(
      context: context,
      builder: (x) => AlertDialog(
        title: const Text('Mesajı düzenle'),
        content: TextField(
          controller: c,
          inputFormatters: const [Utf8ByteLimitFormatter(5000)],
          maxLines: 4,
          autofocus: true,
        ),
               actions: [
          BenButton(
            label: 'Vazgeç',
            variant: BenButtonVariant.ghost,
            onPressed: () => Navigator.pop(x),
          ),
          BenButton(
            label: 'Kaydet',
            icon: Icons.check_rounded,
            onPressed: () async {
              final t = c.text.trim();

              if (t.isEmpty) {
                return;
              }

              try {
                await _repository.editMessage(
                  messageId: m.id,
                  body: t,
                );

                if (mounted) {
                  setState(() {
                    final currentIndex =
                        _messages.indexWhere((message) => message.id == m.id);
                    if (currentIndex >= 0) _messages[currentIndex].text = t;
                  });
                }

                if (x.mounted) {
                  Navigator.pop(x);
                }
              } catch (error) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        error.toString().replaceFirst('ApiException: ', ''),
                      ),
                    ),
                  );
                }
              }
            },
          ),
        ],
      ),
    );

    c.dispose();
  }

  Future<void> _delete(_Message m) async {
    try {
      await _repository.deleteMessage(m.id);

      if (mounted) {
        setState(() {
          final index =
            _messages.indexWhere((message) => message.id == m.id);
        if (index >= 0) {
          _messages[index]
            ..text = 'Bu mesaj silindi'
            ..deleted = true;
        }
        });
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error.toString().replaceFirst('ApiException: ', ''),
            ),
          ),
        );
      }
    }
  }

  void _menu(_Message message) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Düzenle'),
              onTap: () {
                Navigator.pop(c);
                _edit(message);
              },
            ),
            ListTile(
              leading: const Icon(
                Icons.delete_outline,
                color: Colors.red,
              ),
              title: const Text('Sil'),
              onTap: () {
                Navigator.pop(c);
                _delete(message);
              },
            ),
          ],
        ),
      ),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _scrollController.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext c) {
    final dark = Theme.of(c).brightness == Brightness.dark;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: (dark ? BenTokens.night : Colors.white).withValues(alpha: .82),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Row(
          children: [
            _Avatar(chat: widget.chat, mediaRepository: widget.mediaRepository, size: 38),
            const SizedBox(width: 10),
            Text(widget.chat.name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          ],
        ),
      ),
      body: Stack(
        children: [
          Positioned.fill(child: BenCosmicBackdrop(dark: dark)),
          SafeArea(
            top: false,
            child: Column(
              children: [
                if (_connectionIssue)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 88, 18, 6),
                    child: Row(
                      children: [
                        const Icon(Icons.sync_rounded, size: 14, color: BenTokens.cyan),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            'Bağlantı yenileniyor. Mesajların cihazda görünmeye devam edecek.',
                            style: TextStyle(
                              color: Theme.of(c).colorScheme.onSurface.withValues(alpha: .68),
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: _loading
                      ? const Center(child: CircularProgressIndicator())
                      : ListView.builder(
                          controller: _scrollController,
                          padding: EdgeInsets.fromLTRB(18, _connectionIssue ? 8 : 88, 18, 18),
                          itemCount: _messages.length + 1,
                          itemBuilder: (_, i) {
                            if (i == 0) {
                              if (_loadingOlder) {
                                return const Padding(
                                  padding: EdgeInsets.symmetric(vertical: 14),
                                  child: Center(
                                    child: SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    ),
                                  ),
                                );
                              }
                              if (_hasOlderMessages) {
                                return Center(
                                  child: TextButton.icon(
                                    onPressed: _loadOlderMessages,
                                    icon: const Icon(Icons.history_rounded, size: 16),
                                    label: const Text('Daha eski mesajları yükle'),
                                  ),
                                );
                              }
                              return const Padding(
                                padding: EdgeInsets.symmetric(vertical: 12),
                                child: Center(
                                  child: Text(
                                    'Konuşmanın başlangıcı',
                                    style: TextStyle(
                                      color: BenTokens.muted,
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              );
                            }
                            final m = _messages[i - 1];
                            return GestureDetector(
                              onLongPress:
                                  m.mine && !m.deleted ? () => _menu(m) : null,
                              child: Align(
                                alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                                child: Container(
                                  constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(c).width * .78),
                                  margin: const EdgeInsets.only(bottom: 10),
                                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                  decoration: BoxDecoration(
                                    gradient: m.mine && !m.deleted
                                        ? const LinearGradient(
                                            begin: Alignment.topLeft,
                                            end: Alignment.bottomRight,
                                            colors: [BenTokens.cyanBright, BenTokens.cyan],
                                          )
                                        : null,
                                    color: m.deleted
                                        ? (dark
                                            ? const Color(0xAA24312E)
                                            : Colors.black.withValues(alpha: .045))
                                        : (m.mine
                                            ? null
                                            : (dark
                                                ? const Color(0xCC18332F)
                                                : Colors.white.withValues(alpha: .94))),
                                    borderRadius: BorderRadius.only(
                                      topLeft: const Radius.circular(18),
                                      topRight: const Radius.circular(18),
                                      bottomLeft: Radius.circular(m.mine ? 18 : 5),
                                      bottomRight: Radius.circular(m.mine ? 5 : 18),
                                    ),
                                    border: Border.all(
                                      color: m.deleted
                                          ? BenTokens.cyan.withValues(alpha: .08)
                                          : (m.mine
                                              ? Colors.white.withValues(alpha: .18)
                                              : BenTokens.cyan.withValues(alpha: .12)),
                                    ),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(alpha: dark ? .12 : .045),
                                        blurRadius: 12,
                                        offset: const Offset(0, 4),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    crossAxisAlignment: m.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        m.deleted ? 'Bu mesaj silindi' : m.text,
                                        style: TextStyle(
                                          fontWeight: m.deleted
                                              ? FontWeight.w500
                                              : FontWeight.w600,
                                          fontStyle: m.deleted
                                              ? FontStyle.italic
                                              : FontStyle.normal,
                                          color: m.deleted
                                              ? Theme.of(c)
                                                  .colorScheme
                                                  .onSurface
                                                  .withValues(alpha: .55)
                                              : (m.mine ? BenTokens.ink : null),
                                        ),
                                      ),
                                      if (m.mine && !m.deleted)
                                        Text(
                                          m.read ? 'Okundu ✓✓' : 'Gönderildi ✓',
                                          style: TextStyle(fontSize: 10, color: BenTokens.ink.withValues(alpha: .65)),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Expanded(
                          child: BenSurface(
                            glass: true,
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
                            radius: BorderRadius.circular(24),
                            child: TextField(
                              controller: _controller,
                              inputFormatters: const [Utf8ByteLimitFormatter(5000)],
                              textInputAction: TextInputAction.send,
                              onSubmitted: (_) => _send(),
                              minLines: 1,
                              maxLines: 5,
                              decoration: const InputDecoration(
                                hintText: 'Mesaj yaz...',
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(vertical: 12),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        FloatingActionButton.small(
                          heroTag: 'ben-chat-send',
                          onPressed: _sending ? null : _send,
                          backgroundColor: BenTokens.cyan,
                          foregroundColor: BenTokens.ink,
                          child: _sending
                              ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                              : const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}