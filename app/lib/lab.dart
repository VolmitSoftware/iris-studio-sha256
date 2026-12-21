part of 'studio.dart';

extension _Lab on _Studio {
  Widget lab({Json? recipe}) {
    final current = galleryPath == path ? models : const <Model>[];
    return stack([
      heading(recipe == null ? 'Fixed model' : 'Procedural object'),
      if (recipe != null) ...[
        hint(
          'Open parts to edit stems, branches and attachments. Materials map each role to a block.',
        ),
        bar([
          for (final role in ['parts', 'materials', 'rules'])
            if (recipe[role] is List)
              action(
                'Edit $role',
                () => setState(() {
                  crumbs.add(role);
                  query = '';
                }),
              ),
          action(
            'Vary seed',
            () => change(() {
              recipe['seed'] = math.Random().nextInt(2147483647);
              history!.edit(pack.write(path, recipe));
            }),
          ),
        ]),
      ],
      if (host.hasEngine)
        bar([
          action(
            recipe == null ? 'Render model' : 'Generate variants',
            busy
                ? null
                : () => run(() async {
                    final source = pack, resource = path;
                    final key = resource.startsWith('objects/')
                        ? resource.substring(8, resource.length - 4)
                        : resource.substring(0, resource.length - 5);
                    final result = await host.models(source, key);
                    if (history?.current != source || path != resource) return;
                    galleryPath = resource;
                    models = result;
                    modelIndex = 0;
                    angle = 0;
                    progress = 1;
                    renderObject();
                  }),
            primary: true,
          ),
          if (current.isNotEmpty)
            action(
              'Rotate',
              () => setState(() {
                angle++;
                renderObject();
              }),
            ),
          if (current.isNotEmpty)
            action(
              'Replay layers',
              replay?.isActive == true ? null : replayObject,
            ),
        ])
      else
        hint('Generate textured models with the desktop engine.'),
      if (current.isNotEmpty) ...[
        Image.memory(objectImage!, alt: 'Object preview', height: 280),
        bar([
          for (final (i, model) in current.indexed)
            action(
              '#$i · ${model.voxels.length} blocks',
              () => setState(() {
                modelIndex = i;
                progress = 1;
                renderObject();
              }),
              primary: i == modelIndex,
            ),
        ]),
        action(
          'Save model image',
          () => run(() async {
            await host.save('model-$modelIndex.png', objectImage!);
          }),
        ),
      ],
    ]);
  }

  void renderObject() {
    objectImage = models[modelIndex].render(
      widget.atlas,
      angle: angle,
      fraction: progress,
    );
  }

  void replayObject() {
    progress = 0;
    replay = Timer.periodic(const Duration(milliseconds: 120), (timer) {
      if (!mounted ||
          path != galleryPath ||
          tab != 'Resources' ||
          models.isEmpty ||
          history == null) {
        timer.cancel();
        return;
      }
      setState(() {
        progress = math.min(1, timer.tick / 16);
        renderObject();
        if (progress == 1) timer.cancel();
      });
    });
  }
}
