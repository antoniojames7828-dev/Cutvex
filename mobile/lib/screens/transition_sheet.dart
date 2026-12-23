import 'package:flutter/material.dart';

import '../core/editor_controller.dart';
import '../core/look.dart';
import '../core/project.dart' as p;

const _groups = <String, List<(String, String, IconData)>>{
  'Basic': [
    ('dissolve', 'Dissolve', Icons.opacity_rounded),
    ('fadeBlack', 'Fade black', Icons.brightness_2_rounded),
    ('fadeWhite', 'Fade white', Icons.brightness_7_rounded),
    ('slide', 'Slide', Icons.arrow_back_rounded),
    ('push', 'Push', Icons.keyboard_double_arrow_left_rounded),
    ('wipe', 'Wipe', Icons.border_vertical_rounded),
  ],
  'Camera': [
    ('whipPan', 'Whip pan', Icons.swipe_left_rounded),
    ('zoom', 'Zoom', Icons.zoom_in_map_rounded),
    ('spin', 'Spin', Icons.rotate_right_rounded),
    ('shake', 'Shake', Icons.vibration_rounded),
  ],
  'Glitch': [
    ('glitch', 'Glitch', Icons.broken_image_rounded),
    ('rgbSplit', 'RGB split', Icons.filter_b_and_w_rounded),
  ],
  'Light': [
    ('lightLeak', 'Light leak', Icons.wb_sunny_rounded),
    ('blur', 'Blur', Icons.blur_on_rounded),
  ],
};

/// Drawer for one seam. The preview above keeps repeating the two seconds around it.
class TransitionSheet extends StatefulWidget {
  final EditorController controller;
  final String clipId;
  const TransitionSheet({super.key, required this.controller, required this.clipId});
  @override
  State<TransitionSheet> createState() => _TransitionSheetState();
}

class _TransitionSheetState extends State<TransitionSheet> {
  late double _seconds;
  bool _changedHere = false;

  EditorController get _c => widget.controller;
  p.Clip? get _clip => _c.clip(widget.clipId);

  @override
  void initState() {
    super.initState();
    final us = _clip?.transitionUs ?? 0;
    _seconds = us == 0 ? .5 : us / 1e6;
    WidgetsBinding.instance.addPostFrameCallback((_) => _loop());
  }

  void _loop() {
    final c = _clip;
    if (mounted && c != null) _c.loopSeam(c);
  }

  /// All choices made while the drawer is open become one undo step.
  void _set(String command, Map<String, Object?> params) {
    if (_changedHere) _c.undo();
    final error = _c.edit(command, params);
    _changedHere = error == null;
    if (error != null) toast(context, error, above: 330);
    final c = _clip;
    if (c != null && c.transitionUs > 0) _seconds = c.transitionUs / 1e6;
    setState(() {});
    _loop();
  }

  void _choose(String? type) => type == null
      ? _set('removeTransition', {'clipId': widget.clipId})
      : _set('setTransition', {'clipId': widget.clipId, 'type': type, 'durationSec': _seconds});

  @override
  Widget build(BuildContext context) {
    final now = _clip?.transition;
    return DefaultTabController(
      length: _groups.length,
      initialIndex: _groups.values.toList().indexWhere((g) => g.any((t) => t.$1 == now)).clamp(0, 3),
      child: SizedBox(
        height: 312,
        child: Column(children: [
          Row(children: [
            const Expanded(
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                tabs: [Tab(text: 'Basic'), Tab(text: 'Camera'), Tab(text: 'Glitch'), Tab(text: 'Light')],
              ),
            ),
            IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.check_rounded, semanticLabel: 'Done')),
          ]),
          Expanded(
            child: TabBarView(children: [
              for (final g in _groups.values)
                ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
                  children: [
                    _option(null, 'None', Icons.block_rounded, now),
                    for (final (type, name, icon) in g) _option(type, name, icon, now),
                  ],
                ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(children: [
              const Text('Length'),
              Expanded(
                child: Slider(
                  value: _seconds.clamp(.1, 3),
                  min: .1,
                  max: 3,
                  divisions: 29,
                  onChanged: now == null ? null : (v) => setState(() => _seconds = v),
                  onChangeEnd: (_) => _choose(now),
                ),
              ),
              SizedBox(width: 40, child: Text('${_seconds.toStringAsFixed(1)} s', textAlign: TextAlign.end)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 14),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton(
                onPressed: now == null
                    ? null
                    : () {
                        _set('setTransitionAll', {'type': now, 'durationSec': _seconds});
                        final skipped = _c.result['skipped'] as int? ?? 0;
                        toast(context,
                            skipped == 0 ? 'Used on every seam' : 'Used on every seam except $skipped with very short clips',
                            above: 330);
                      },
                child: const Text('Apply to all'),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _option(String? type, String name, IconData icon, String? now) {
    final on = type == now;
    return Padding(
      padding: const EdgeInsets.only(right: 10),
      child: Semantics(
        button: true,
        selected: on,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _choose(type),
          child: SizedBox(
            width: 72,
            child: Column(children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: Look.black.line,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: on ? Colors.white : Colors.transparent, width: 2.5),
                ),
                child: Icon(icon, color: on ? Colors.white : Look.black.dim),
              ),
              const SizedBox(height: 6),
              Text(name, maxLines: 1, style: TextStyle(fontSize: 11.5, color: on ? Colors.white : Look.black.dim)),
            ]),
          ),
        ),
      ),
    );
  }
}
