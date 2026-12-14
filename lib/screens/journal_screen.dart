import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../models/memory.dart';
import '../services/memory_repository.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

typedef JournalCreateCallback = Future<Memory?> Function();
typedef JournalEditCallback = Future<Memory?> Function(Memory memory);
typedef JournalDeleteCallback = Future<bool> Function(Memory memory);

class JournalScreen extends StatefulWidget {
  final int userId;
  final MemoryRepositoryContract memoryRepository;
  final MemoryRepository localRepository;
  final JournalCreateCallback onCreateEntry;
  final JournalEditCallback onEditEntry;
  final JournalDeleteCallback onDeleteEntry;

  const JournalScreen({
    super.key,
    required this.userId,
    required this.memoryRepository,
    required this.localRepository,
    required this.onCreateEntry,
    required this.onEditEntry,
    required this.onDeleteEntry,
  });

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  List<Memory> _entries = const [];
  bool _loading = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    _loadEntries();
  }

  Future<void> _loadEntries() async {
    if (mounted) setState(() => _loading = true);
    List<Memory> remote = const [];
    var offline = false;
    try {
      remote = await widget.memoryRepository.list(
        scope: 'journal',
        userId: widget.userId,
        limit: 100,
      );
    } catch (_) {
      offline = true;
    }
    final localEntries = await widget.localRepository.getAll();
    final byId = <String, Memory>{};
    for (final entry in remote) {
      if (entry.ownerId == widget.userId && entry.isJournalEntry && !entry.isExpired) {
        byId[entry.id] = entry;
      }
    }
    for (final entry in localEntries) {
      if (entry.ownerId == widget.userId && entry.isJournalEntry && !entry.isExpired) {
        byId.putIfAbsent(entry.id, () => entry);
      }
    }
    final entries = byId.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (!mounted) return;
    setState(() {
      _entries = entries;
      _offline = offline;
      _loading = false;
    });
  }

  Future<void> _create() async {
    final entry = await widget.onCreateEntry();
    if (!mounted) return;
    if (entry != null) {
      await _loadEntries();
      if (!mounted || _entries.any((item) => item.createdAt.isAtSameMomentAs(entry.createdAt))) return;
      setState(() {
        _entries = [entry, ..._entries]
          ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      });
    } else {
      await _loadEntries();
    }
  }

  Future<void> _open(Memory entry) async {
    final localEntries = await widget.localRepository.getAll();
    Memory? resolvedEntry;
    for (final candidate in localEntries) {
      if (candidate.ownerId == widget.userId && candidate.isJournalEntry &&
          candidate.createdAt.isAtSameMomentAs(entry.createdAt)) {
        resolvedEntry = candidate;
        break;
      }
    }
    final selectedEntry = resolvedEntry ?? entry;
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => JournalEntryReaderScreen(
          memory: selectedEntry,
          onEdit: widget.onEditEntry,
          onDelete: widget.onDeleteEntry,
        ),
      ),
    );
    if (changed == true && mounted) await _loadEntries();
  }

  String _dateLabel(DateTime value) {
    final date = value.toLocal();
    return '${date.day.toString().padLeft(2, '0')}.${date.month.toString().padLeft(2, '0')}.${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: AppBar(
        backgroundColor: BenTokens.night,
        surfaceTintColor: Colors.transparent,
        title: const Text('BEN Günlük', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(
            tooltip: 'Yeni günlük kaydı',
            onPressed: _create,
            icon: const Icon(Icons.add_rounded, color: BenTokens.cyan),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _create,
        backgroundColor: BenTokens.cyan,
        foregroundColor: BenTokens.ink,
        icon: const Icon(Icons.edit_note_rounded),
        label: const Text('Yeni kayıt', style: TextStyle(fontWeight: FontWeight.w900)),
      ),
      body: RefreshIndicator(
        color: BenTokens.cyan,
        onRefresh: _loadEntries,
        child: _loading && _entries.isEmpty
            ? const Center(child: CircularProgressIndicator(color: BenTokens.cyan))
            : _entries.isEmpty
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(24, 70, 24, 130),
                    children: [
                      Container(
                        width: 86,
                        height: 86,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: BenTokens.cyan.withValues(alpha: .12),
                          border: Border.all(color: BenTokens.cyan.withValues(alpha: .25)),
                        ),
                        child: const Icon(Icons.menu_book_rounded, color: BenTokens.cyan, size: 42),
                      ),
                      const SizedBox(height: 22),
                      const Text('Kendine ait bir alan.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 8),
                      const Text(
                        'Düşüncelerini, gün içinde yaşadıklarını ve saklamak istediğin hikâyeleri burada biriktir. Bu kayıtlar yalnızca sana özeldir.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70, fontSize: 13, height: 1.5),
                      ),
                      const SizedBox(height: 24),
                      Center(child: FilledButton.icon(onPressed: _create, icon: const Icon(Icons.edit_note_rounded), label: const Text('İlk günlük kaydını yaz'))),
                    ],
                  )
                : ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
                    children: [
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: BenTokens.cyan.withValues(alpha: .08),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: BenTokens.cyan.withValues(alpha: .18)),
                        ),
                        child: const Row(children: [
                          Icon(Icons.lock_rounded, color: BenTokens.cyan, size: 18),
                          SizedBox(width: 9),
                          Expanded(child: Text('Günlüğün sana özeldir. Paylaşımlarda, profilde ve haritada görünmez.', style: TextStyle(color: Colors.white70, fontSize: 11, height: 1.35, fontWeight: FontWeight.w700))),
                        ]),
                      ),
                      if (_offline) ...[
                        const SizedBox(height: 10),
                        const Text('Bağlantı yok. Cihazında kayıtlı günlüklerin gösteriliyor.', style: TextStyle(color: BenTokens.gold, fontSize: 11)),
                      ],
                      const SizedBox(height: 14),
                      for (final entry in _entries)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: _JournalEntryTile(
                            memory: entry,
                            dateLabel: _dateLabel(entry.createdAt),
                            onTap: () => _open(entry),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }
}

class _JournalEntryTile extends StatelessWidget {
  final Memory memory;
  final String dateLabel;
  final VoidCallback onTap;

  const _JournalEntryTile({required this.memory, required this.dateLabel, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final preview = (memory.text ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');
    return Material(
      color: const Color(0xFF10232B),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: BenTokens.cyan.withValues(alpha: .16)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(color: BenTokens.cyan.withValues(alpha: .12), shape: BoxShape.circle),
                child: const Icon(Icons.menu_book_rounded, color: BenTokens.cyan),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dateLabel, style: const TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: .7)),
                    const SizedBox(height: 5),
                    Text(memory.title?.trim().isNotEmpty == true ? memory.title!.trim() : 'Başlıksız kayıt', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 5),
                    Text(preview.isEmpty ? 'Henüz metin yok.' : preview, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12, height: 1.4)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: BenTokens.muted),
            ],
          ),
        ),
      ),
    );
  }
}

class JournalEntryReaderScreen extends StatefulWidget {
  final Memory memory;
  final JournalEditCallback onEdit;
  final JournalDeleteCallback onDelete;

  const JournalEntryReaderScreen({super.key, required this.memory, required this.onEdit, required this.onDelete});

  @override
  State<JournalEntryReaderScreen> createState() => _JournalEntryReaderScreenState();
}

class _JournalEntryReaderScreenState extends State<JournalEntryReaderScreen> {
  late Memory _memory;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _memory = widget.memory;
  }

  Future<void> _edit() async {
    final updated = await widget.onEdit(_memory);
    if (updated != null && mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: BenTokens.panel,
        title: const Text('Günlük kaydı silinsin mi?'),
        content: const Text('Bu kayıt cihazından ve hesabından silinecek.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Vazgeç')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Sil')),
        ],
      ),
    );
    if (confirmed != true || _busy) return;
    setState(() => _busy = true);
    final deleted = await widget.onDelete(_memory);
    if (!mounted) return;
    if (deleted) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final created = _memory.createdAt.toLocal();
    final date = '${created.day.toString().padLeft(2, '0')}.${created.month.toString().padLeft(2, '0')}.${created.year}';
    return Scaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: AppBar(
        backgroundColor: BenTokens.night,
        surfaceTintColor: Colors.transparent,
        title: const Text('Günlük kaydı', style: TextStyle(fontWeight: FontWeight.w900)),
        actions: [
          IconButton(tooltip: 'Düzenle', onPressed: _busy ? null : _edit, icon: const Icon(Icons.edit_rounded, color: BenTokens.cyan)),
          IconButton(tooltip: 'Sil', onPressed: _busy ? null : _delete, icon: const Icon(Icons.delete_outline_rounded, color: BenTokens.gold)),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
        children: [
          Row(children: [
            const Icon(Icons.lock_rounded, color: BenTokens.cyan, size: 15),
            const SizedBox(width: 7),
            const Text('SADECE SENİN GÜNLÜĞÜN', style: TextStyle(color: BenTokens.cyan, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.1)),
            const Spacer(),
            Text(date, style: const TextStyle(color: BenTokens.muted, fontSize: 10, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 20),
          Text(_memory.title?.trim().isNotEmpty == true ? _memory.title!.trim() : 'Başlıksız kayıt', style: const TextStyle(color: Colors.white, fontSize: 28, height: 1.15, fontWeight: FontWeight.w900, letterSpacing: -.6)),
          const SizedBox(height: 20),
          Container(height: 1, color: BenTokens.cyan.withValues(alpha: .18)),
          const SizedBox(height: 20),
          SelectableText(_memory.text ?? '', style: const TextStyle(color: Color(0xFFE7F0F0), fontSize: 16, height: 1.75)),
        ],
      ),
    );
  }
}
