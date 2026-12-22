package art.arcane.iris.probe;

import art.arcane.iris.generation.runtime.Engine;
import art.arcane.iris.generation.hydrology.query.HydrologyFeatureType;
import art.arcane.iris.pack.loading.IrisData;
import art.arcane.iris.pack.value.IrisDirection;
import art.arcane.iris.pack.value.IrisPosition;
import art.arcane.iris.structure.graph.StructureGraphCatalog;
import art.arcane.iris.structure.placement.StructureAssembler;
import art.arcane.iris.structure.placement.StructurePlacementGrid;
import art.arcane.iris.structure.placement.StructurePlacementScope;
import art.arcane.iris.generation.mantle.CavePreview;
import art.arcane.iris.generation.mantle.StudioFalls;
import art.arcane.iris.generation.noise.IrisGeneratorStyle;
import art.arcane.volmlib.util.math.RNG;
import java.util.function.DoubleBinaryOperator;
import art.arcane.iris.studio.map.StudioPicks;
import art.arcane.iris.studio.render.IrisRenderer;
import art.arcane.iris.studio.map.components.MapLabels;
import art.arcane.iris.studio.map.components.MapLayer;
import art.arcane.iris.studio.map.components.MapStyle;
import art.arcane.iris.studio.map.components.MapTile;
import art.arcane.iris.studio.map.components.MapTileRenderer;
import art.arcane.iris.studio.map.components.PickDisplay;
import art.arcane.iris.studio.map.components.StudioPoolOverlay;
import art.arcane.iris.studio.map.components.TileType;
import com.google.gson.Gson;

import javax.imageio.ImageIO;
import java.awt.image.BufferedImage;
import java.awt.image.DataBufferInt;
import java.io.BufferedReader;
import java.io.DataOutputStream;
import java.io.File;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.LinkedHashMap;
import java.util.Map;

/** One isolated, immutable pack and seed. No server, socket, or active world. */
public final class StudioPreview {
    private static final Gson JSON = new Gson();
    private static final Path RESULT = Path.of("preview.bin");
    private final String dimension;
    private final long seed;
    private final Engine engine;
    private final MapTileRenderer renderer;
    private final StudioPools pools = new StudioPools();

    private record TileKey(int x, int z, double step, int size, MapLayer layer) {}
    private TileKey last;
    private MapTile cached;
    private MapTileRenderer.TileRender pendingWater;
    private String measurements;
    private java.util.List<String> surfaceMaterials;
    private StudioPools.Projection poolPixels;
    private MapTile withPools;
    private boolean complete;
    private long waterRevision;
    private long lastSample;
    private Thread focus;
    private Partial partial;

    // Both images matter. A shaded pixel can change without changing its
    // feature, and a dimmed highlight can hide changes to the label grid.
    private record Partial(String[] command, BufferedImage labels, BufferedImage styled) {
        boolean matches(Partial other) {
            return other != null && Arrays.equals(command, other.command)
                    && samePixels(labels, other.labels) && samePixels(styled, other.styled);
        }

        private static boolean samePixels(BufferedImage a, BufferedImage b) {
            return a.getRaster().getDataBuffer() instanceof DataBufferInt left
                    && b.getRaster().getDataBuffer() instanceof DataBufferInt right
                    && Arrays.equals(left.getData(), right.getData());
        }
    }

    // The water map stops at the viewport. A falling column at its edge
    // can have its source in the next chunk, even with shading turned off.
    private boolean waterReady(MapTileRenderer.TileRender job, TileKey key) {
        if (!job.complete()) return false;
        if (key.layer().type() != TileType.RIVER || key.step() > 2) return true;
        var runtime = engine.getComplex().getHydrologyRuntime();
        if (!runtime.enabled()) return true;
        double radius = key.size() * key.step() / 2;
        int x0 = (int) Math.floor(key.x() - radius) >> 4;
        int z0 = (int) Math.floor(key.z() - radius) >> 4;
        int x1 = ((int) Math.ceil(key.x() + radius) - 1) >> 4;
        int z1 = ((int) Math.ceil(key.z() + radius) - 1) >> 4;
        boolean ready = true;
        for (int x = x0 - 1; x <= x1 + 1; x++) {
            ready &= !runtime.rasterPreview(x, z0 - 1).provisional();
            ready &= !runtime.rasterPreview(x, z1 + 1).provisional();
        }
        for (int z = z0; z <= z1; z++) {
            ready &= !runtime.rasterPreview(x0 - 1, z).provisional();
            ready &= !runtime.rasterPreview(x1 + 1, z).provisional();
        }
        return ready;
    }

    private long revision() {
        return renderer.previewRevision() + renderer.riverRevision();
    }

    // Ask Iris for the central chunk as a foreground sample. Its catchment
    // then takes priority over offscreen shading. Keep the command stream
    // available for a pan or a handoff to 3D while Iris plans it.
    private void focusWater(int x, int z) {
        if (focus != null && focus.isAlive()) return;
        var runtime = engine.getComplex().getHydrologyRuntime();
        if (!runtime.enabled()) return;
        focus = Thread.startVirtualThread(() -> {
            try (var lease = engine.acquireGenerationLease("studio_water");
                 var area = runtime.openPregeneration()) {
                // Keep world-generation prefetch settings from expanding a
                // single preview request beyond its contributing neighbors.
                area.bound(x >> 9, z >> 9, x >> 9, z >> 9);
                runtime.raster(x >> 4, z >> 4);
            } catch (Exception error) {
                System.err.println("Water focus failed: " + error);
            }
        });
    }

    private static String value(String token) {
        return token.equals("-") ? null : new String(java.util.Base64.getUrlDecoder().decode(token), StandardCharsets.UTF_8);
    }

    private StudioPreview(Engine engine, String dimension, long seed) {
        this.dimension = dimension;
        this.seed = seed;
        this.engine = engine;
        this.renderer = new MapTileRenderer(engine);
    }

    public static void main(String[] args) {
        int code = 0;
        ImageIO.setUseCache(false);
        try {
            run(args[0], Long.parseLong(args[1]), args);
        } catch (Throwable error) {
            error.printStackTrace();
            code = 1;
        }
        System.exit(code);
    }

    private static void run(String dimension, long seed, String[] args) throws Exception {
        progress("Validating the draft with Iris");
        try (var workspace = RealPackProbeSupport.openWorkspace(new File("input"), dimension, "[studio]")) {
            progress("Loading " + dimension + " and its generators");
            try (var session = workspace.openEngine(seed, false, "studio");
                 var reader = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
                if (args.length > 2 && args[2].equals("window")) {
                    new art.arcane.iris.studio.map.StudioWindow(session.engine(), dimension, workspace.pack().toPath())
                            .show(Integer.parseInt(args[3]), Integer.parseInt(args[4]), args[5],
                                    Boolean.parseBoolean(args[6]), args.length > 7 && args[7].equals("check"));
                    return;
                }
                var preview = new StudioPreview(session.engine(), dimension, seed);
                RealPackProbeSupport.drainReported();
                for (String line; (line = reader.readLine()) != null;) {
                    if (line.equals("quit")) break;
                    String[] request = line.split(" ");
                    // Generation writes the same result file and can add cave pools.
                    if (!request[0].equals("map")) preview.partial = null;
                    if (request[0].equals("chunk") || request[0].equals("region")) {
                        preview.surfaceMaterials = null;
                    }
                    int x = Integer.parseInt(request[1]);
                    int z = Integer.parseInt(request[2]);
                    switch (request[0]) {
                        case "chunk" -> preview.chunk(x, z);
                        case "region" -> StudioRegion.write(preview.engine, x, z, Integer.parseInt(request[3]), RESULT, preview.pools);
                        case "map" -> preview.map(x, z, request);
                        case "noise" -> noise(preview.engine.getData(), seed, x, z, request);
                        case "cave" -> preview.cave(x, z, request);
                        case "assemble" -> preview.assemble(value(request[3]), Long.parseLong(request[4]));
                        default -> throw new IllegalArgumentException("Unknown preview operation");
                    }
                    for (var issue : RealPackProbeSupport.drainReported()) {
                        System.err.println("Iris reported " + issue);
                    }
                    System.out.println("STUDIO_READY");
                }
            }
        }
    }

    private static void progress(String message) {
        System.out.println("STUDIO_PROGRESS " + message);
    }

    private void chunk(int x, int z) throws Exception {
        progress("Generating chunk " + x + ", " + z);
        var chunk = RealPackProbeSupport.generateChunk(engine, x, z);
        pools.record(engine, chunk);
        progress("Reading " + chunk.height() + " levels");
        var header = new ChunkDump.Header(dimension, seed, engine.getMinHeight(), chunk.height());
        try (var writer = new ChunkDump.Writer(RESULT, header)) {
            writer.write(ChunkDump.capture(x, z, chunk.blocks(), chunk.biomes(), chunk.height()));
        }
    }

    private void assemble(String key, long assemblySeed) throws Exception {
        progress("Compiling " + key);
        try (var lease = engine.acquireGenerationLease("studio_replay")) {
            var data = engine.getData();
            var structure = data.getStructureLoader().load(key, false);
            if (structure == null) throw new IllegalArgumentException("Missing structure " + key);
            var graph = StructureGraphCatalog.compile(data, structure);
            progress("Assembling " + key);
            var replay = StructureAssembler.replay(graph, assemblySeed);
            // The public replay contains bounds, not rotations. Resolve the same
            // seed through the placement API to get the exact model transforms.
            var layout = StructureAssembler.forCompilation(graph, new IrisPosition(0, 0, 0))
                    .assemble(new RNG(assemblySeed));
            var transforms = layout.pieces().stream().map(piece -> Map.of(
                    "x", piece.getX(), "y", piece.getY(), "z", piece.getZ(),
                    "north", piece.getRotation().rotate(IrisDirection.NORTH_NEGATIVE_Z).name(),
                    "object", piece.getPiece().getObject())).toList();
            Files.writeString(RESULT, JSON.toJson(Map.of("replay", replay,
                    "transforms", transforms, "diagnostics", graph.getDiagnostics())));
        }
    }

    private void cave(int x, int z, String[] args) throws Exception {
        int y = Integer.parseInt(args[3]);
        var key = value(args[4]);
        progress("Sampling " + (key == null ? "combined carving" : key));
        var volume = CavePreview.sample(engine, x, y, z, key == null ? CavePreview.COMBINED : key, Long.parseLong(args[5]));
        Map<String,Integer> biomes = new LinkedHashMap<>();
        int n = CavePreview.SIZE;
        try (var out = new DataOutputStream(new java.io.BufferedOutputStream(Files.newOutputStream(RESULT)))) {
            for (int j=0; j<n; j++) {
                for (int k=0; k<n; k++) {
                    for (int i=0; i<n; i++) {
                        out.writeByte(volume.cell(i, j, k).ordinal());
                        String biome = volume.biome(i, j, k);
                        int id = biome == null ? 0 : biomes.computeIfAbsent(biome, b -> biomes.size()+1);
                        out.writeShort(id);
                        if (volume.hasDensity()) out.writeFloat(volume.density(i,j,k));
                    }
                }
            }
        }
        Files.writeString(Path.of("cave.json"), JSON.toJson(Map.of(
                "origin", new int[]{volume.x0(), volume.y0(), volume.z0()}, "size", n,
                "seed", Long.toString(volume.seed()), "density", volume.hasDensity(), "biomes", biomes.keySet())));
    }

    // Keep this in sync with NoiseExplorerGUI.loadPackGeneratorSources().
    public static void noise(IrisData data, long seed, int x, int z, String[] args) throws Exception {
        var key = value(args[3]);
        double step = Double.parseDouble(args[4]);
        int size = Integer.parseInt(args[5]);
        if (size < 1 || size > 2048 || !Double.isFinite(step) || step <= 0) {
            throw new IllegalArgumentException("Invalid sampling grid");
        }
        var runtime = data.standalonePackRuntime();
        DoubleBinaryOperator sample;
        if (args[6].equals("image")) {
            var definition = data.getImageMapLoader().load(key);
            var image = data.getImageLoader().load(definition.getSource());
            var compiled = art.arcane.iris.generation.image.CompiledIrisImageMap.compile(definition, image);
            sample = compiled::sampleNormalized;
        } else if (args[6].equals("expression")) {
            if (data.getExpressionLoader().load(key) == null) throw new IllegalArgumentException("Missing " + key);
            var style = new IrisGeneratorStyle().setExpression(key).create(seed, runtime);
            sample = (a, b) -> style.noise(a, b);
        } else {
            var generator = data.getGeneratorLoader().load(key);
            if (generator == null) throw new IllegalArgumentException("Missing " + key);
            long mixedSeed = new RNG(seed).nextParallelRNG(3245).lmax();
            sample = (a, b) -> generator.getHeight(runtime, a, b, mixedSeed);
        }
        progress("Sampling " + key);
        try (var out = new DataOutputStream(new java.io.BufferedOutputStream(Files.newOutputStream(RESULT)))) {
            for (int j = 0; j < size; j++) {
                for (int i = 0; i < size; i++) {
                    out.writeFloat((float) sample.applyAsDouble(x + (i - size / 2) * step, z + (j - size / 2) * step));
                }
            }
        }
    }

    private record Subject(short id, String kind, String key, String name, int color) {}

    // A grid start is a candidate. Terrain, water and assembly checks happen
    // later, during generation. Count each chunk once even for overlapping rules.
    private void placementStarts(int x, int z, double span, String target) throws Exception {
        if (!(span > 0 && span <= 4096)) throw new IllegalArgumentException("Invalid placement extent");
        progress("Checking structure placements");
        long mantle = engine.getSeedManager().getMantle();
        int left = (int) Math.ceil((x - span / 2 - 8) / 16);
        int top = (int) Math.ceil((z - span / 2 - 8) / 16);
        var starts = new java.util.ArrayList<int[]>();
        for (int cz = top; cz * 16L + 8 < z + span / 2; cz++) {
            for (int cx = left; cx * 16L + 8 < x + span / 2; cx++) {
                for (var placement : StructurePlacementScope.placementsAt(engine, cx, cz)) {
                    if (placement.getDistribution() == null || !placement.hasIrisStructures()) continue;
                    if (!target.equals("*") && !placement.getStructures().contains(target)) continue;
                    if (StructurePlacementGrid.startsInChunk(placement, cx, cz, mantle)) {
                        starts.add(new int[]{cx, cz});
                        break;
                    }
                }
            }
        }
        Files.writeString(Path.of("starts.json"), JSON.toJson(starts));
    }

    // Resolve an entire chunk at a time so Iris can reuse its effective
    // water columns, including the configured seam at a fluid boundary.
    // Preview scope prevents a pointer inspection from starting generation.
    private java.util.List<String> surfaceMaterials(BufferedImage plain, java.util.Set<Integer> featureColors,
                                                     int size, double left, double top, double step) throws Exception {
        var complex = engine.getComplex();
        var runtime = complex.getHydrologyRuntime();
        if (!runtime.enabled()) return java.util.List.of();
        var indices = java.nio.ByteBuffer.allocate(size * size * 2);
        var palette = new LinkedHashMap<String, Integer>();
        int right = (int) Math.ceil(left + size * step) - 1;
        int bottom = (int) Math.ceil(top + size * step) - 1;
        // Iris ranks all features touched by a pixel. Only a block from
        // the winning feature can supply its color or measured material.
        var lakes = new java.util.HashSet<Long>();
        var plan = runtime.planPreview((int) Math.floor(left), (int) Math.floor(top), right, bottom);
        for (var lake : plan.lakes()) lakes.add(lake.id());
        var distance = new double[size * size];
        try (var ignored = runtime.preview()) {
            for (int cz = (int) Math.floor(top) >> 4; cz <= (bottom >> 4); cz++) {
                for (int cx = (int) Math.floor(left) >> 4; cx <= (right >> 4); cx++) {
                    var raster = runtime.rasterSnapshot(cx, cz);
                    if (raster.provisional() || raster.empty()) continue;
                    var falls = StudioFalls.surface(engine, cx, cz, raster);
                    for (int dz = 0; dz < 16; dz++) {
                        int z = (cz << 4) + dz;
                        int j0 = Math.max(0, (int) Math.floor((z - top) / step));
                        int j1 = Math.min(size, (int) Math.ceil((z + 1 - top) / step));
                        if (j0 >= j1) continue;
                        for (int dx = 0; dx < 16; dx++) {
                            if (raster.fluid(dx, dz) == null) continue;
                            int x = (cx << 4) + dx;
                            int i0 = Math.max(0, (int) Math.floor((x - left) / step));
                            int i1 = Math.min(size, (int) Math.ceil((x + 1 - left) / step));
                            if (i0 >= i1) continue;
                            var feature = switch (raster.role(dx, dz)) {
                                case CHANNEL -> runtime.channelType(raster.tier(dx, dz));
                                case POND -> lakes.contains(raster.featureId(dx, dz))
                                        ? HydrologyFeatureType.LAKE : HydrologyFeatureType.POND;
                                case INLET -> HydrologyFeatureType.SEA_INLET;
                                case MOUTH -> HydrologyFeatureType.MOUTH;
                                case WATERFALL -> HydrologyFeatureType.WATERFALL;
                                case CASCADE -> HydrologyFeatureType.CASCADE;
                                default -> null;
                            };
                            if (feature == null) continue;
                            int color = IrisRenderer.hydrologyFeatureColor(feature) & 0xffffff;
                            int id = 0;
                            for (int j = j0; j < j1; j++) {
                                for (int i = i0; i < i1; i++) {
                                    if ((plain.getRGB(i, j) & 0xffffff) != color) continue;
                                    // Match WaterMap's half-open sample bounds even at
                                    // fractional zoom where inverse division can round up.
                                    double u = left + i * step, v = top + j * step;
                                    if (x + 1 <= u || x >= left + (i + 1) * step ||
                                            z + 1 <= v || z >= top + (j + 1) * step) continue;
                                    int index = j * size + i;
                                    double a = x + .5 - (u + step / 2), b = z + .5 - (v + step / 2);
                                    double d = a * a + b * b;
                                    if (indices.getShort(index * 2) != 0 && distance[index] <= d) continue;
                                    if (id == 0) {
                                        String key = falls == null ? null : falls[dz * 16 + dx];
                                        if (key == null) key = complex.resolveWaterFluid(x, z).key();
                                        id = palette.computeIfAbsent(key, k -> palette.size() + 1);
                                        if (id > 65535) throw new IllegalStateException("Water material palette overflow");
                                    }
                                    distance[index] = d;
                                    indices.putShort(index * 2, (short) id);
                                }
                            }
                        }
                    }
                }
            }
        }
        // Match label precedence, including surface features without a
        // material sample (such as a dam). Never recolor them as cave fluid.
        var wet = poolPixels.wet();
        for (int i = wet.nextSetBit(0); i >= 0; i = wet.nextSetBit(i + 1)) {
            if (featureColors.contains(plain.getRGB(i % size, i / size) & 0xffffff)) continue;
            String key = poolPixels.lava().get(i) ? "minecraft:lava" : "minecraft:water";
            int id = palette.computeIfAbsent(key, k -> palette.size() + 1);
            if (id > 65535) throw new IllegalStateException("Water material palette overflow");
            indices.putShort(i * 2, (short) id);
        }
        if (!palette.isEmpty()) Files.write(Path.of("water.bin"), indices.array());
        return java.util.List.copyOf(palette.keySet());
    }

    private void map(int x, int z, String[] args) throws Exception {
        var previous = partial;
        partial = null;
        TileType type = TileType.valueOf(args[3]);
        double step = Double.parseDouble(args[4]);
        int size = Integer.parseInt(args[5]);
        if (size < 1 || size > 2048) throw new IllegalArgumentException("Invalid map dimensions");
        boolean shade = Boolean.parseBoolean(args[6]);
        String region = args.length > 10 ? value(args[10]) : null;
        String highlight = args.length > 11 ? value(args[11]) : null;
        String target = args.length > 14 ? value(args[14]) : null;
        boolean progressive = args.length > 15 && args[15].equals("progressive");
        if (target != null) placementStarts(x, z, step * size, target);
        var layer = region == null
                ? new MapLayer(type, null, PickDisplay.valueOf(args[9]), Boolean.parseBoolean(args[8]))
                : MapLayer.regionPreview(region, PickDisplay.valueOf(args[9]));
        var style = new MapStyle(shade, Boolean.parseBoolean(args[7]), null, renderer.defaultHeightRange());
        if (highlight != null && type != TileType.RIVER) {
            String key = highlight.substring(highlight.indexOf('/') + 1, highlight.lastIndexOf('.'));
            var kind = highlight.startsWith("regions/") ? MapLabels.Kind.REGION : MapLabels.Kind.BIOME;
            style = style.withHighlight(new MapStyle.Highlight(kind, key, key));
        }
        var query = new TileKey(x, z, step, size, layer);
        long revision = revision();
        boolean water = type == TileType.RIVER || layer.waterOverlay();
        if (!query.equals(last) || cached == null || (shade && !cached.hasHeights())
                || (water && (!complete || revision != waterRevision))) {
            progress("Sampling " + size + " × " + size + " map");
            // Keep resolved rasters and terrain samples across partial frames.
            // A pan or a change of scale always starts a different tile.
            boolean resume = pendingWater != null && query.equals(last) && (!shade || cached.hasHeights());
            if (!resume && type == TileType.RIVER && step <= 2) focusWater(x, z);
            var job = resume ? pendingWater
                    : renderer.prepareTile(x - size * step / 2, z - size * step / 2, step, size, layer, shade);
            if (!resume || revision != waterRevision) {
                lastSample = System.nanoTime();
                cached = job.render(() -> false);
                complete = waterReady(job, query);
            }
            if (type == TileType.RIVER && !complete) {
                progress("Planning surface water");
                long started = System.nanoTime();
                long budget = progressive ? 250_000_000L : 30_000_000_000L;
                while (!complete && System.nanoTime() - started < budget) {
                    Thread.sleep(40);
                    long next = revision();
                    // Retry periodically even if Iris dropped a speculative
                    // request and no completion advanced the revision.
                    if (next == revision && System.nanoTime() - lastSample < 1_000_000_000L) continue;
                    revision = next;
                    lastSample = System.nanoTime();
                    if (!job.complete()) cached = job.render(() -> false);
                    complete = waterReady(job, query);
                }
            }
            pendingWater = type == TileType.RIVER && !complete ? job : null;
            waterRevision = revision;
            last = query;
            if (!resume) measurements = null;
            surfaceMaterials = null;
        }
        MapTile tile = cached;
        double width = size * step * (args.length > 12 ? Double.parseDouble(args[12]) : 1);
        double height = size * step * (args.length > 13 ? Double.parseDouble(args[13]) : 1);
        String area = width + "/" + height;
        if (!area.equals(measurements)) {
            if (layer.type().drawsPickNoise()) progress("Measuring noise and picks");
            Files.writeString(Path.of("picks.json"), JSON.toJson(StudioPicks.measure(engine, layer, x, z, width, height)));
            measurements = area;
        }
        progress("Drawing " + type.name().toLowerCase().replace('_', ' '));
        // The Rivers layer reports water types, including dry cells, independently
        // of shading and borders. Use the renderer's own unshaded palette.
        BufferedImage plain = type == TileType.RIVER ? tile.image(MapStyle.PLAIN) : null;
        BufferedImage image = null;
        if (plain != null && progressive && !complete) {
            image = tile.image(style);
            partial = new Partial(args, plain, image);
            if (partial.matches(previous)) {
                System.out.println("STUDIO_UNCHANGED");
                return;
            }
        }
        Map<Short, Subject> labels = new LinkedHashMap<>();
        Map<Integer, Short> waterIds = new LinkedHashMap<>();
        if (plain != null) {
            for (var feature : IrisRenderer.mapWaterTypes()) {
                int color = IrisRenderer.hydrologyFeatureColor(feature) & 0xffffff;
                short id = (short) feature.code();
                String key = feature.key();
                labels.put(id, new Subject(id, "WATER", key,
                        Character.toUpperCase(key.charAt(0)) + key.substring(1).replace('_', ' '), color));
                waterIds.put(color, id);
            }
        }
        // Keep feature IDs independent of the material under the pointer.
        // A cached highlight reuses both the plain tile and its material file.
        if (surfaceMaterials == null) {
            poolPixels = water && step <= 16 ? pools.project(x, z, size, step) : new StudioPools.Projection();
            withPools = StudioPoolOverlay.apply(tile, renderer, step, poolPixels.wet(),
                    plain == null ? null : waterIds.keySet());
            surfaceMaterials = plain != null && complete && step > 0 && step <= 2
                    ? surfaceMaterials(plain, waterIds.keySet(), size, x - size * step / 2, z - size * step / 2, step) : java.util.List.of();
        }
        Files.writeString(Path.of("coverage.json"), JSON.toJson(Map.of(
                "complete", complete, "materials", surfaceMaterials)));
        if (image == null || withPools != tile) image = withPools.image(style);
        if (plain != null && highlight != null) {
            // MapTile owns the styled image. A highlight must never change
            // its cached pixels or the unshaded feature IDs.
            image = new BufferedImage(image.getColorModel(), image.copyData(null),
                    image.isAlphaPremultiplied(), null);
        }
        if (type == TileType.HEIGHT) {
            // MapTile samples are offsets from the dimension floor. Studio's
            // inspector, region rulers and linked clients use world Y.
            int floor = engine.getMinHeight();
            try (var out = new DataOutputStream(new java.io.BufferedOutputStream(Files.newOutputStream(Path.of("heights.bin"))))) {
                for (int j = 0; j < size; j++) {
                    for (int i = 0; i < size; i++) out.writeShort(floor + (int) Math.round(tile.heightAt(i, j)));
                }
            }
        }
        try (var out = new DataOutputStream(new java.io.BufferedOutputStream(Files.newOutputStream(Path.of("labels.bin"))))) {
            for (int j = 0; j < size; j++) {
                for (int i = 0; i < size; i++) {
                    if (plain != null) {
                        short waterId = waterIds.getOrDefault(plain.getRGB(i, j) & 0xffffff, (short) -1);
                        // Iris draws cave pools below every surface feature.
                        if (waterId < 0 && poolPixels.wet().get(j * size + i)) {
                            waterId = (short) HydrologyFeatureType.CAVE_POOL.code();
                        }
                        out.writeShort(waterId);
                        if (highlight != null && (waterId < 0 || !highlight.equals("water/" + labels.get(waterId).key()))) {
                            image.setRGB(i, j, (image.getRGB(i, j) & 0xfcfcfc) >>> 2);
                        }
                        continue;
                    }
                    short id = tile.subjectAt(i, j);
                    out.writeShort(id);
                    if (id != MapLabels.NONE && !labels.containsKey(id)) {
                        var label = tile.labels().label(id);
                        labels.put(id, new Subject(id, label.kind().name(), label.key(), label.name(),
                                renderer.legendColor(label, layer.type()) & 0xffffff));
                    }
                }
            }
        }
        Files.writeString(Path.of("labels.json"), JSON.toJson(labels.values()));
        ImageIO.write(image, "png", RESULT.toFile());
    }
}
