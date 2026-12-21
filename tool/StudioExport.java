import art.arcane.iris.pack.PackValidator;
import art.arcane.iris.pack.datapack.export.*;
import art.arcane.volmlib.util.io.IO;
import art.arcane.iris.pack.loading.IrisData;
import art.arcane.iris.pack.PackExportClosure;
import com.google.gson.JsonParser;
import org.zeroturnaround.zip.ZipUtil;
import com.google.gson.Gson;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.zip.ZipFile;

/** One process per export. Both platform and export roots are disposable. */
public final class StudioExport {
    private final Path root = Path.of(".").toAbsolutePath().normalize();
    private final Path output = root.resolve("product");
    private final List<String> errors = new ArrayList<>();
    private final List<String> warnings = new ArrayList<>();
    private final LinkedHashMap<String,Object> report = new LinkedHashMap<>();

    public static void main(String[] args) {
        var job = new StudioExport();
        try {
            StudioObjects.initialize(job.root);
            job.run(args);
        } catch (Throwable error) {
            error.printStackTrace();
            job.errors.add(error.toString());
        }
        try {
            job.report.put("errors", job.errors);
            job.report.put("warnings", job.warnings);
            Files.writeString(job.root.resolve("preview.bin"), new Gson().toJson(job.report));
        } catch (IOException error) {
            error.printStackTrace();
            System.exit(1);
        }
        System.exit(0);
    }

    private static void progress(String text) {
        System.out.println("STUDIO_PROGRESS " + text);
    }

    private void run(String[] args) throws IOException {
        String key = args[0];
        if (!key.matches("[a-z0-9_-]{1,64}")) throw new IllegalArgumentException("Invalid dimension key");
        var source = root.resolve("input");
        progress("Checking files and references with Iris");
        var validation = PackValidator.validateForPackaging(source.toFile());
        warnings.addAll(validation.getWarnings());
        errors.addAll(validation.getBlockingErrors());
        report.put("version", validation.getMinecraftVersion());
        if (!validation.isLoadable()) return;
        switch (args[1]) {
            case "validate" -> { return; }
            case "package" -> {
                progress("Compiling " + key + ".iris");
                compile(source, key, Boolean.parseBoolean(args[2]));
                verifyPackage(key);
            }
            case "datapack" -> {
                var request = WorldgenExportRequest.builder()
                        .pack(source).dimension(key).version(args[2]).mode(args[3])
                        .namespace(args[4]).objects(Boolean.parseBoolean(args[5]))
                        .exportRoot(root.resolve("datapacks")).build();
                var result = WorldgenDatapackExporter.create().export(request, new WorldgenExportProgress() {
                    public void stage(String stage) { progress("Datapack   •   " + stage); }
                    public void resources(int done, int total) {
                        if (done == total || done % 100 == 0) progress("Writing " + done + " of " + total);
                    }
                });
                report.put("diagnostics", result.diagnostics());
                if (!result.isSuccess()) {
                    errors.add(result.message());
                    return;
                }
                Files.move(result.output(), output);
                try (var zip = new ZipFile(output.toFile())) {
                    if (zip.getEntry("pack.mcmeta") == null) throw new IOException("Missing pack.mcmeta");
                    report.put("entries", zip.size());
                }
            }
            default -> throw new IllegalArgumentException("Unknown export operation");
        }
    }

    // Keep the modded packager's root layout and snippet references. Copy
    // the selected resource graph byte-for-byte except for JSON minification.
    private void compile(Path source, String key, boolean minify) throws IOException {
        var stage = Files.createDirectory(root.resolve("stage"));
        var hashes = new StringBuilder();
        var data = IrisData.openRuntime(source.toFile());
        var metadata = new LinkedHashMap<String, Object>();
        try {
            var dimension = data.getDimensionLoader().load(key, false);
            if (dimension == null) throw new IOException("Could not load " + key);
            for (var id : PackExportClosure.collectDimensionKeys(dimension)) {
                if (data.getDimensionLoader().load(id, false) == null) throw new IOException("Missing dimension " + id);
            }
            metadata.put("version", dimension.getVersion());
        } finally {
            data.close();
        }
        try (var files = Files.walk(source)) {
            for (var input : files.filter(Files::isRegularFile).sorted().toList()) {
                var relative = source.relativize(input);
                if (relative.getNameCount() < 2 || relative.startsWith("snippet") ||
                        relative.toString().startsWith(".")) continue;
                var target = stage.resolve(relative);
                Files.createDirectories(target.getParent());
                if (minify && input.toString().endsWith(".json")) {
                    var json = JsonParser.parseString(Files.readString(input)).toString();
                    Files.writeString(target, json);
                    hashes.append(IO.hash(json));
                } else {
                    Files.copy(input, target);
                    hashes.append(IO.hash(target.toFile()));
                }
            }
        }
        hashes.append(PackExportClosure.copySnippets(source.toFile(), stage.toFile()));
        metadata.put("hash", IO.hash(hashes.toString()));
        metadata.put("time", System.currentTimeMillis());
        Files.writeString(stage.resolve("package.json"), new Gson().toJson(metadata));
        ZipUtil.pack(stage.toFile(), output.toFile(), 9);
    }

    private void verifyPackage(String key) throws IOException {
        progress("Validating the compiled archive");
        var folder = Files.createDirectories(root.resolve("verify").resolve(key));
        try (var zip = new ZipFile(output.toFile())) {
            for (var member : zip.stream().toList()) {
                if (member.isDirectory()) continue;
                var file = folder.resolve(member.getName()).normalize();
                if (!file.startsWith(folder)) throw new IOException("Unexpected path in package");
                Files.createDirectories(file.getParent());
                try (var input = zip.getInputStream(member)) { Files.copy(input, file); }
            }
            report.put("entries", zip.size());
        }
        if (!Files.exists(folder.resolve("dimensions/" + key + ".json")) ||
                !Files.exists(folder.resolve("package.json"))) throw new IOException("Incomplete Iris package");
        var validation = PackValidator.validateForPackaging(folder.toFile());
        for (var message : validation.getBlockingErrors()) errors.add("Compiled pack   •   " + message);
        for (var message : validation.getWarnings()) warnings.add("Compiled pack   •   " + message);
    }
}
