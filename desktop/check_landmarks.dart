import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/distribution.dart';
import 'package:iris_studio/landscapes.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';

import 'lib/engine.dart';

/// Verify the complete catalog with Iris, including the compiled copy.
Future<void> main() async {
  final catalog = LandscapeCatalog(
    File('../app/lib/assets/landscapes.zip').readAsBytesSync(),
  );
  final draft = Creation(Foundation.blank, catalog: catalog)
    ..name = 'Landmark survey'
    ..key = 'landmark-survey'
    ..spacing = 14
    ..landmarks.addAll(catalog.landmarks.keys);
  final pack = draft.build();
  final inspector = PackInspector(
    Schemas(File('../app/lib/assets/schemas.zip').readAsBytesSync()),
  );
  final index = inspector.index(pack);
  if (index.exportErrors.isNotEmpty) {
    throw StateError(index.exportErrors.join('\n'));
  }
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  try {
    final result = await engine.prepareExport(
      distributionFiles(index),
      const ExportRequest(ExportKind.package),
    );
    if (result.errors.isNotEmpty) throw StateError(result.errors.join('\n'));
    final reopened = Pack.unzip(result.product!);
    for (final item in catalog.landmarks.values) {
      final file = 'structures/${item.id}.json';
      final data = await engine.assemble(reopened, 1337, file, 73);
      if (!data['replay']['outcome'].startsWith('COMPLETE') ||
          data['transforms'].length != 1) {
        throw StateError('${item.name}: ${data["diagnostics"]}');
      }
      stdout.writeln('Assembled ${item.name} from the compiled pack.');
    }
    final chunk = await engine.generate(reopened, 1337, 0, 0);
    stdout.writeln('Generated ${chunk.height} levels.');
    File('../build/${pack.key}.iris').writeAsBytesSync(result.product!);
    File('../build/${pack.key}.zip').writeAsBytesSync(pack.zip());
  } finally {
    await engine.close();
  }
}
