package art.arcane.iris.studio.map;

import art.arcane.iris.configuration.IrisSettings;
import art.arcane.iris.generation.runtime.Engine;
import art.arcane.iris.spi.IrisPlatforms;
import art.arcane.iris.studio.view.GuiHost;

import javax.imageio.ImageIO;
import javax.swing.*;
import java.awt.*;
import java.awt.event.ActionEvent;
import java.awt.event.WindowAdapter;
import java.awt.event.WindowEvent;
import java.awt.image.BufferedImage;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.util.Arrays;
import java.util.Base64;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.zip.ZipEntry;
import java.util.zip.ZipOutputStream;

/** Hosts the same MapWindow as /iris studio ui, over a private draft snapshot. */
public final class StudioWindow {
    private final Engine engine;
    private final String dimension;
    private final Path pack;
    private final CountDownLatch closed = new CountDownLatch(1);
    private final AtomicBoolean exporting = new AtomicBoolean();
    private JFrame frame;
    private MapCanvas canvas;

    public StudioWindow(Engine engine, String dimension, Path pack) {
        this.engine = engine;
        this.dimension = dimension;
        this.pack = pack;
    }

    public void show(int x, int z, String view, boolean dark, boolean check) throws Exception {
        if (!GuiHost.isAvailable()) throw new IOException("A desktop display is required for Iris Studio");
        GuiHost.set(new GuiHost.Provider() {
            public Engine findActiveEngine() { return engine; }
        });
        var cache = IrisPlatforms.get().dataFolder().toPath().resolve("cache/VolmitAtlas.zip");
        Files.createDirectories(cache.getParent());
        try (var input = getClass().getResourceAsStream("/volmit-atlas/VolmitAtlas.zip")) {
            if (input == null) throw new IOException("Missing bundled VolmitAtlas");
            Files.write(cache, VolmitAtlasSource.readVerified(input));
        }
        VolmitAtlas.requireLoaded();
        IrisSettings.get().getGui().setTheme((dark ? StudioTheme.Mode.DARK : StudioTheme.Mode.LIGHT).settingName());
        try {
            MapWindow.openStudio(new PaletteExplorerStart(engine, null, null, null, x, z));
            EventQueue.invokeAndWait(() -> connect(view));
            System.out.println("STUDIO_READY");
            if (check) verify();
            Thread.startVirtualThread(() -> {
                try {
                    // Parent sends a byte or closes its pipe on application exit.
                    System.in.read();
                } catch (IOException ignored) {
                } finally {
                    EventQueue.invokeLater(frame::dispose);
                }
            });
            closed.await();
        } finally {
            GuiHost.shutdown();
        }
    }

    private static <T> T find(Component component, Class<T> type) {
        if (type.isInstance(component)) return type.cast(component);
        if (component instanceof Container container) {
            for (Component child : container.getComponents()) {
                T found = find(child, type);
                if (found != null) return found;
            }
        }
        return null;
    }

    private void connect(String requested) {
        frame = Arrays.stream(Frame.getFrames()).filter(f -> f instanceof JFrame && f.isShowing())
                .map(JFrame.class::cast).filter(f -> find(f, MapCanvas.class) != null)
                .findFirst().orElseThrow(() -> new IllegalStateException("Iris could not open the Studio map"));
        canvas = find(frame, MapCanvas.class);
        frame.addWindowListener(new WindowAdapter() {
            public void windowClosed(WindowEvent event) { closed.countDown(); }
        });
        frame.setTitle("Iris Studio  ·  " + dimension + "  ·  Local snapshot");
        var toolbar = find(frame, JToolBar.class);
        var edit = StudioToolbar.toolbarButton("Editor", "Edit a resource in the local draft");
        edit.addActionListener(event -> {
            var menu = new JPopupMenu();
            item(menu, "Edit biome at pin or center", () -> editAt("biome"));
            item(menu, "Edit region at pin or center", () -> editAt("region"));
            item(menu, "Edit cave biome at pin or center", () -> editAt("cave"));
            item(menu, "Edit dimension", () -> send("dimensions/" + dimension + ".json"));
            menu.addSeparator();
            item(menu, "Review snapshot changes…", this::review);
            menu.show(edit, 0, edit.getHeight());
        });
        toolbar.add(edit, 1);
        for (var component : toolbar.getComponents()) {
            if (component instanceof JToggleButton toggle &&
                    ("Entities".equals(toggle.getText()) || "Follow".equals(toggle.getText()))) {
                toggle.setEnabled(false);
                toggle.setToolTipText("Requires a player in a running world");
            }
        }
        frame.validate();
        select(requested);
    }

    private void select(String label) {
        for (var view : MapView.values()) {
            if (view.label().equals(label) && view != MapView.BIOMES && view != MapView.PREGEN) {
                var action = frame.getRootPane().getActionMap().get("view-" + view.name());
                if (action != null) action.actionPerformed(new ActionEvent(frame, ActionEvent.ACTION_PERFORMED, label));
                return;
            }
        }
    }

    private static void item(JPopupMenu menu, String label, Runnable action) {
        var item = menu.add(label);
        item.addActionListener(e -> action.run());
    }

    private void editAt(String target) {
        var point = canvas.inspectionPoint();
        Thread.startVirtualThread(() -> {
            try (var lease = engine.acquireGenerationLease("studio_editor")) {
                var terrain = engine.getComplex();
                if (target.equals("region")) {
                    var region = terrain.getRegionStream().get(point.x, point.y);
                    if (region == null) throw new IllegalStateException("No region here");
                    send("regions/" + region.getLoadKey() + ".json");
                } else {
                    var biome = (target.equals("cave") ? terrain.getCaveBiomeStream() : terrain.getTrueBiomeStream())
                            .get(point.x, point.y);
                    if (biome == null) throw new IllegalStateException("No " + target + " biome here");
                    send("biomes/" + biome.getLoadKey() + ".json");
                }
            } catch (Exception error) {
                alert(error.toString());
            }
        });
    }

    private void send(String name) {
        System.out.println("STUDIO_EDIT " + Base64.getEncoder().encodeToString(name.getBytes(StandardCharsets.UTF_8)));
        EventQueue.invokeLater(frame::toBack);
    }

    private void alert(String message) {
        EventQueue.invokeLater(() -> JOptionPane.showMessageDialog(frame, message, "Local snapshot", JOptionPane.INFORMATION_MESSAGE));
    }

    private void review() {
        if (!exporting.compareAndSet(false, true)) return;
        Thread.startVirtualThread(() -> {
            try {
                var file = Files.createTempFile(Path.of("."), "review-", ".zip");
                var count = 0;
                try (var out = new ZipOutputStream(Files.newOutputStream(file));
                     var paths = Files.walk(pack)) {
                    for (var path : paths.filter(p -> Files.isRegularFile(p, LinkOption.NOFOLLOW_LINKS)).toList()) {
                        String key = pack.relativize(path).toString().replace('\\', '/');
                        if (!key.matches("(?:(?:dimensions|image-maps|procedural)/.+[.]json|images/.+[.]png)")) continue;
                        var old = Path.of("input").resolve(key);
                        if (Files.exists(old) && Files.mismatch(old, path) == -1) continue;
                        out.putNextEntry(new ZipEntry(key));
                        Files.copy(path, out);
                        out.closeEntry();
                        count++;
                    }
                }
                if (count == 0) {
                    Files.delete(file);
                    alert("No image map, dimension or procedural files have changed in this snapshot.");
                } else {
                    System.out.println("STUDIO_REVIEW " + file.getFileName());
                    EventQueue.invokeLater(frame::toBack);
                }
            } catch (IOException error) {
                alert(error.toString());
            } finally {
                exporting.set(false);
            }
        });
    }

    private void verify() throws Exception {
        Thread.sleep(1600);
        EventQueue.invokeAndWait(() -> {
            if (!frame.isShowing() || !frame.isDisplayable()) throw new IllegalStateException("Studio window closed");
            var image = new BufferedImage(frame.getWidth(), frame.getHeight(), BufferedImage.TYPE_INT_RGB);
            var g = image.createGraphics();
            try {
                frame.printAll(g);
                ImageIO.write(image, "png", Path.of("window.png").toFile());
            } catch (IOException e) {
                throw new RuntimeException(e);
            } finally {
                g.dispose();
            }
            editAt("biome");
            editAt("region");
        });
        System.out.println("STUDIO_CAPTURE");
    }
}
