import 'package:flutter/material.dart';

/// Visual themes for a shareable BEN text memory.
enum MemoryTextCardStyle {
  paper('paper', 'Kâğıt', Color(0xFFF8F8F6), Color(0xFF20292D), Color(0xFF12343B), Color(0xFF61D6D0), Color(0xFFE2E6E5)),
  midnight('midnight', 'Gece', Color(0xFF111D24), Color(0xFFF4F8F8), Color(0xFF28454E), Color(0xFF70E0D8), Color(0xFF32464F)),
  ocean('ocean', 'Okyanus', Color(0xFFE7F6F5), Color(0xFF15363B), Color(0xFFB9E4E0), Color(0xFF087F8C), Color(0xFFC4E5E2)),
  rose('rose', 'Gün batımı', Color(0xFFFFF0F1), Color(0xFF482932), Color(0xFFEACBD3), Color(0xFFB05B72), Color(0xFFEACBD3));

  const MemoryTextCardStyle(this.key, this.label, this.background, this.foreground, this.avatarBackground, this.accent, this.divider);
  final String key;
  final String label;
  final Color background;
  final Color foreground;
  final Color avatarBackground;
  final Color accent;
  final Color divider;

  static MemoryTextCardStyle fromKey(String? value) {
    for (final style in values) {
      if (style.key == value) return style;
    }
    return MemoryTextCardStyle.paper;
  }
}
