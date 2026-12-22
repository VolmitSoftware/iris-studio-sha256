import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart' show RenderEditable;
import 'package:arcane_ui/arcane_ui.dart' as a;
import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:iris_studio/studio_theme.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio_desktop/surface.dart';
import 'package:image/image.dart' as image;

void main() {
  testWidgets('MCP captures only the visible preview, including field overlays', (tester) async {
    final slots = nativeSlots()
      ..registerLayout(previewCanvasSlot, (canvas, render) =>
          NativePreviewCanvas(canvas.label, child: render(canvas.child)));
    await tester.pumpWidget(ArcaneApp(slots: slots, child: a.Center(
      child: a.Stack(children: [
        previewCanvas('Noise samples', a.Container(width: 90, height: 60,
          color: const a.Color(0xff112233), child: a.Center(
            child: a.Container(width: 8, height: 8, color: const a.Color(0xff5599ff))))),
        a.Positioned.fill(child: a.Container(color: const a.Color(0xffff0000))),
      ]),
    )));
    await tester.pump();
    final capture = terrainCaptures().single;
    expect(capture.name, 'Noise samples');
    image.Image? frame;
    capture.png().then((bytes) => frame = image.decodePng(bytes));
    for (int i = 0; i < 30 && frame == null; i++) {
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(frame, isNotNull);
    expect(frame!.width, 90 * tester.view.devicePixelRatio);
    expect(frame!.height, 60 * tester.view.devicePixelRatio);
    expect(frame!.getPixel(0, 0).r, 0x11);
    expect(frame!.getPixel(frame!.width ~/ 2, frame!.height ~/ 2).b, 0xff);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(terrainCaptures(), isEmpty);
    final closed = expectLater(capture.png(), throwsFormatException);
    await tester.pump();
    await closed;
  });
  testWidgets('Studio text stays centered inside one 28 pixel frame', (tester) async {
    await tester.pumpWidget(ArcaneApp(child:a.ArcaneThemeProvider(
      theme:studioTheme,
      child:a.Center(child:a.Container(width:316,height:28,
        padding:const a.EdgeInsets.symmetric(horizontal:7),
        alignment:a.Alignment.centerLeft,
        decoration:a.BoxDecoration(border:a.Border.all(color:const a.Color(0xff4e5157))),
        child:a.SizedBox(width:double.infinity, child:a.TextInput(
          size:a.ComponentSize.sm,name:'name',placeholder:'name',
          value:'Baobab Grove',borderless:true,onChanged:(_){},
        )))),
    )));
    final field = find.byType(EditableText);
    final mouse = await tester.createGesture(kind:PointerDeviceKind.mouse);
    await mouse.addPointer();
    final middle = tester.getCenter(find.byType(ArcaneApp));
    for (final action in ['rest','hover','focus']) {
      if(action=='hover') await mouse.moveTo(middle);
      if(action=='focus') await tester.tap(field);
      await tester.pumpAndSettle();
      final editable = tester.state<EditableTextState>(field).renderEditable;
      final caret = editable.getLocalRectForCaret(const TextPosition(offset:0));
      final center = editable.localToGlobal(caret.center);
      expect(center.dy,closeTo(middle.dy,1.5),reason:action);
      expect(editable, isA<RenderEditable>());
    }
    await mouse.removePointer();
  });

  testWidgets('middle click closes a tab, mouse side buttons navigate', (tester) async {
    final actions = <String>[];
    final data = EditorTabSurface(const a.SizedBox.shrink(),
      ()=>actions.add('close'),(_){});
    await tester.pumpWidget(nativeMouseNavigation(actions.add,
      nativeEditorTab(data,GestureDetector(behavior:HitTestBehavior.opaque,
        onTap:()=>actions.add('select'),child:const SizedBox.expand()))));
    for(final button in [kMiddleMouseButton,kBackMouseButton,kForwardMouseButton,kPrimaryButton]){
      final mouse = await tester.startGesture(const Offset(28,10),
          kind:PointerDeviceKind.mouse,buttons:button);
      await mouse.up();
      await tester.pump();
    }
    expect(actions,['close','MOUSEBACK','MOUSEFORWARD','select']);
  });
  testWidgets('True and False select one value and Space toggles the switch', (tester) async {
    bool value = false;
    final writes = <bool>[];
    await tester.pumpWidget(WidgetsApp(
      color: const Color(0xff000000),
      builder: (_, _) => Center(child: StatefulBuilder(builder: (_,setState) =>
        NativeSwitch(StudioSwitch('fullbright',value,(next) => setState(() {
          writes.add(next);
          value = next;
        }), true)))),
    ));
    for (final side in ['True','True','False']) {
      await tester.tap(find.text(side));
      await tester.pump();
    }
    expect(writes,[true,false]);
    expect(tester.widget<FocusableActionDetector>(find.byType(FocusableActionDetector)).focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(writes,[true,false,true]);
  });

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
