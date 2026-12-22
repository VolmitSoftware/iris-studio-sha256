import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/host.dart';
import 'package:iris_studio/live_noise.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/schema.dart';
import 'package:iris_studio/studio.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

class _Host extends StudioHost implements StandaloneNoiseWorker {
  final jobs = <Completer<Float32List>>[];
  int cancellations = 0;
  @override
  bool get hasEngine => true;
  @override
  NoiseWorker createNoiseWorker() => this;
  @override
  void cancel() => cancellations++;
  @override
  Future<String?> read(String key) async => null;
  @override
  Future<Float32List> sampleField(
    Pack pack,
    int seed,
    NoiseRequest grid, {
    Report? report,
  }) {
    expect(grid.size, 512);
    expect(pack.files.keys, [grid.path]);
    final job = Completer<Float32List>();
    jobs.add(job);
    return job.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  testWidgets(
    'a visible generator refines once, resamples edits and stops when closed',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1550, 1100);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final host = _Host();
      final atlas = (await tester.runAsync(() => repositoryAtlas('..')))!;
      final schemas = Schemas(
        File('../app/lib/assets/schemas.zip').readAsBytesSync(),
      );
      final pack =
          (Creation(Foundation.overworld)
                ..key = 'test'
                ..name = 'Test')
              .build();
      final slots = nativeSlots()
        ..register(surfaceSlot, desktopSurface)
        ..register(terrainSlot, NativeTerrain.new);
      await tester.pumpWidget(
        ArcaneApp(
          slots: slots,
          child: Studio(
            atlas,
            schemas,
            host,
            initialPack: pack,
            noise: File('../app/lib/assets/noise.zip').readAsBytesSync(),
          ),
        ),
      );
      Future<void> settle() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      Finder text(String value) => find.text(value, findRichText: true);
      host.onKey!('N', false, false);
      await settle();
      expect(host.jobs, hasLength(1));
      expect(text('Sample with Iris'), findsNothing);
      expect(text('Sketch · Sampling with Iris…'), findsOneWidget);
      host.jobs.single.complete(
        Float32List(512 * 512)..fillRange(0, 512 * 512, .875),
      );
      await settle();
      expect(text('Mean 0.8750'), findsOneWidget);
      await tester.tap(text('Output'));
      await settle();
      expect(host.jobs, hasLength(1));
      await tester.tap(text('Dunes'));
      await settle();
      expect(host.jobs, hasLength(2));
      host.onKey!('F5', false, false);
      await settle();
      expect(host.cancellations, 1);
      host.jobs.last.complete(Float32List(512 * 512));
      await settle();
      expect(text('Mean 0.0000'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await settle();
    },
  );
}
