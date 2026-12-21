import art.arcane.iris.generation.noise.NoiseStyle;
import art.arcane.volmlib.util.math.RNG;

import java.nio.file.Files;
import java.nio.file.Path;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/** Offline style swatches. Each tile samples a 512-block field at seed 1337. */
public class NoiseAtlas {
    public static void main(String[] args) throws Exception {
        int size = 160;
        int count = 0;
        try (var out = new ZipOutputStream(Files.newOutputStream(Path.of(args[0])))) {
            for (NoiseStyle style : NoiseStyle.values()) {
                var source = style.create(new RNG(1337));
                var tile = new byte[size * size];
                for (int y = 0; y < size; y++) {
                    for (int x = 0; x < size; x++) {
                        double sample = source.noise((x - size / 2) * 512d / size, (y - size / 2) * 512d / size);
                        tile[y * size + x] = (byte) Math.round(Math.clamp(sample, 0, 1) * 255);
                    }
                }
                var entry = new ZipEntry(style.name());
                entry.setTime(0);
                out.putNextEntry(entry);
                out.write(tile);
                out.closeEntry();
                count++;
            }
        }
        System.out.println("Sampled " + count + " Iris styles");
    }
}
