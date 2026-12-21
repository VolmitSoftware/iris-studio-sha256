import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:iris_studio/region.dart' show RegionCrop;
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
  bool cancelled = false;
  return MouseRegion(
    cursor: SystemMouseCursors.precise,
    onHover: (event) =>
        surface.hover?.call(event.localPosition.dx, event.localPosition.dy),
    child: Listener(
      // Flutter also ends an accepted pan after a pointer cancellation.
      onPointerCancel: (_) => cancelled = true,
      onPointerDown: (_) => cancelled = false,
      onPointerSignal: (event) {
        if (event is PointerScrollEvent) {
          surface.wheel?.call(event.scrollDelta.dy);
        }
      },
      child: GestureDetector(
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

class NativeTerrain extends StatefulWidget {
  final TerrainFrame data;
  const NativeTerrain(this.data, {super.key});

  @override
  State<NativeTerrain> createState() => _NativeTerrainState();
}

class _NativeTerrainState extends State<NativeTerrain> {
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
      camera.value = Matrix4.identity();
    }
    if (oldWidget.data.frame != widget.data.frame) decode();
    if (oldWidget.data.patch != widget.data.patch) decodePatch();
  }

  void decode() {
    if (pending) return;
    pending = true;
    final frame = widget.data.frame;
    ui.decodeImageFromPixels(
      frame.rgba.buffer.asUint8List(),
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      (next) {
        pending = false;
        if (!mounted) {
          next.dispose();
          return;
        }
        final previous = image;
        setState(() => image = next);
        previous?.dispose();
        if (frame != widget.data.frame) decode();
      },
    );
  }

  @override
  void dispose() {
    camera.removeListener(track);
    camera.dispose();
    detail?.dispose();
    image?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.data.label,
    image: true,
    child: Listener(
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
          return InteractiveViewer(
            transformationController: camera,
            trackpadScrollCausesScale: true,
            scaleFactor: 350,
            minScale: .5,
            maxScale: widget.data.viewport == null ? 12 : 64,
            boundaryMargin: const EdgeInsets.all(double.infinity),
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
          );
        },
      ),
    ),
  );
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
    if (bounds == null || overlay == null || !RegionCrop.enabled(zoom, ratio)) {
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
