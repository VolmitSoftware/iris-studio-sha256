import art.arcane.iris.pack.loading.IrisData;
import art.arcane.iris.probe.StudioPreview;
import java.io.BufferedReader;
import java.io.File;
import java.io.InputStreamReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Path;
import javax.imageio.ImageIO;

/** One private dependency tree per field window. Retain the VM and native
 * libraries across edits. Release all lazy readers before acknowledging a
 * frame so Studio can update just the files that changed. */
public final class StudioNoise {
    public static void main(String[] args) {
        int code = 0;
        try (var reader = new BufferedReader(new InputStreamReader(System.in, StandardCharsets.UTF_8))) {
            ImageIO.setUseCache(false);
            StudioObjects.initialize(Path.of(".").toAbsolutePath());
            var root = new File("input").getAbsoluteFile();
            for (String line; (line = reader.readLine()) != null;) {
                if (line.equals("quit")) break;
                String[] request = line.split(" ");
                if (request.length != 8 || !request[0].equals("noise")) {
                    throw new IllegalArgumentException("Expected a field request");
                }
                var data = IrisData.openRuntime(root);
                try {
                    StudioPreview.noise(data, Long.parseLong(request[7]),
                            Integer.parseInt(request[1]), Integer.parseInt(request[2]), request);
                } finally {
                    data.close();
                }
                System.out.println("STUDIO_READY");
            }
        } catch (Throwable error) {
            error.printStackTrace();
            code = 1;
        }
        System.exit(code);
    }
}
