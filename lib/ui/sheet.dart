import 'package:flutter/material.dart';

import 'look.dart';

/// A page to work on: its name, a way back, and one thing to do at the bottom.
class Sheet extends StatelessWidget {
  const Sheet({required this.title, required this.children, this.bottom, super.key});
  final String title;
  final List<Widget> children;
  final Widget? bottom;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, Gap.page, 4),
                child: Row(
                  children: [
                    IconButton(
                      tooltip: 'Back',
                      color: Paints.white,
                      icon: const Icon(Icons.arrow_back),
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(title, style: type(28, width: 85, weight: 850, colour: Paints.white, height: 1.1)),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView(padding: const EdgeInsets.fromLTRB(Gap.page, 12, Gap.page, 24), children: children),
              ),
              if (bottom != null)
                Padding(padding: const EdgeInsets.fromLTRB(Gap.page, 8, Gap.page, Gap.page), child: bottom),
            ],
          ),
        ),
      ),
    ),
  );
}
