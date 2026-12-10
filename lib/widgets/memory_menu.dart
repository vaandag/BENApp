import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

enum MemoryAction {
  photo,
  video,
  music,
  text,
  location,
  live,
}

class MemoryMenu {
  static Future<void> show(
    BuildContext context, {
    required ValueChanged<MemoryAction> onSelected,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height;
        final actions = <_MemoryActionOptionData>[
          _MemoryActionOptionData(
            icon: Icons.photo_camera_outlined,
            title: 'Fotoğraf',
            subtitle: 'Bir kare bırak',
            action: MemoryAction.photo,
          ),
          _MemoryActionOptionData(
            icon: Icons.videocam_outlined,
            title: 'Video',
            subtitle: 'Hareketli anını kaydet',
            action: MemoryAction.video,
          ),
          _MemoryActionOptionData(
            icon: Icons.graphic_eq_rounded,
            title: 'Müzik',
            subtitle: 'Sesinle iz bırak',
            action: MemoryAction.music,
          ),
          _MemoryActionOptionData(
            icon: Icons.edit_note_rounded,
            title: 'Yazı',
            subtitle: 'Bir düşünce paylaş',
            action: MemoryAction.text,
          ),
          _MemoryActionOptionData(
            icon: Icons.location_on_outlined,
            title: 'Konum',
            subtitle: 'Bir yere iz bırak',
            action: MemoryAction.location,
          ),
          _MemoryActionOptionData(
            icon: Icons.sensors_rounded,
            title: 'Canlı yayın',
            subtitle: 'Şimdi canlıya geç',
            action: MemoryAction.live,
            accent: BenTokens.cyan,
          ),
        ];

        return ConstrainedBox(
          constraints: BoxConstraints(maxHeight: height * .84),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [BenTokens.navy, BenTokens.ink],
                ),
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
                border: Border(
                  top: BorderSide(color: BenTokens.cyan.withValues(alpha: .24), width: 1),
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 42,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .34),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              BenTokens.cyanSoft,
                              BenTokens.cyanBright,
                              BenTokens.cyanDeep,
                            ],
                          ),
                          border: Border.all(
                            color: BenTokens.cyanSoft.withValues(alpha: .70),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: BenTokens.cyan.withValues(alpha: .26),
                              blurRadius: 13,
                              offset: const Offset(0, 4),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .28),
                              blurRadius: 7,
                              offset: const Offset(0, 3),
                            ),
                          ],
                        ),
                        child: const Icon(
                          Icons.add_rounded,
                          color: BenTokens.ink,
                          size: 23,
                        ),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Anı oluştur',
                              style: TextStyle(
                                color: BenTokens.white,
                                fontSize: 23,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -.6,
                              ),
                            ),
                            SizedBox(height: 3),
                            Text(
                              'BEN dünyasına yeni bir iz bırak.',
                              style: TextStyle(
                                color: BenTokens.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final itemWidth = (constraints.maxWidth - 12) / 2;
                      return Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        children: actions
                            .map(
                              (item) => _MemoryOption(
                                width: itemWidth,
                                data: item,
                                onTap: () {
                                  Navigator.pop(sheetContext);
                                  onSelected(item.action);
                                },
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Center(
                    child: Text(
                      'İnsan  •  Zaman  •  Yer  •  Anı',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: .34),
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _MemoryActionOptionData {
  final IconData icon;
  final String title;
  final String subtitle;
  final MemoryAction action;
  final Color accent;

  const _MemoryActionOptionData({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    this.accent = BenTokens.cyan,
  });
}

class _MemoryOption extends StatelessWidget {
  final double width;
  final _MemoryActionOptionData data;
  final VoidCallback onTap;

  const _MemoryOption({
    required this.width,
    required this.data,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = data.accent;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(19),
      elevation: 5,
      shadowColor: accent.withValues(alpha: .18),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [BenTokens.panel2, BenTokens.panel, BenTokens.night2],
          ),
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: accent.withValues(alpha: .24)),
        ),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(19),
          splashColor: accent.withValues(alpha: .16),
          child: SizedBox(
            width: width,
            height: 116,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(13, 12, 12, 11),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          gradient: const LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              BenTokens.panel2,
                              BenTokens.navy,
                              BenTokens.ink,
                            ],
                          ),
                          border: Border.all(
                            color: accent.withValues(alpha: .48),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: accent.withValues(alpha: .16),
                              blurRadius: 12,
                              offset: const Offset(0, 3),
                            ),
                            BoxShadow(
                              color: Colors.black.withValues(alpha: .32),
                              blurRadius: 7,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          data.icon,
                          color: BenTokens.cyanBright,
                          size: 22,
                        ),
                      ),
                      const Spacer(),
                      Icon(
                        Icons.arrow_outward_rounded,
                        color: BenTokens.muted.withValues(alpha: .62),
                        size: 16,
                      ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    data.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BenTokens.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    data.subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BenTokens.muted,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
