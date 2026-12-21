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
  const Surface(
    this.image,
    this.width,
    this.height,
    this.label, {
    this.pick,
    this.hover,
    this.drag,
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

class TerrainFrame {
  final Pixels frame;
  final double height;
  final String label;
  final Object camera;
  final void Function(double) zoom;
  const TerrainFrame(
    this.frame,
    this.height,
    this.label,
    this.camera,
    this.zoom,
  );
  Widget widget() => SizedBox(
    height: height,
    child: PlatformSlot(terrainSlot, this, fallback: const SizedBox.shrink()),
  );
}

const terrainSlot = Slot<TerrainFrame>('iris.studio.terrain');
