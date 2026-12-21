import 'dart:convert';
import 'dart:js_interop';

import 'package:iris_studio/surface.dart';
import 'package:jaspr/client.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:web/web.dart' as web;

// Pointer events may carry fractional CSS pixels (for example on a scaled
// canvas). Reading those coordinates through integer getters fails in JS.
extension type _Coordinates(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
  external double get offsetX;
  external double get offsetY;
}

final _sources = Expando<String>();

class BrowserSurface extends StatefulComponent {
  final Surface surface;
  const BrowserSurface(this.surface);
  @override
  State<BrowserSurface> createState() => _SurfaceState();
}

class _SurfaceState extends State<BrowserSurface> {
  double? startX, startY;
  @override
  Component build(BuildContext context) {
    final s = component.surface;
    final image = s.image;
    return Component.element(
      tag: 'div',
      attributes: {
        'aria-label': s.label,
        'role': image == null ? 'separator' : 'img',
      },
      styles: dom.Styles(
        raw: {
          'width': '${s.width}px',
          'height': image == null ? '100%' : '${s.height}px',
          'touch-action': 'none',
          'cursor': image == null ? 'col-resize' : 'crosshair',
          'background-size': 'cover',
          'background-position': 'center',
          if (image != null)
            'background-image':
                'url("${_sources[image] ??= "data:image/png;base64,${base64Encode(image)}"}")',
        },
      ),
      events: {
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          final point = _Coordinates(event);
          (event.currentTarget as web.Element).setPointerCapture(
            event.pointerId,
          );
          startX = point.clientX;
          startY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          final point = _Coordinates(event);
          if (startX != null && s.resize != null) {
            s.resize!(point.clientX - startX!);
            startX = point.clientX;
          } else {
            s.hover?.call(point.offsetX, point.offsetY);
          }
        },
        'pointercancel': (_) {
          startX = null;
          startY = null;
        },
        'pointerup': (e) {
          if (startX == null) return;
          final event = e as web.PointerEvent;
          final point = _Coordinates(event);
          final dx = point.clientX - startX!, dy = point.clientY - startY!;
          startX = null;
          startY = null;
          if (dx.abs() + dy.abs() < 4) {
            s.pick?.call(point.offsetX, point.offsetY);
          } else {
            s.drag?.call(dx, dy);
          }
        },
        'wheel': (e) {
          if (s.wheel == null) return;
          e.preventDefault();
          s.wheel?.call((e as web.WheelEvent).deltaY);
        },
      },
    );
  }
}
