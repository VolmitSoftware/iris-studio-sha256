package art.arcane.iris.probe;

import art.arcane.iris.generation.hydrology.cave.HydrologyCaveAction;
import art.arcane.iris.generation.hydrology.cave.HydrologyCaveCell;
import art.arcane.iris.generation.runtime.Engine;

import java.util.BitSet;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/** The probe has no server generation history. Retain the top generated
 * pool fluid in each column for the lifetime of this pack and seed. */
final class StudioPools {
    private record Chunk(int x, int z) {}
    record Projection(BitSet wet, BitSet lava) {
        Projection() { this(new BitSet(), new BitSet()); }
    }
    private final Map<Chunk, Projection> columns = new ConcurrentHashMap<>();

    void record(Engine engine, RealPackProbeSupport.GeneratedChunk chunk) {
        var hydrology = engine.getDimension().getHydrology();
        if (hydrology == null || !hydrology.isEnabled() || hydrology.getDensity() <= 0) return;
        var fluids = new Projection();
        // Mantle traversal order need not follow Y. A column can cross
        // both a deep lava pool and a shallower water pool.
        int[] top = new int[256];
        engine.getMantle().getMantle().iterateChunk(chunk.chunkX(), chunk.chunkZ(),
                HydrologyCaveCell.class, (x, y, z, cell) -> {
                    if (cell == null || cell.action() != HydrologyCaveAction.POOL_SOURCE) return;
                    var block = chunk.blocks().get(x, y, z);
                    if (block != null && (block.isFluid() || block.isWaterLogged())) {
                        int i = z * 16 + x;
                        if (y < top[i]) return;
                        top[i] = y;
                        fluids.wet.set(i);
                        fluids.lava.set(i, !block.isWater() && !block.isWaterLogged());
                    }
                });
        var key = new Chunk(chunk.chunkX(), chunk.chunkZ());
        if (fluids.wet.isEmpty()) columns.remove(key);
        else columns.put(key, fluids);
    }

    Projection project(int centerX, int centerZ, int size, double step) {
        var pixels = new Projection();
        double span = size * step;
        double left = centerX - span / 2, top = centerZ - span / 2;
        columns.forEach((chunk, fluids) -> {
            var wet = fluids.wet;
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
                    int from = row * size + Math.max(0, x0);
                    int to = row * size + Math.min(size, x1);
                    pixels.wet.set(from, to);
                    // At overview scales, retain a lava hazard even if
                    // a water pool also occupies the same pixel.
                    if (fluids.lava.get(bit)) pixels.lava.set(from, to);
                }
            }
        });
        return pixels;
    }
}
