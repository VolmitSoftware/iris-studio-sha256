import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart';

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
