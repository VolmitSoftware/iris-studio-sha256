import 'dart:ui' as ui;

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

class NativeTerrain extends StatefulWidget {
  final TerrainFrame data;
  const NativeTerrain(this.data, {super.key});

  @override
  State<NativeTerrain> createState() => _NativeTerrainState();
}

class _NativeTerrainState extends State<NativeTerrain> {
  final camera = TransformationController();
  ui.Image? image;
  bool pending = false;

  @override
  void initState() {
    super.initState();
    decode();
  }

  @override
  void didUpdateWidget(NativeTerrain oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.data.camera != widget.data.camera) {
      camera.value = Matrix4.identity();
    }
    if (oldWidget.data.frame != widget.data.frame) decode();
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
    camera.dispose();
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
      child: InteractiveViewer(
        transformationController: camera,
        onInteractionUpdate: (_) =>
            widget.data.zoom(camera.value.getMaxScaleOnAxis()),
        trackpadScrollCausesScale: true,
        scaleFactor: 350,
        minScale: .5,
        maxScale: 12,
        boundaryMargin: const EdgeInsets.all(double.infinity),
        child: RepaintBoundary(
          child: RawImage(
            image: image,
            width: double.infinity,
            height: widget.data.height,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.low,
          ),
        ),
      ),
    ),
  );
}
