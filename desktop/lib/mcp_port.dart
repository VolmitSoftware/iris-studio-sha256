import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/atlas.dart';

import 'engine.dart';
import 'mcp_workspace.dart';

/// Local IPC for the stdio executable. Each grant owns a private temporary
/// directory (0700 on Unix). Only a random request ID crosses the directory
/// boundary. No listener, remote endpoints or shell commands.
class DesktopAgentPort implements AgentPort {
  final Directory support;
  final Engine shared;
  final List<ViewCapture> Function() views;
  DesktopAgentPort(this.support, this.shared, this.views);
  Directory? _directory;
  McpWorkspace? _workspace;
  Timer? _watch;
  bool _working = false;
  @override
  bool get active => _directory != null;
  @override
  bool get editing => _workspace?.draft.edit != null;
  @override
  String get status => !active
      ? 'Off'
      : editing
      ? 'Edit draft'
      : 'Read only';
  File get marker => File('${support.path}/iris-mcp-active');
  @override
  String get command {
    final folder = File(Platform.resolvedExecutable).parent;
    final name = Platform.isWindows ? 'iris-studio-mcp.exe' : 'iris-studio-mcp';
    final local = File('${folder.path}/$name');
    if (local.existsSync()) return local.path;
    for (var p = folder; p.parent.path != p.path; p = p.parent) {
      if (p.path.endsWith('/desktop') || p.path.endsWith(r'\desktop')) {
        return '${p.parent.path}/build/$name';
      }
    }
    return local.path;
  }

  @override
  void start(AgentDraft draft) {
    stop();
    support.createSync(recursive: true);
    final dir = _directory = support.createTempSync('iris-mcp-');
    _workspace = McpWorkspace(
      draft,
      Engine(shared.home, sharedInputs: shared.inputs),
      views,
    );
    final temp = File('${dir.path}/active')
      ..writeAsStringSync(dir.uri.pathSegments.where((s) => s.isNotEmpty).last);
    temp.renameSync(marker.path);
    _watch = Timer.periodic(
      const Duration(milliseconds: 130),
      (_) => _scan(dir),
    );
  }

  @override
  void stop() {
    _watch?.cancel();
    final dir = _directory;
    _directory = null;
    _workspace?.engine.cancel();
    _workspace = null;
    if (dir == null) return;
    try {
      if (marker.existsSync() &&
          dir.uri.pathSegments.where((s) => s.isNotEmpty).last ==
              marker.readAsStringSync()) {
        marker.deleteSync();
      }
    } on FileSystemException {
      /* Already closed. */
    }
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException {
      /* Exiting. */
    }
  }

  static final _call = RegExp(r'^call-[a-f0-9]{32}$');
  Future<void> _scan(Directory dir) async {
    if (_working || dir != _directory) return;
    _working = true;
    try {
      await for (final file in dir.list(followLinks: false)) {
        if (dir != _directory) return;
        final name = file.uri.pathSegments.last;
        if (file is! File) continue;
        if ((name.startsWith('result-') ||
                name.startsWith('write-') ||
                name.startsWith('pending-')) &&
            DateTime.now().difference(await file.lastModified()).inMinutes >
                1) {
          await file.delete();
        }
        if (!_call.hasMatch(name)) continue;
        if (dir != _directory) return;
        final workspace = _workspace!;
        Json answer;
        try {
          if (await file.length() > 32 << 20) {
            throw const FormatException('Request exceeds 32 MiB.');
          }
          final request = jsonDecode(await file.readAsString()) as Json;
          if (dir != _directory || !await file.exists()) return;
          if (DateTime.now().millisecondsSinceEpoch > request['expires']) {
            await file.delete();
            continue;
          }
          if (dir != _directory) return;
          answer = {
            'data': await workspace.call(request['tool'], request['arguments']),
          };
        } on FormatException catch (e) {
          answer = {'error': e.message};
        } on StateError catch (e) {
          answer = {'error': e.message};
        } catch (_) {
          answer = {
            'error': 'Cannot complete this operation. Check the resource, arguments and engine availability.',
          };
        }
        if (_directory != dir || !await file.exists()) continue;
        // Consume exactly once, even if a client exits during response delivery.
        await file.delete();
        final temp = File('${dir.path}/pending-${name.substring(5)}');
        String encoded;
        try {
          encoded = jsonEncode(answer);
        } on JsonUnsupportedObjectError {
          encoded = jsonEncode({
            'error':
                'Result cannot be encoded. Read the current draft revision.',
          });
        }
        if (_directory != dir) return;
        await temp.writeAsString(encoded);
        await temp.rename('${dir.path}/result-${name.substring(5)}');
        break;
      }
    } on FileSystemException {
      /* Tool was cancelled or grant revoked. */
    } finally {
      _working = false;
    }
  }
}
