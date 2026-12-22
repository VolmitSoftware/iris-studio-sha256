part of 'studio.dart';

/// The walking camera owns its input and draws only while moving. A stopped
/// player gets a higher resolution frame without a permanent render loop.
class _WalkView extends StatefulWidget {
  final RegionWalk player;
  final double width, height;
  final void Function() exit;
  final void Function(Pixels) save;
  final Widget? dock;
  const _WalkView(
    this.player,
    this.width,
    this.height,
    this.exit,
    this.save,
    this.dock,
  );
  @override
  State<_WalkView> createState() => _WalkState();
}

class _WalkState extends State<_WalkView> {
  late Pixels image;
  RegionWalk get player => widget.player;
  Timer? ticker, settle;
  final time = Stopwatch();
  double get height => math.max(1, widget.height - 34);
  bool changed = false;
  @override
  void initState() {
    super.initState();
    draw(false);
  }

  @override
  void didUpdateWidget(_WalkView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.player != player ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height) {
      draw(false);
    }
  }

  @override
  void dispose() {
    ticker?.cancel();
    settle?.cancel();
    player.keys.clear();
    super.dispose();
  }

  void draw(bool moving) {
    final aspect = (widget.width / height).clamp(.5, 4.0);
    final width = math
        .min(widget.width, math.sqrt((moving ? 40000 : 320000) * aspect))
        .round()
        .clamp(1, 1120);
    image = player.render(width, math.max(1, (width / aspect).round()));
  }

  void wake() {
    changed = true;
    if (ticker != null) return;
    time
      ..reset()
      ..start();
    ticker = Timer.periodic(const Duration(milliseconds: 24), (_) {
      final active = player.step(time.elapsedMicroseconds / 1e6);
      time.reset();
      if (!active && !changed) {
        ticker?.cancel();
        ticker = null;
        return;
      }
      changed = false;
      setState(() => draw(true));
      settle?.cancel();
      settle = Timer(const Duration(milliseconds: 130), () {
        if (mounted) setState(() => draw(false));
      });
    });
  }

  bool key(String name, bool down) {
    if (name == 'BLUR') {
      player.keys.clear();
      return false;
    }
    if (name == 'ESCAPE') {
      if (down) widget.exit();
      return true;
    }
    if (!const {
      'W',
      'A',
      'S',
      'D',
      'ARROWUP',
      'ARROWDOWN',
      'ARROWLEFT',
      'ARROWRIGHT',
      'SPACE',
      'SHIFT',
    }.contains(name)) {
      return false;
    }
    if (down) {
      if (player.keys.add(name)) {
        player.step(.016);
        wake();
      }
    } else {
      player.keys.remove(name);
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final view = TerrainFrame(
      image,
      height,
      'Walk around',
      player,
      (_) {},
      widthUnits: image.width,
      heightUnits: image.height,
      walkKey: key,
      orbit: (dx, dy) {
        player.look(dx, dy);
        wake();
      },
    );
    return stack([
      SizedBox(
        height: 32,
        child: Row(
          spacing: 6,
          children: [
            tool(
              'Exit walk',
              widget.exit,
              icon: ArcaneIcon.arrowLeft,
              tip: 'Return to orbit · Esc',
            ),
            if (widget.width > 620)
              label(player.location, mono: true, size: 11),
            if (widget.width > 800)
              label(
                'WASD · Drag to look · Space to jump · Shift to run',
                muted: true,
                size: 11,
              ),
            if (widget.width > 480) const Spacer(),
            label('FOV ${player.fov.round()}°', mono: true, size: 11),
            Expanded(
              child: Slider(
                label: 'Field of view',
                min: 40,
                max: 115,
                value: player.fov,
                onChanged: (v) {
                  setState(() => player.fov = v);
                  wake();
                },
              ),
            ),
            tool('Save walk PNG', () {
              draw(false);
              widget.save(image);
            }, icon: ArcaneIcon.download),
            ?widget.dock,
          ],
        ),
      ),
      view.widget(),
    ], gap: 2);
  }
}
