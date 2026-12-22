"""Run from desktop/check_mcp.dart against the Test Valley browser export."""
import asyncio
import base64
import os
from pathlib import Path
from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client

async def main():
    config = StdioServerParameters(command=os.environ['IRIS_STUDIO_MCP'],
        env={'IRIS_STUDIO_SUPPORT': os.environ['IRIS_STUDIO_SUPPORT']})
    async with stdio_client(config) as streams, ClientSession(*streams) as client:
        await client.initialize()
        tools = await client.list_tools()
        assert len(tools.tools) >= 16
        assert len((await client.list_resources()).resources) == 3
        assert len((await client.list_resource_templates()).resourceTemplates) == 2
        assert len((await client.list_prompts()).prompts) == 2
        await client.read_resource('iris://draft/project')
        await client.get_prompt('review_pack', {'task':'review'})
        async def call(name, **args):
            reply = await client.call_tool('iris_'+name, args)
            if reply.isError:
                raise ValueError(name,reply.content[0].text)
            print(name, args.get('path',''), flush=True)
            if len(reply.content)>1:
                data=base64.b64decode(reply.content[1].data)
                assert data.startswith(b'\x89PNG')
                Path('../build/mcp-'+args.get('path',name).split('/')[0]+'.png').write_bytes(data)
            return reply.structuredContent
        project=await call('project')
        assert project['engine'] and project['editing']
        assert (await call('catalog',query='stone'))['items']
        assert (await call('list',type='biomes'))['items']
        path='procedural/trees/canopy.json'
        await call('schema',path=path)
        await call('references',path=path)
        await call('read',path=path)
        tree=await call('render',path=path,seed=1337)
        assert tree['blocks']>0
        await call('render',path=path,bounds={'y':[tree['floor'],tree['floor']]},seed=1337)
        await call('render',path='objects/landmark.iob')
        await call('render',path='generators/terrain.json')
        await call('render',path='caves/halls.json')
        await call('render',path='structures/landmark.json')
        await call('map',layer='BIOME')
        water=await call('map',layer='RIVER',x=-256,z=256,surfaceMaterials=True)
        assert water['surfaceMaterials'] and sum(water['materialSamples'].values())>0
        features=await call('map',layer='RIVER',x=-256,z=256,surfaceMaterials=False)
        assert not features['surfaceMaterials'] and features['materialSamples']==water['materialSamples']
        assert water['center']==[-256,256] and water['scale']==1 and water['complete']
        assert any(row['path'].startswith('water/') for row in water['shares'])
        world=await call('region',x=-1)
        assert world['limits']['x']==[-512,-1]
        await call('region',x=-1,bounds={'x':[-260,-230],'y':[-16,48],'z':[0,31]})
        await call('region',x=-1,walk=True,fov=80)
        for target in ['regions/uplands.json', 'dimensions/test-valley.json']:
            focused = await call('region', path=target, x=-1, z=0)
            assert focused['source']=='Iris' and focused['blocksAcross']==512
            assert focused['path']==target and focused['region']==[-1,0]
        await call('schema',type='biomes',pointer='/layers/0')
        assert (await call('catalog',block='oak_log'))['states']['axis']
        change = dict(op='create', path='objects/edited.iob',
            value={'size':[3,3,3],'voxels':[[0,0,0,'minecraft:gold_block']]})
        rev=project['revision']
        assert not (await call('edit',revision=rev,changes=[change],dryRun=True))['applied']
        applied=await call('edit',revision=rev,changes=[change])
        assert (await call('render',path=change['path']))['blocks']==1
        assert (await client.call_tool('iris_edit',{'revision':rev,'changes':[change]})).isError
        restored=await call('undo',revision=applied['revision'])
        assert restored['revision']==rev
        await call('validate')
        print('SDK, engine resources, map, negative region and cached crop passed.')
asyncio.run(main())
