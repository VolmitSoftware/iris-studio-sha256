import art.arcane.iris.pack.loading.IrisData;
import art.arcane.iris.generation.geometry.IrisBlockVector;
import art.arcane.iris.probe.StubPlatform;
import art.arcane.iris.spi.IrisPlatforms;
import art.arcane.iris.spi.IrisServices;
import art.arcane.iris.generation.runtime.MeteredCache;
import art.arcane.iris.generation.runtime.PreservationRegistry;
import java.io.File;
import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Comparator;

public class StudioObjects {
    static void initialize(Path root) {
        StubPlatform.bindGenerationStateHandlers();
        StubPlatform.errorSink(Throwable::printStackTrace);
        IrisPlatforms.bind(new StubPlatform(root.resolve("platform").toFile()));
        IrisServices.register(PreservationRegistry.class, new PreservationRegistry() {
            public void register(Thread thread) {}
            public void register(java.util.concurrent.ExecutorService service) {}
            public void registerCache(MeteredCache cache) {}
            public void dereference() {}
        });
    }

    public static void main(String[] args) {
        try {
            initialize(Path.of(".").toAbsolutePath());
            var pack = IrisData.get(new File(args[0]));
            try (var out = Files.newBufferedWriter(Path.of(args[2]))) {
                var variants = pack.objectVariants(args[1]);
                if (variants.isEmpty()) throw new IOException("No loadable model for " + args[1]);
                for (var variant : variants) {
                    out.write("variant\n");
                    var blocks = variant.getBlocks();
                    var positions = new java.util.ArrayList<IrisBlockVector>();
                    blocks.keys().forEach(positions::add);
                    positions.sort(Comparator.comparingInt(IrisBlockVector::getBlockY)
                            .thenComparingInt(p -> p.getBlockX() + p.getBlockZ())
                            .thenComparingInt(IrisBlockVector::getBlockX));
                    for (var pos : positions) {
                        var block = blocks.get(pos);
                        if (!block.isAir()) {
                            out.write(pos.getBlockX() + " " + pos.getBlockY() + " " + pos.getBlockZ() + " " + block.key() + "\n");
                        }
                    }
                }
            } finally {
                pack.close();
            }
        } catch (Throwable error) {
            error.printStackTrace();
            System.exit(1);
        }
        System.exit(0);
    }
}
