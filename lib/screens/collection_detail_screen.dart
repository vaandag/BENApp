import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';
import '../features/collections/domain/collection_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/world/domain/world_discovery_repository_contract.dart';
import '../models/memory.dart';
import '../models/memory_collection.dart';
import '../widgets/ben_secondary_bottom_nav.dart';

class CollectionDetailScreen extends StatefulWidget {
  final MemoryCollection collection;
  final CollectionRepositoryContract collectionRepository;
  final MemoryRepositoryContract memoryRepository;
  final WorldDiscoveryRepositoryContract? discoveryRepository;
  final int userId;
  final Future<void> Function(Memory memory) onOpenMemory;

  const CollectionDetailScreen({
    super.key,
    required this.collection,
    required this.collectionRepository,
    required this.memoryRepository,
    this.discoveryRepository,
    required this.userId,
    required this.onOpenMemory,
  });

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  late MemoryCollection _collection;
  List<Memory> _memories = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _collection = widget.collection;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await widget.collectionRepository.listMemories(
        collectionId: _collection.id,
        limit: 100,
      );
      if (!mounted) return;
      setState(() {
        _memories = rows;
        _collection = _collection.copyWith(itemCount: rows.length);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Bu koleksiyonun anıları yüklenemedi.';
      });
    }
  }

  Future<void> _togglePublic() async {
    final repository = widget.discoveryRepository;
    if (repository == null || _busy) {
      _showMessage('Paylaşım hizmeti şu anda kullanılamıyor.');
      return;
    }
    final next = !_collection.isPublic;
    setState(() => _busy = true);
    try {
      final slug = await repository.setCollectionPublic(
        collectionId: _collection.id,
        isPublic: next,
      );
      if (!mounted) return;
      setState(() {
        _collection = _collection.copyWith(
          isPublic: next,
          shareSlug: slug,
          clearShareSlug: !next,
        );
      });
      if (next && slug != null) {
        await Clipboard.setData(ClipboardData(text: slug));
        await repository.trackEvent(
          eventName: 'collection_public',
          properties: {'surface': 'collection_detail'},
        );
        _showMessage('Koleksiyon herkese açıldı. Paylaşım kodu kopyalandı: ' + slug);
      } else {
        _showMessage('Koleksiyon artık özel.');
      }
    } catch (_) {
      if (mounted) _showMessage('Koleksiyon görünürlüğü değiştirilemedi.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addMemory() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final owned = await widget.memoryRepository.list(
        scope: 'discover',
        userId: widget.userId,
        limit: 100,
      );
      final existing = _memories.map((item) => item.id).toSet();
      final available = owned.where((memory) =>
        memory.ownerId == widget.userId &&
        memory.entryFormat == 'post' &&
        !memory.isExpired &&
        int.tryParse(memory.id) != null &&
        !existing.contains(memory.id)
      ).toList(growable: false);

      if (!mounted) return;
      if (available.isEmpty) {
        _showMessage('Bu koleksiyona eklenebilecek başka bir anın yok.');
        return;
      }

      final selected = await showModalBottomSheet<Memory>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        backgroundColor: BenTokens.panel,
        builder: (sheetContext) => _AvailableMemoriesSheet(
          memories: available,
          onSelect: (memory) => Navigator.pop(sheetContext, memory),
        ),
      );
      if (selected == null || !mounted) return;

      await widget.collectionRepository.addMemory(
        collectionId: _collection.id,
        memoryId: selected.id,
      );
      await _load();
      if (mounted) _showMessage('Anı koleksiyona eklendi.');
    } catch (_) {
      if (mounted) _showMessage('Anı eklenemedi. Yeniden deneyebilirsin.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removeMemory(Memory memory) async {
    if (_busy) return;
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!.trim()
        : _typeTitle(memory.type);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Anı koleksiyondan çıkarılsın mı?'),
        content: Text('"' + title + '" koleksiyondan çıkarılacak. Anının kendisi silinmez.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Vazgeç'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Çıkar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    setState(() => _busy = true);
    try {
      await widget.collectionRepository.removeMemory(
        collectionId: _collection.id,
        memoryId: memory.id,
      );
      await _load();
      if (mounted) _showMessage('Anı koleksiyondan çıkarıldı.');
    } catch (_) {
      if (mounted) _showMessage('Anı koleksiyondan çıkarılamadı.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text(message),
      ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return BENPageScaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      bottomNavigationBar: const BENSecondaryBottomNav(),
      appBar: BENAppBar(
        backgroundColor: Colors.transparent,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Text(
          _collection.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          if (widget.discoveryRepository != null)
            IconButton(
              tooltip: _collection.isPublic ? 'Paylaşımı kapat' : 'Koleksiyonu paylaş',
              onPressed: _busy ? null : _togglePublic,
              icon: Icon(_collection.isPublic ? Icons.public_rounded : Icons.share_outlined),
            ),
          IconButton(
            tooltip: 'Yenile',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: BenTokens.cyan,
        foregroundColor: BenTokens.ink,
        onPressed: _loading || _busy ? null : _addMemory,
        icon: const Icon(Icons.add_rounded),
        label: const Text('Anı ekle'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Yeniden dene'),
                        ),
                      ],
                    ),
                  ),
                )
              : _memories.isEmpty
                  ? _EmptyCollection(onAdd: _addMemory)
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                      itemCount: _memories.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (context, index) => _CollectionMemoryTile(
                        memory: _memories[index],
                        onRemove: () => _removeMemory(_memories[index]),
                        onOpen: () => widget.onOpenMemory(_memories[index]),
                      ),
                    ),
    );
  }
}

class _AvailableMemoriesSheet extends StatelessWidget {
  final List<Memory> memories;
  final ValueChanged<Memory> onSelect;

  const _AvailableMemoriesSheet({
    required this.memories,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    return FractionallySizedBox(
      heightFactor: .82,
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 6, 20, 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Koleksiyona anı ekle',
                style: TextStyle(
                  color: BenTokens.white,
                  fontSize: 19,
                  fontWeight: FontWeight.w900,
                ),
              ),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              itemCount: memories.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: BenTokens.line),
              itemBuilder: (context, index) {
                final memory = memories[index];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  leading: _MemoryTypeIcon(type: memory.type),
                  title: Text(
                    memory.title?.trim().isNotEmpty == true
                        ? memory.title!
                        : _typeTitle(memory.type),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  subtitle: Text(
                    _preview(memory),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: BenTokens.muted, fontSize: 12),
                  ),
                  trailing: const Icon(Icons.add_circle_outline_rounded,
                      color: BenTokens.cyan),
                  onTap: () => onSelect(memory),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _CollectionMemoryTile extends StatelessWidget {
  final Memory memory;
  final VoidCallback onRemove;
  final VoidCallback onOpen;

  const _CollectionMemoryTile({
    required this.memory,
    required this.onRemove,
    required this.onOpen,
  });

  @override
  Widget build(BuildContext context) {
    final title = memory.title?.trim().isNotEmpty == true
        ? memory.title!
        : _typeTitle(memory.type);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onOpen,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: Theme.of(context).colorScheme.outlineVariant.withValues(alpha: .55),
        ),
      ),
      child: Row(
        children: [
          _MemoryTypeIcon(type: memory.type),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  _preview(memory),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.3,
                    color: Theme.of(context).colorScheme.onSurface.withValues(alpha: .62),
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _date(memory.createdAt),
                  style: const TextStyle(
                    color: BenTokens.cyan,
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Anı seçenekleri',
            onSelected: (value) {
              if (value == 'remove') onRemove();
            },
            itemBuilder: (_) => const [
              PopupMenuItem<String>(
                value: 'remove',
                child: Row(
                  children: [
                    Icon(Icons.remove_circle_outline_rounded),
                    SizedBox(width: 8),
                    Text('Koleksiyondan çıkar'),
                  ],
                ),
              ),
            ],
          ),
        ],
        ),
      ),
    ),
    );
  }
}

class _MemoryTypeIcon extends StatelessWidget {
  final MemoryType type;
  const _MemoryTypeIcon({required this.type});

  @override
  Widget build(BuildContext context) {
    final icon = switch (type) {
      MemoryType.photo => Icons.photo_outlined,
      MemoryType.video => Icons.videocam_outlined,
      MemoryType.music => Icons.music_note_rounded,
      MemoryType.location => Icons.place_outlined,
      MemoryType.text => Icons.notes_rounded,
    };
    return Container(
      width: 42,
      height: 42,
      decoration: BoxDecoration(
        color: BenTokens.cyan.withValues(alpha: .10),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: BenTokens.cyan.withValues(alpha: .20)),
      ),
      child: Icon(icon, color: BenTokens.cyan, size: 21),
    );
  }
}

class _EmptyCollection extends StatelessWidget {
  final VoidCallback onAdd;
  const _EmptyCollection({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.auto_stories_outlined,
                color: BenTokens.cyan, size: 44),
            const SizedBox(height: 14),
            const Text('Bu koleksiyon henüz boş',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18)),
            const SizedBox(height: 7),
            const Text(
              'Haritanda ve profilinde biriken anılarından seçerek buraya ekleyebilirsin.',
              textAlign: TextAlign.center,
              style: TextStyle(color: BenTokens.muted, height: 1.4),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('İlk anını ekle'),
            ),
          ],
        ),
      ),
    );
  }
}

String _typeTitle(MemoryType type) {
  switch (type) {
    case MemoryType.photo: return 'Fotoğraf anısı';
    case MemoryType.video: return 'Video anısı';
    case MemoryType.music: return 'Müzik anısı';
    case MemoryType.location: return 'Konum anısı';
    case MemoryType.text: return 'Yazı anısı';
  }
}

String _preview(Memory memory) {
  final text = (memory.text ?? memory.description ?? '').trim();
  if (text.isNotEmpty) return text;
  if (memory.hasLocation) {
    return memory.latitude!.toStringAsFixed(4) + ', ' +
        memory.longitude!.toStringAsFixed(4);
  }
  return _typeTitle(memory.type);
}

String _date(DateTime date) {
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return day + '.' + month + '.' + local.year.toString();
}
