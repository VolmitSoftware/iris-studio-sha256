import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/surface.dart';

Widget desktopSurface(Surface surface) {
  if (surface.resize case final resize?) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => resize(d.delta.dx),
      ),
    );
  }
  Offset start = Offset.zero;
  return MouseRegion(
    cursor: SystemMouseCursors.precise,
    onHover: (event) =>
        surface.hover?.call(event.localPosition.dx, event.localPosition.dy),
    child: Listener(
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          surface.wheel?.call(event.scrollDelta.dy);
        }
      },
      child: GestureDetector(
        onTapUp: (d) =>
            surface.pick?.call(d.localPosition.dx, d.localPosition.dy),
        onPanStart: (details) => start = details.localPosition,
        onPanEnd: (details) {
          final end = details.localPosition - start;
          surface.drag?.call(end.dx, end.dy);
        },
        child: Image.memory(
          surface.image!,
          semanticLabel: surface.label,
          width: surface.width,
          height: surface.height,
          fit: BoxFit.cover,
          filterQuality: FilterQuality.none,
          gaplessPlayback: true,
        ),
      ),
    ),
  );
}
