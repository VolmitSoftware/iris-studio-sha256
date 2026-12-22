import 'dart:io';

import 'package:image/image.dart' as im;
import 'package:iris_studio/creation.dart';
import 'package:iris_studio/jigsaw_kits.dart';
import 'package:iris_studio/live_region.dart';
import 'package:iris_studio/mojang_io.dart';
import 'package:iris_studio/materials.dart';
import 'package:iris_studio/noise.dart';
import 'package:iris_studio/pack.dart';
import 'package:iris_studio/region.dart';
import 'package:iris_studio/resource_render.dart';
import 'package:iris_studio/resources.dart';
import 'package:iris_studio/schema.dart';
import 'package:test/test.dart';

Future<void> main() async {
  final atlas=await repositoryAtlas('..');
  final noise=NoiseAtlas(File('lib/assets/noise.zip').readAsBytesSync());
  final schemas=Schemas(File('lib/assets/schemas.zip').readAsBytesSync());
  final world=(Creation(Foundation.overworld)..name='Hills'..key='hills'
    ..trees=true..flowers=true..spawns=true..caves=true..landShare=1).build();
  final pack=world.insertKit('ruins',jigsawTemplates[2],parent:world.dimension)
      .write('expressions/waves.json',{'expression':'0.5+sin(x/37)*cos(y/42)*0.5'})
      .write('blocks/flower.json',{'block':'minecraft:poppy'})
      .write('markers/night.json',{'spawners':['night']})
      .write('images/map.png',im.encodePng(im.Image(width:4,height:4,numChannels:3)
        ..setPixelRgb(1,1,250,182,41)))
      .write('image-maps/sample.json',{'type':'RGB_HEIGHT','source':'map','outOfBounds':'MIRROR'})
      .write('mods/rock.json',{'blockReplacers':[{
        'find':[{'block':'stone'}],
        'replace':{'palette':[{'block':'sandstone'}]},
      }]});
  ResourceRenderer render(Pack p)=>ResourceRenderer(p,atlas,noise,1337,small:true);
  for(final type in [...schemas.types,'objects','images']) {
    test('renders $type from an unexported draft',(){
      final key=pack.files.keys.firstWhere((k)=>k.startsWith('$type/'));
      final preview=render(pack).render(key);
      final image=im.decodePng(preview.png)!;
      expect(image.any((p)=>p.a!=0),isTrue,reason:key);
      expect(preview.title,isNot('Settings'),reason:key);
    });
  }
  test('crops are registered to the same projected model and support cancellation',() async {
    final scene=render(pack).render('biomes/starter.json').scene!;
    final full=scene.overview(8);
    final crop=RegionCrop(scene.width~/2-6,scene.height~/2-6,12,12,8);
    final patch=(await scene.detail(crop,()=>true))!;
    for(int i=0;i<patch.height;i++) {
      final offset=(crop.top*8+i)*full.width + crop.left*8;
      expect(patch.rgba.sublist(i*patch.width,(i+1)*patch.width),
          full.rgba.sublist(offset,offset+patch.width));
    }
    expect(await scene.detail(crop,()=>false),isNull);
    final dense=atlas.render('oak_leaves',const {},4);
    expect(dense.width,272);
    expect(dense.any((p)=>p.a==0),isTrue);
    final edge=atlas.render('stone',const {},4);
    expect(edge.getPixel(135,8).a,255);
    expect(edge.getPixel(132,8).a,0);
  });
  test('linked edits change the image, missing models report the broken link',(){
    const key='biomes/starter.json';
    final before=render(pack).render(key).png;
    final next=pack.write(key,{'layers':[{'palette':[{'block':'sand'}]}]});
    expect(render(next).render(key).png,isNot(equals(before)));
    const missing='jigsaw-pieces/missing.json';
    expect(()=>render(pack.write(missing,{'object':'missing'})).render(missing),throwsFormatException);
  });
  test('metadata is hidden from navigation and retained in the archive',(){
    final hidden=['README.md','IrisDimensions-license.md','Schema.json','foo.code-workspace',
      '.idea/a.xml','.github/ci.yml','.iris/b.json','.DS_Store','.gitignore','biomes/.DS_Store'];
    final input=Pack(pack.key,{...pack.files,for(final name in hidden) name:encodeDocument({})});
    final index=PackInspector(schemas).index(input);
    expect(index.visibleFiles,unorderedEquals(pack.files.keys));
    expect(index.children[''],isNot(contains('.iris')));
    expect(Pack.unzip(input.zip()).files.keys,containsAll(hidden));
  });
  test('palette sketches include interior layers and their bottom faces', () {
    final sample = PaletteSample(pack, [
      {'palette': [{'block': 'snow_block'}]},
      {'palette': [{'block': 'stone'}], 'minHeight': 3, 'maxHeight': 3},
    ], 1);
    final volume = RegionVolume.model(sample.model);
    expect(sample.model.voxels.length, 22 * 14 * 4);
    for (int y = -3; y < 0; y++) {
      expect(volume.block(11, 11, y), endsWith('stone'));
    }
    expect(volume.block(11, 11, 0), endsWith('snow_block'));
  });
  test('the biome region targets an unassigned biome without modifying the draft', () async {
    const file = 'biomes/unused/bright.json';
    final sample = world.write(file, {
      'layers': [{'palette': [{'block': 'gold_block'}]}],
    });
    final focused = terrainSource(sample, file);
    expect(focused.read(focused.dimension)['focus'], 'unused/bright');
    expect(sample.read(sample.dimension).containsKey('focus'), isFalse);
    for (final name in sample.files.keys.where((f) => f != sample.dimension)) {
      expect(focused.files[name], same(sample.files[name]));
    }
    final area = await estimateRegion((pack: focused, seed: 12, x: 0, z: 0), () => true);
    expect(area.width, 512);
    for (final x in [0, 255, 511]) {
      for (final z in [0, 255, 511]) {
        expect([for (int y = 0; y < area.height; y++) area.block(x,z,area.floor+y)],
            contains(endsWith('gold_block')));
      }
    }
  });
  test('MCA sketch samples placements, cave openings and every chunk offline',() async {
    final area=await estimateRegion((pack:world,seed:1337,x:-32,z:0),()=>true,noise:noise);
    expect(area.width,512);
    expect(area.regionX,-1);
    expect(area.palette.any((key)=>key.contains('oak_leaves')),isTrue);
    bool caves=false, trees=false;
    for(int x=0;x<512;x+=4) {
      for(int z=0;z<512;z+=4) {
        if(area.block(x,z,-10).endsWith('air')) caves=true;
        if(!trees) {
          for(int y=64;y<120;y++) {
            if(area.block(x,z,y).contains('oak_leaves')) trees=true;
          }
        }
      }
    }
    expect(caves,isTrue);
    expect(trees,isTrue);
  });
}
