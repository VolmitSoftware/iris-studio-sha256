part of 'studio.dart';

extension _Assistants on _Studio {
  Widget assistant(String type) {
    final keyValid = identifier.hasMatch(newKey);
    void insert(Pack Function() build, String destination) {
      try {
        final next = build();
        change(() => history!.edit(next));
        newKey = '';
        openResource(destination);
      } catch (e) {
        setState(() => message = e.toString());
      }
    }

    final destinations = [
      for (final file in pack.files.keys)
        if (type != 'dimensions' &&
                file.startsWith('objects/') &&
                file.endsWith('.iob') ||
            file.endsWith('.json') &&
                [
                  'caves',
                  'spawners',
                  'structures',
                  if (type != 'dimensions') 'procedural',
                ].contains(file.split('/').first))
          file,
    ]..sort();
    return stack([
      bar([
        tool('Create spawn group', () => newPopulation(owner: path)),
        tool('Entities and loot', () => showView('Entities and loot')),
      ]),
      if (type == 'regions' || type == 'biomes') ...[
        heading(type == 'regions' ? 'Create a land biome' : 'Grow a tree'),
        _FieldFrame(TextInput(
          name: type == 'regions' ? 'Biome key' : 'Tree key',
          placeholder: type == 'regions' ? 'Biome key' : 'Tree key',
          size:ComponentSize.sm,borderless:true,
          value: newKey,
          onChanged: (v) => setState(() => newKey = v),
        )),
        if (type == 'regions')
          bar([
            for (final style in Foundation.values)
              action(
                style.title,
                keyValid
                    ? () => insert(
                        () => pack.insertBiome(path, newKey, style),
                        'biomes/$newKey.json',
                      )
                    : null,
              ),
          ])
        else
          bar([
            for (final pine in [false, true])
              action(
                pine ? 'Tall spruce' : 'Branching oak',
                keyValid
                    ? () => insert(
                        () => pack.insertTree(path, newKey, pine: pine),
                        'procedural/trees/$newKey.json',
                      )
                    : null,
              ),
          ]),
      ],
      if (destinations.isNotEmpty) ...[
        heading('Add a placement'),
        searchBox('Search models, caves and spawners',placementQuery,
          (v) => setState(() => placementQuery = v)),
        stack([
          for (final dest
              in destinations.where((p) => p.contains(placementQuery)).take(8))
            rowItem(dest, () => insert(() => pack.attach(path, dest), path),
              text:loadKey(dest),leading:fileIcon(dest),tip:dest,trailing: ArcaneIcon.plus(size:IconSize.xs)),
        ],gap:0),
      ],
    ]);
  }
}
