import art.arcane.iris.pack.loading.IrisData;
import art.arcane.iris.pack.schema.SchemaBuilder;
import art.arcane.iris.probe.StubPlatform;
import art.arcane.iris.spi.IrisPlatforms;
import art.arcane.iris.spi.IrisServices;
import art.arcane.iris.generation.runtime.*;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Set;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

class Schemas {
    public static void main(String[] args) throws Exception {
        Path root = Files.createTempDirectory(Path.of("build"), "schema-");
        StubPlatform.bindGenerationStateHandlers();
        StubPlatform.errorSink(Throwable::printStackTrace);
        IrisPlatforms.bind(new StubPlatform(root.resolve("platform").toFile()));
        IrisServices.register(PreservationRegistry.class, new PreservationRegistry() {
            public void register(Thread thread) {}
            public void register(java.util.concurrent.ExecutorService service) {}
            public void registerCache(MeteredCache cache) {}
            public void dereference() {}
        });
        var pack = IrisData.get(root.resolve("blank").toFile());
        if (pack.getLoaders().isEmpty()) throw new IllegalStateException("No registered Iris loaders");
        try (var zip = new ZipOutputStream(Files.newOutputStream(Path.of(args[0])))) {
            for (var loader : pack.getLoaders().values()) {
                String folder = loader.getFolderName();
                if (Set.of("objects", "images", "matter").contains(folder)) continue;
                var schema = new SchemaBuilder(loader.getObjectClass(), pack).construct();
                System.out.println(folder);
                var file = new ZipEntry(folder + ".json");
                file.setTime(0);
                zip.putNextEntry(file);
                zip.write(schema.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));
                zip.closeEntry();
            }
        } finally {
            pack.close();
        }
    }
}
