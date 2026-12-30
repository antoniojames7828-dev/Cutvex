import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/backup.dart';
import '../core/look.dart';
import '../core/project.dart' show clock, fileSize;
import '../core/server.dart';

/// Projects in the user's own cloud storage, next to those on the phone.
class BackupScreen extends StatefulWidget {
  final AppState state;
  const BackupScreen(this.state, {super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  AppState get _s => widget.state;
  List<CloudProject>? _there;
  int _bytes = 0, _room = 0;
  String? _error, _busy;
  bool _agreed = false;
  double? _done;

  @override
  void initState() {
    super.initState();
    if (_s.studio.isSet) _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final r = await _s.studio.cloud();
      if (!mounted) return;
      if (r['ready'] != true) {
        setState(() => _error = 'The cloud backup is not set up yet. Your server still needs ${(r['missing'] as List).join(', ')}.');
        return;
      }
      setState(() {
        _there = [for (final m in r['projects'] as List) CloudProject((m as Map).cast<String, dynamic>())];
        _bytes = r['bytes'] as int;
        _room = r['room'] as int;
      });
    } on ServerException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _work(String said, Future<void> Function(void Function(String, double?) say) job) async {
    if (_busy != null) return;
    void say(String what, double? done) {
      if (mounted) {
        setState(() {
          _busy = what;
          _done = done;
        });
      }
    }

    say('Starting...', null);
    String result = said;
    try {
      await job(say);
    } on ServerException catch (e) {
      result = e.message;
    } on PlatformException catch (e) {
      result = 'This did not work: ${e.message ?? 'a file could not be read'}.';
    } on FileSystemException {
      result = 'A file of this project could not be read.';
    }
    if (!mounted) return;
    setState(() => _busy = null);
    toast(context, result);
    await _load();
  }

  Future<void> _send(Draft d) async {
    if (!_agreed) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Copy this project to your cloud?'),
          content: const Text('The project with all its videos, photos and sounds is sent to the storage that is connected to your server. '
              'Use Wi-Fi: this can be a lot of data. You can delete it there at any time.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Send it')),
          ],
        ),
      );
      if (ok != true) return;
      _agreed = true;
    }
    await _work('Saved in the cloud', (say) => Backup(_s).save(d, say));
  }

  Future<void> _delete(CloudProject p) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this backup?'),
        content: const Text('Only the copy in the cloud is deleted. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) await _work('Deleted from the cloud', (_) => _s.studio.cloudDelete(p.id));
  }

  static String _day(DateTime? t) => t == null ? '' : '${t.year}-${'${t.month}'.padLeft(2, '0')}-${'${t.day}'.padLeft(2, '0')}';

  Widget _row(Look k, {required Widget lead, required String title, required String about, required List<Widget> act}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Container(width: 52, height: 64, clipBehavior: Clip.antiAlias, decoration: BoxDecoration(color: k.card, borderRadius: BorderRadius.circular(10)), child: lead),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: FontWeight.w600, color: k.text)),
              Text(about, style: TextStyle(fontSize: 12.5, color: k.dim)),
            ]),
          ),
          ...act,
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final k = Look.of(_s.white), free = _busy == null && _there != null, there = {for (final p in _there ?? const <CloudProject>[]) p.id: p};
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 18, bottom: 4), child: Text(t, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: k.text)));
    return PopScope(
      canPop: _busy == null,
      onPopInvokedWithResult: (gone, _) {
        if (!gone) toast(context, 'Please wait until the files have arrived');
      },
      child: Scaffold(
        backgroundColor: k.bg,
        body: SafeArea(
          child: Column(children: [
            Row(children: [
              IconButton(onPressed: _busy == null ? () => Navigator.pop(context) : null, icon: Icon(Icons.arrow_back_rounded, color: k.text, semanticLabel: 'Back to projects')),
              Expanded(child: Text('Cloud backup', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: k.text))),
            ]),
            if (_busy != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  LinearProgressIndicator(value: _done, minHeight: 6, borderRadius: BorderRadius.circular(3), backgroundColor: k.line),
                  const SizedBox(height: 6),
                  Text(_busy!, style: TextStyle(color: k.dim)),
                ]),
              ),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 4, 16, 24), children: [
                if (!_s.studio.isSet)
                  Text('Connect your server first: open any project, tap AI, then the gear. The backup uses the storage that is connected to it.', style: TextStyle(color: k.dim))
                else if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: k.dim)),
                  Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _load, child: const Text('Try again'))),
                ] else if (_there == null)
                  Text('Asking your server. A sleeping one needs about a minute...', style: TextStyle(color: k.dim))
                else ...[
                  Text('${fileSize(_bytes)} of ${fileSize(_room)} used. Projects on this phone stay here as well.', style: TextStyle(color: k.dim)),
                  head('On this phone'),
                  if (_s.drafts.isEmpty) Text('No projects yet.', style: TextStyle(color: k.dim)),
                  for (final d in _s.drafts)
                    _row(k,
                        lead: File(d.coverPath).existsSync() ? Image.file(File(d.coverPath), fit: BoxFit.cover, cacheWidth: 160) : Icon(Icons.movie_outlined, color: k.dim),
                        title: 'Project, ${clock(d.project.durationUs)}',
                        about: there[d.id]?.edited == null ? 'Not in the cloud' : there[d.id]!.edited!.isBefore(d.edited) ? 'Changed since the backup' : 'Saved in the cloud',
                        act: [TextButton(onPressed: free ? () => _send(d) : null, child: Text(there[d.id] == null ? 'Back up' : 'Update'))]),
                  head('In the cloud'),
                  if (_there!.isEmpty) Text('Nothing yet.', style: TextStyle(color: k.dim)),
                  for (final p in _there!)
                    _row(k, lead: Icon(Icons.cloud_done_outlined, color: k.dim), title: p.title, about: '${_day(p.edited)}  ${fileSize(p.bytes)}', act: [
                      TextButton(onPressed: free ? () => _work('It is on your phone again, as a new project', (say) => Backup(_s).restore(p, say)) : null, child: const Text('Restore')),
                      IconButton(onPressed: free ? () => _delete(p) : null, icon: Icon(Icons.delete_outline_rounded, size: 20, color: k.dim, semanticLabel: 'Delete backup')),
                    ]),
                ],
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
