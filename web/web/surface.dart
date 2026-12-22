import 'dart:typed_data';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:js_interop';

import 'package:iris_studio/region.dart' show RegionCrop;
import 'package:iris_studio/surface.dart';
import 'package:jaspr/client.dart';
import 'package:jaspr/dom.dart' as dom;
import 'package:web/web.dart' as web;

@JS('irisOpenPane')
external JSFunction? _openPane(String title,double width,double height,JSFunction closed);

class BrowserPaneWindow extends PaneWindow {
  JSFunction? move;
  @override
  Future<bool> open(String title,double width,double height) async {
    move=_openPane(title,width,height,(() {
      move=null;
      onClose?.call();
    }).toJS);
    return move!=null;
  }
  @override
  void close() {
    move?.callAsFunction(null,null);
    move=null;
  }
}

class BrowserPane extends StatefulComponent {
  final BrowserPaneWindow window;
  final Component child;
  const BrowserPane(this.window,this.child);
  @override
  State<BrowserPane> createState()=>_BrowserPaneState();
}

class _BrowserPaneState extends State<BrowserPane> {
  final node=GlobalNodeKey<web.HTMLDivElement>();
  @override
  Component build(BuildContext context) {
    context.binding.addPostFrameCallback((){
      if(mounted && node.currentNode!=null) component.window.move?.callAsFunction(null,node.currentNode);
    });
    return Component.element(tag:'div',key:node,children:[
      Component.element(tag:'div',children:[component.child]),
    ]);
  }
}

Component browserEditorTab(EditorTabSurface tab, Component child) =>
    Component.element(
      tag: 'div',
      events: {
        'mouseenter': (_) => tab.hover(true),
        'mouseleave': (_) => tab.hover(false),
        'mousedown': (event) {
          if ((event as web.MouseEvent).button == 1) event.preventDefault();
        },
        'auxclick': (event) {
          if ((event as web.MouseEvent).button != 1) return;
          event.preventDefault();
          tab.close();
        },
      },
      children: [child],
    );

// Pointer events may carry fractional CSS pixels (for example on a scaled
// canvas). Reading those coordinates through integer getters fails in JS.
extension type _Coordinates(JSObject _) implements JSObject {
  external double get clientX;
  external double get clientY;
  external double get offsetX;
  external double get offsetY;
}

final _sources = Expando<String>();

void _panKey(web.Event event,void Function(double,double) pan) {
  final key = event as web.KeyboardEvent;
  if (key.altKey || key.metaKey || key.ctrlKey) return;
  final step = key.shiftKey ? 128.0 : 32.0;
  switch(key.key) {
    case 'ArrowLeft': pan(step,0);
    case 'ArrowRight': pan(-step,0);
    case 'ArrowUp': pan(0,step);
    case 'ArrowDown': pan(0,-step);
    default: return;
  }
  key.preventDefault();
  key.stopPropagation();
}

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
  bool panning = false;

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
        if (s.drag != null || s.pan!=null) 'tabindex':'0',
        'role': s.layers != null ? 'slider' : s.resize != null ? 'separator' : 'img',
        if (s.layers case final levels?) ...{
          'tabindex': '0',
          'aria-orientation': s.horizontalLayers ? 'horizontal' : 'vertical',
          'aria-valuemin': '${levels.min}',
          'aria-valuemax': '${levels.max}',
          'aria-valuenow': '${levels.value}',
          'aria-valuetext': levels.description,
        },
        if(s.resize!=null) 'aria-orientation':s.vertical ? 'horizontal' : 'vertical',
      },
      styles: dom.Styles(
        raw: {
          'width': s.vertical ? '100%' : '${s.width}px',
          'height': s.resize!=null && !s.vertical ? '100%' : '${s.height}px',
          'touch-action': 'none',
          'cursor': s.layers != null ? (s.horizontalLayers ? 'ew-resize' : 'ns-resize') : s.resize==null ? 'crosshair' : s.vertical ? 'row-resize' : 'col-resize',
          'background-size': 'cover',
          'background-position': 'center',
          if (image != null) 'border-radius': '${studioRadius}px',
          if (image != null)
            'background-image':
                'url("${_sources[image] ??= "data:image/png;base64,${base64Encode(image)}"}")',
        },
      ),
      events: {
        if ((s.pan??s.drag) case final pan?) 'keydown': (e) => _panKey(e,pan),
        if (s.layers case final levels?) 'keydown': (e) {
          final key = e as web.KeyboardEvent;
          if (key.key == ' ' && levels.swap != null) {
            e.preventDefault();
            e.stopPropagation();
            if (!key.repeat) levels.swap!();
            return;
          }
          final step = key.shiftKey ? 8 : 1;
          final y = switch (key.key) {
            'ArrowUp' || 'ArrowRight' => levels.value + step,
            'ArrowDown' || 'ArrowLeft' => levels.value - step,
            'Home' => levels.min,
            'End' => levels.max,
            _ => null,
          };
          if (y == null) return;
          e.preventDefault();
          e.stopPropagation();
          levels.set(y.clamp(levels.min, levels.max));
        },
        if (s.clearSelection!=null) 'contextmenu':(e)=>e.preventDefault(),
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          final point = _Coordinates(event);
          if(pointer!=null) return;
          if(event.button==2) {s.clearSelection?.call();return;}
          panning=event.button==1 && (s.pan!=null || s.shiftRange!=null);
          if(panning) s.shiftRange?.call(point.offsetX,point.offsetY,true);
          if (event.button != 0 && !panning) return;
          if(panning) e.preventDefault();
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
          if(pointer!=null && panning) {
            s.shiftRange?.call(point.offsetX,point.offsetY,false);
            s.pan?.call(point.clientX-startX,point.clientY-startY);
            startX=point.clientX;
            startY=point.clientY;
          } else if (pointer != null && s.resize != null) {
            s.resize!(s.vertical ? point.clientY-startY : point.clientX - startX);
            startX = point.clientX;
            startY = point.clientY;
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
          if(panning) {
            final p=_Coordinates(event);
            s.shiftRange?.call(p.offsetX,p.offsetY,false);
            pointer=null;panning=false;return;
          }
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
          if (s.wheel == null && s.wheelAt==null) return;
          e.preventDefault();
          final delta=(e as web.WheelEvent).deltaY;
          s.wheel?.call(delta);
          s.wheelAt?.call(_Coordinates(e).offsetX,_Coordinates(e).offsetY,
            delta*(e.deltaMode==1 ? 16 : e.deltaMode==2 ? s.height : 1));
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
  final turn=TurnGesture();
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
  double travel = 0;
  void point(web.Event e,bool click) {
    final view = component.data;
    if (click ? view.pick == null : view.hover == null) return;
    final box = (e.currentTarget as web.Element).getBoundingClientRect();
    final pos = _Coordinates(e);
    view.point(click,(pos.clientX-box.left-dx)/scale,
        (pos.clientY-box.top-dy)/scale,box.width,box.height);
  }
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
        !view.model && !RegionCrop.enabled(scale, web.window.devicePixelRatio)) {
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
    if(component.data.walkKey!=null) return;
    final box = (e.currentTarget as web.Element).getBoundingClientRect();
    final point = _Coordinates(e);
    final unit = switch (event.deltaMode) {
      1 => 16,
      2 => box.height,
      _ => 1,
    };
    final next = (scale * math.exp(-event.deltaY * unit / 350)).clamp(
      .5,
      component.data.orbit!=null ? 64.0 : component.data.model || component.data.viewport == null ? 12.0 : 64.0,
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
    turn.end();
    _resize?.disconnect();
    if (_request case final id?) web.window.cancelAnimationFrame(id);
    super.dispose();
  }

  @override
  Component build(BuildContext context) {
    final view = component.data;
    if (_camera != view.camera) {
      turn.end();
      _camera = view.camera;
      if(view.walkKey!=null) {
        web.window.requestAnimationFrame((double _){_viewport.currentNode?.focus();}.toJS);
      }
      dx = dy = 0;
      scale = 1;
      pointer = null;
      move(report: false);
    }
    if (view.source != _shown || view.patch != _patch) {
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

          final source = component.data.source;
          final refreshModel=component.data.model && source!=_shown;
          if (source is Uint8List && source != _shown) {
            _shown = source;
            final image = web.HTMLImageElement();
            image.onLoad.first.then((_) {
              if (!mounted || component.data.source != source) return;
              canvas.width = image.naturalWidth;
              canvas.height = image.naturalHeight;
              (canvas.getContext('2d') as web.CanvasRenderingContext2D).drawImage(image,0,0);
              move(report:false);
            });
            image.src = _sources[source] ??= 'data:image/png;base64,${base64Encode(source)}';
          } else if (source != _shown) {
            final frame = component.data.frame;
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
          move(report: refreshModel);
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
          'border-radius': '${studioRadius}px',
          'cursor': 'grab',
          'touch-action': 'none',
          'user-select': 'none',
        },
      ),
      events: {
        'wheel': wheel,
        if(view.rotate!=null || view.orbit!=null) 'contextmenu':(e)=>e.preventDefault(),
        if(view.walkKey case final key?) ...{
          for(final type in ['keydown','keyup'])
            type:(e){
              final event=e as web.KeyboardEvent;
              if(key(event.key==' ' ? 'SPACE' : event.key.toUpperCase(),type=='keydown')){
                e.preventDefault();
                e.stopPropagation();
              }
            },
          'blur':(_)=>key('BLUR',false),
        } else 'keydown': (e) => _panKey(e,(x,y) {
          dx += x;
          dy += y;
          move();
        }),
        if (view.model || view.source is Uint8List) 'dblclick': (_) {
          scale=1;
          dx=dy=0;
          move();
        },
        'pointerdown': (e) {
          final event = e as web.PointerEvent;
          if(!event.isPrimary) return;
          if(view.walkKey!=null) _viewport.currentNode?.focus();
          if((event.button==2 || event.button==0 && view.walkKey!=null) && (view.rotate!=null || view.orbit!=null)) {
            event.preventDefault();
            (event.currentTarget as web.Element).setPointerCapture(event.pointerId);
            final box=(event.currentTarget as web.Element).getBoundingClientRect();
            final point=_Coordinates(event);
            view.grabAt((point.clientX-box.left-dx)/scale,(point.clientY-box.top-dy)/scale,
              box.width,box.height,scale*web.window.devicePixelRatio);
            turn.begin(event.pointerId,_Coordinates(event).clientX,(d)=>component.data.rotate?.call(d),
                y:_Coordinates(event).clientY,orbit:view.orbit);
            return;
          }
          if(event.button!=0) return;
          pointer = event.pointerId;
          travel = 0;
          (e.currentTarget as web.Element).setPointerCapture(event.pointerId);
          final point = _Coordinates(event);
          lastX = point.clientX;
          lastY = point.clientY;
        },
        'pointermove': (e) {
          final event = e as web.PointerEvent;
          if(turn.pointer==event.pointerId) {
            turn.move(event.pointerId,_Coordinates(event).clientX,view.rotate,y:_Coordinates(event).clientY);
            return;
          }
          if (pointer == null) {
            this.point(e,false);
            return;
          }
          if (pointer != event.pointerId) return;
          final point = _Coordinates(event);
          travel += (point.clientX-lastX).abs()+(point.clientY-lastY).abs();
          dx += point.clientX - lastX;
          dy += point.clientY - lastY;
          lastX = point.clientX;
          lastY = point.clientY;
          move();
        },
        'pointerup': (e) {
          turn.release((e as web.PointerEvent).pointerId,view.rotate);
          if (e.pointerId != pointer) return;
          pointer = null;
          if (travel < 4) point(e,true);
        },
        'lostpointercapture': (_) {turn.end();pointer=null;},
        'pointercancel': (_) {turn.end();pointer=null;},
      },
      key: _viewport,
      attributes: {'role': 'img', 'aria-label': view.label, 'tabindex':'0'},
    );
  }
}
