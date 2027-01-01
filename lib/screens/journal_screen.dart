import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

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
    return BENPageScaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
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
                      const Text('KENDİNE AYIRDIĞIN SAYFALAR', textAlign: TextAlign.center, style: TextStyle(color: BenTokens.gold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 2.2)),
                      const SizedBox(height: 9),
                      const Text('Kendine ait bir alan.', textAlign: TextAlign.center, style: TextStyle(color: BenTokens.journalBright, fontSize: 25, fontFamily: 'serif', height: 1.15, fontWeight: FontWeight.w700)),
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
                        padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [BenTokens.journalBackdropTop, BenTokens.journalBackdropBottom]),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: BenTokens.gold.withValues(alpha: .24)),
                        ),
                        child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [Icon(Icons.lock_outline_rounded, color: BenTokens.gold, size: 16), SizedBox(width: 8), Text('YALNIZCA SANA AİT', style: TextStyle(color: BenTokens.gold, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.6))]),
                          SizedBox(height: 9),
                          Text('Burada hayatının küçük izleri birikir.', style: TextStyle(color: BenTokens.journalBright, fontFamily: 'serif', fontSize: 20, height: 1.18, fontWeight: FontWeight.w700)),
                          SizedBox(height: 6),
                          Text('Günlük kayıtların paylaşımlarda, profilinde ve haritada görünmez.', style: TextStyle(color: BenTokens.journalMuted, fontSize: 11, height: 1.45)),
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
      color: const BenTokens.journalPaper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const BenTokens.journalPaperBorder),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: const BoxDecoration(color: BenTokens.journalPaperRaised, shape: BoxShape.circle),
                child: const Icon(Icons.menu_book_rounded, color: BenTokens.journalGold),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(dateLabel, style: const TextStyle(color: BenTokens.journalGold, fontSize: 10, fontWeight: FontWeight.w900, letterSpacing: 1.0)),
                    const SizedBox(height: 5),
                    Text(memory.title?.trim().isNotEmpty == true ? memory.title!.trim() : 'Başlıksız kayıt', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: BenTokens.journalInk, fontFamily: 'serif', fontSize: 18, height: 1.15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text(preview.isEmpty ? 'Henüz metin yok.' : preview, maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(color: BenTokens.journalText, fontSize: 12, height: 1.5)),
                  ],
                ),
              ),
              const Icon(Icons.arrow_outward_rounded, color: BenTokens.journalGold, size: 17),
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
    return BENPageScaffold(
      backgroundColor: BenTokens.night,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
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
            const Icon(Icons.lock_rounded, color: BenTokens.gold, size: 15),
            const SizedBox(width: 7),
            const Text('KİŞİSEL ARŞİV · SADECE SEN', style: TextStyle(color: BenTokens.gold, fontSize: 9, fontWeight: FontWeight.w900, letterSpacing: 1.25)),
            const Spacer(),
            Text(date, style: const TextStyle(color: BenTokens.muted, fontSize: 10, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.fromLTRB(22, 25, 22, 30),
            decoration: BoxDecoration(
              color: const BenTokens.journalPaper,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const BenTokens.journalPaperBorder),
              boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 24, offset: Offset(0, 12))],
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_memory.title?.trim().isNotEmpty == true ? _memory.title!.trim() : 'Başlıksız kayıt', style: const TextStyle(color: BenTokens.journalInk, fontFamily: 'serif', fontSize: 30, height: 1.12, fontWeight: FontWeight.w700, letterSpacing: -.4)),
              const SizedBox(height: 18),
              Container(height: 1, color: const BenTokens.journalDivider),
              const SizedBox(height: 19),
              SelectableText(_memory.text ?? '', style: const TextStyle(color: Color(0xFF38342D), fontFamily: 'serif', fontSize: 17, height: 1.85)),
            ]),
          ),
        ],
      ),
    );
  }
}
