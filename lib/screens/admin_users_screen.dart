import 'dart:async';

import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/trust/domain/trust_repository_contract.dart';
import '../features/media/domain/media_repository_contract.dart';

/// Privacy-safe administrative account directory backed by admin/users.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key, required this.repository, required this.mediaRepository});

  final TrustRepositoryContract repository;
  final MediaRepositoryContract mediaRepository;

  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> _users = const [];
  bool _loading = false;
  String? _error;
  int _requestGeneration = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    if (query.length < 2) {
      _requestGeneration++;
      setState(() {
        _users = const [];
        _loading = false;
        _error = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 350), () {
      _search(query);
    });
  }

  Future<void> _search(String query) async {
    final generation = ++_requestGeneration;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final users = await widget.repository.searchAdminUsers(query);
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _users = users;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || generation != _requestGeneration) return;
      setState(() {
        _users = const [];
        _loading = false;
        _error = error.toString();
      });
    }
  }

  void _showUser(Map<String, dynamic> user) {
    final username = '${user['username'] ?? 'Kullanıcı'}';
    final id = int.tryParse('${user['id'] ?? ''}') ?? 0;
    final avatar = '${user['avatar_url'] ?? ''}';
    final avatarImage = _protectedAvatar(widget.mediaRepository, avatar);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: BenTokens.panel,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 8, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: 34,
                backgroundColor: BenTokens.panel2,
                backgroundImage: avatarImage,
                child: avatarImage == null
                    ? null
                    : const Icon(Icons.person_rounded,
                        color: BenTokens.cyan, size: 34),
              ),
              const SizedBox(height: 12),
              Text(
                '@$username',
                style: const TextStyle(
                  color: BenTokens.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Hesap #$id',
                style: const TextStyle(color: BenTokens.muted),
              ),
              const SizedBox(height: 16),
              const Text(
                'Bu dizin hesap araması için salt okunur görünüm sunar. '
                'Hesap yaptırımları ve rol değişiklikleri, ayrı güvenlik '
                'kontrolleri hazır olduğunda eklenecektir.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: BenTokens.muted,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BenTokens.night,
      appBar: AppBar(
        title: const Text(
          'Kullanıcı dizini',
          style: TextStyle(fontWeight: FontWeight.w900),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: BenTokens.panel,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: BenTokens.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Hesap ara',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Kullanıcı adından en az iki harfle ara. Sonuçlar güvenli '
                  'hesap arama API’sinden gelir.',
                  style: TextStyle(
                    color: BenTokens.muted,
                    fontSize: 11,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: _query,
                  onChanged: _onQueryChanged,
                  onSubmitted: (value) {
                    _debounce?.cancel();
                    if (value.trim().length >= 2) _search(value.trim());
                  },
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: 'Kullanıcı adı',
                    prefixIcon: const Icon(Icons.search_rounded),
                    suffixIcon: IconButton(
                      tooltip: 'Temizle',
                      onPressed: () {
                        _query.clear();
                        _onQueryChanged('');
                      },
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Arama sonuçları',
                  style: TextStyle(
                    color: BenTokens.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              if (_loading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else
                Text(
                  '${_users.length}',
                  style: const TextStyle(
                    color: BenTokens.muted,
                    fontWeight: FontWeight.w800,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_error != null)
            _message(Icons.error_outline_rounded, _error!)
          else if (_query.text.trim().length < 2)
            _message(
              Icons.manage_search_rounded,
              'Kullanıcı aramak için en az iki harf yaz.',
            )
          else if (!_loading && _users.isEmpty)
            _message(
              Icons.person_search_rounded,
              'Eşleşen hesap bulunamadı.',
            )
          else
            for (final user in _users)
              _UserRow(
                user: user,
                mediaRepository: widget.mediaRepository,
                onTap: () => _showUser(user),
              ),
        ],
      ),
    );
  }

  Widget _message(IconData icon, String value) => Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: BenTokens.panel.withValues(alpha: .65),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: BenTokens.line),
        ),
        child: Row(
          children: [
            Icon(icon, color: BenTokens.cyan),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                value,
                style: const TextStyle(color: BenTokens.muted, fontSize: 12),
              ),
            ),
          ],
        ),
      );
}

class _UserRow extends StatelessWidget {
  const _UserRow({required this.user, required this.mediaRepository, required this.onTap});

  final Map<String, dynamic> user;
  final MediaRepositoryContract mediaRepository;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final avatar = '${user['avatar_url'] ?? ''}';
    final avatarImage = _protectedAvatar(mediaRepository, avatar);
    final username = '${user['username'] ?? 'Kullanıcı'}';
    final id = user['id'] ?? '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: BenTokens.panel,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: BenTokens.line),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: BenTokens.panel2,
                  backgroundImage: avatarImage,
                  child: avatarImage == null
                      ? null
                      : const Icon(Icons.person_rounded,
                          color: BenTokens.cyan),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '@$username',
                        style: const TextStyle(
                          color: BenTokens.white,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Hesap #$id',
                        style: const TextStyle(
                          color: BenTokens.muted,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded,
                    color: BenTokens.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


ImageProvider? _protectedAvatar(MediaRepositoryContract mediaRepository, String storedUrl) {
  if (storedUrl.trim().isEmpty) return null;
  try {
    final request = mediaRepository.resolveProtectedMedia(storedUrl);
    return NetworkImage(request.uri.toString(), headers: request.headers);
  } catch (_) {
    return null;
  }
}
