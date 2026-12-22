// Real stdio client and bundled engine, isolated from the active editor.
import 'dart:async';
import 'dart:io';

import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

import 'lib/engine.dart';
import 'lib/mcp_port.dart';

Future<void> main(List<String> args) async {
  final dir = await Directory.systemTemp.createTemp('studio-test-');
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final schemas = Schemas(
    File('../app/lib/assets/schemas.zip').readAsBytesSync(),
    File('../app/lib/assets/registry.zip').readAsBytesSync(),
  );
  final inspector = PackInspector(schemas);
  final atlas = await repositoryAtlas('..');
  var pack = Pack.unzip(File(args.first).readAsBytesSync());
  final port = DesktopAgentPort(dir, engine, () => []);
  final agent = AgentDraft(
    atlas: atlas,
    schemas: schemas,
    noise: NoiseAtlas(File('../app/lib/assets/noise.zip').readAsBytesSync()),
    current: () => pack,
    index: () => inspector.index(pack),
    selection: () => <String, dynamic>{'seed': 1337},
    edit: (before, after) async {
      if (pack != before) throw StateError('Wrong draft');
      pack = after;
      return null;
    },
    reveal: (_, _) {},
  );
  try {
    port.start(agent);
    final proc = await Process.start(
      args[1],
      args.skip(2).toList(),
      environment: {
        'IRIS_STUDIO_SUPPORT': dir.path,
        'IRIS_STUDIO_MCP': File('../build/iris-studio-mcp').absolute.path,
      },
    );
    await Future.wait([
      stdout.addStream(proc.stdout),
      stderr.addStream(proc.stderr),
    ]);
    exitCode = await proc.exitCode;
  } finally {
    port.stop();
    await engine.close();
    await dir.delete(recursive: true);
  }
}
