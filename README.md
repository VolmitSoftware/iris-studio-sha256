# Iris Studio

Iris Studio edits local Iris packs in a shared Arcane UI application. The Jaspr client runs from disk. The Flutter desktop host uses an isolated Java 25 process for Iris generation and model previews. See [the Iris manual](https://github.com/VolmitSoftware/docs/blob/master/iris/10-studio-vscode-schemas.md) for authoring and export.

## Build from a checkout

Use Dart 3.13, Flutter 3.47.9 and a Java 25 JDK. For the Mac bundle, use a standalone Temurin 25 JDK. The engine script selects a cached Gradle Temurin toolchain when available, or accepts an explicit path to its `jlink` via `IRIS_JLINK`. The engine build uses sibling Iris and VolmLib checkouts and their existing Gradle cache. Set `IRIS_DIR` to select another Iris checkout. Set `IRIS_ENGINE_LIB` to an existing engine `lib` folder to link only the Java runtime. The tested engine is Iris 4.4.0. Dependencies are locked per host.

Both clients read the Arcane UI adapters from `build/arcane`. `tool/arcane.sh` fills that folder from sibling `TimeZone-LLC` checkouts, or from the published packages plus `tool/arcane_ui_*.patch`. After changing a sibling checkout, run `tool/arcane.sh patch` and commit the patches so other machines build the same interface.

```sh
tool/arcane.sh
(cd app && dart pub get --enforce-lockfile && dart analyze && dart test)
(cd web && dart pub get --enforce-lockfile && dart analyze)
tool/web.sh
tool/engine.sh
(cd desktop && flutter pub get --offline --enforce-lockfile && dart analyze && dart run tool_check.dart)
```

Open `web/build/index.html` with its sibling `assets.js`, `main.js` and `packages/` folder. No server is needed. On macOS, use Xcode and run `tool/macos.sh`. The script writes the local, ad hoc signed bundle path to `build/app-path`. For Flutter 3.47.9 it marks macOS window FFI structs as VM entry points in a build-only package copy to avoid a compiler snapshot failure. The installed SDK stays unchanged. The Java runtime targets the build machine's architecture. On Linux and Windows, `tool/desktop.sh` builds the application and its archive. Windows needs Git Bash and Visual Studio with the C++ desktop workload. Separate preview windows are available on macOS and in the browser.

Run `python3 tool/dmg.py` after building to create `build/iris-studio-macos.dmg`. It checks the signed application and embedded engine, stages a copy with a shortcut to Applications and verifies the compressed image. This local build is ad hoc signed and has no Apple notarization.

```sh
app=$(cat build/app-path)
IRIS_STUDIO_CHECK=1 "$app/Contents/MacOS/iris_studio_desktop"
```

The self-check launches the app, draws a frame, generates a chunk and loads an object gallery. Set `IRIS_STUDIO_CHECK=ui` for a disposable visual check, or `IRIS_STUDIO_CHECK=pack` with a pack ZIP on stdin. The app prints the temporary folder containing its captured frames. Use `IRIS_STUDIO_CHECK=window` with a pack ZIP on stdin to verify the original Studio window and resource selection at a nonzero position. Set `IRIS_STUDIO_VIEW` to a Studio view label for this check. The web check uses Node with Playwright and Chromium installed. Set `BROWSER` to a Chromium executable if Playwright has no matching installation. It opens the file URL offline and creates a test ZIP.

For a pack with surface water in region (0, 0) at seed 1337, run the packaged check below. It waits for the Rivers plan and all 1,024 chunks of the matching 3D region, then reports the folder containing `rivers.png` and `world.png`.

```sh
IRIS_STUDIO_CHECK=water "$app/Contents/MacOS/iris_studio_desktop" < build/browser.zip
```

```sh
node tool/browser.cjs
tool/verify-export.sh
python3 tool/hosting.py
node tool/landscapes.cjs
node tool/foundations.cjs
node tool/health.cjs
node tool/geography.cjs && node tool/shared.cjs
node tool/properties.cjs && python3 tool/check-properties.py
(cd app && dart run tool/images.dart ../build)
node tool/design.cjs && python3 tool/check-design.py
(cd desktop && dart run check_images.dart)
(cd app && dart run tool/check_pack.dart /path/to/pack)
```

## Local development

Use `tool/develop.sh` from a Mac development checkout to run Flutter in debug mode with the runtime embedded in the signed app bundle. Press `r` in its terminal after a Dart change. The debugger uses a dynamically assigned loopback port. The DevTools and DDS servers are disabled.

From another terminal in the checkout, use `kill -USR1 "$(cat build/live.pid)"` to hot reload the running app. Use `Projects` to save the open tabs, region coordinates, cuts and camera angle with a local draft. Reopen the draft from **Recent projects**.

In the template and world previews, right-drag a block to orbit around it. Left-drag to pan and scroll to zoom. Drag the endpoints on Z (left), Y (right) and X (bottom) to isolate a volume. Middle-drag a blue range to slide it without resizing. **Frame selection** centers the volume. Choose **Walk around** or **Pick starting block** for first-person inspection. Move with WASD, drag to look, hold Shift to run, press Space to jump and Escape to leave.

Run `tool/web.sh && python3 tool/preview.py` after a successful web change. Open `build/preview/index.html` directly. This separate development copy checks a local build stamp and reloads when input, the current wizard and draft writes finish. An open project resumes its saved resource, tool and map position from IndexedDB. Use `node tool/check-preview.cjs` to exercise refresh in an isolated offline Chromium tab. The public client under `build/hosting` has no refresh script or build stamp.

## Local desktop MCP

`tool/develop.sh` and `tool/macos.sh` build the stdio adapter. Run `tool/mcp.sh` separately after editing the adapter. Open a project and select **Agent access (MCP)** in the desktop footer. Enable **Read only** for inspection or **Edit draft** for navigation and undoable changes. Use the command shown in the panel in an MCP client. For Codex CLI from this checkout, run

```sh
codex mcp add iris-studio -- "$PWD/build/iris-studio-mcp"
```

The grant is available to local programs running as your user until you select **Off**, switch projects or close the draft. Use `iris_project` for the current revision, `iris_views` and `iris_viewport` for visible canvases, or `iris_render`, `iris_map` and `iris_region` to generate independent PNGs. Use `dryRun` with `iris_edit` before applying a batch. The adapter has no server Apply, export or deployment commands.

With the Test Valley ZIP from the Blank workflow and a built engine, the following checks run against an isolated draft and the file preview.

```sh
node tool/walk.cjs
node tool/pack-tabs.cjs
node tool/noise-graph.cjs
(cd app && dart run tool/images.dart ../build)
(cd desktop && dart run check_water.dart combined)
node tool/hydrology.cjs
(cd desktop && dart run check_noise_graph.dart ../build/noise-graph.zip)
(cd desktop && dart run check_field.dart ../build/noise-graph.zip ../build/images.zip)
(cd desktop && dart run check_water_region.dart ../build/browser.zip)
(cd desktop && dart run check_live.dart ../build/browser.zip)
(cd desktop && dart run check_mcp.dart ../build/browser.zip uv run --with 'mcp>=1.20,<2' python ../tool/check_mcp.py)
```

## Verify the Blank export in Paper

Use an isolated Paper 26.4 instance in the shared ServerMultiplexor workspace. Build the browser client first. With Playwright on the Node path and a small fixed model in `IRIS_MODEL`, run `IRIS_FROM_BLANK=1 node tool/browser.cjs`. Extract `build/browser.zip` into the instance’s `plugins/Iris/packs/` directory before starting it with Iris installed. Run `multiplexor gameplay prepare <instance>` while stopped. Start through Multiplexor and run `iris create name=launchvalley type=test-valley seed=1337` in its console.

After the world is ready, run the following from this checkout with `INSTANCE` set to that server’s name.

```sh
../ServerMultiplexor/multiplexor gameplay run valley "$INSTANCE" --scenario "$PWD/tool/valley-entry.mjs" --version 26.4 --no-viewer --username ValleyEntry --assertion-timeout 30
```

The operator bot enters the dimension and checks the world key, horizontal oak logs, dry east-facing stairs and frozen surface blocks near spawn. The seed and the edited blocks come from the complete Blank browser test. Stop the disposable instance through its console and remove it after the check.

## Check desktop previews in Chromium

Open an authoring ZIP on desktop, choose **3D world → Share preview** and save the one-use code to a private file outside the project. Set `IRIS_PREVIEW_FILE` to that file and `IRIS_PREVIEW_PACK` to the identical ZIP. Run `node tool/preview-link.cjs` against the staged web build. It uses an existing share, verifies origin, revision and replay refusals, generates two chunks, cancels and regenerates a 32 × 32 region across negative coordinates, checks map picks, highlights, region isolation, water sampling and PNG downloads, then disconnects. Set `IRIS_PAIR_FROM_MAP=1` to start in **Position**. The preview listener binds only to IPv4 loopback while sharing. It has no file upload or edit route.

## Test a local server connection

Open `build/preview/index.html#connect` or use **Open Studio desktop** from the Mac browser’s connection panel. The only desktop URL is `iris-studio://connect`. Both links open an empty form. To prefill the review, open a private `.pair` file with Iris Studio in Finder. A shell launch supports `--connect` or `--pair-file <path>` for sandbox-accessible files. If macOS denies access, use **Open .pair file** inside the app. No pairing request goes out until you choose **Open server draft**. Run `node tool/check-launch.cjs` against the staged browser build to check initial launch, navigation and reload offline.

Use a disposable Bukkit instance with an installed authoring pack. Run `iris studio editor pack=standard` in the server console for the Standard Overworld fixture. Use the reported file once per check.

```sh
IRIS_PAIR_FILE=/path/to/one-use.pair node tool/pairing.cjs
app=$(cat build/app-path)
IRIS_STUDIO_CHECK=pair "$app/Contents/MacOS/iris_studio_desktop" < /path/to/another.pair
```

The browser check opens the local build and exercises pairing, snapshot refresh, draft persistence and export. The native check generates a chunk from the received pack. While an isolated test job is running, request a separate code with `pregen=true` and set `IRIS_PREGEN_CHECK=1`. That check pauses, resumes and cancels the job. Set `IRIS_STUDIO_URL` to test a deployed site instead of the local build. Close the listener with `iris studio editor stop=true`. A connected browser draft suspends development refresh until disconnected.

### Connect to a server on another computer

Browsers only allow plain HTTP to the same computer, so a remote server needs HTTPS. Configure `studio.editor` in the Iris settings in one of two ways.

- Behind a reverse proxy or tunnel with a certificate, set `advertisedUrl` to its `https://` address and `port` to the fixed local port it forwards to. Keep `listenAddress` on `127.0.0.1`.
- Without a proxy, set `listenAddress`, `port`, `tlsCertificate` and `tlsPrivateKey`. Both PEM files are relative to the Iris folder. Browsers reject self-signed certificates.

The next `iris studio editor` code carries the new address.

### Verify a visual project from Blank

Set `IRIS_MODEL` to a valid local IOB file. This exercise uses the visual controls to build a dimension, save the ZIP, reopen the local draft and generate terrain with Iris. The second check compiles the exported pack and reopens it for generation.

```sh
IRIS_FROM_BLANK=1 IRIS_WEB_ROOT=build/hosting IRIS_MODEL=/path/to/model.iob node tool/browser.cjs
tool/verify-export.sh
(cd desktop && dart run check_export.dart browser)
```

## Rebuild the template library

The bundled `app/lib/assets/landscapes.zip` adapts public-domain resources from [IrisDimensions Overworld](https://github.com/IrisDimensions/overworld/tree/1996704905bd6d7fc358ccd14e0b31558ac159be) and [IrisDimensions Underworld](https://github.com/IrisDimensions/underworld/tree/8f5e40023a7138311e63e920e85895ccd447df61). Both packs provide the [same public-domain dedication](IrisDimensions-license.txt). Normal builds use the checked-in archive and need neither source pack.

To regenerate, put those checkouts under a common directory as `overworld` and `underworld`. The selection in `app/tool/landscapes.dart` lists the climate, surface biomes, sea, shore and cave biomes for each region. The compiler follows schema references, selects representative fixed models and includes biome spawners, linked entities and the fallback container loot table. It omits recursive biome pools, structures and deposits that require the full biome catalog. The wizard scales deposit heights to the build limits and fits underground landmarks to the available space below sea level. It keeps the packs in separate namespaces. The wizard copies selected resources into a self-contained project.

```sh
(cd app && dart run tool/landscapes.dart /path/to/IrisDimensions)
(cd desktop && dart run check_foundations.dart --samples)
(cd app && dart run tool/samples.dart)
(cd desktop && dart run check_regions.dart --write)
(cd app && dart run tool/samples.dart --regions-only && dart test test/landscapes_test.dart test/region_test.dart)
```

The wizard’s optional surface landmarks use separate copies of 43 models grouped into 17 editable jigsaw pools. The catalog builder expands undersized model bounds while keeping the original block and tile data. Run `cd desktop && dart run check_landmarks.dart` to compile and assemble the sets. Run `node tool/landmarks.cjs` from the repository root against a staged web build to exercise selection, rotation, mixed sources and export.

The sample builder uses the bundled engine at seed 1337. Each of the 13 foundations has a 32 × 32 chunk region in `app/lib/assets/regions/`. The browser loads only the selected region. `app/lib/assets/samples.zip` holds region thumbnails, 110 individual chunk samples and their thumbnails. These previews stay outside authoring exports. Regenerate both sets after changing a foundation. Run `cd desktop && dart run check_regions.dart standard overworld` to compare the engine’s regions with standalone chunks without replacing the bundled files.

## Updating offline data

Block textures come from Mojang. The desktop app and the browser build read the Minecraft Java Edition client download with HTTP range requests and fetch only the block PNGs, not the whole JAR. The desktop app caches them in its application support directory and writes a block-only archive for the Java preview window. The browser caches them in Cache Storage. Command-line tools and tests cache them in `.cache/mojang`, which is ignored by Git. If Mojang is unreachable on first launch, the desktop app accepts a resource pack ZIP. Never commit or bundle Mojang files. Set `MojangAssets.studioVersion` in `app/lib/mojang_assets.dart` when changing engine versions. Run `cd desktop && dart run check_textures.dart` to check cache and selection behavior offline.

`app/lib/assets/shapes.zip` holds the Studio preview geometry with its credits and GPL license. It contains no textures. The atlas tests render every default model with the vanilla textures. To refresh the schema archive after an engine update, use the Java tools with an empty pack and review the changes.

```sh
engine=$(cat build/engine-path)
java --add-modules jdk.incubator.vector -cp "$engine/lib/*" tool/Schemas.java build/schemas.zip
cp build/schemas.zip app/lib/assets/schemas.zip
java --add-modules jdk.incubator.vector -cp "$engine/lib/*" tool/NoiseAtlas.java app/lib/assets/noise.zip
(cd app && dart test)
```

The project model preserves original bytes for untouched files. Editing a JSON resource serializes that document again. The web client uses IndexedDB and browser storage limits apply. Export a ZIP for a portable copy. Local validation checks common references and height settings. Test generation with the target Iris version before using an export in a world.

## Build workflow

Every push builds the website and the macOS, Windows and Linux applications. Put `[dont build]` in the commit message to skip it. `[skip build]` and `[no build]` work too. Only the last commit of a push counts.

After the builds, the browser checks and the engine check pass, a draft GitHub release receives all five files. Firebase Hosting then deploys the website archive from that release. `master` goes to the live site. Other branches get a preview channel that expires after seven days.

The engine job builds public Iris and VolmLib `master`. Set the repository variables `IRIS_REF` and `VOLMLIB_REF` to use other revisions. The deployment signs in with the `FIREBASE_SERVICE_ACCOUNT` repository secret. The applications have no platform certificate, so macOS and Windows warn on first launch.

Set `IRIS_MODEL` to a local `.iob` path when running the browser check to include fixed-model import and jigsaw placement. The ordinary check includes terrain, additional regions and biomes, block states, caves, trees, hydrology, entities, spawners and loot.

## Deploy the website by hand

The default Firebase project is `iris-dimension-studio`. Build the static client with `tool/web.sh` and stage the public files under `build/hosting` with `python3 tool/hosting.py`. Open its `index.html` directly to review it offline. `firebase deploy --only hosting` publishes whatever is staged there and does not rebuild it.

Keep `service-account.json` at the ignored repository root with owner-only permissions. The build and browser do not use it.
