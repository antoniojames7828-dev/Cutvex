import 'package:flutter/material.dart';

import '../core/features.dart';
import '../core/look.dart';

/// The list of all 100 tools, with an honest word on each.
class ToolsScreen extends StatelessWidget {
  const ToolsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, semanticLabel: 'Close list')),
              const Text('All 100 tools', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                itemCount: kFeatures.length,
                itemBuilder: (_, i) {
                  final f = kFeatures[i];
                  final (word, color) = switch (f.state) {
                    FeatureState.ready => ('Ready', const Color(0xFF7BE0C3)),
                    FeatureState.partly => ('Ready, with limits', const Color(0xFFFFD60A)),
                    FeatureState.server => ('Needs your server', kBlue),
                    FeatureState.planned => ('Not built yet', Look.black.dim),
                  };
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (i == 0 || kFeatures[i - 1].group != f.group)
                      Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(f.group, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 34, child: Text('${f.id}', style: TextStyle(color: Look.black.dim))),
                        Expanded(child: Text(f.name)),
                        const SizedBox(width: 10),
                        if (f.isLocked) const Padding(padding: EdgeInsets.only(right: 5), child: Icon(Icons.lock_rounded, size: 15)),
                        Text(word, style: TextStyle(fontSize: 12.5, color: color)),
                      ]),
                    ),
                  ]);
                },
              ),
            ),
          ]),
        ),
      );
}
