import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart';

import 'region.dart';

/// Pointer coordinates are in view pixels. Both hosts use the same centered
/// cover transform for map picking, panning, zooming and resize handles.
class Surface {
  final Uint8List? image;
  final String label;
  final double width, height;
  final void Function(double x, double y)? pick, hover, drag;
  final void Function(double delta)? wheel, resize;

  /// Continuous drags use local coordinates, unlike the final map pan delta.
  final void Function(double x, double y)? dragStart, dragUpdate;
  final void Function(bool cancelled)? dragEnd;
  const Surface(
    this.image,
    this.width,
    this.height,
    this.label, {
    this.pick,
    this.hover,
    this.drag,
    this.dragStart,
    this.dragUpdate,
    this.dragEnd,
    this.wheel,
    this.resize,
  });
  Widget widget() => PlatformSlot(
    surfaceSlot,
    this,
    fallback: image == null
        ? const SizedBox.shrink()
        : Image.memory(
            image!,
            width: width,
            height: height,
            alt: label,
            cover: true,
          ),
  );
}

const surfaceSlot = Slot<Surface>('iris.studio.surface');
Widget resizeEdge(void Function(double) resize) =>
    Surface(null, 6, 0, 'Resize sidebar', resize: resize).widget();

typedef TerrainPatch = ({RegionCrop bounds, Pixels pixels});

class TerrainFrame {
  final Pixels frame;
  final double height;
  final String label;
  final Object camera;
  final void Function(double) zoom;
  final TerrainPatch? patch;
  final int widthUnits, heightUnits;
  final void Function(
    double w,
    double h,
    double zoom,
    double dx,
    double dy,
    double ratio,
  )?
  viewport;
  const TerrainFrame(
    this.frame,
    this.height,
    this.label,
    this.camera,
    this.zoom, {
    this.patch,
    this.viewport,
    this.widthUnits = 0,
    this.heightUnits = 0,
  });
  Widget widget() => SizedBox(
    height: height,
    child: PlatformSlot(terrainSlot, this, fallback: const SizedBox.shrink()),
  );
}

const terrainSlot = Slot<TerrainFrame>('iris.studio.terrain');
