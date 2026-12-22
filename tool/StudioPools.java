package art.arcane.iris.probe;

import art.arcane.iris.generation.hydrology.cave.HydrologyCaveAction;
import art.arcane.iris.generation.hydrology.cave.HydrologyCaveCell;
import art.arcane.iris.generation.runtime.Engine;

import java.util.BitSet;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/** The probe has no server generation history. Keep one bit per generated
 * pool column in this pack/seed session, including the fluid actually placed. */
final class StudioPools {
    private record Chunk(int x, int z) {}
    private final Map<Chunk, BitSet> columns = new ConcurrentHashMap<>();

    void record(Engine engine, RealPackProbeSupport.GeneratedChunk chunk) {
        var hydrology = engine.getDimension().getHydrology();
        if (hydrology == null || !hydrology.isEnabled() || hydrology.getDensity() <= 0) return;
        var wet = new BitSet(256);
        engine.getMantle().getMantle().iterateChunk(chunk.chunkX(), chunk.chunkZ(),
                HydrologyCaveCell.class, (x, y, z, cell) -> {
                    if (cell == null || cell.action() != HydrologyCaveAction.POOL_SOURCE) return;
                    var block = chunk.blocks().get(x, y, z);
                    if (block != null && (block.isFluid() || block.isWaterLogged())) {
                        wet.set(z * 16 + x);
                    }
                });
        var key = new Chunk(chunk.chunkX(), chunk.chunkZ());
        if (wet.isEmpty()) columns.remove(key);
        else columns.put(key, wet);
    }

    BitSet project(int centerX, int centerZ, int size, double step) {
        var pixels = new BitSet();
        double span = size * step;
        double left = centerX - span / 2, top = centerZ - span / 2;
        columns.forEach((chunk, wet) -> {
            double x = chunk.x * 16 - left, z = chunk.z * 16 - top;
            if (x >= span || z >= span || x + 16 <= 0 || z + 16 <= 0) return;
            for (int bit = wet.nextSetBit(0); bit >= 0; bit = wet.nextSetBit(bit + 1)) {
                double u = x + bit % 16, v = z + bit / 16;
                // Aggregate blocks at overview scales. When zoomed in, fill
                // exactly the pixels whose sample falls inside this block.
                int x0 = (int) (step >= 1 ? Math.floor(u / step) : Math.ceil(u / step));
                int z0 = (int) (step >= 1 ? Math.floor(v / step) : Math.ceil(v / step));
                int x1 = step >= 1 ? x0 + 1 : (int) Math.ceil((u + 1) / step);
                int z1 = step >= 1 ? z0 + 1 : (int) Math.ceil((v + 1) / step);
                if (x1 <= 0 || x0 >= size) continue;
                for (int row = Math.max(0, z0); row < Math.min(size, z1); row++) {
                    pixels.set(row * size + Math.max(0, x0), row * size + Math.min(size, x1));
                }
            }
        });
        return pixels;
    }
}
