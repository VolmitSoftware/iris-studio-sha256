import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/agent_port.dart';
import 'package:iris_studio/atlas.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio_desktop/engine.dart';
import 'package:iris_studio_desktop/mcp_port.dart';
import 'package:iris_studio_desktop/mcp_workspace.dart';

class _Atlas implements Atlas {
  @override
  List<String> get blocks => ['stone'];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final schemas = Schemas(
    File('../app/lib/assets/schemas.zip').readAsBytesSync(),
  );
  final inspector = PackInspector(schemas);
  final initial =
      (Creation(Foundation.blank)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  final engine = Engine('missing');
  late Pack pack;
  final png = Pixels(16, 16).png();
  AgentDraft grant(bool edit) => AgentDraft(
    atlas: _Atlas(),
    schemas: schemas,
    noise: NoiseAtlas(null),
    current: () => pack,
    index: () => inspector.index(pack),
    selection: () => {'seed': 42},
    reveal: (_, _) {},
    edit: edit
        ? (before, after) async {
            expect(before, same(pack));
            pack = after;
            return null;
          }
        : null,
  );
  McpWorkspace workspace(bool edit) => McpWorkspace(
    grant(edit),
    engine,
    () => [(name: 'preview', png: () async => png)],
  );
  setUp(() {
    pack = initial;
  });

  test('agent transaction updates linked files atomically and refuses stale or read-only writes', () async {
    final m = workspace(true), read = workspace(false);
    final biome = pack.files.keys.firstWhere((p) => p.startsWith('biomes/'));
    final target = inspector.index(pack).usedBy[biome]!.first.from;
    final rev = m.revision(pack);
    final args = <String, dynamic>{
      'revision': rev,
      'changes': [
        {'op': 'rename', 'path': biome, 'to': 'biomes/renamed.json'},
        {
          'op': 'add',
          'path': 'biomes/renamed.json',
          'pointer': '/name',
          'value': 'New name',
        },
      ],
    };
    expect(
      (await m.call('iris_edit', {...args, 'dryRun': true}))['applied'],
      false,
    );
    expect(pack, same(initial));
    await expectLater(
      read.call('iris_edit', {...args, 'revision': read.revision(pack)}),
      throwsFormatException,
    );
    await expectLater(
      read.call('iris_open', {'path': biome}),
      throwsFormatException,
    );
    await expectLater(
      m.call('iris_read', {'path': 'service-account.json'}),
      throwsFormatException,
    );
    await expectLater(
      m.call('iris_edit', {
        'revision': rev,
        'changes': [
          {'op': 'delete', 'path': biome},
        ],
      }),
      throwsFormatException,
    );
    expect(pack, same(initial));
    final changed = await m.call('iris_edit', args);
    expect(changed['changed'], contains(target));
    expect(pack.read('biomes/renamed.json')['name'], 'New name');
    expect(jsonEncode(pack.read(target)), contains('renamed'));
    await expectLater(m.call('iris_edit', args), throwsFormatException);
    await m.call('iris_undo', {'revision': changed['revision']});
    expect(pack, same(initial));
    await m.call('iris_redo', {'revision': m.revision(pack)});
    expect(pack.read('biomes/renamed.json')['name'], 'New name');
  });

  test('rollback, pointers, images and visible canvas capture', () async {
    final m = workspace(true);
    final changes = [
      {'op': 'create', 'path': 'images/test.png', 'value': base64Encode(png)},
      {
        'op': 'add',
        'path': pack.dimension,
        'pointer': '/a~1b~0c',
        'value': [5],
      },
      {
        'op': 'add',
        'path': pack.dimension,
        'pointer': '/a~1b~0c/-',
        'value': 8,
      },
    ];
    await expectLater(
      m.call('iris_edit', {
        'revision': m.revision(pack),
        'changes': [
          ...changes,
          {'op': 'remove', 'path': pack.dimension, 'pointer': '/missing'},
        ],
      }),
      throwsFormatException,
    );
    expect(pack, same(initial));
    await m.call('iris_edit', {
      'revision': m.revision(pack),
      'changes': changes,
    });
    expect(
      (await m.call('iris_read', {
        'path': pack.dimension,
        'pointer': '/a~1b~0c/1',
      }))['value'],
      8,
    );
    expect(
      (await m.call('iris_read', {'path': 'images/test.png'}))['png'],
      base64Encode(png),
    );
    expect((await m.call('iris_viewport', {}))['png'], base64Encode(png));
  });

  test(
    'the desktop grants only the active draft, and revocation removes requests',
    () async {
      final temp = Directory.systemTemp.createTempSync();
      final port = DesktopAgentPort(temp, engine, () => []);
      addTearDown(() {
        port.stop();
        temp.deleteSync(recursive: true);
      });
      port.start(grant(false));
      final dir = Directory('${temp.path}/${port.marker.readAsStringSync()}');
      final id = '0' * 32;
      final request = File('${dir.path}/call-$id');
      final result = File('${dir.path}/result-$id');
      request.writeAsStringSync(
        jsonEncode({
          'tool': 'iris_project',
          'arguments': {},
          'expires': DateTime.now().millisecondsSinceEpoch + 5000,
        }),
      );
      for (int i = 0; i < 80 && !result.existsSync(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(jsonDecode(result.readAsStringSync())['data']['editing'], isFalse);
      port.start(grant(true));
      expect(dir.existsSync(), isFalse);
      expect(port.editing, isTrue);
      port.stop();
      expect(temp.listSync(), isEmpty);
    },
  );
}
