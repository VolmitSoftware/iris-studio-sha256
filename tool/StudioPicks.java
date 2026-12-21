package art.arcane.iris.studio.map;

import art.arcane.iris.generation.runtime.Engine;
import art.arcane.iris.generation.terrain.IrisRegion;
import art.arcane.iris.studio.map.components.MapLayer;
import art.arcane.iris.studio.map.components.TileType;

import java.util.Comparator;
import java.util.LinkedHashMap;
import java.util.List;

/** The same noise bands, region samples and rarity math as Iris's PickInspectorPanel. */
public final class StudioPicks {
    private StudioPicks() {}

    public record Row(String key, String name, int color, double weight, double share) {}
    public record Chart(String title, long samples, long[] counts, List<Row> rows) {}
    public record Section(String key, String name, int color, int samples, List<Chart> charts) {}

    private static Chart chart(NoisePickSpread spread) {
        return new Chart(spread.title(), spread.sampleCount(), spread.histogram(),
                spread.rows().stream().map(row -> new Row(row.option().key(), row.option().name(),
                        row.option().color(), row.weightShare(), row.actualShare())).toList());
    }

    private static final class Samples {
        final IrisRegion region;
        final List<PickMeasuring.TypedSpread> spreads;
        int count;

        Samples(Engine engine, IrisRegion region) {
            this.region = region;
            this.spreads = PickMeasuring.biomeSpreads(engine, engine.getComplex(), region);
        }

        void record(Engine engine, double x, double z, boolean isolate) {
            count++;
            var complex = engine.getComplex();
            var surface = isolate ? complex.surfacePickAsIfIn(region, x, z).type() : complex.baseTypeIn(region, x, z);
            for (var entry : spreads) {
                if (entry.type() == surface) {
                    entry.spread().add(complex.biomePickNoise(region, surface, x, z));
                }
            }
        }

        Section section(Engine engine) {
            return new Section(region.getLoadKey(), region.getName(), PickMeasuring.regionColor(engine, region),
                    count, spreads.stream().filter(entry -> entry.spread().sampleCount() > 0)
                    .map(entry -> chart(entry.spread())).toList());
        }
    }

    public static List<Section> measure(Engine engine, MapLayer layer, double x, double z,
                                        double width, double height) {
        if (!layer.type().drawsPickNoise()) return List.of();
        var area = new MapCensus.ViewArea(x - width / 2, z - height / 2, x + width / 2, z + height / 2);
        var complex = engine.getComplex();
        if (layer.type() == TileType.REGION) {
            var spread = NoisePickSpread.of("Region noise in view", PickMeasuring.regionOptions(engine));
            PickMeasuring.forEachSample(area, (u, v) -> spread.add(complex.getRegionStyleStream().get(u, v)));
            return List.of(new Section("", "Regions", 0, (int) spread.sampleCount(), List.of(chart(spread))));
        }
        var selected = layer.previewRegionKey() == null ? null :
                engine.getData().getRegionLoader().load(layer.previewRegionKey());
        var groups = new LinkedHashMap<String, Samples>();
        PickMeasuring.forEachSample(area, (u, v) -> {
            var region = selected != null ? selected : complex.getRegionStream().get(u, v);
            if (region != null) {
                groups.computeIfAbsent(region.getLoadKey(), ignored -> new Samples(engine, region))
                        .record(engine, u, v, selected != null);
            }
        });
        return groups.values().stream().map(group -> group.section(engine))
                .sorted(Comparator.comparingInt(Section::samples).reversed()).toList();
    }
}
