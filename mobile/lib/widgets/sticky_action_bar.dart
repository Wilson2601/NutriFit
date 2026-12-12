import 'package:flutter/material.dart';

/// A bar that stays fixed at the bottom of a page, above the navigation bar (or at the very
/// bottom when the page has none), so the main action is always in reach without scrolling.
class StickyActionBar extends StatelessWidget {
  final List<Widget> children;
  final bool safeBottom;
  const StickyActionBar({super.key, required this.children, this.safeBottom = false});

  @override
  Widget build(BuildContext context) {
    Widget content = Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
    if (safeBottom) content = SafeArea(top: false, child: content);
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFFF5FAF3),
        border: Border(top: BorderSide(color: Color(0xFFE3EADF))),
        boxShadow: [BoxShadow(color: Color(0x14000000), blurRadius: 8, offset: Offset(0, -2))],
      ),
      child: content,
    );
  }
}
