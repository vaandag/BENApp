import 'package:flutter/material.dart';
import '../widgets/ben_app_bar.dart';
import '../widgets/ben_page_scaffold.dart';

import '../core/theme/app_tokens.dart';
import '../features/collections/domain/collection_repository_contract.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../models/memory.dart';
import '../models/memory_collection.dart';
import '../services/memory_repository.dart';
import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/collection_card.dart';
import 'collection_detail_screen.dart';

class CollectionsScreen extends StatefulWidget {
  final CollectionRepositoryContract? collectionRepository;
  final MemoryRepositoryContract? memoryRepository;
  final int? userId;
  final Future<void> Function(Memory memory)? onOpenMemory;
  final MemoryRepository? localMemoryRepository;

  const CollectionsScreen({
    super.key,
    this.collectionRepository,
    this.memoryRepository,
    this.userId,
    this.onOpenMemory,
    this.localMemoryRepository,
  });

  @override
  State<CollectionsScreen> createState() => _CollectionsScreenState();
}

class _CollectionsScreenState extends State<CollectionsScreen> {
  List<MemoryCollection> _collections = [];
  bool _loading = true;
  bool _working = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repository = widget.collectionRepository;
    final userId = widget.userId;
    if (repository == null || userId == null || userId <= 0) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = 'Koleksiyon hizmeti bu ekrandan açılamıyor.';
        });
      }
      return;
    }

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      var rows = await repository.list();

      // Legacy collections had no account owner. Ask before assigning new
      // local collections to the active account; keep device data untouched.
      // Already imported collections are reconciled again so memories that
      // finish syncing later can be attached without creating duplicate rows.
      final localRepository = widget.localMemoryRepository;
      if (localRepository != null) {
        final legacy = await localRepository.getCollections();
        final importedIds = rows
            .map((item) => item.legacyId)
            .whereType<String>()
            .toSet();
        final notYetImported = legacy
            .where((item) => !importedIds.contains(item.id))
            .toList(growable: false);

        var includeNewLegacy = notYetImported.isEmpty;
        if (notYetImported.isNotEmpty && mounted) {
          includeNewLegacy =
              await _confirmLegacyImport(notYetImported.length) == true;
        }

        final previouslyApproved = legacy
            .where((item) => importedIds.contains(item.id))
            .toList(growable: false);
        final approvedForSync = includeNewLegacy
            ? legacy
            : previouslyApproved;

        if (approvedForSync.isNotEmpty) {
          await repository.importLegacyCollections(
            userId: userId,
            collections: approvedForSync,
            memories: await localRepository.getAll(),
          );
          rows = await repository.list();
        }
      }

      if (!mounted) return;
      setState(() {
        _collections = rows;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Koleksiyonlar yüklenemedi. Bağlantını kontrol edip yeniden dene.';
      });
    }
  }

  Future<bool?> _confirmLegacyImport(int count) {
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eski koleksiyonlarını aktar'),
        content: Text(
          'Bu cihazda $count eski koleksiyon bulundu. Bir kopyası bu hesaba aktarılacak. '
          'Anılar yalnızca sunucuda bu hesaba ait olduğu doğrulanırsa bağlanır. '
          'Cihazdaki eski kayıtlar silinmez.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Şimdi değil'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Aktar'),
          ),
        ],
      ),
    );
  }

  Future<(String, String?)?> _showCollectionDialog({
    MemoryCollection? existing,
  }) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final description = TextEditingController(text: existing?.description ?? '');
    try {
      return await showDialog<(String, String?)>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(existing == null ? 'Yeni koleksiyon' : 'Koleksiyonu düzenle'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                autofocus: true,
                maxLength: 80,
                decoration: const InputDecoration(labelText: 'Koleksiyon adı'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: description,
                maxLength: 500,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Açıklama (isteğe bağlı)'),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Vazgeç'),
            ),
            FilledButton(
              onPressed: () {
                final cleanName = name.text.trim();
                if (cleanName.isEmpty) return;
                final cleanDescription = description.text.trim();
                Navigator.pop(
                  dialogContext,
                  (cleanName, cleanDescription.isEmpty ? null : cleanDescription),
                );
              },
              child: Text(existing == null ? 'Oluştur' : 'Kaydet'),
            ),
          ],
        ),
      );
    } finally {
      name.dispose();
      description.dispose();
    }
  }

  Future<void> _createCollection() async {
    final repository = widget.collectionRepository;
    if (repository == null || _working) return;
    final result = await _showCollectionDialog();
    if (result == null) return;

    setState(() => _working = true);
    try {
      await repository.create(name: result.$1, description: result.$2);
      await _load();
    } catch (_) {
      _showMessage('Koleksiyon oluşturulamadı. Yeniden deneyebilirsin.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _editCollection(MemoryCollection collection) async {
    if (_working) return;
    final result = await _showCollectionDialog(existing: collection);
    if (result == null) return;
    setState(() => _working = true);
    try {
      await widget.collectionRepository!.update(collection.copyWith(
        name: result.$1,
        description: result.$2,
        clearDescription: result.$2 == null,
      ));
      await _load();
    } catch (_) {
      _showMessage('Koleksiyon güncellenemedi. Yeniden deneyebilirsin.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _toggleFavorite(MemoryCollection collection) async {
    if (_working) return;
    setState(() => _working = true);
    try {
      await widget.collectionRepository!.update(collection.copyWith(
        isFavorite: !collection.isFavorite,
      ));
      await _load();
    } catch (_) {
      _showMessage('Koleksiyon tercihi kaydedilemedi.');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _openCollection(MemoryCollection collection) async {
    final repository = widget.collectionRepository;
    final memories = widget.memoryRepository;
    final userId = widget.userId;
    if (repository == null || memories == null || userId == null || userId <= 0) {
      _showMessage('Koleksiyon detayları şu anda açılamıyor.');
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => CollectionDetailScreen(
          collection: collection,
          collectionRepository: repository,
          memoryRepository: memories,
          userId: userId,
          onOpenMemory: widget.onOpenMemory ?? (_) async {},
        ),
      ),
    );
    await _load();
  }

  Future<void> _deleteCollection(MemoryCollection collection) async {
    final repository = widget.collectionRepository;
    if (repository == null || _working) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Koleksiyon silinsin mi?'),
        content: Text(
          '"${collection.name}" koleksiyonu silinecek. Anıların kendisi silinmez.',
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
    if (confirmed != true) return;

    setState(() => _working = true);
    try {
      await repository.delete(collection.id);
      await _load();
    } catch (_) {
      _showMessage('Koleksiyon silinemedi. Yeniden deneyebilirsin.');
    } finally {
      if (mounted) setState(() => _working = false);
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
        title: const Text('Koleksiyonlar', style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          IconButton(
            tooltip: 'Yenile',
            onPressed: _loading || _working ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: BenTokens.cyan,
        foregroundColor: BenTokens.ink,
        onPressed: _loading || _working ? null : _createCollection,
        child: const Icon(Icons.add_rounded),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, color: BenTokens.cyan, size: 38),
                        const SizedBox(height: 14),
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 16),
                        FilledButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Yeniden dene'),
                        ),
                      ],
                    ),
                  ),
                )
              : _collections.isEmpty
                  ? const _EmptyCollections()
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                      itemCount: _collections.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final collection = _collections[index];
                        return CollectionCard(
                          collection: collection,
                          onTap: () => _openCollection(collection),
                          onEdit: () => _editCollection(collection),
                          onToggleFavorite: () => _toggleFavorite(collection),
                          onDelete: () => _deleteCollection(collection),
                        );
                      },
                    ),
    );
  }
}

class _EmptyCollections extends StatelessWidget {
  const _EmptyCollections();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 82,
              height: 82,
              decoration: BoxDecoration(
                color: dark ? BenTokens.panel2 : BenTokens.paper,
                borderRadius: BorderRadius.circular(26),
              ),
              child: const Icon(Icons.folder_outlined, size: 38, color: BenTokens.cyan),
            ),
            const SizedBox(height: 20),
            const Text('Henüz koleksiyon yok',
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'Anılarını şehir, dönem veya tema gibi başlıklarla düzenlemek için ilk koleksiyonunu oluştur.',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: .58),
                height: 1.45,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
