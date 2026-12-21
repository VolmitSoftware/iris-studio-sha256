import 'dart:convert';

import 'package:iris_studio/surface.dart';
import 'package:jaspr/client.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:web/web.dart' as web;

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
          (event.currentTarget as web.Element).setPointerCapture(
            event.pointerId,
          );
          startX = event.clientX.toDouble();
          startY = event.clientY.toDouble();
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          if (startX != null && s.resize != null) {
            s.resize!(event.clientX - startX!);
            startX = event.clientX.toDouble();
          } else {
            s.hover?.call(event.offsetX.toDouble(), event.offsetY.toDouble());
          }
        },
        'pointercancel': (_) {
          startX = null;
          startY = null;
        },
        'pointerup': (e) {
          if (startX == null) return;
          final event = e as web.PointerEvent;
          final dx = event.clientX - startX!, dy = event.clientY - startY!;
          startX = null;
          startY = null;
          if (dx.abs() + dy.abs() < 4) {
            s.pick?.call(event.offsetX.toDouble(), event.offsetY.toDouble());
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
