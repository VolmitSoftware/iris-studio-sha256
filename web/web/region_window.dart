import 'dart:js_interop';
import 'package:iris_studio/surface.dart';

@JS('irisOpenRegion')
external JSFunction? _open(JSFunction event, JSFunction camera);

class BrowserRegionWindow extends RegionWindow {
  JSFunction? _receive;

  @override
  Future<bool> open() async {
    _receive = _open(((String command, double y) {
      switch (command) {
        case 'close':
          _receive = null;
          onClose?.call();
        case 'rotate':
          rotate?.call(y<0 ? -1 : 1);
        case 'surface':
          surface?.call();
        case 'slice':
          slice?.call(y);
      }
    }).toJS, ((double w, double h, double zoom, double x, double y, double ratio) {
      viewport?.call(w, h, zoom, x, y, ratio);
    }).toJS);
    return _receive != null;
  }

  @override
  void send(String command, Map<String, Object> data) {
    _receive?.callAsFunction(null, command.toJS, data.jsify());
  }

  @override
  void close() {
    send('close', {});
    _receive = null;
  }
}
