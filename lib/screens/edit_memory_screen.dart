import 'package:flutter/material.dart';

import '../widgets/ben_secondary_bottom_nav.dart';
import '../widgets/ben_top_bar_surface.dart';
import '../core/theme/app_tokens.dart';
import '../models/memory.dart';
import '../services/memory_repository.dart';
import '../features/memories/domain/memory_repository_contract.dart';
import '../features/memories/domain/text_card_style.dart';

class EditMemoryScreen extends StatefulWidget {
  final Memory memory;
  final MemoryRepositoryContract memoryRepository;
  final bool forceLocal;

  const EditMemoryScreen({
    super.key,
    required this.memory,
    required this.memoryRepository,
    this.forceLocal = false,
  });

  @override
  State<EditMemoryScreen> createState() => _EditMemoryScreenState();
}

class _EditMemoryScreenState extends State<EditMemoryScreen> {
  final _formKey = GlobalKey<FormState>();
  final _titleController = TextEditingController();
  final _bodyController = TextEditingController();
  final _tagsController = TextEditingController();
  final _localRepository = MemoryRepository();

  late String _privacy;
  late String _textCardStyle;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleController.text = widget.memory.title ?? '';
    _bodyController.text =
        widget.memory.text ?? widget.memory.description ?? '';
    _tagsController.text = widget.memory.tags.join(', ');
    _privacy = widget.memory.privacy;
    _textCardStyle = MemoryTextCardStyle.fromKey(widget.memory.textCardStyle).key;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _bodyController.dispose();
    _tagsController.dispose();
    super.dispose();
  }

  List<String> _readTags() => _tagsController.text
      .split(RegExp(r'[,;\n]+'))
      .map((tag) => tag.trim().replaceFirst(RegExp(r'^#+'), ''))
      .where((tag) => tag.isNotEmpty)
      .toSet()
      .toList(growable: false);

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final title = _titleController.text.trim();
    final body = _bodyController.text.trim();
    final tags = _readTags();
    if (tags.length > 12 || tags.any((tag) => tag.length > 32)) {
      _showMessage('En fazla 12 etiket kullanabilirsin; her etiket 32 karakteri geçmemeli.');
      return;
    }

    setState(() => _saving = true);
    final updated = widget.memory.copyWith(
      title: title,
      text: body,
      tags: tags,
      privacy: widget.memory.isJournalEntry ? 'private' : _privacy,
      textCardStyle: _textCardStyle,
      updatedAt: DateTime.now(),
    );

    try {
      final id = int.tryParse(widget.memory.id);
      final isServerMemory = !widget.forceLocal && widget.memory.ownerId != null && id != null;
      if (isServerMemory) {
        await widget.memoryRepository.update(updated);
      } else {
        await _localRepository.replace(updated);
      }

      if (!mounted) return;
      Navigator.of(context).pop<Memory>(updated);
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      _showMessage(error.toString().replaceFirst('ApiException: ', ''));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      // Keep the persistent BEN navigation available while editing so this
      // route still feels like part of the app shell, not a detached window.
      bottomNavigationBar: const BENSecondaryBottomNav(),
      body: SafeArea(
        child: Column(
          children: [
            BenTopBarSurface(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: 'Geri',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 40,
                      height: 44,
                    ),
                    onPressed: _saving
                        ? null
                        : () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: BenTokens.white,
                      size: 21,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      widget.memory.isJournalEntry
                          ? 'Günlük kaydını düzenle'
                          : 'Anıyı düzenle',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: BenTokens.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -.2,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: _saving ? null : _save,
                    style: TextButton.styleFrom(
                      foregroundColor: BenTokens.cyanBright,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: _saving
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: BenTokens.cyanBright,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 17),
                    label: Text(
                      _saving ? 'Kaydediliyor' : 'Kaydet',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Form(
                key: _formKey,
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                  children: [
            if (!widget.memory.isJournalEntry) Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: dark ? BenTokens.panel : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.colorScheme.outline.withValues(alpha: .18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'İÇERİK',
                    style: TextStyle(
                      color: BenTokens.cyan,
                      fontSize: 10,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _titleController,
                    maxLength: 160,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Başlık',
                      hintText: 'Anına bir başlık ver',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return 'Başlık boş bırakılamaz.';
                      return null;
                    },
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _bodyController,
                    minLines: 5,
                    maxLines: 10,
                    maxLength: 10000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Açıklama',
                      alignLabelWithHint: true,
                      hintText: 'Anının ayrıntılarını yaz…',
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (widget.memory.type == MemoryType.text && !widget.memory.isJournalEntry) ...[
                    const SizedBox(height: 14),
                    const Text('YAZI KARTI TEMASI', style: TextStyle(color: BenTokens.cyan, fontSize: 10, letterSpacing: 1.2, fontWeight: FontWeight.w900)),
                    const SizedBox(height: 8),
                    Wrap(spacing: 8, runSpacing: 6, children: [
                      for (final style in MemoryTextCardStyle.values)
                        ChoiceChip(
                          label: Text(style.label),
                          selected: _textCardStyle == style.key,
                          onSelected: _saving ? null : (_) => setState(() => _textCardStyle = style.key),
                          selectedColor: BenTokens.cyan.withValues(alpha: .2),
                          backgroundColor: style.background,
                          side: BorderSide(color: _textCardStyle == style.key ? BenTokens.cyan : style.divider),
                          labelStyle: TextStyle(color: _textCardStyle == style.key ? BenTokens.cyanBright : style.foreground, fontSize: 11, fontWeight: FontWeight.w800),
                        ),
                    ]),
                    const SizedBox(height: 10),
                  ],
                  TextFormField(
                    controller: _tagsController,
                    maxLength: 400,
                    decoration: const InputDecoration(
                      labelText: 'Etiketler',
                      hintText: 'istanbul, arkadaşlar, yaz',
                      helperText: 'Etiketleri virgülle ayır. En fazla 12 etiket.',
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: dark ? BenTokens.panel : Colors.white,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.colorScheme.outline.withValues(alpha: .18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'GİZLİLİK',
                    style: TextStyle(
                      color: BenTokens.cyan,
                      fontSize: 10,
                      letterSpacing: 1.4,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _privacy,
                    decoration: const InputDecoration(
                      labelText: 'Kimler görebilir?',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'public',
                        child: Text('Herkese açık'),
                      ),
                      DropdownMenuItem(
                        value: 'followers',
                        child: Text('Takipçilerim'),
                      ),
                      DropdownMenuItem(
                        value: 'private',
                        child: Text('Sadece ben'),
                      ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) setState(() => _privacy = value);
                          },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              widget.memory.isJournalEntry
                  ? 'Günlük kaydı yalnızca sana özeldir. Başlık, metin ve etiketlerini düzenleyebilirsin.'
                  : 'Medya, konum ve Story süresi korunur. Bu ekranda yalnızca yazı, etiket ve gizlilik bilgileri değişir.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: .55),
              ),
            ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
