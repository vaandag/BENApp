import 'package:flutter/material.dart';

import '../features/memories/domain/text_card_style.dart';
import '../models/memory.dart';
import 'ben_text_card_frame.dart';

/// The branded image composition used when a text memory is shared outside BEN.
class BENTextShareCard extends StatelessWidget {
  const BENTextShareCard({super.key, required this.memory});

  final Memory memory;

  @override
  Widget build(BuildContext context) {
    final style = MemoryTextCardStyle.fromKey(memory.textCardStyle);
    final title = memory.title?.trim() ?? '';
    final body = (memory.text ?? '').trim();
    final created = memory.createdAt.toLocal();
    final date =
        '${created.day.toString().padLeft(2, '0')}.${created.month.toString().padLeft(2, '0')}.${created.year}';

    return BENTextCardFrame(
      backgroundColor: style.background,
      authorLabel: memory.ownerUsername?.trim().isNotEmpty == true
          ? memory.ownerUsername!.trim()
          : 'BEN',
      padding: const EdgeInsets.fromLTRB(28, 19, 24, 88),
      constraints: const BoxConstraints(minHeight: 350),
      stampSize: 66,
      logoSize: 64,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (title.isNotEmpty) ...[
            Text(
              title,
              style: TextStyle(
                color: style.foreground,
                fontSize: 25,
                height: 1.16,
                fontWeight: FontWeight.w900,
                letterSpacing: -.45,
              ),
            ),
            const SizedBox(height: 18),
          ],
          Text(
            body,
            style: TextStyle(
              color: style.foreground,
              fontSize: 19,
              height: 1.58,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 30),
          Container(height: 1, color: style.divider),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  'İNSAN  ·  ZAMAN  ·  YER  ·  ANI',
                  style: TextStyle(
                    color: style.accent,
                    fontSize: 8,
                    fontWeight: FontWeight.w900,
                    letterSpacing: .9,
                  ),
                ),
              ),
              Text(
                date,
                style: TextStyle(
                  color: style.foreground.withValues(alpha: .58),
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
