import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var pairing: FlutterMethodChannel?
  private var waitingForEditor = true
  private var pendingCode: String?

  // Keep a single launch event while Flutter loads assets. URL launches
  // contain no code. Files still require confirmation inside Studio.
  func handleOpen(_ urls: [URL]) {
    guard urls.count == 1, let url = urls.first else { return }
    let code: String
    if url.absoluteString == "iris-studio://connect" {
      code = ""
    } else if url.isFileURL && url.pathExtension.lowercased() == "pair" {
      code = readPairFile(url) ?? "invalid"
    } else {
      return
    }
    if waitingForEditor {
      pendingCode = code
    } else {
      pairing?.invokeMethod("review", arguments: code)
    }
    makeKeyAndOrderFront(nil)
  }

  private func readPairFile(_ url: URL) -> String? {
    let scoped = url.startAccessingSecurityScopedResource()
    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
    guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]),
          values.isRegularFile == true, values.isSymbolicLink != true,
          let size = values.fileSize, (1...4098).contains(size),
          let handle = try? FileHandle(forReadingFrom: url) else { return nil }
    defer { try? handle.close() }
    guard let data = try? handle.read(upToCount: 4099), data.count == size,
          let text = String(data: data, encoding: .utf8),
          text.hasPrefix("IRS1.") else { return nil }
    return text
  }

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
    let registrar = flutterViewController.registrar(forPlugin: "StudioPairing")
    pairing = FlutterMethodChannel(name: "iris.studio/pairing", binaryMessenger: registrar.messenger)
    pairing?.setMethodCallHandler { [weak self] call, result in
      guard let self, call.method == "ready" else {
        result(FlutterMethodNotImplemented)
        return
      }
      self.waitingForEditor = false
      result(self.pendingCode)
      self.pendingCode = nil
    }

    super.awakeFromNib()
    // Shell launches can bypass Launch Services (for example a local build).
    let args = CommandLine.arguments.dropFirst()
    if args.count == 1 && args.first == "--connect" {
      handleOpen([URL(string: "iris-studio://connect")!])
    } else if args.count == 2 && args.first == "--pair-file", let path = args.last {
      handleOpen([URL(fileURLWithPath: path)])
    }
  }
}
