import 'dart:convert';

import '../widgets/ben_secondary_bottom_nav.dart';
import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/social/domain/comment_focus_order.dart';
import '../features/social/domain/social_repository_contract.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../core/theme/app_tokens.dart';
import '../services/auth_service.dart';
import '../services/trust_safety_actions.dart';

class _Comment {
  String text;
  String username;
  int? id;
  final int? userId;
  final int? memoryId;
  final int? parentCommentId;
  DateTime createdAt;
  int likes;
  bool liked;
  _Comment(this.text, {this.id, this.userId, this.memoryId, this.parentCommentId, String? username, DateTime? createdAt, this.likes = 0, this.liked = false})
      : username = username ?? (AuthService.currentUser?.username ?? 'BEN'),
        createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
        'body': text,
        'username': username,
        if (id != null) 'id': id,
        if (userId != null) 'user_id': userId,
        'created_at': createdAt.toIso8601String(),
        'likes': likes,
        'liked': liked,
        if (memoryId != null) 'memory_id': memoryId,
        if (parentCommentId != null) 'parent_comment_id': parentCommentId,
      };

  factory _Comment.fromJson(Map<String, dynamic> json) => _Comment(
        '${json['body'] ?? ''}',
        id: int.tryParse('${json['id'] ?? ''}'),
        userId: int.tryParse('${json['user_id'] ?? json['userId'] ?? ''}'),
        memoryId: int.tryParse('${json['memory_id'] ?? json['memoryId'] ?? ''}'),
        parentCommentId: int.tryParse('${json['parent_comment_id'] ?? json['parentCommentId'] ?? ''}'),
        username: '${json['username'] ?? 'BEN'}',
        createdAt: DateTime.tryParse('${json['created_at'] ?? ''}'),
        likes: int.tryParse('${json['likes_count'] ?? json['likes'] ?? 0}') ?? 0,
        liked: json['liked'] == true || json['liked'] == 1 || json['liked'] == '1',
      );
}

class CommentsScreen extends StatefulWidget {
  final String title;
  final int initialCount;
  final int? memoryId;
  final String? memoryKey;
  final int? initialCommentId;
  final SocialRepositoryContract repository;
  final TrustRepositoryContract trustRepository;

  const CommentsScreen({
    super.key,
    this.title = 'Yorumlar',
    this.initialCount = 0,
    this.memoryId,
    this.memoryKey,
    this.initialCommentId,
    required this.repository,
    required this.trustRepository,
  });

  @override
  State<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends State<CommentsScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _commentsScrollController = ScrollController();
  final Map<int, GlobalKey> _commentKeys = <int, GlobalKey>{};
  bool _initialTargetScrollScheduled = false;
  final FocusNode _commentFocusNode = FocusNode();
  late final SocialRepositoryContract _repository;
  final List<_Comment> _comments = <_Comment>[];
  int? _editingIndex;
  int? _replyingToId;
  String? _replyingToName;
  bool _loading = true;
  bool _sending = false;

  // Comments are isolated by the immutable memory id whenever one exists.
  // Never fall back to a title for a persisted comment collection: titles are
  // not unique and can cause comments from another memory to appear here.
  String get _storeKey {
    final accountId = AuthService.currentUser?.id ?? 0;
    return widget.memoryId != null
        ? 'ben_comments_memory_${widget.memoryId}_user_$accountId'
        : 'ben_comments_key_${widget.memoryKey ?? widget.title}_user_$accountId';
  }
  String get _currentName => AuthService.currentUser?.username.trim().isNotEmpty == true
      ? AuthService.currentUser!.username
      : 'BEN';

  @override
  void initState() {
    super.initState();
    _repository = widget.repository;
    _loadComments();
  }

  Future<void> _loadComments() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storeKey);
    final cached = <_Comment>[];
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          for (final rawComment in decoded.whereType<Map>()) {
            final comment = _Comment.fromJson(Map<String, dynamic>.from(rawComment));
            if (widget.memoryId != null && comment.memoryId != widget.memoryId) continue;
            if (comment.text.trim().isEmpty) continue;
            cached.add(comment);
          }
        }
      } catch (_) {}
    }

    final id = widget.memoryId;
    if (id == null) {
      _comments.addAll(cached);
    } else {
      try {
        final rows = await _repository.listMemoryComments(id);
        for (final row in rows) {
          final rawMemoryId = row['memory_id'] ?? row['memoryId'];
          if (rawMemoryId == null ||
              int.tryParse('$rawMemoryId') != widget.memoryId) {
            continue;
          }
          final incoming = _Comment.fromJson(row);
          if (incoming.id != null && incoming.text.trim().isNotEmpty) {
            _comments.add(incoming);
          }
        }
      } catch (_) {
        // Offline fallback only uses comments that were confirmed by the
        // server previously. Old local-only failed sends are not shown as live.
        _comments.addAll(cached.where((comment) => comment.id != null));
      }
    }

    if (!mounted) return;
    setState(() => _loading = false);
    _scheduleInitialTargetScroll();
    await _persistLocal();
  }

  void _scheduleInitialTargetScroll() {
    final targetId = widget.initialCommentId;
    if (_initialTargetScrollScheduled || targetId == null || targetId <= 0) return;
    final targetExists = _comments.any((comment) => comment.id == targetId);
    if (!targetExists) return;
    _initialTargetScrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final targetContext = _commentKeys[targetId]?.currentContext;
      if (targetContext == null) return;
      await Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 550),
        curve: Curves.easeInOutCubic,
        alignment: .22,
      );
    });
  }

  Future<void> _persistLocal() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _storeKey,
      jsonEncode(_comments.map((c) => c.toJson()).toList()),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    _commentsScrollController.dispose();
    _commentFocusNode.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_sending) return;
    final text = _controller.text.trim();
    if (text.isEmpty) return;

    final editingIndex = _editingIndex;
    final comment = editingIndex == null
        ? _Comment(
            text,
            memoryId: widget.memoryId,
            username: _currentName,
            userId: AuthService.currentUser?.id,
            parentCommentId: _replyingToId,
          )
        : _comments[editingIndex];

    if (editingIndex != null && comment.id != null) {
      setState(() => _sending = true);
      try {
        await _repository.editComment(commentId: comment.id!, body: text);
      } catch (error) {
        if (!mounted) return;
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum düzenlenemedi: $error')),
        );
        return;
      }
    }

    if (editingIndex == null && widget.memoryId != null) {
      setState(() => _sending = true);
      try {
        comment.id = await _repository.createComment(
          memoryId: widget.memoryId!,
          body: text,
          parentCommentId: _replyingToId,
        );
      } catch (error) {
        if (!mounted) return;
        setState(() => _sending = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum gönderilemedi: $error')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      if (editingIndex == null) {
        _comments.add(comment);
      } else {
        comment.text = text;
        comment.username = _currentName;
        comment.createdAt = DateTime.now();
        _editingIndex = null;
      }
      _controller.clear();
      _replyingToId = null;
      _replyingToName = null;
      _sending = false;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    await _persistLocal();
  }

  Future<void> _toggleCommentLike(int index) async {
    final comment = _comments[index];
    if (widget.memoryId != null && comment.id != null) {
      try {
        final response = await _repository.toggleCommentLike(comment.id!);
        if (!mounted) return;
        setState(() {
          comment.liked = response['active'] as bool;
          comment.likes = int.tryParse('${response['count'] ?? comment.likes}') ?? comment.likes;
        });
        await _persistLocal();
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum beğenisi kaydedilemedi: $error')),
        );
      }
      return;
    }

    setState(() {
      comment.liked = !comment.liked;
      comment.likes = (comment.likes + (comment.liked ? 1 : -1))
          .clamp(0, 1 << 30)
          .toInt();
    });
    await _persistLocal();
  }

  void _replyTo(int index) {
    final selected = _comments[index];
    final parent = selected.parentCommentId == null
        ? selected
        : _comments.firstWhere(
            (comment) => comment.id == selected.parentCommentId,
            orElse: () => selected,
          );
    final name = parent.username.trim().isEmpty ? 'BEN' : parent.username.trim();
    setState(() {
      _editingIndex = null;
      _replyingToId = parent.id;
      _replyingToName = name;
      _controller.text = '@$name ';
    });
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
    FocusScope.of(context).requestFocus(_commentFocusNode);
  }

  void _edit(int index) {
    setState(() {
      _editingIndex = index;
      _replyingToId = null;
      _replyingToName = null;
    });
    _controller.text = _comments[index].text;
    _controller.selection = TextSelection.collapsed(offset: _controller.text.length);
  }

  Future<void> _delete(int index) async {
    final comment = _comments[index];
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Yorumu sil?'),
        content: const Text(
          'Sunucuya kaydedilen yorumun herkes için silinecek. Yerel yorumlar bu cihazdan kaldırılır.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sil'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    if (comment.id != null) {
      try {
        await _repository.deleteComment(comment.id!);
      } catch (error) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Yorum silinemedi: $error')),
        );
        return;
      }
    }

    if (!mounted) return;
    setState(() {
      final removedId = comment.id;
      if (comment.parentCommentId == null && removedId != null) {
        // The API removes replies together with their parent comment.
        _comments.removeWhere(
          (item) => item.id == removedId || item.parentCommentId == removedId,
        );
      } else {
        _comments.removeAt(index);
      }
      // List positions may have shifted after removing a parent and its thread.
      if (_editingIndex != null) {
        _editingIndex = null;
        _controller.clear();
      }
    });
    await _persistLocal();
  }

  Future<void> _reportComment(int index) async {
    final comment = _comments[index];
    final commentId = comment.id;
    if (commentId == null || commentId <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bu yorum sunucuya kaydedilmediği için şikâyet edilemiyor.'),
        ),
      );
      return;
    }
    await TrustSafetyActions.report(
      context,
      targetType: 'comment',
      targetId: commentId,
      repository: widget.trustRepository,
    );
  }

  void _menu(int index) {
    final comment = _comments[index];
    final currentId = AuthService.currentUser?.id;
    final isMine = comment.userId != null && currentId != null
        ? comment.userId == currentId
        : comment.username.trim().toLowerCase() == _currentName.toLowerCase();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isMine) ...[
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Düzenle'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _edit(index);
                },
              ),
              ListTile(
                leading: const Icon(Icons.delete_outline, color: Colors.red),
                title: const Text('Sil'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _delete(index);
                },
              ),
            ] else
              ListTile(
                leading: const Icon(Icons.flag_outlined),
                title: const Text('Yorumu şikâyet et'),
                onTap: () {
                  Navigator.pop(sheetContext);
                  _reportComment(index);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _close() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (mounted) Navigator.of(context).pop(_comments.length);
  }

  String _time(DateTime value) {
    final d = DateTime.now().difference(value);
    if (d.inMinutes < 1) return 'şimdi';
    if (d.inMinutes < 60) return '${d.inMinutes} dk önce';
    if (d.inHours < 24) return '${d.inHours} sa önce';
    return '${d.inDays} gün önce';
  }


  List<_Comment> get _orderedComments => orderCommentThreads<_Comment>(
        comments: _comments,
        focusCommentId: widget.initialCommentId,
        idOf: (comment) => comment.id,
        parentIdOf: (comment) => comment.parentCommentId,
        createdAtOf: (comment) => comment.createdAt,
      );

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return BENPageScaffold(
      bottomNavigationBar: const BENSecondaryBottomNav(),
      backgroundColor: dark ? BenTokens.night : BenTokens.paper,
      appBar: BENAppBar(
        leading: IconButton(onPressed: _close, icon: const Icon(Icons.arrow_back_rounded)),
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        titleSpacing: 2,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.title}${_comments.isEmpty ? '' : '  ${_comments.length}'}',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 18),
            ),
            Text(
              'BEN dünyasından izler',
              style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: scheme.onSurface.withValues(alpha: .48)),
            ),
          ],
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _comments.isEmpty
                    ? _EmptyComments(dark: dark)
                    : ListView.builder(
                        controller: _commentsScrollController,
                        physics: const BouncingScrollPhysics(),
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
                        itemCount: _orderedComments.length,
                        itemBuilder: (_, displayIndex) {
                          final comment = _orderedComments[displayIndex];
                          final index = _comments.indexOf(comment);
                          final isReply = comment.parentCommentId != null;
                          final commentKey = comment.id == null
                              ? null
                              : _commentKeys.putIfAbsent(comment.id!, GlobalKey.new);
                          return KeyedSubtree(
                            key: commentKey,
                            child: Padding(
                              padding: EdgeInsets.only(left: isReply ? 34 : 0),
                              child: _CommentCard(
                              comment: comment,
                              time: _time(comment.createdAt),
                              dark: dark,
                              currentUser: _currentName,
                              onMenu: () => _menu(index),
                              onLike: () => _toggleCommentLike(index),
                              onReply: () => _replyTo(index),
                                highlighted: comment.id != null &&
                                    comment.id == widget.initialCommentId,
                              ),
                            ),
                          );
                        },
                      ),
          ),
          _Composer(
            controller: _controller,
            focusNode: _commentFocusNode,
            editing: _editingIndex != null,
            replyTo: _replyingToName,
            sending: _sending,
            onSubmit: _submit,
            onCancelReply: () => setState(() {
              _replyingToId = null;
              _replyingToName = null;
            }),
            onCancelEdit: () => setState(() {
              _editingIndex = null;
              _controller.clear();
            }),
          ),
        ],
      ),
    );
  }
}

class _EmptyComments extends StatelessWidget {
  final bool dark;
  const _EmptyComments({required this.dark});
  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 76,
              height: 76,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: const LinearGradient(colors: [BenTokens.cyanBright, BenTokens.cyanDeep]),
                boxShadow: [BoxShadow(color: BenTokens.cyan.withValues(alpha: .18), blurRadius: 30)],
              ),
              child: const Icon(Icons.forum_rounded, color: BenTokens.ink, size: 34),
            ),
            const SizedBox(height: 16),
            const Text('Henüz yorum yok', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w900)),
            const SizedBox(height: 5),
            Text('İlk izi sen bırak.', style: TextStyle(fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .5))),
          ],
        ),
      );
}

class _CommentCard extends StatelessWidget {
  final _Comment comment;
  final String time;
  final bool dark;
  final String currentUser;
  final VoidCallback onMenu;
  final VoidCallback onLike;
  final VoidCallback onReply;
  final bool highlighted;
  const _CommentCard({required this.comment, required this.time, required this.dark, required this.currentUser, required this.onMenu, required this.onLike, required this.onReply, this.highlighted = false});

  @override
  Widget build(BuildContext context) {
    final name = comment.username.trim().isEmpty ? 'BEN' : comment.username;
    final initial = name.isEmpty ? 'B' : name.substring(0, 1).toUpperCase();
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [BenTokens.panel2, BenTokens.panel]
              : const [BenTokens.paper, Color(0xFFEAF1EE)],
        ),
        border: Border.all(
          color: BenTokens.cyan.withValues(
            alpha: highlighted ? .85 : (dark ? .17 : .13),
          ),
          width: highlighted ? 1.6 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: dark ? .16 : .035),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 46,
            height: 46,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [BenTokens.cyanBright, BenTokens.cyanDeep]),
              boxShadow: [BoxShadow(color: BenTokens.cyan.withValues(alpha: .20), blurRadius: 14)],
            ),
            child: Text(initial, style: const TextStyle(color: BenTokens.ink, fontSize: 17, fontWeight: FontWeight.w900)),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(child: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14))),
                    const SizedBox(width: 6),
                    Container(width: 6, height: 6, decoration: const BoxDecoration(shape: BoxShape.circle, color: BenTokens.cyanBright)),
                    const SizedBox(width: 6),
                    Text(time, style: TextStyle(fontSize: 10, fontWeight: FontWeight.w700, color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .42))),
                  ],
                ),
                if (highlighted) ...[
                  const SizedBox(height: 7),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: BenTokens.cyan.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: const Text(
                      'Bildirimin geldiği yorum',
                      style: TextStyle(
                        color: BenTokens.cyanBright,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 7),
                Text(comment.text, style: const TextStyle(fontSize: 14.5, height: 1.38, fontWeight: FontWeight.w600)),
                const SizedBox(height: 9),
                Row(children: [
                  _TinyAction(icon: comment.liked ? Icons.favorite_rounded : Icons.favorite_border_rounded, label: comment.likes > 0 ? 'Beğen ${comment.likes}' : 'Beğen', active: comment.liked, onTap: onLike),
                  const SizedBox(width: 8),
                  _TinyAction(icon: Icons.reply_rounded, label: 'Yanıtla', onTap: onReply),
                ]),
              ],
            ),
          ),
          IconButton(onPressed: onMenu, icon: const Icon(Icons.more_horiz_rounded)),
        ],
      ),
    );
  }
}

class _TinyAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback? onTap;
  const _TinyAction({required this.icon, required this.label, this.active = false, this.onTap});
  @override
  Widget build(BuildContext context) {
    final child = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
      decoration: BoxDecoration(
        color: active ? BenTokens.cyan.withValues(alpha: .13) : Theme.of(context).colorScheme.onSurface.withValues(alpha: .055),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [Icon(icon, size: 13, color: active ? BenTokens.cyanBright : null), const SizedBox(width: 4), Text(label, style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w800))]),
    );
    return onTap == null ? child : InkWell(onTap: onTap, borderRadius: BorderRadius.circular(99), child: child);
  }
}

class _Composer extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool editing;
  final String? replyTo;
  final bool sending;
  final VoidCallback onSubmit;
  final VoidCallback onCancelEdit;
  final VoidCallback onCancelReply;
  const _Composer({required this.controller, required this.focusNode, required this.editing, required this.replyTo, required this.sending, required this.onSubmit, required this.onCancelEdit, required this.onCancelReply});
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
        decoration: BoxDecoration(
          color: dark ? BenTokens.night2 : BenTokens.paper,
          border: Border(top: BorderSide(color: BenTokens.line.withValues(alpha: .55))),
        ),
        child: Column(children: [
          if (editing) Row(children: [const Icon(Icons.edit_rounded, size: 14, color: BenTokens.cyanBright), const SizedBox(width: 6), const Expanded(child: Text('Yorum düzenleniyor', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800))), TextButton(onPressed: onCancelEdit, child: const Text('İptal'))]),
          if (!editing && replyTo != null) Row(children: [const Icon(Icons.reply_rounded, size: 14, color: BenTokens.cyanBright), const SizedBox(width: 6), Expanded(child: Text('@$replyTo kişisine yanıt veriyorsun', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800))), TextButton(onPressed: onCancelReply, child: const Text('İptal'))]),
          Row(children: [
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                onSubmitted: (_) => onSubmit(),
                decoration: InputDecoration(
                  hintText: 'Yorumunu bırak...',
                  filled: true,
                  fillColor: dark ? BenTokens.panel2 : const Color(0xFFE4E4E4),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 44,
              height: 44,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: BenTokens.cyan,
                  borderRadius: BorderRadius.circular(13),
                ),
                child: IconButton(
                  tooltip: 'Yorumu gönder',
                  onPressed: sending ? null : onSubmit,
                  icon: sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: BenTokens.ink,
                          ),
                        )
                      : const Icon(
                          Icons.arrow_upward_rounded,
                          color: BenTokens.ink,
                        ),
                ),
              ),
            ),
          ]),
        ]),
      ),
    );
  }
}
