import 'dart:convert';
import 'dart:math' as math;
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

class BrowserTerrain extends StatefulComponent {
  final TerrainFrame data;
  const BrowserTerrain(this.data);
  @override
  State<BrowserTerrain> createState() => _BrowserTerrainState();
}

class _BrowserTerrainState extends State<BrowserTerrain> {
  final _viewport = GlobalNodeKey<web.HTMLDivElement>();
  // Jaspr reconciles element attributes before animation callbacks. Keep the
  // backing store private so a resize and its first paint are atomic.
  final canvas = web.HTMLCanvasElement()
    ..style.cssText =
        'display:block;width:100%;height:100%;object-fit:contain;'
        'transform-origin:0 0;will-change:transform;';
  Object? _shown;
  int? _request;
  Object? _camera;
  double scale = 1, dx = 0, dy = 0, lastX = 0, lastY = 0;
  int? pointer;
  String get transform => 'translate3d(${dx}px, ${dy}px, 0) scale($scale)';

  // Only move the composited canvas. Wheel and drag events never invalidate
  // the terrain, allocate a new frame or trigger a Jaspr rebuild.
  void move() {
    canvas.style.transform = transform;
  }

  void wheel(web.Event e) {
    final event = e as web.WheelEvent;
    e.preventDefault();
    final box = (e.currentTarget as web.Element).getBoundingClientRect();
    final point = _Coordinates(e);
    final unit = switch (event.deltaMode) {
      1 => 16,
      2 => box.height,
      _ => 1,
    };
    final next = (scale * math.exp(-event.deltaY * unit / 350)).clamp(.5, 12.0);
    final change = next / scale;
    dx += (point.clientX - box.left - dx) * (1 - change);
    dy += (point.clientY - box.top - dy) * (1 - change);
    scale = next;
    move();
    component.data.zoom(scale);
  }

  @override
  void dispose() {
    if (_request case final id?) web.window.cancelAnimationFrame(id);
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final view = component.data;
    if (_camera != view.camera) {
      _camera = view.camera;
      dx = dy = 0;
      scale = 1;
      pointer = null;
      move();
    }
    if (view.frame != _shown) {
      _request ??= web.window.requestAnimationFrame(
        ((num _) {
          _request = null;
          final viewport = _viewport.currentNode;
          if (viewport == null) return;
          if (canvas.parentNode != viewport) viewport.appendChild(canvas);
          final frame = component.data.frame;
          final context =
              canvas.getContext('2d') as web.CanvasRenderingContext2D;
          if (canvas.width != frame.width) canvas.width = frame.width;
          if (canvas.height != frame.height) canvas.height = frame.height;
          final data = context.createImageData(frame.width.toJS, frame.height);
          data.data.toDart.setAll(0, frame.rgba.buffer.asUint8List());
          context.putImageData(data, 0, 0);
          _shown = frame;
        }).toJS,
      );
    }
    return Component.element(
      tag: 'div',
      styles: dom.Styles(
        raw: {
          'height': '${view.height}px',
          'width': '100%',
          'overflow': 'hidden',
          'cursor': 'grab',
          'touch-action': 'none',
          'user-select': 'none',
        },
      ),
      events: {
        'wheel': wheel,
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          if (!event.isPrimary || event.button != 0) return;
          pointer = event.pointerId;
          (e.currentTarget as web.Element).setPointerCapture(event.pointerId);
          final point = _Coordinates(event);
          lastX = point.clientX;
          lastY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          if (pointer != event.pointerId) return;
          final point = _Coordinates(event);
          dx += point.clientX - lastX;
          dy += point.clientY - lastY;
          lastX = point.clientX;
          lastY = point.clientY;
          move();
        },
        'lostpointercapture': (_) => pointer = null,
      },
      key: _viewport,
      attributes: {'role': 'img', 'aria-label': view.label},
    );
  }
}
