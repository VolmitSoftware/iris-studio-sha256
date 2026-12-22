import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/material.dart' show Material, MaterialType;
import 'dart:ui' as ui;
import 'package:arcane_ui/arcane_ui.dart' as arcane;
import 'package:arcane_ui_flutter/arcane_ui_flutter.dart';
import 'package:iris_studio/surface.dart';
import 'package:iris_studio/studio_theme.dart';

Future<void> checkPaneWindows() async {
  final binding=WidgetsBinding.instance;
  final windows=<MacPaneWindow>[];
  final initial=binding.platformDispatcher.views.length;
  final keys=[GlobalKey(),GlobalKey()];
  final slots=nativeSlots()
    ..registerLayout(paneSlot,(pane,render)=>nativePane(pane,
        KeyedSubtree(key:keys[windows.indexOf(pane.window as MacPaneWindow)],child:render(pane.child))));
  // Rebuild the same editor when panes change, as the running app does.
  final revision = ValueNotifier(0);
  runApp(ValueListenableBuilder<int>(
    valueListenable: revision,
    builder: (_, value, child) => ArcaneApp(slots:slots,child:arcane.ArcaneThemeProvider(
      theme:studioTheme,child:arcane.Stack(children:[
        const arcane.Text('Editor'),
        for(final (i,pane) in windows.indexed)
          arcane.Positioned(left:0,top:0,width:0,height:0,
            child:arcane.PlatformSlot(paneSlot,PaneContent(pane,
              arcane.LayoutBuilder(builder:(_,bounds)=>arcane.Column(children:[
                arcane.Text('Pane $i ${bounds.maxWidth}'),
                arcane.TextInput(name:'Field $i',value:'Title',onChanged:(_){}),
              ]))),fallback:const arcane.SizedBox.shrink())),
      ]))),
  ));
  Future<void> draw() async {
    revision.value++;
    await Future<void>.delayed(const Duration(milliseconds:220));
    await binding.endOfFrame;
  }
  await draw();
  for(int i=0;i<2;i++){
    final pane=MacPaneWindow();
    if(!await pane.open('Inspector $i',440,580)) throw StateError('Cannot open pane');
    windows.add(pane);
    await draw();
    if(View.of(keys[i].currentContext!) != pane.view) throw StateError('Wrong view');
    final size=keys[i].currentContext!.size!;
    if(size.width<330 || size.height<300) throw StateError('Empty pane $size');
    debugPrint('Pane $i rendered at ${size.width} × ${size.height}');
  }
  for (final key in keys) {
    final size = key.currentContext!.size!;
    if ((size.width - 440).abs() > 1 || (size.height - 580).abs() > 1) {
      throw StateError('A second preview resized the first or joined its tab group');
    }
  }
  while(windows.isNotEmpty){
    final pane=windows.removeLast();
    debugPrint('Dock pane ${windows.length}');
    pane.close();
    await draw();
  }
  await Future<void>.delayed(const Duration(milliseconds:350));
  if(binding.platformDispatcher.views.length!=initial) throw StateError('Pane views not released');
}

class MacPaneWindow extends PaneWindow {
  static const _channel = MethodChannel('iris.studio/panes');
  static final _windows = <int,MacPaneWindow>{};
  ui.FlutterView? view;
  @override
  Future<bool> open(String title,double width,double height) async {
    _channel.setMethodCallHandler((call) async {
      if(call.method=='closed') {
        final window=_windows.remove(call.arguments);
        if(window!=null) {
          window.view=null;
          window.onClose?.call();
        }
      }
    });
    final id=await _channel.invokeMethod<int>('open',{'title':title,'width':width,'height':height});
    if(id==null) return false;
    view=ui.PlatformDispatcher.instance.views.where((v)=>v.viewId==id).firstOrNull;
    if(view==null) {
      await _channel.invokeMethod<void>('close',id);
      return false;
    }
    _windows[id]=this;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if(view?.viewId==id) unawaited(_channel.invokeMethod<void>('show',id));
    });
    return true;
  }
  @override
  void close() {
    final id=view?.viewId;
    view=null;
    if(id!=null && _windows.remove(id)!=null) {
      unawaited(_channel.invokeMethod<void>('close',id));
    }
  }
}

Widget nativePane(PaneContent pane,Widget child) {
  final view=(pane.window as MacPaneWindow).view;
  return ViewAnchor(
    view:view==null ? null : View(view:view,child:Overlay.wrap(
      child:Material(type:MaterialType.transparency,child:child))),
    child:const SizedBox.shrink(),
  );
}

class MacRegionWindow extends RegionWindow {
  static const _channel = MethodChannel('iris.studio/live');
  bool _open = false;

  @override
  Future<bool> open() async {
    if (await _channel.invokeMethod<bool>('open') != true) return false;
    _open = true;
    _channel.setMethodCallHandler((call) async {
      if (!_open) return;
      switch (call.method) {
        case 'closed':
          _open = false;
          _channel.setMethodCallHandler(null);
          onClose?.call();
        case 'rotate':
          rotate?.call(call.arguments as int? ?? 1);
        case 'surface':
          surface?.call();
        case 'slice':
          slice?.call((call.arguments as num).toDouble());
        case 'camera':
          final v = (call.arguments as List).cast<double>();
          viewport?.call(v[0], v[1], v[2], v[3], v[4], v[5]);
      }
    });
    return true;
  }

  @override
  void send(String command, Map<String, Object> data) {
    if (_open) unawaited(_channel.invokeMethod<void>(command, data));
  }

  @override
  void close() {
    if (!_open) return;
    _open = false;
    _channel.setMethodCallHandler(null);
    unawaited(_channel.invokeMethod<void>('close'));
  }
}
