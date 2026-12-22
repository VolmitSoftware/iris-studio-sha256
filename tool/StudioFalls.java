package art.arcane.iris.generation.mantle;

import art.arcane.iris.generation.hydrology.raster.ChunkWaterRaster;
import art.arcane.iris.generation.hydrology.raster.FluidSeams;
import art.arcane.iris.generation.runtime.Engine;

/** Query the same fall plan as the terrain pass without generating a chunk.
 * A fall can cover a sealed riverbed with a different material. */
public final class StudioFalls {
    private StudioFalls() {}

    public static String[] surface(Engine engine, int cx, int cz, ChunkWaterRaster own) {
        if (!MantleHydrologyComponent.isEnabledFor(engine.getDimension())) return null;
        var complex = engine.getComplex();
        if (!complex.allowsMantleChunkWrite(cx, cz)) return null;
        var runtime = complex.getHydrologyRuntime();
        var around = new ChunkWaterRaster[9];
        for (int slot = 0; slot < around.length; slot++) {
            var raster = slot == 4 ? own : runtime.rasterSnapshot(cx + slot % 3 - 1, cz + slot / 3 - 1);
            if (raster.provisional()) return null;
            around[slot] = raster;
        }
        int[] heads = new int[18 * 18];
        complex.effectiveWaterHeads(cx, cz, around, heads);
        var falls = MantleHydrologyComponent.plan(cx, cz, engine.getTarget().getHeight(), heads);
        if (falls == null) return null;
        String[] materials = new String[256];
        var planner = complex.getSubterrainPlanner();
        for (int i = 0; i < materials.length; i++) {
            if (!falls.falling(i)) continue;
            if (planner != null && !planner.isEmpty()) {
                int y = falls.top()[i];
                while (y >= falls.bottom()[i] &&
                        planner.sample(falls.blockX(i), y + engine.getWorld().minHeight(), falls.blockZ(i)).owned()) y--;
                if (y < falls.bottom()[i]) continue;
            }
            int x = falls.sourceX(i), z = falls.sourceZ(i);
            var source = around[((z >> 4) - cz + 1) * 3 + (x >> 4) - cx + 1];
            var profile = FluidSeams.fallingFluid(runtime.settings().seams(),
                    source.fluid(x & 15, z & 15), own.fluid(i & 15, i >> 4));
            // The legend groups still and falling levels of the same fluid.
            materials[i] = complex.resolveWaterFluid(profile, x, z).key();
        }
        return materials;
    }
}
