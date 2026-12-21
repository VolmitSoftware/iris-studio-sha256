import 'dart:io';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/recipes.dart';

void main(List<String> args) {
  final root = Directory(args.single);
  var pack =
      (Creation(Foundation.overworld)
            ..key = 'samples'
            ..name = 'Samples')
          .build();
  for (final (i, name) in recipeTemplates.indexed) {
    final recipe = Recipe(recipeTemplate(name));
    final model = Growth(pack, recipe, 32, 1).model();
    if (recipe.issues.isNotEmpty || model.voxels.isEmpty) {
      throw StateError('$name failed: ${recipe.issues}');
    }
    print(
      '$name · ${recipe.nodes.length} parts, ${model.voxels.length} preview blocks',
    );
    pack = pack.write('procedural/examples/$i.json', recipe.doc);
  }
  for (final entry in pack.files.entries) {
    final file = File('${root.path}/${entry.key}');
    file.createSync(recursive: true, exclusive: true);
    file.writeAsBytesSync(entry.value);
  }
}
