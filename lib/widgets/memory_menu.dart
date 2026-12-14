import 'package:flutter/material.dart';
import '../core/theme/app_tokens.dart';

enum MemoryAction { photo, video, music, text, location, journal, live }

class MemoryMenuSelection {
  final MemoryAction action;
  final String? postType;
  const MemoryMenuSelection(this.action, {this.postType});
}

class MemoryMenu {
  static Future<void> show(BuildContext context, {
    required ValueChanged<MemoryMenuSelection> onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _MemoryMenuSheet(onSelected: onSelected),
    );
  }
}

class _MemoryMenuSheet extends StatefulWidget {
  final ValueChanged<MemoryMenuSelection> onSelected;
  const _MemoryMenuSheet({required this.onSelected});
  @override
  State<_MemoryMenuSheet> createState() => _MemoryMenuSheetState();
}

class _MemoryMenuSheetState extends State<_MemoryMenuSheet> {
  String? _category;

  static const _types = <_MemoryTypeOption>[
    _MemoryTypeOption(Icons.photo_camera_outlined, 'Fotoğraf', 'Bir kare bırak', MemoryAction.photo),
    _MemoryTypeOption(Icons.videocam_outlined, 'Video', 'Hareketli anını kaydet', MemoryAction.video),
    _MemoryTypeOption(Icons.graphic_eq_rounded, 'Müzik', 'Sesinle iz bırak', MemoryAction.music),
    _MemoryTypeOption(Icons.edit_note_rounded, 'Yazı', 'Bir düşünce paylaş', MemoryAction.text),
    _MemoryTypeOption(Icons.location_on_outlined, 'Konum', 'Bir yere iz bırak', MemoryAction.location),
  ];

  void _choose(MemoryAction action, {String? postType}) {
    Navigator.pop(context);
    widget.onSelected(MemoryMenuSelection(action, postType: postType));
  }

  @override
  Widget build(BuildContext context) {
    final height = MediaQuery.sizeOf(context).height;
    final choosingType = _category == 'story' || _category == 'memory';
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: height * .78),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 26),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topCenter, end: Alignment.bottomCenter,
            colors: [Color(0xFF132B32), BenTokens.navy, BenTokens.ink],
          ),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(30)),
          border: Border(top: BorderSide(color: BenTokens.cyan.withValues(alpha: .20))),
        ),
        child: AnimatedSize(
          duration: BenTokens.motionStandard,
          curve: BenTokens.motionCurve,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(child: Container(width: 42, height: 4, decoration: BoxDecoration(color: Colors.white.withValues(alpha: .30), borderRadius: BorderRadius.circular(99)))),
            const SizedBox(height: 22),
            Row(children: [
              if (choosingType)
                IconButton(visualDensity: VisualDensity.compact, onPressed: () => setState(() => _category = null), icon: const Icon(Icons.arrow_back_rounded, color: BenTokens.muted))
              else
                Container(width: 42, height: 42, decoration: BoxDecoration(shape: BoxShape.circle, color: BenTokens.cyan.withValues(alpha: .14), border: Border.all(color: BenTokens.cyan.withValues(alpha: .28))), child: const Icon(Icons.add_rounded, color: BenTokens.cyanBright, size: 24)),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(choosingType ? (_category == 'story' ? 'An paylaş' : 'Anı oluştur') : 'Ne bırakmak istersin?', style: const TextStyle(color: BenTokens.white, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4)),
                const SizedBox(height: 3),
                Text(choosingType ? 'İçerik türünü seç.' : 'BEN dünyasında nasıl bir iz bırakacaksın?', style: const TextStyle(color: BenTokens.muted, fontSize: 12, fontWeight: FontWeight.w500)),
              ])),
            ]),
            const SizedBox(height: 20),
            if (!choosingType) ...[
              _CategoryCard(icon: Icons.bolt_rounded, title: 'An', subtitle: '24 saatlik, geçici paylaşımlar', accent: BenTokens.cyanBright, onTap: () => setState(() => _category = 'story')),
              const SizedBox(height: 10),
              _CategoryCard(icon: Icons.bookmark_rounded, title: 'Anı', subtitle: 'Profilinde ve BEN haritanda kalıcı iz', accent: BenTokens.gold, onTap: () => setState(() => _category = 'memory')),
              const SizedBox(height: 10),
              _CategoryCard(icon: Icons.menu_book_rounded, title: 'Günlük', subtitle: 'Yalnızca senin görebildiğin uzun yazılar', accent: BenTokens.cyanBright, onTap: () => _choose(MemoryAction.journal)),
              const SizedBox(height: 10),
              _CategoryCard(icon: Icons.sensors_rounded, title: 'Canlı', subtitle: 'Şimdi canlı yayın başlat', accent: BenTokens.cyan, onTap: () => _choose(MemoryAction.live)),
            ] else
              LayoutBuilder(builder: (context, constraints) {
                final width = (constraints.maxWidth - 10) / 2;
                return Wrap(spacing: 10, runSpacing: 10, children: _types.map((item) => SizedBox(
                  width: width,
                  child: _TypeCard(data: item, onTap: () => _choose(item.action, postType: _category)),
                )).toList());
              }),
            const SizedBox(height: 14),
            Center(child: Text('İNSAN  •  ZAMAN  •  YER  •  ANI', style: TextStyle(color: Colors.white.withValues(alpha: .28), fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.3))),
          ]),
        ),
      ),
    );
  }
}

class _MemoryTypeOption {
  final IconData icon;
  final String title;
  final String subtitle;
  final MemoryAction action;
  const _MemoryTypeOption(this.icon, this.title, this.subtitle, this.action);
}

class _CategoryCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final Color accent;
  final VoidCallback onTap;
  const _CategoryCard({required this.icon, required this.title, required this.subtitle, required this.accent, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent, borderRadius: BorderRadius.circular(20),
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(20), child: Ink(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      decoration: BoxDecoration(color: BenTokens.panel2.withValues(alpha: .66), borderRadius: BorderRadius.circular(20), border: Border.all(color: accent.withValues(alpha: .20))),
      child: Row(children: [
        Container(width: 48, height: 48, decoration: BoxDecoration(color: accent.withValues(alpha: .10), borderRadius: BorderRadius.circular(15)), child: Icon(icon, color: accent, size: 23)),
        const SizedBox(width: 13),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(color: BenTokens.white, fontSize: 16, fontWeight: FontWeight.w800)),
          const SizedBox(height: 3),
          Text(subtitle, style: const TextStyle(color: BenTokens.muted, fontSize: 11, height: 1.3)),
        ])),
        Icon(Icons.chevron_right_rounded, color: BenTokens.muted.withValues(alpha: .75)),
      ]),
    )),
  );
}

class _TypeCard extends StatelessWidget {
  final _MemoryTypeOption data;
  final VoidCallback onTap;
  const _TypeCard({required this.data, required this.onTap});

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.transparent, borderRadius: BorderRadius.circular(18),
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(18), child: Ink(
      height: 112, padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(color: BenTokens.panel2.withValues(alpha: .62), borderRadius: BorderRadius.circular(18), border: Border.all(color: BenTokens.cyan.withValues(alpha: .16))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(data.icon, color: BenTokens.cyanBright, size: 23),
        const Spacer(),
        Text(data.title, style: const TextStyle(color: BenTokens.white, fontSize: 14, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(data.subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: BenTokens.muted, fontSize: 10)),
      ]),
    )),
  );
}
