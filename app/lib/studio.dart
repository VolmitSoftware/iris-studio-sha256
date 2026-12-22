import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:arcane_ui/arcane_ui.dart';
import 'package:image/image.dart' as im;

import 'atlas.dart';
import 'agent_port.dart';
import 'creation.dart';
import 'landscapes.dart';
import 'samples.dart';
import 'region.dart';
import 'live_region.dart';
import 'live_geography.dart';
import 'live_noise.dart';
import 'live_water.dart';
import 'components.dart';
import 'host.dart';
import 'pack.dart';
import 'distribution.dart';
import 'direct.dart';
import 'revisions.dart';
import 'templates.dart';
import 'population.dart';
import 'geography.dart';
import 'navigation.dart';
import 'project_search.dart';
import 'materials.dart';
import 'iob.dart';
import 'jigsaw.dart';
import 'jigsaw_kits.dart';
import 'recipes.dart';
import 'preview.dart';
import 'preview_link.dart';
import 'preview_map.dart';
import 'preview_tools.dart';
import 'noise.dart';
import 'image_map.dart';
import 'caves.dart';
import 'water.dart';
import 'water_map.dart';
import 'image_preview.dart';
import 'expression.dart';
import 'schema.dart';
import 'setting_guide.dart';
import 'resources.dart';
import 'resource_render.dart';
import 'studio_icons.dart';
import 'studio_theme.dart';
import 'surface.dart';
import 'sketch.dart';
import 'terrain_grid.dart';
import 'placement.dart';
import 'object_placement.dart';

part 'chrome.dart';
part 'agent_panel.dart';
part 'resume.dart';
part 'draft_recovery.dart';
part 'history_editor.dart';
part 'connection.dart';
part 'shell.dart';
part 'views.dart';
part 'field_view.dart';
part 'region_view.dart';
part 'model_preview.dart';
part 'walk_view.dart';
part 'live_panel.dart';
part 'panes.dart';
part 'picks.dart';
part 'property.dart';
part 'setting_preview.dart';
part 'resource_preview.dart';
part 'geography_preview.dart';
part 'property_search.dart';
part 'workspace_tools.dart';
part 'color.dart';
part 'library.dart';
part 'template_editor.dart';
part 'population_editor.dart';
part 'geography_editor.dart';

part 'wizard.dart';
part 'wizard_preview.dart';
part 'lab.dart';
part 'object_trial.dart';
part 'compare.dart';
part 'noise_editor.dart';
part 'noise_graph_view.dart';
part 'image_editor.dart';
part 'fields.dart';
part 'cave_editor.dart';
part 'water_editor.dart';
part 'water_view.dart';
part 'placement_view.dart';
part 'jigsaw_editor.dart';
part 'curves.dart';
part 'designer.dart';
part 'recipe_controls.dart';
part 'assistants.dart';
part 'editor.dart';
part 'export_editor.dart';
part 'shared_editor.dart';
part 'design.dart';
part 'inspector.dart';
part 'palettes.dart';

class Studio extends StatefulWidget {
  final Atlas atlas;
  final Schemas schemas;
  final StudioHost host;
  final Pack? initialPack;
  final Uint8List? noise;
  final LandscapeCatalog? catalog;
  final TerrainSamples? samples;
  const Studio(
    this.atlas,
    this.schemas,
    this.host, {
    this.initialPack,
    this.noise,
    this.catalog,
    this.samples,
    super.key,
  });
  @override
  State<Studio> createState() => _Studio();
}

class _Studio extends State<Studio> {
  StudioHost get host => widget.host;
  late final landscape = Landscape(widget.atlas);
  final thumbnails = <Foundation, Uint8List>{};
  (Foundation, Pack)? galleryPack;
  final foundationCounts = <Foundation, String>{};
  int galleryRegion = -2, galleryBiome = 0;
  final gallery = GalleryView();
  (Foundation, RegionVolume)? galleryArea;
  (RegionVolume, int)? generatedArea;
  int regionRequest = 0;
  bool wholeSample = true, regionMode = false;
  String regionError = '';
  final recent = <String, String>{};
  var message = '',
      draftId = '',
      query = '',
      blockQuery = '',
      selectedBlock = 'grass_block';
  bool editState = false, inspecting = false, packBlocksOnly = false;
  int templateIndex = Foundation.standard.index;
  String customState = '', customValue = '';
  var busy = false;
  var paletteUI = _PaletteState();
  _ModelMonitor? currentModel;
  late final modelWindows = <String,_ModelMonitor>{};
  var placementQuery = '';
  var tab = 'Overview', path = '', resourceType = 'biomes', newKey = '';
  final crumbs = <dynamic>[];
  final state = <String, String>{};
  int page = 0, step = 0, seed = 1337, cx = 0, cz = 0;
  Chunk? chunk;
  PreviewShare? previewShare;
  PreviewLink? previewLink;
  Timer? previewExpiry;
  void stopSharing() {
    previewExpiry?.cancel();
    previewShare?.stop();
    previewShare = null;
    final link = previewLink;
    previewLink = null;
    if (link != null) {
      unawaited(link.close());
      world = null;
      waterUI.link = null;
      noiseUI.source = null;
      imageUI.clearSample();
      caveUI.revision = null;
      jigUI.revision = null;
      comparison.invalidate();
      galleryPath = '';
      models = [];
      designer.exact = false;
      chunk = null;
      generatedArea = null;
      regionMode = false;
      hover = viewError = '';
    }
  }

  var wizardUI = _WizardState();
  Creation? draft;
  String region = '', biome = '';
  Foundation biomePreset = Foundation.overworld;
  History? history;
  LiveRegion? live;
  LiveRegion? explorer;
  bool get liveDetached => windows.containsKey(_liveWindow);
  late final resourceCameras=<String,SliceCamera>{};
  late final geographyPreviews = <String, LiveGeography>{};
  final geography = _GeographyState();
  var journal = RevisionJournal();
  String historyWarning = '';
  final objectUI = _ObjectState();
  final designer = _DesignerState();
  var comparison = _Comparison();
  late final noiseAtlas = NoiseAtlas(widget.noise);
  var noiseUI = _NoiseState();
  late final noiseWindows = <String, _NoiseState>{};
  var imageUI = _ImageState();
  var caveUI = _CaveState();
  var jigUI = _JigsawState();
  var waterUI = _WaterState();
  late final waterWindows = <String, _WaterState>{};
  List<Model> models = [];
  String galleryPath = '';
  int modelIndex = 0;

  late final inspector = PackInspector(widget.schemas);
  ResourceIndex get index => inspector.index(pack);
  var view = 'Biomes',
      pane = 'Settings',
      drawer = '',
      filter = '',
      browserQuery = '';
  String look = 'Dark', activity = '', selectedKey = '';
  String get fileType => Schemas.forPath(path);
  String? get file =>
      history != null && pack.files.containsKey(path) ? path : null;
  bool get dark => look == 'Dark' || look == 'Match system' && host.systemDark;
  bool showSide = true,
      mobileMenu = false,
      allKeys = true,
      dirty = false;
  bool get sideViews => tab == 'Maps' || tab == 'Tool' || tab == 'References';
  String? lastToolFile;
  bool get narrow => winWidth < 760;
  double sideWidth = 270, winWidth = 1280, winHeight = 800;
  late final paneWidths = <String,double>{};
  late final windows = <String,PaneWindow>{};
  double get panelWidth => narrow
      ? math.min(306.0, winWidth - 12)
      : math.min(sideWidth, winWidth * .4);
  double? fraction;
  final watch = Stopwatch();
  Timer? tick;
  int _requestId = 0;
  int _writeRevision = 0;
  final folders = <String>{'dimensions'};
  final projectSearch = ProjectSearch();
  late final visits = _Visits();
  final editors = <String, _Location>{};
  // Keep activation order separate so a click never reorders the strip.
  late final recentEditors = editors.keys.toSet();
  late final expandedSettings = <String,Set<String>>{};
  bool settingsSide = false;
  bool toolListVisible=false;
  bool revealBranch = false;
  double branchOffset = 0;
  void Function(int)? moveSearch;
  int searchRows = 0;
  final backStack = <({String path, List<dynamic> trail})>[];
  WorldMap? world;
  MapStats? measured;
  bool useBundledMaps=false;
  late final mapCache=<(Pack,int,bool),List<WorldMap>>{};
  Timer? hoverFrame;
  int? worldSeed;
  String? highlighted, regionPreview;
  final expandedRegions = <String, bool>{};
  bool? riverMaterialOverride;
  bool shading = true, borders = true, water = true, grid = true;
  String display = 'PICKS';
  Timer? wheelTimer;
  int batchRadius = 1;
  bool legend = true;
  int mapX = 0, mapZ = 0;
  double mapScale = 4;
  String hover = '', viewError = '';
  bool get generating => tick != null;
  Widget Function(double, double)? dialog;
  String dialogName = '';
  String referenceQuery = '';
  String get status => history == null
      ? 'Iris Studio'
      : '${pack.key}   /   ${index.visibleFiles.length} files';
  void refresh() {
    if (!mounted) return;
    if (pendingWaterMap) renderMap();
    setState(() {});
  }

  @override
  void dispose() {
    wizardUI.releaseTerrain();
    host.agent?.stop();
    hoverFrame?.cancel();
    dockAll();
    resourceCameras.clear();
    closeGeographyPreviews();
    stopLive();
    stopSharing();
    wheelTimer?.cancel();
    tick?.cancel();
    host.watchPairing(null);
    host.onCheckpoint = null;
    host.onKey = null;
    host.onAppearance = null;
    host.cancelPreview();
    host.closeStudio();
    super.dispose();
  }

  DirectSession? session;
  ServerCopy? serverCopy;
  Pack get pack => history!.current;
  void Function(String)? choose;
  Future<void> saving = Future.value();
  String? draftFailure;
  final invalid = <String>{};
  late final ignoredWarnings = <String>{};
  final numbers = <String, String>{};

  @override
  void initState() {
    super.initState();
    if (widget.samples != null) {
      unawaited(loadRegion(Foundation.values[templateIndex]));
    }
    host.onKey = shortcut;
    host.onCheckpoint = checkpoint;
    host.onAppearance = refresh;
    if (widget.initialPack != null) load(widget.initialPack!, 'preview-check');
    restore().whenComplete(() {
      if (!mounted) return;
      host.watchPairing((code) {
        if (!mounted) return;
        if (history != null ||
            draft != null ||
            choose != null ||
            dialog != null ||
            busy) {
          setState(
            () => message = 'Return to Projects and choose Connect to server to open a new link.',
          );
          return;
        }
        connect(initial: code);
      });
    });
  }

  Future<void> restore() async {
    try {
      final theme = await host.read('appearance');
      if (theme != null &&
          mounted &&
          ['Match system', 'Light', 'Dark'].contains(theme)) {
        setState(() => look = theme);
      }
      final library = await host.read('part-library');
      if (library != null && mounted) {
        final data = jsonDecode(library);
        if (data is Json) {
          designer.saved.addAll({
            for (final e in data.entries)
              if (e.value is Json) e.key: e.value as Json,
          });
        }
      }
      final value = await host.read('recent');
      if (value != null && mounted) {
        final stored = Map<String, String>.from(jsonDecode(value));
        stored.removeWhere((key, _) => !RegExp(r'^pack-[0-9]+$').hasMatch(key));
        setState(() => recent.addAll(stored));
        await resumeSavedView();
      }
    } catch (_) {
      if (mounted) {
        setState(() => message = 'Could not read the local draft list.');
      }
    }
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      message = '';
    });
    try {
      await work();
    } catch (e) {
      message = e.toString();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<String?> readRevisions(String id) async {
    try {
      return await host.read('history-$id');
    } catch (_) {
      // Treat unreadable history just like a damaged journal when opening.
      return 'unreadable';
    }
  }

  void persist() {
    if (draftId == 'preview-check') return;
    final snapshot = pack, id = draftId;
    final timeline = history!, store = journal;
    store.date(snapshot);
    final revision = ++_writeRevision;
    dirty = true;
    draftFailure = null;
    saving = saving
        .then((_) async {
          if (timeline.current != snapshot ||
              revision != _writeRevision && history == timeline) {
            return;
          }
          String? changes;
          String warning = '';
          try {
            changes = store.encode(timeline);
          } catch (e) {
            warning =
                'The draft was saved, but history could not be encoded. $e';
          }
          await host.saveDraft(id, snapshot);
          recent.remove(id);
          final label =
              '${snapshot.key}  ·  ${DateTime.now().toLocal().toString().substring(0, 16)}';
          recent[id] = label;
          await host.write('recent', jsonEncode(recent));
          try {
            if (changes != null) await host.write('history-$id', changes);
          } catch (e) {
            warning =
                'The draft was saved, but its history could not be stored. $e';
          }
          if (mounted) {
            setState(() {
              if (history == timeline && revision == _writeRevision) {
                dirty = false;
                historyWarning = warning;
                if (warning.isNotEmpty) message = warning;
              }
            });
          }
        })
        .catchError((Object e) {
          if (mounted && history == timeline && revision == _writeRevision) {
            setState(() {
              draftFailure = e.toString();
              message = 'Draft save failed. Select Unsaved to retry or save a recovery ZIP.';
            });
          }
        });
  }

  void load(Pack input, [String? id, String? savedHistory]) {
    wizardUI.releaseTerrain();
    host.agent?.stop();
    dockAll();
    resourceCameras.clear();
    closeGeographyPreviews();
    stopLive();
    if (history != null) host.releaseInputs();
    stopSharing();
    session = null;
    serverCopy = null;
    invalid.clear();
    ignoredWarnings.clear();
    numbers.clear();
    placementQuery = '';
    newKey = '';
    draft = null;
    host.closeStudio();
    paletteUI = _PaletteState();
    currentModel = null;
    objectUI.clear();
    comparison = _Comparison();
    noiseUI = _NoiseState();
    imageUI = _ImageState();
    caveUI = _CaveState();
    jigUI = _JigsawState();
    waterUI = _WaterState();
    designer.reset("");
    journal = RevisionJournal();
    historyWarning = '';
    dirty = false;
    draftFailure = null;
    try {
      history = journal.restore(input, savedHistory);
    } catch (_) {
      history = History(input);
      historyWarning = 'The saved history does not match this draft. Your last saved files are open.';
      message = historyWarning;
    }
    draftId = id ?? 'pack-${DateTime.now().microsecondsSinceEpoch}';
    cancelGeneration();
    lastToolFile = null;
    tab = 'Maps';
    view = 'Biomes';
    mapX = mapZ = cx = cz = 0;
    mapScale = 4;
    display = 'PICKS';
    measured=null;
    mapCache.clear();
    world = null;
    highlighted = regionPreview = null;
    expandedRegions.clear();
    viewError = '';
    hover = '';
    drawer = '';
    pane = 'Settings';
    browserQuery = filter = selectedKey = query = '';
    mobileMenu = false;
    path = input.dimension;
    backStack.clear();
    visits.clear();
    editors.clear();
    recentEditors.clear();
    expandedSettings.clear();
    folders
      ..clear()
      ..add('dimensions');
    scheduleMicrotask(() {
      if (mounted && history?.current == input && tab == 'Maps') renderMap();
    });
    crumbs.clear();
    models = [];
    galleryPath = '';
    chunk = null;
    generatedArea = null;
    regionMode = false;
    if (id == null) persist();
  }

  void change(void Function() edit) {
    stopSharing();
    cancelGeneration();
    setState(() {
      edit();
      measured=null;
      mapCache.clear();
      forgetEditors(editors.keys.where((file) => !pack.files.containsKey(file)).toSet());
      world = null;
      highlighted = regionPreview = null;
      expandedRegions.clear();
      hover = '';
      viewError = '';
      if (file == null && history != null) {
        path = pack.dimension;
        crumbs.clear();
      }
      models = [];
      galleryPath = '';
      chunk = null;
      generatedArea = null;
      regionMode = false;
      message = '';
    });
    persist();
    // Undo, redo and agent edits can change a pack while a map is visible.
    // Only resample the latest revision if the map is still on screen.
    if (tab == 'Maps' && _tiles.containsKey(view)) {
      final revision = history?.current;
      scheduleMicrotask(() {
        if (mounted && history?.current == revision && tab == 'Maps' &&
            world == null && !generating) {
          renderMap();
        }
      });
    }
  }

  void browse(
    void Function(String) done, [
    String block = 'grass_block',
    Map<String, String>? data,
  ]) {
    setState(() {
      editState = data != null || draft == null && history == null;
      choose = done;
      selectedBlock = browserKey(block);
      if (selectedBlock.isEmpty) selectedBlock = 'grass_block';
      inspecting = false;
      customState = customValue = '';
      dialog = null;
      drawer = '';
      packBlocksOnly = false;
      blockQuery = '';
      page = 0;
      state
        ..clear()
        ..addAll(data ?? {});
    });
  }

  void start(Foundation template) => setState(() {
    selectTemplate(template);
    wizardUI.releaseTerrain();
    wizardUI = _WizardState();
    draft = Creation(template, catalog: widget.catalog);
    step = 0;
    invalid.clear();
    numbers.clear();
    message = '';
    region = '';
    biome = '';
  });

  @override
  Widget build(BuildContext context) => ArcaneThemeProvider(
    theme: studioTheme,
    brightness: dark ? Brightness.dark : Brightness.light,
    child: SafeArea(
      child: LayoutBuilder(
        builder: (context, bounds) {
          winWidth = bounds.maxWidth;
          winHeight = bounds.maxHeight;
          return shell(winWidth, winHeight);
        },
      ),
    ),
  );
}
