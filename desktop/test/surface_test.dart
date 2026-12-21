import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';

void main() {
  testWidgets('curve drag keeps its local origin across redraws', (
    tester,
  ) async {
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final starts = <Offset>[], updates = <Offset>[], taps = <Offset>[];
    final ends = <bool>[];
    Future<void> draw() => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: desktopSurface(
            Surface(
              bytes,
              200,
              100,
              'taper',
              pick: (x, y) => taps.add(Offset(x, y)),
              dragStart: (x, y) => starts.add(Offset(x, y)),
              dragUpdate: (x, y) => updates.add(Offset(x, y)),
              dragEnd: ends.add,
            ),
          ),
        ),
      ),
    );
    await draw();
    final origin = tester.getTopLeft(find.byType(Image));
    const point = Offset(50, 25);
    final drag = await tester.startGesture(origin + point);
    await drag.moveBy(const Offset(52, 10));
    await draw();
    await drag.moveBy(const Offset(10, 10));
    await drag.up();
    expect(starts, [point]);
    expect(updates.last, const Offset(112, 45));
    expect(ends, [false]);
    expect(taps, isEmpty);
    final second = await tester.startGesture(origin + point);
    await second.moveBy(const Offset(60, 0));
    await second.cancel();
    expect(ends, [false, true]);
    await tester.tapAt(origin + point);
    expect(taps, [point]);
  });
}
