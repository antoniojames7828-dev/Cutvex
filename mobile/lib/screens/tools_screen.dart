import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/features.dart';
import '../core/look.dart';
import '../core/speed.dart';

/// The list of all 100 tools, with an honest word on each.
class ToolsScreen extends StatelessWidget {
  /// What the last visit to the editor measured.
  final File speed;
  const ToolsScreen(this.speed, {super.key});

  void _report(BuildContext context) {
    final text = Speed.told(speed);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Speed on this phone'),
        content: SingleChildScrollView(
          child: Text(text ?? 'Nothing was measured yet. Open a project, play it, scroll the timeline, trim a clip, then close the project and come back here.',
              style: const TextStyle(fontSize: 12.5, height: 1.4)),
        ),
        actions: [
          if (text != null)
            FilledButton(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: text));
                  Navigator.pop(context);
                },
                child: const Text('Copy')),
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: Colors.black,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close_rounded, semanticLabel: 'Close list')),
              const Expanded(child: Text('All 100 tools', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
              TextButton(onPressed: () => _report(context), child: const Text('Speed report')),
              const SizedBox(width: 6),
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
                    FeatureState.server => ('Coming soon', kBlue),
                    FeatureState.planned => ('Not built yet', Look.black.dim),
                  };
                  return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (i == 0 || kFeatures[i - 1].group != f.group)
                      Padding(padding: const EdgeInsets.only(top: 18, bottom: 6), child: Text(f.group, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 34, child: Text('${f.id}', style: TextStyle(color: Look.black.dim))),
                        Expanded(child: Text(f.name.replaceFirst(RegExp(r' \(Cloudflare.*\)$'), ''))),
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
