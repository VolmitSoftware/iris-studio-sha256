import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/water.dart';

import 'lib/engine.dart';

Future<void> main(List<String> args) async {
  final engine = Engine(File('../build/engine-path').readAsStringSync().trim());
  final start =
      (Creation(Foundation.overworld)
            ..name = 'Rain garden'
            ..key = 'rain-garden'
            ..caves = true)
          .build();
  final clock = Stopwatch()..start();
  void report(String message, [double? fraction]) {
    if (fraction == null) stdout.writeln('${clock.elapsed} $message');
  }

  try {
    for (final e in [
      if (args.isEmpty) ...waterTemplates.keys,
      'All water features',
    ]) {
      final dim = start.read(start.dimension);
      final h = <String, dynamic>{};
      if (e == 'All water features') {
        for (final t in waterTemplates.keys) {
          applyWaterTemplate(h, t);
        }
        h['fluids'] = [
          waterFluid('water', 'water'),
          waterFluid('lava', 'lava', 'crust'),
          waterFluid('crust', 'obsidian'),
        ];
        h['underground']['cavePools']['deepFluid'] = 'lava';
        h['underground']['cavePools']['deepFluidMaxY'] = -40;
        h['underground']['caveSprings'] = {'enabled': true, 'fluid': 'water'};
        h['ponds']['decorators'] = waterPlants.values.toList();
        h['climate']['dryness'] = .35;
        dim['hydrologyPolicy'] = {
          ...waterPolicies['Wetlands']!,
          'shoreBiomes': ['starter'],
          'shoreBiomeWidth': 4,
        };
      } else {
        applyWaterTemplate(h, e);
      }
      if (waterIssues(h).isNotEmpty) throw StateError('Invalid preset $e');
      dim['hydrology'] = h;
      final pack = start.write(start.dimension, dim);
      report(e);
      final chunk = await engine.generate(pack, 1337, 0, 0, report: report);
      if (chunk.height != 384) throw StateError('Failed to generate terrain');
      if (e != 'All water features') continue;
      File('../build/water.zip').writeAsBytesSync(pack.zip());
      for (final step in [2.0, 4.0]) {
        final result = await engine.map(
          pack,
          1337,
          MapRequest('RIVER', size: 256, scale: step, borders: false),
          report: report,
        );
        report(
          '$step  complete=${result.complete}   ${result.shares.map((s) => "${s.subject.name} ${s.fraction.toStringAsFixed(4)}").join(", ")}',
        );
        File('../build/rain-$step.png').writeAsBytesSync(result.image);
        if (result.subjects.length != 12 ||
            result.shares.isEmpty ||
            !result.complete) {
          throw StateError('Missing water labels or incomplete water plans');
        }
      }
    }
  } finally {
    await engine.close();
  }
}
