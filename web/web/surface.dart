import 'dart:typed_data';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:js_interop';

import 'package:iris_studio/region.dart' show RegionCrop;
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
  int? pointer;
  double startX = 0, startY = 0, localX = 0, localY = 0;
  bool dragging = false;

  void cancel(web.Event e) {
    if ((e as web.PointerEvent).pointerId != pointer) return;
    pointer = null;
    if (dragging) component.surface.dragEnd?.call(true);
    dragging = false;
  }

  void move(web.PointerEvent event) {
    final s = component.surface;
    final point = _Coordinates(event);
    if (!dragging &&
        (point.clientX - startX).abs() + (point.clientY - startY).abs() >= 4) {
      dragging = true;
      s.dragStart?.call(localX, localY);
    }
    if (dragging) s.dragUpdate?.call(point.offsetX, point.offsetY);
  }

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
          if (pointer != null || event.button != 0) return;
          pointer = event.pointerId;
          localX = point.offsetX;
          localY = point.offsetY;
          (event.currentTarget as web.Element).setPointerCapture(
            event.pointerId,
          );
          startX = point.clientX;
          startY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          final point = _Coordinates(event);
          if (pointer != null && pointer != event.pointerId) return;
          if (pointer != null && s.resize != null) {
            s.resize!(point.clientX - startX);
            startX = point.clientX;
          } else if (pointer != null && s.dragStart != null) {
            move(event);
          } else {
            s.hover?.call(point.offsetX, point.offsetY);
          }
        },
        'pointercancel': cancel,
        'lostpointercapture': cancel,
        'pointerup': (e) {
          final event = e as web.PointerEvent;
          if (pointer != event.pointerId) return;
          final point = _Coordinates(event);
          move(event);
          pointer = null;
          if (dragging) {
            dragging = false;
            s.drag?.call(point.clientX - startX, point.clientY - startY);
            s.dragEnd?.call(false);
          } else {
            s.pick?.call(point.offsetX, point.offsetY);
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
  final detail = web.HTMLCanvasElement()
    ..style.cssText =
        'position:absolute;top:0;left:0;pointer-events:none;transform-origin:0 0;';
  TerrainPatch? _patch;
  web.ResizeObserver? _resize;
  Object? _shown;
  int? _request;
  Object? _camera;
  double scale = 1, dx = 0, dy = 0, lastX = 0, lastY = 0;
  int? pointer;
  String get transform => 'translate3d(${dx}px, ${dy}px, 0) scale($scale)';

  // Only move the composited canvas. Wheel and drag events never invalidate
  // the terrain, allocate a new frame or trigger a Jaspr rebuild.
  void move({bool report = true}) {
    canvas.style.transform = transform;
    final view = component.data;
    final node = _viewport.currentNode;
    if (node == null) return;
    final box = node.getBoundingClientRect();
    final w = box.width, h = box.height;
    final backing = math.min(w / canvas.width, h / canvas.height);
    canvas.style.setProperty(
      'image-rendering',
      backing * scale * web.window.devicePixelRatio >= 1 ? 'pixelated' : 'auto',
    );
    if (view.viewport == null) {
      detail.style.display = 'none';
      canvas.style.removeProperty('clip-path');
      return;
    }
    if (report) {
      view.zoom(scale);
      view.viewport!(w, h, scale, dx, dy, web.window.devicePixelRatio);
    }
    final patch = _patch;
    if (patch == null ||
        !RegionCrop.enabled(scale, web.window.devicePixelRatio)) {
      detail.style.display = 'none';
      canvas.style.removeProperty('clip-path');
      return;
    }
    final fit = math.min(w / view.widthUnits, h / view.heightUnits);
    final crop = patch.bounds;
    final l = (w - fit * view.widthUnits) / 2 + crop.left * fit;
    final t = (h - fit * view.heightUnits) / 2 + crop.top * fit;
    final r = l + crop.width * fit, b = t + crop.height * fit;
    // Remove the backing pixels under transparent texels in the new patch.
    canvas.style.setProperty(
      'clip-path',
      'polygon(evenodd, 0 0,100% 0,100% 100%,0 100%,0 0, ${l}px ${t}px,${r}px ${t}px,${r}px ${b}px,${l}px ${b}px,${l}px ${t}px)',
    );
    final magnification = fit * scale / crop.scale;
    detail.style
      ..display = 'block'
      ..setProperty(
        'image-rendering',
        magnification * web.window.devicePixelRatio >= 1 ? 'pixelated' : 'auto',
      )
      ..transform =
          'translate3d(${dx + scale * l}px,${dy + scale * t}px,0) scale($magnification)';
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
    final next = (scale * math.exp(-event.deltaY * unit / 350)).clamp(
      .5,
      component.data.viewport == null ? 12.0 : 64.0,
    );
    final change = next / scale;
    dx += (point.clientX - box.left - dx) * (1 - change);
    dy += (point.clientY - box.top - dy) * (1 - change);
    scale = next;
    if (component.data.viewport == null) component.data.zoom(scale);
    move();
  }

  @override
  void dispose() {
    _resize?.disconnect();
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
      move(report: false);
    }
    if (view.frame != _shown || view.patch != _patch) {
      _request ??= web.window.requestAnimationFrame(
        ((num _) {
          _request = null;
          final viewport = _viewport.currentNode;
          if (viewport == null) return;
          if (canvas.parentNode != viewport) viewport.appendChild(canvas);
          if (_resize == null) {
            _resize = web.ResizeObserver(
              ((
                JSArray<web.ResizeObserverEntry> _,
                web.ResizeObserver __,
              ) => move()).toJS,
            )..observe(viewport);
          }
          void paint(
            web.HTMLCanvasElement layer,
            int width,
            int height,
            Uint8List rgba,
          ) {
            final context =
                layer.getContext('2d') as web.CanvasRenderingContext2D;
            if (layer.width != width) layer.width = width;
            if (layer.height != height) layer.height = height;
            final data = context.createImageData(width.toJS, height);
            data.data.toDart.setAll(0, rgba);
            context.putImageData(data, 0, 0);
          }

          final frame = component.data.frame;
          if (frame != _shown) {
            paint(
              canvas,
              frame.width,
              frame.height,
              frame.rgba.buffer.asUint8List(),
            );
            _shown = frame;
          }
          final patch = component.data.patch;
          if (patch != _patch) {
            _patch = patch;
            if (patch == null) {
              detail.remove();
              detail.width = detail.height = 0;
            } else {
              if (detail.parentNode != viewport) viewport.appendChild(detail);
              final pixels = patch.pixels;
              paint(
                detail,
                pixels.width,
                pixels.height,
                pixels.rgba.buffer.asUint8List(),
              );
            }
          }
          move(report: false);
        }).toJS,
      );
    }
    return Component.element(
      tag: 'div',
      styles: dom.Styles(
        raw: {
          'position': 'relative',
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
