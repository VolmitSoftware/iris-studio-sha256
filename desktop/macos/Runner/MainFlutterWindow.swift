import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var pairing: FlutterMethodChannel?
  private var live: FlutterMethodChannel?
  private var region: RegionPanel?
  private var panes: [Int64: NSWindow] = [:]
  private var paneObservers: [Int64: NSObjectProtocol] = [:]
  private var paneChannel: FlutterMethodChannel?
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
    // Preserve the implicit view for plugins. Additional Flutter controllers
    // share this engine, including the editor's single in-memory draft.
    let engine = FlutterEngine(name: "Iris Studio", project: nil, allowHeadlessExecution: true)
    let flutterViewController = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    let multiView = NSSelectorFromString("enableMultiView")
    let canDetach = engine.responds(to: multiView)
    if canDetach {
      engine.viewController = nil
      engine.perform(multiView)
      engine.viewController = flutterViewController
    }
    let available = (self.screen ?? NSScreen.main)?.visibleFrame.size ?? NSSize(width:1440, height:880)
    self.minSize = NSSize(width:820, height:520)
    self.title = "Iris Studio"
    self.styleMask.insert(.fullSizeContentView)
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.titlebarSeparatorStyle = .none
    self.backgroundColor = NSColor(red:27/255, green:28/255, blue:31/255, alpha:1)
    self.contentViewController = flutterViewController
    self.setContentSize(NSSize(width:min(1440,available.width), height:min(880,available.height - 40)))
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)
    let registrar = flutterViewController.registrar(forPlugin: "StudioPairing")
    let tools = FlutterMethodChannel(name: "iris.studio/panes", binaryMessenger: registrar.messenger)
    paneChannel = tools
    tools.setMethodCallHandler { [weak self, weak engine, weak tools] call, result in
      guard let self, let engine, canDetach else { result(nil); return }
      if call.method == "close", let id = call.arguments as? Int64 {
        self.panes[id]?.close()
        result(nil)
        return
      }
      if call.method == "show", let id = call.arguments as? Int64 {
        self.panes[id]?.makeKeyAndOrderFront(nil)
        result(nil)
        return
      }
      guard call.method == "open", let data = call.arguments as? [String: Any],
            let title = data["title"] as? String else { result(nil); return }
      let controller = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
      let id = controller.viewIdentifier
      let frame = NSRect(x: 0, y: 0, width: data["width"] as? CGFloat ?? 438,
                         height: data["height"] as? CGFloat ?? 680)
      let window = NSWindow(contentRect: frame, styleMask: [.titled, .closable,
        .miniaturizable, .resizable], backing: .buffered, defer: false)
      // Each preview needs its own visible surface, even when macOS is set
      // to combine document windows into tabs.
      window.tabbingMode = .disallowed
      window.isReleasedWhenClosed = false
      window.title = title + " — Iris Studio"
      window.contentMinSize = NSSize(width: 340, height: 310)
      window.contentViewController = controller
      window.setContentSize(frame.size)
      window.center()
      if ProcessInfo.processInfo.environment["IRIS_STUDIO_CHECK"] == nil {
        window.setFrameAutosaveName("IrisPane." + title)
      }
      self.panes[id] = window
      self.paneObservers[id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
          object: window, queue: .main) { [weak self, weak tools] _ in
        if let observer = self?.paneObservers.removeValue(forKey: id) {
          NotificationCenter.default.removeObserver(observer)
        }
        self?.panes[id] = nil
        tools?.invokeMethod("closed", arguments: id)
      }
      result(id)
    }
    let channel = FlutterMethodChannel(name: "iris.studio/live", binaryMessenger: registrar.messenger)
    live = channel
    channel.setMethodCallHandler { [weak self, weak channel] call, result in
      guard let self, let channel else { result(false); return }
      switch call.method {
      case "open":
        let panel = RegionPanel(channel) { [weak self] in
          self?.region = nil
          channel.invokeMethod("closed", arguments: nil)
        }
        self.region = panel
        panel.showWindow(nil)
        result(true)
      case "close":
        self.region?.close()
        result(nil)
      case "draw", "caption":
        if let data = call.arguments as? [String: Any] {
          self.region?.update(data)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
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
    NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
      object: self, queue: .main) { [weak self] _ in
        guard let self else { return }
        self.region?.close()
        for pane in Array(self.panes.values) { pane.close() }
      }
    // Shell launches can bypass Launch Services (for example a local build).
    let args = CommandLine.arguments.dropFirst()
    if args.count == 1 && args.first == "--connect" {
      handleOpen([URL(string: "iris-studio://connect")!])
    } else if args.count == 2 && args.first == "--pair-file", let path = args.last {
      handleOpen([URL(fileURLWithPath: path)])
    }
  }
}

private final class RegionPanel: NSWindowController, NSWindowDelegate {
  let channel: FlutterMethodChannel
  let closed: () -> Void
  let terrain = RegionCanvas()
  let status = NSTextField(labelWithString: "Preparing terrain…")
  let level = NSTextField(labelWithString: "")
  let slider = NSSlider()

  init(_ channel: FlutterMethodChannel, closed: @escaping () -> Void) {
    self.channel = channel
    self.closed = closed
    let frame = NSRect(x: 0, y: 0, width: 840, height: 720)
    let panel = NSWindow(contentRect: frame, styleMask: [.titled, .closable,
      .miniaturizable, .resizable], backing: .buffered, defer: false)
    super.init(window: panel)
    panel.isReleasedWhenClosed = false
    panel.title = "Live region — Iris Studio"
    panel.minSize = NSSize(width: 480, height: 320)
    panel.delegate = self
    panel.center()
    panel.setFrameAutosaveName("IrisLiveRegion")
    terrain.channel = channel
    terrain.wantsLayer = true
    terrain.layer?.cornerRadius = 4
    terrain.layer?.masksToBounds = true
    slider.target = self
    slider.action = #selector(scrub)
    slider.isContinuous = true
    slider.setAccessibilityLabel("Region slice")
    slider.setContentHuggingPriority(.defaultLow, for: .horizontal)
    status.lineBreakMode = .byTruncatingTail
    level.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
    let controls = NSStackView(views: [
      NSButton(title: "Fit view", target: self, action: #selector(fit)),
      NSButton(title: "Surface", target: self, action: #selector(surface)),
      slider, level,
      NSButton(title: "Dock", target: self, action: #selector(dock))
    ])
    let content = panel.contentView!
    for view in [status, terrain, controls] as [NSView] {
      view.translatesAutoresizingMaskIntoConstraints = false
      content.addSubview(view)
    }
    NSLayoutConstraint.activate([
      status.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
      status.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
      status.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
      terrain.topAnchor.constraint(equalTo: status.bottomAnchor, constant: 10),
      terrain.leadingAnchor.constraint(equalTo: content.leadingAnchor),
      terrain.trailingAnchor.constraint(equalTo: content.trailingAnchor),
      terrain.bottomAnchor.constraint(equalTo: controls.topAnchor, constant: -8),
      controls.leadingAnchor.constraint(equalTo: status.leadingAnchor),
      controls.trailingAnchor.constraint(equalTo: status.trailingAnchor),
      controls.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -8),
      level.widthAnchor.constraint(equalToConstant: 60)
    ])
  }

  required init?(coder: NSCoder) { nil }
  func windowWillClose(_ notification: Notification) { closed() }
  @objc private func dock() { close() }
  @objc private func fit() { terrain.fit() }
  @objc private func surface() { channel.invokeMethod("surface", arguments: nil) }
  @objc private func scrub() {
    channel.invokeMethod("slice", arguments: slider.integerValue)
  }
  func update(_ data: [String: Any]) {
    if let text = data["text"] as? String {
      status.stringValue = text
      window?.appearance = NSAppearance(named: data["dark"] as? Bool == true ? .darkAqua : .aqua)
      return
    }
    guard let floor = data["floor"] as? Int, let top = data["top"] as? Int,
          let y = data["y"] as? Int else { return }
    slider.minValue = Double(floor)
    slider.maxValue = Double(top)
    if slider.cell?.isHighlighted != true { slider.integerValue = y }
    level.stringValue = "Y \(y)"
    terrain.update(data)
  }
}

private final class RegionCanvas: NSView {
  weak var channel: FlutterMethodChannel?
  private var base: CGImage?, patch: CGImage?
  private var units = NSSize.zero
  private var crop = NSRect.zero
  private var dx: CGFloat = 0, dy: CGFloat = 0, zoom: CGFloat = 1
  override var isFlipped: Bool { true }

  private func moved() {
    needsDisplay = true
    guard let window, !bounds.isEmpty else { return }
    channel?.invokeMethod("camera", arguments: [bounds.width, bounds.height,
      zoom, dx, dy, window.backingScaleFactor].map { Double($0) })
  }
  override func setFrameSize(_ size: NSSize) {
    super.setFrameSize(size)
    moved()
  }
  func fit() {
    dx = 0; dy = 0; zoom = 1
    moved()
  }
  override var acceptsFirstResponder: Bool { true }
  override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(self) }
  private var turnTimer: Timer?
  private var rightTap = false
  private var startX: CGFloat = 0
  override func rightMouseDown(with event: NSEvent) {
    rightTap = true
    startX = event.locationInWindow.x
    turnTimer?.invalidate()
    let timer = Timer(timeInterval: 0.52, repeats: true) { [weak self] timer in
      guard let self, self.window?.isVisible == true, NSEvent.pressedMouseButtons & 2 != 0
        else { timer.invalidate(); return }
      self.rightTap = false
      self.channel?.invokeMethod("rotate", arguments: 1)
    }
    turnTimer = timer
    RunLoop.main.add(timer, forMode: .common)
  }
  override func rightMouseDragged(with event: NSEvent) {
    let change = event.locationInWindow.x - startX
    if abs(change) > 5 { rightTap = false; turnTimer?.invalidate() }
    if abs(change) < 46 { return }
    startX = event.locationInWindow.x
    channel?.invokeMethod("rotate", arguments: change < 0 ? -1 : 1)
  }
  override func rightMouseUp(with event: NSEvent) {
    turnTimer?.invalidate()
    if rightTap { channel?.invokeMethod("rotate", arguments: 1) }
  }
  override func keyDown(with event: NSEvent) {
    guard event.modifierFlags.intersection([.control, .command, .option]).isEmpty
      else { super.keyDown(with: event); return }
    let step: CGFloat = event.modifierFlags.contains(.shift) ? 128 : 32
    switch event.keyCode {
      case 123: dx += step
      case 124: dx -= step
      case 125: dy -= step
      case 126: dy += step
      default: super.keyDown(with: event); return
    }
    moved()
  }
  override func mouseDragged(with event: NSEvent) {
    dx += event.deltaX; dy += event.deltaY
    moved()
  }
  private func magnify(_ factor: CGFloat, _ event: NSEvent) {
    let next = max(0.5, min(64, zoom * factor))
    let point = convert(event.locationInWindow, from: nil)
    dx += (point.x - dx) * (1 - next / zoom)
    dy += (point.y - dy) * (1 - next / zoom)
    zoom = next
    moved()
  }
  override func scrollWheel(with event: NSEvent) {
    magnify(exp(event.scrollingDeltaY / (event.hasPreciseScrollingDeltas ? 350 : 12)), event)
  }
  override func magnify(with event: NSEvent) { magnify(1 + event.magnification, event) }

  func update(_ data: [String: Any]) {
    func number(_ key: String) -> Int { data[key] as? Int ?? 0 }
    func image(_ key: String, _ w: Int, _ h: Int) -> CGImage? {
      guard let bytes = data[key] as? FlutterStandardTypedData,
            w > 0, h > 0, bytes.data.count == w * h * 4,
            let provider = CGDataProvider(data: bytes.data as CFData) else { return nil }
      return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32,
        bytesPerRow: w * 4, space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
    if let frame = image("bytes", number("width"), number("height")) { base = frame }
    patch = image("detail", number("pw"), number("ph"))
    if let patch {
      let scale = CGFloat(max(1, number("scale")))
      crop = NSRect(x: CGFloat(number("left")), y: CGFloat(number("edge")),
        width: CGFloat(patch.width) / scale, height: CGFloat(patch.height) / scale)
    }
    let size = NSSize(width: number("w"), height: number("h"))
    if size != units { units = size; moved() }
    needsDisplay = true
  }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.textBackgroundColor.setFill()
    bounds.fill()
    guard let base, units.width > 0, units.height > 0,
          let context = NSGraphicsContext.current?.cgContext else { return }
    let scale = min(bounds.width / units.width, bounds.height / units.height) * zoom
    context.translateBy(x: dx + (bounds.width * zoom - units.width * scale) / 2,
                        y: dy + (bounds.height * zoom - units.height * scale) / 2)
    context.scaleBy(x: scale, y: scale)
    func drawImage(_ image: CGImage, _ rect: NSRect) {
      context.saveGState()
      context.translateBy(x: rect.minX, y: rect.maxY)
      context.scaleBy(x: 1, y: -1)
      context.interpolationQuality = rect.width * scale >= CGFloat(image.width) ? .none : .medium
      context.draw(image, in: NSRect(origin: .zero, size: rect.size))
      context.restoreGState()
    }
    drawImage(base, NSRect(origin: .zero, size: units))
    if let patch, zoom >= 3.5 {
      crop.fill()
      drawImage(patch, crop)
    }
  }
}
