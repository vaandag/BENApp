import 'package:flutter/material.dart';

import '../core/theme/app_tokens.dart';

/// Canonical search field shared by discovery and memory-search surfaces.
class BenSearchField extends StatelessWidget {
  const BenSearchField({
    super.key,
    required this.hintText,
    this.controller,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.onChanged,
    this.onSubmitted,
    this.textInputAction = TextInputAction.search,
    this.suffixIcon,
  });

  final String hintText;
  final TextEditingController? controller;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;
  final TextInputAction textInputAction;
  final Widget? suffixIcon;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: BenTokens.panel2,
        borderRadius: BorderRadius.circular(BenTokens.radiusMd),
        border: Border.all(
          color: BenTokens.cyan.withValues(alpha: .18),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: .12),
            blurRadius: 16,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: TextField(
        controller: controller,
        focusNode: focusNode,
        autofocus: autofocus,
        enabled: enabled,
        onChanged: onChanged,
        onSubmitted: onSubmitted,
        textInputAction: textInputAction,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              color: BenTokens.white,
              fontWeight: FontWeight.w600,
            ),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: BenTokens.muted.withValues(alpha: .82),
              ),
          prefixIcon: const Icon(
            Icons.search_rounded,
            color: BenTokens.cyan,
            size: 21,
          ),
          suffixIcon: suffixIcon,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          disabledBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: BenTokens.space4,
            vertical: BenTokens.space4,
          ),
        ),
      ),
    );
  }
}

/// Consistent result switcher for search tabs.
class BenSearchSegment extends StatelessWidget {
  const BenSearchSegment({
    super.key,
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final foreground = selected ? BenTokens.cyanBright : BenTokens.muted;
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: '$label, $count sonuç',
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(BenTokens.radiusMd),
            child: AnimatedContainer(
              duration: BenTokens.motionFast,
              curve: BenTokens.motionCurve,
              padding: const EdgeInsets.symmetric(
                horizontal: BenTokens.space4,
                vertical: BenTokens.space3,
              ),
              decoration: BoxDecoration(
                color: selected
                    ? BenTokens.cyan.withValues(alpha: .13)
                    : BenTokens.panel,
                borderRadius: BorderRadius.circular(BenTokens.radiusMd),
                border: Border.all(
                  color: selected
                      ? BenTokens.cyan.withValues(alpha: .52)
                      : BenTokens.line.withValues(alpha: .72),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                  ),
                  const SizedBox(width: BenTokens.space2),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: BenTokens.space2,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: selected
                          ? BenTokens.cyan.withValues(alpha: .16)
                          : BenTokens.navy,
                      borderRadius: BorderRadius.circular(99),
                    ),
                    child: Text(
                      '$count',
                      style: Theme.of(context).textTheme.labelMedium?.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w800,
                          ),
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
