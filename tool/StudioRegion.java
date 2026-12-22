package art.arcane.iris.probe;

import art.arcane.iris.generation.runtime.Engine;
import art.arcane.volmlib.nativelib.terrain.NativeBlockState;
import java.io.BufferedOutputStream;
import java.io.DataOutputStream;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.stream.IntStream;

/** An aligned Anvil footprint, stored as vertical runs so scrubbing never calls Iris. */
final class StudioRegion {
    private record Tile(String[] names, int[] runs) {}

    static void write(Engine engine, int x, int z, int size, Path file, StudioPools pools) throws IOException {
        if (size != 32 && size != 8 && size != 4) throw new IllegalArgumentException("Invalid chunk width");
        int cx = Math.floorDiv(x, size) * size, cz = Math.floorDiv(z, size) * size;
        int height = engine.getTarget().getHeight();
        int count = size * size;
        AtomicInteger done = new AtomicInteger();
        Tile[] tiles = IntStream.range(0, count).parallel().mapToObj(i -> {
            var chunk = RealPackProbeSupport.generateChunk(engine, cx + i / size, cz + i % size);
            pools.record(engine, chunk);
            int[] runs = new int[256 * 16];
            int next = 0;
            var names = new LinkedHashMap<String, Integer>();
            for (int dx = 0; dx < 16; dx++) {
                for (int dz = 0; dz < 16; dz++) {
                    NativeBlockState last = null;
                    String previous = null;
                    for (int y = 0; y < height; y++) {
                        var state = chunk.blocks().get(dx, y, dz);
                        if (y != 0 && state == last) continue;
                        last = state;
                        String key = state == null ? "minecraft:air" : state.key();
                        if (key.equals(previous)) continue;
                        previous = key;
                        int index = names.computeIfAbsent(key, k -> names.size());
                        if (next == runs.length) runs = Arrays.copyOf(runs, next * 2);
                        runs[next++] = (index << 16) | y;
                    }
                }
            }
            int progress = done.incrementAndGet();
            if (progress % size == 0) System.out.println("STUDIO_PROGRESS Generated " + progress + " of " + count + " chunks");
            return new Tile(names.keySet().toArray(String[]::new), Arrays.copyOf(runs, next));
        }).toArray(Tile[]::new);
        var palette = new LinkedHashMap<String, Integer>();
        for (Tile tile : tiles) {
            for (String key : tile.names) palette.computeIfAbsent(key, k -> palette.size());
        }
        if (palette.size() > 65535) throw new IOException("Region palette overflow");
        try (var out = new DataOutputStream(new BufferedOutputStream(Files.newOutputStream(file)))) {
            out.writeInt(0x49525331);
            out.writeInt(cx);
            out.writeInt(cz);
            out.writeInt(engine.getMinHeight());
            out.writeShort(height);
            out.writeShort(size);
            out.writeInt(palette.size());
            for (String key : palette.keySet()) out.writeUTF(key);
            // In chunk X/Z, then local X/Z order. Every column starts at 0.
            for (Tile tile : tiles) {
                int[] ids = Arrays.stream(tile.names).mapToInt(palette::get).toArray();
                for (int run : tile.runs) {
                    out.writeInt(Integer.reverseBytes((ids[run >>> 16] << 16) | (run & 65535)));
                }
            }
        }
    }
}
