import 'dart:convert';
import 'dart:typed_data';

import 'package:iris_studio/creation.dart';
import 'package:iris_studio/iob.dart';
import 'package:iris_studio/recipes.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

void main() {
  final pack =
      (Creation(Foundation.overworld)
            ..key = 'sample'
            ..name = 'Sample')
          .build();
  Recipe from(String name) => Recipe(Schemas.copy(recipeTemplate(name)));
  test('object templates and isolated subtree previews are repeatable', () {
    for (final name in recipeTemplates) {
      final recipe = from(name);
      expect(recipe.issues, isEmpty, reason: name);
      final growth = Growth(pack, recipe, 42, 0);
      expect(growth.clipped, isFalse, reason: name);
      expect(growth.model().voxels, isNotEmpty, reason: name);
      expect(
        growth.model().voxels,
        Growth(pack, recipe, 42, 0).model().voxels,
        reason: name,
      );
    }
    final growth = Growth(pack, from('Branching oak'), 42, 0);
    final leaves = growth.model('parts.0.children.1').voxels;
    expect(leaves, isNotEmpty);
    expect(leaves.every((v) => v.block.endsWith('leaves')), isTrue);
  });
  test('moves retain extension properties and copy constraints', () {
    final recipe = from('Branching oak');
    final root = recipe.nodes.first;
    final copy = recipe.nodes.firstWhere((p) => p.isCopy);
    expect(() => recipe.remove(copy), throwsStateError);
    expect(() => recipe.move(root, copy), throwsStateError);
    expect(() => recipe.remove(root), throwsStateError);
    final leaf = recipe.nodes.last;
    leaf.data['futureSetting'] = {'test': 13};
    final destination = recipe.move(leaf, copy);
    final fresh = Recipe(recipe.doc);
    expect(fresh.byKey(destination).data['futureSetting'], {'test': 13});
    expect(fresh.issues, isEmpty);
  });
  test('role rename and graft preserve independent materials', () {
    final recipe = from('Branching oak');
    final other = from('Tall spruce');
    final selected = recipe.nodes.first;
    recipe.graft(selected, other.template(other.nodes.first));
    final combined = Recipe(recipe.doc);
    expect(combined.issues, isEmpty);
    expect(combined.roles, containsAll(['wood', 'wood-2', 'crown', 'crown-2']));
    combined.renameRole('wood', 'bark');
    expect(combined.doc['rootRole'], 'bark');
    expect(combined.nodes.first.data['role'], 'bark');
    expect(other.nodes.first.data['role'], 'wood');
  });
  test('mutation respects locks and keeps ranges and keyframe positions', () {
    final recipe = from('Branching oak');
    final start = recipe.nodes.first.shape;
    final length = Schemas.copy(start['length']);
    final taper = Schemas.copy(start['taper']);
    recipe.vary(19, {'length'});
    expect(start['length'], length);
    expect(start['taper'], isNot(taper));
    expect(start['taper'][1].first, taper[1].first);
    expect(
      recipeValue([
        [0, 0],
        [.5, 10],
        [1, 0],
      ], .25),
      5,
    );
    expect(recipeValue({'shape': 'power', 'exponent': 2}, .5), .25);
    for (final shape in curveShapes.keys) {
      expect(
        recipeValue(<String, dynamic>{'shape': shape}, .3).isFinite,
        isTrue,
      );
    }
  });
  test(
    'IOB signed coordinates, directional states, legacy and missing palettes',
    () {
      Uint8List model(bool v2, {int index = 0}) {
        final out = BytesBuilder();
        void integer(int n) =>
            out.add((ByteData(4)..setInt32(0, n)).buffer.asUint8List());
        void short(int n) =>
            out.add((ByteData(2)..setInt16(0, n)).buffer.asUint8List());
        void text(String s) {
          short(s.length);
          out.add(utf8.encode(s));
        }

        const block = 'minecraft:oak_log[axis=x]';
        integer(4);
        integer(7);
        integer(4);
        if (v2) {
          text('Iris V2 IOB;');
          short(1);
          text(block);
        }
        integer(1);
        short(-2);
        short(0);
        short(1);
        if (v2) {
          short(index);
          integer(0);
        } else {
          text(block);
        }
        return out.takeBytes();
      }

      for (final file in [model(false), model(true)]) {
        final item = FixedObject.read(file);
        expect(item.model.voxels.single, (
          x: -2,
          y: 0,
          z: 1,
          block: 'minecraft:oak_log[axis=x]',
        ));
      }
      expect(
        () => FixedObject.read(model(true, index: 1)),
        throwsFormatException,
      );
      expect(() => FixedObject.read(Uint8List(0)), throwsFormatException);
    },
  );
}
