import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let available = (self.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width:1440, height:880)
    self.minSize = NSSize(width:820, height:520)
    self.title = "Iris Studio"
    self.backgroundColor = NSColor(red:30/255, green:31/255, blue:34/255, alpha:1)
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width:min(1440,available.width), height:min(880,available.height - 40)))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
