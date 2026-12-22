import 'dart:ui' as ui;
import 'package:flutter/rendering.dart' show PipelineOwner, RenderRepaintBoundary;
import 'mcp_workspace.dart' show ViewCapture;
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/region.dart' show RegionCrop;
import 'package:iris_studio/surface.dart';

Widget nativeMouseNavigation(void Function(String) navigate, Widget child) =>
    Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (event.kind != PointerDeviceKind.mouse) return;
        if (event.buttons == kBackMouseButton) navigate('MOUSEBACK');
        if (event.buttons == kForwardMouseButton) navigate('MOUSEFORWARD');
      },
      child: child,
    );

Widget nativeEditorTab(EditorTabSurface tab, Widget child) => MouseRegion(
  onEnter: (_) => tab.hover(true),
  onExit: (_) => tab.hover(false),
  child: GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTertiaryTapUp: (_) => tab.close(),
    child: child,
  ),
);

Widget _panKeys(void Function(double,double)? pan, Widget child) {
  if (pan == null) return child;
  return Focus(
    onKeyEvent: (node,event) {
      final keys = HardwareKeyboard.instance;
      if (event is KeyUpEvent || keys.isAltPressed || keys.isMetaPressed ||
          keys.isControlPressed) {
        return KeyEventResult.ignored;
      }
      final step = keys.isShiftPressed ? 128.0 : 32.0;
      switch (event.logicalKey) {
        case LogicalKeyboardKey.arrowLeft: pan(step,0);
        case LogicalKeyboardKey.arrowRight: pan(-step,0);
        case LogicalKeyboardKey.arrowUp: pan(0,step);
        case LogicalKeyboardKey.arrowDown: pan(0,-step);
        default: return KeyEventResult.ignored;
      }
      return KeyEventResult.handled;
    },
    child: Builder(builder:(context) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => Focus.of(context).requestFocus(),
      child: child,
    )),
  );
}

Widget desktopSurface(Surface surface) {
  if (surface.layers case final layers?) {
    void select(int y) => layers.set(y.clamp(layers.min, layers.max));
    void scrub(Offset p) => surface.pick!(p.dx, p.dy);
    return Semantics(
      label: surface.label,
      slider: true,
      value: layers.description,
      increasedValue: layers.value < layers.max ? '${layers.value + 1}' : null,
      decreasedValue: layers.value > layers.min ? '${layers.value - 1}' : null,
      onIncrease: layers.value < layers.max ? () => select(layers.value + 1) : null,
      onDecrease: layers.value > layers.min ? () => select(layers.value - 1) : null,
      child: Focus(
        onKeyEvent: (_, event) {
          if (event is KeyUpEvent) return KeyEventResult.ignored;
          final step = HardwareKeyboard.instance.isShiftPressed ? 8 : 1;
          switch (event.logicalKey) {
            case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowRight:
              select(layers.value + step);
            case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowLeft:
              select(layers.value - step);
            case LogicalKeyboardKey.space when layers.swap != null:
              if (event is KeyDownEvent) layers.swap!();
            case LogicalKeyboardKey.home: select(layers.min);
            case LogicalKeyboardKey.end: select(layers.max);
            default: return KeyEventResult.ignored;
          }
          return KeyEventResult.handled;
        },
        child: Builder(builder: (context) {
          final node = Focus.of(context);
          return MouseRegion(
            cursor: surface.horizontalLayers ? SystemMouseCursors.resizeLeftRight : SystemMouseCursors.resizeUpDown,
            child: Listener(
              onPointerDown:(event){
                if(event.buttons==kMiddleMouseButton) {
                  node.requestFocus();
                  surface.shiftRange?.call(event.localPosition.dx,event.localPosition.dy,true);
                }
              },
              onPointerMove:(event){
                if(event.buttons==kMiddleMouseButton) surface.shiftRange?.call(event.localPosition.dx,event.localPosition.dy,false);
              },
              child:GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onTapUp: (e) {
                node.requestFocus();
                scrub(e.localPosition);
              },
              onPanStart: (e) {
                node.requestFocus();
                scrub(e.localPosition);
              },
              onPanUpdate: (e) => surface.dragUpdate!(e.localPosition.dx,e.localPosition.dy),
              child: Container(
                width: surface.width, height: surface.height,
                decoration: node.hasFocus ? BoxDecoration(
                  border: Border.all(color: const Color(0x80548af7)),
                  borderRadius: BorderRadius.circular(studioRadius),
                ) : null,
              ),
            )),
          );
        }),
      ),
    );
  }
  if (surface.resize case final resize?) {
    return MouseRegion(
      cursor: surface.vertical ? SystemMouseCursors.resizeUpDown : SystemMouseCursors.resizeLeftRight,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: surface.vertical ? null : (d) => resize(d.delta.dx),
        onVerticalDragUpdate: surface.vertical ? (d)=>resize(d.delta.dy) : null,
      ),
    );
  }
  Offset start = Offset.zero;
  bool cancelled = false;
  final view = _panKeys(surface.pan ?? surface.drag, MouseRegion(
    cursor: SystemMouseCursors.precise,
    onHover: (event) =>
        surface.hover?.call(event.localPosition.dx, event.localPosition.dy),
    child: Listener(
      // Flutter also ends an accepted pan after a pointer cancellation.
      onPointerCancel: (_) => cancelled = true,
      onPointerDown: (e) {
        cancelled=false;
        if(e.buttons==kSecondaryMouseButton) surface.clearSelection?.call();
      },
      onPointerMove:(e) {
        if(e.buttons==kMiddleMouseButton) surface.pan?.call(e.delta.dx,e.delta.dy);
      },
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          surface.wheel?.call(event.scrollDelta.dy);
          surface.wheelAt?.call(event.localPosition.dx,event.localPosition.dy,event.scrollDelta.dy);
        }
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) =>
            surface.pick?.call(d.localPosition.dx, d.localPosition.dy),
        dragStartBehavior: surface.dragStart == null
            ? DragStartBehavior.start
            : DragStartBehavior.down,
        onPanStart: (details) {
          start = details.localPosition;
          surface.dragStart?.call(start.dx, start.dy);
        },
        onPanUpdate: (d) =>
            surface.dragUpdate?.call(d.localPosition.dx, d.localPosition.dy),
        onPanCancel: () => surface.dragEnd?.call(true),
        onPanEnd: (details) {
          final end = details.localPosition - start;
          surface.drag?.call(end.dx, end.dy);
          surface.dragEnd?.call(cancelled);
        },
        child: ClipRRect(
          borderRadius: BorderRadius.circular(studioRadius),
          child: surface.image==null ? SizedBox(width:surface.width,height:surface.height) : Image.memory(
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
    ),
  ));
  return surface.image == null ? view : NativePreviewCanvas(surface.label, child: view);
}

class NativeSwitch extends StatefulWidget {
  final StudioSwitch data;
  const NativeSwitch(this.data, {super.key});

  @override
  State<NativeSwitch> createState() => _NativeSwitchState();
}

class _NativeSwitchState extends State<NativeSwitch> {
  bool focused = false;
  final node = FocusNode();

  @override
  void dispose() {
    node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    void toggle() => data.onChanged(!data.value);
    void select(double x) {
      final value = x < 52;
      if (value != data.value) data.onChanged(value);
    }
    Widget half(bool value) {
      final selected = data.value == value;
      return Expanded(child: Container(
        alignment: Alignment.center,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(2),
          color: selected ? const Color(0xff3164c6) : null,
        ),
        child: Text(value ? 'True' : 'False', style: TextStyle(
          fontSize: 12, height: 1.1,
          fontWeight: selected ? FontWeight.w600 : FontWeight.normal,
          color: selected ? const Color(0xffffffff) : null,
        )),
      ));
    }
    return Semantics(
      toggled: data.value,
      label: data.label,
      onTap: toggle,
      excludeSemantics: true,
      child: FocusableActionDetector(
        focusNode: node,
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: (v) => setState(() => focused = v),
        shortcuts: const {
          SingleActivator(LogicalKeyboardKey.space): ActivateIntent(),
          SingleActivator(LogicalKeyboardKey.enter): ActivateIntent(),
        },
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(onInvoke: (_) {
            toggle();
            return null;
          }),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => node.requestFocus(),
          onTapUp: (details) => details.localPosition.dx >= 104
              ? toggle() : select(details.localPosition.dx),
          onHorizontalDragEnd: (details) => select(details.localPosition.dx),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Container(
                width: 104,
                height: 26,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(studioRadius),
                  border: Border.all(color: Color(focused ? 0xff548af7 : 0x99767b85)),
                ),
                padding: const EdgeInsets.all(1),
                child: Row(children: [half(true),half(false)]),
            ),
            if (!data.inline) ...[
              const SizedBox(width: 8),
              Flexible(child: Text(data.label, style: const TextStyle(fontSize: 13))),
            ],
          ]),
        ),
      ),
    );
  }
}

// Capture just the canvas, never the containing window or a pairing dialog.
final _canvases = <_PreviewBoundary>{};
List<ViewCapture> terrainCaptures() => [
  for (final view in _canvases)
    if (view.available) (name: view.label, png: view.capture),
];

class NativePreviewCanvas extends SingleChildRenderObjectWidget {
  final String label;
  final bool ready;
  const NativePreviewCanvas(this.label, {required super.child, this.ready = true, super.key});

  @override
  RenderRepaintBoundary createRenderObject(BuildContext context) =>
      _PreviewBoundary(label, ready, View.of(context).devicePixelRatio);

  @override
  void updateRenderObject(BuildContext context, covariant RenderRepaintBoundary renderObject) {
    (renderObject as _PreviewBoundary)
      ..label = label
      ..ready = ready
      ..ratio = View.of(context).devicePixelRatio;
  }
}

class _PreviewBoundary extends RenderRepaintBoundary {
  String label;
  bool ready;
  double ratio;
  _PreviewBoundary(this.label, this.ready, this.ratio);

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _canvases.add(this);
  }

  @override
  void detach() {
    _canvases.remove(this);
    super.detach();
  }

  bool get available => ready && attached && hasSize && !size.isEmpty && layer?.attached == true;

  Future<Uint8List> capture() async {
    await WidgetsBinding.instance.endOfFrame;
    if (!available) throw const FormatException('Viewport closed.');
    final frame = await toImage(pixelRatio: math.min(ratio, 2048 / size.longestSide));
    try {
      final data = await frame.toByteData(format: ui.ImageByteFormat.png);
      return Uint8List.sublistView(data!);
    } finally {
      frame.dispose();
    }
  }
}

class NativeTerrain extends StatefulWidget {
  final TerrainFrame data;
  const NativeTerrain(this.data, {super.key});

  @override
  State<NativeTerrain> createState() => _NativeTerrainState();
}

class _NativeTerrainState extends State<NativeTerrain> {
  late final turn=TurnGesture();
  // Claim secondary drags before InteractiveViewer starts a simultaneous pan.
  final secondary = EagerGestureRecognizer(
    allowedButtonsFilter: (buttons) => buttons == kSecondaryMouseButton,
  );
  final camera = TransformationController();
  ui.Image? image, detail;
  TerrainPatch? decodedPatch;
  Size viewport = Size.zero;
  double ratio = 1;
  void track() {
    if (!mounted || viewport.isEmpty) return;
    final value = camera.value, scale = value.getMaxScaleOnAxis();
    final offset = value.getTranslation();
    widget.data.zoom(scale);
    widget.data.viewport?.call(
      viewport.width,
      viewport.height,
      scale,
      offset.x,
      offset.y,
      ratio,
    );
  }

  @override
  void reassemble() {
    super.reassemble();
    camera.removeListener(track);
    camera.addListener(track);
  }

  void decodePatch() {
    final patch = widget.data.patch;
    if (patch == null) {
      decodedPatch = null;
      detail?.dispose();
      detail = null;
      return;
    }
    final frame = patch.pixels;
    ui.decodeImageFromPixels(
      frame.rgba.buffer.asUint8List(),
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      (next) {
        if (!mounted || widget.data.patch != patch) {
          next.dispose();
          return;
        }
        final old = detail;
        setState(() {
          detail = next;
          decodedPatch = patch;
        });
        old?.dispose();
      },
    );
  }

  bool pending = false;

  @override
  void initState() {
    super.initState();
    camera.addListener(track);
    decode();
    decodePatch();
  }

  @override
  void didUpdateWidget(NativeTerrain oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.camera != widget.data.camera) {
      turn.end();
      camera.value = Matrix4.identity();
    }
    if(widget.data.model && oldWidget.data.source!=widget.data.source) {
      WidgetsBinding.instance.addPostFrameCallback((_)=>track());
    }
    if (oldWidget.data.source != widget.data.source) decode();
    if (oldWidget.data.patch != widget.data.patch) decodePatch();
  }

  void decode() {
    if (pending) return;
    pending = true;
    final source = widget.data.source;
    void accept(ui.Image next) {
        pending = false;
        if (!mounted) {
          next.dispose();
          return;
        }
        final previous = image;
        setState(() => image = next);
        previous?.dispose();
        if (source != widget.data.source) decode();
    }
    if (source is Uint8List) {
      ui.decodeImageFromList(source,accept);
    } else {
      final frame = widget.data.frame;
      ui.decodeImageFromPixels(frame.rgba.buffer.asUint8List(),frame.width,
          frame.height,ui.PixelFormat.rgba8888,accept);
    }
  }

  void point(bool click, Offset offset) {
    final local = camera.toScene(offset);
    widget.data.point(click,local.dx,local.dy,viewport.width,viewport.height);
  }

  @override
  void dispose() {
    turn.end();
    secondary.dispose();
    camera.removeListener(track);
    camera.dispose();
    detail?.dispose();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if(widget.data.walkKey case final key?){
      return NativePreviewCanvas(widget.data.label, ready: image != null, child:Focus(
        autofocus:true,debugLabel:'Iris walk',
        onFocusChange:(active){if(!active) key('BLUR',false);},
        onKeyEvent:(_,event){
          final logical=event.logicalKey;
          final name=logical==LogicalKeyboardKey.space ? 'SPACE'
            : logical==LogicalKeyboardKey.shiftLeft || logical==LogicalKeyboardKey.shiftRight ? 'SHIFT'
            : logical.keyLabel.toUpperCase().replaceAll(' ','');
          return key(name,event is! KeyUpEvent) ? KeyEventResult.handled : KeyEventResult.ignored;
        },
        child:Builder(builder:(context)=>Listener(
          behavior:HitTestBehavior.opaque,
          onPointerDown:(_)=>Focus.of(context).requestFocus(),
          onPointerMove:(e){
            if(e.buttons!=0) widget.data.orbit?.call(e.delta.dx,e.delta.dy);
          },
          child:LayoutBuilder(builder:(context,size){
            viewport=Size(size.maxWidth,widget.data.height);
            return Semantics(label:widget.data.label,image:true,
              child:CustomPaint(size:viewport,painter:_TerrainPainter(image,null,null,widget.data,camera,1)));
          }),
        )),
      ));
    }
    return NativePreviewCanvas(widget.data.label, ready: image != null, child:Semantics(
    label: widget.data.label,
    image: true,
    child: _panKeys((x,y) {
      final matrix = camera.value.clone();
      matrix.setTranslationRaw(matrix.entry(0,3)+x,matrix.entry(1,3)+y,0);
      camera.value = matrix;
    }, GestureDetector(
      onDoubleTap: widget.data.model || widget.data.source is Uint8List ?
          () => camera.value = Matrix4.identity() : null,
      onTapUp: widget.data.pick == null ? null : (event) => point(true,event.localPosition),
      child: Listener(
      onPointerDown:(event){
        final rotate=widget.data.rotate;
        if((rotate!=null || widget.data.orbit!=null) && event.buttons==kSecondaryMouseButton) {
          final local = camera.toScene(event.localPosition);
          widget.data.grabAt(local.dx,local.dy,viewport.width,viewport.height,camera.value.getMaxScaleOnAxis()*ratio);
          turn.begin(event.pointer,event.position.dx,(d)=>widget.data.rotate?.call(d),
              y:event.position.dy,orbit:widget.data.orbit);
        }
      },
      onPointerMove:(event)=>turn.move(event.pointer,event.position.dx,widget.data.rotate,y:event.position.dy),
      onPointerUp:(event)=>turn.release(event.pointer,widget.data.rotate),
      onPointerCancel:(event)=>turn.end(event.pointer),
      onPointerHover: widget.data.hover == null ? null : (event) => point(false,event.localPosition),
      // Keep a parent ScrollView from moving the page under the cursor.
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          GestureBinding.instance.pointerSignalResolver.register(event, (_) {});
        }
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = Size(constraints.maxWidth, widget.data.height);
          final pixelRatio = MediaQuery.devicePixelRatioOf(context);
          if (size != viewport || pixelRatio != ratio) {
            viewport = size;
            ratio = pixelRatio;
            WidgetsBinding.instance.addPostFrameCallback((_) => track());
          }
          return ClipRRect(
            borderRadius: BorderRadius.circular(studioRadius),
            child: InteractiveViewer(
            transformationController: camera,
            trackpadScrollCausesScale: true,
            scaleFactor: 350,
            minScale: .5,
            maxScale: widget.data.orbit!=null ? 64 : widget.data.model || widget.data.viewport == null ? 12 : 64,
            boundaryMargin: const EdgeInsets.all(double.infinity),
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: secondary.addPointer,
              child: CustomPaint(
              size: size,
              painter: _TerrainPainter(
                image,
                detail,
                decodedPatch,
                widget.data,
                camera,
                ratio,
              ),
              ),
            ),
            ),
          );
        },
      ),
    ))),
  ));
  }
}

class _TerrainPainter extends CustomPainter {
  final ui.Image? image, detail;
  final TerrainPatch? patch;
  final TerrainFrame frame;
  final TransformationController camera;
  final double ratio;
  _TerrainPainter(
    this.image,
    this.detail,
    this.patch,
    this.frame,
    this.camera,
    this.ratio,
  ) : super(repaint: camera);

  @override
  void paint(Canvas canvas, Size size) {
    final source = image;
    if (source == null) return;
    Rect pixels(ui.Image img) =>
        Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final fit = math.min(
      size.width / source.width,
      size.height / source.height,
    );
    final base = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: source.width * fit,
      height: source.height * fit,
    );
    final bounds = patch?.bounds;
    final overlay = detail;
    final zoom = camera.value.getMaxScaleOnAxis();
    final physicalScale = zoom * ratio;
    final paint = Paint()
      ..filterQuality = physicalScale * fit >= 1
          ? FilterQuality.none
          : FilterQuality.low;
    if (bounds == null || overlay == null || !frame.model && !RegionCrop.enabled(zoom, ratio)) {
      canvas.drawImageRect(source, pixels(source), base, paint);
      return;
    }
    final unit = base.width / frame.widthUnits;
    final rect = Rect.fromLTWH(
      base.left + bounds.left * unit,
      base.top + bounds.top * unit,
      bounds.width * unit,
      bounds.height * unit,
    );
    canvas.save();
    canvas.clipRect(rect, clipOp: ui.ClipOp.difference, doAntiAlias: false);
    canvas.drawImageRect(source, pixels(source), base, paint);
    canvas.restore();
    paint.filterQuality = physicalScale * unit >= bounds.scale
        ? FilterQuality.none
        : FilterQuality.low;
    canvas.drawImageRect(overlay, pixels(overlay), rect, paint);
  }

  @override
  bool shouldRepaint(_TerrainPainter old) =>
      ratio != old.ratio ||
      image != old.image ||
      detail != old.detail ||
      patch != old.patch;
}
