import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var dropChannel: FlutterMethodChannel?
  private var mirrorWindowChannel: FlutterMethodChannel?
  private var floatingPhoneWindow: FloatingPhoneWindowController?
  private var audioPlayer: MacPcmAudioPlayer?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    flutterViewController.backgroundColor = .clear

    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    // macOS Liquid Glass / Finder-style full-bleed translucent window
    self.titleVisibility = .hidden
    self.titlebarAppearsTransparent = true
    self.styleMask.insert(.fullSizeContentView)
    let toolbar = NSToolbar(identifier: "SharIngMainToolbar")
    toolbar.showsBaselineSeparator = false
    self.toolbar = toolbar
    if #available(macOS 11.0, *) {
      self.toolbarStyle = .unified
    }
    self.isMovableByWindowBackground = true
    self.isOpaque = false
    self.backgroundColor = .clear
    self.minSize = NSSize(width: 820, height: 540)

    if let contentView = self.contentView {
      let vibrancy = NSVisualEffectView(frame: contentView.bounds)
      vibrancy.autoresizingMask = [.width, .height]
      vibrancy.material = .sidebar
      vibrancy.blendingMode = .behindWindow
      vibrancy.state = .active
      contentView.addSubview(vibrancy, positioned: .below, relativeTo: nil)
    }

    RegisterGeneratedPlugins(registry: flutterViewController)

    dropChannel = FlutterMethodChannel(
      name: "dev.sharing.shar_ing/drop",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    let filesChannel = FlutterMethodChannel(
      name: "dev.sharing.shar_ing/files",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    filesChannel.setMethodCallHandler { [weak self] call, result in
      if call.method == "setWindowAppearance" {
        let args = call.arguments as? [String: Any]
        let mode = args?["mode"] as? String ?? "system"
        DispatchQueue.main.async { [weak self] in
          switch mode {
          case "light":
            self?.appearance = NSAppearance(named: .aqua)
          case "dark":
            self?.appearance = NSAppearance(named: .darkAqua)
          default:
            self?.appearance = nil
          }
        }
        result(true)
        return
      }
      guard
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        !path.isEmpty
      else {
        result(false)
        return
      }
      let url = URL(fileURLWithPath: path)
      switch call.method {
      case "openFile":
        result(NSWorkspace.shared.open(url))
      case "revealInFolder":
        NSWorkspace.shared.activateFileViewerSelecting([url])
        result(true)
      case "shareFile":
        DispatchQueue.main.async { [weak self] in
          guard let contentView = self?.contentView else {
            result(false)
            return
          }
          let picker = NSSharingServicePicker(items: [url])
          let anchor = NSRect(
            x: contentView.bounds.midX,
            y: contentView.bounds.midY,
            width: 1,
            height: 1
          )
          picker.show(relativeTo: anchor, of: contentView, preferredEdge: .minY)
          result(true)
        }
      case "getVideoThumbnail":
        DispatchQueue.global(qos: .userInitiated).async {
          let asset = AVURLAsset(url: url)
          let generator = AVAssetImageGenerator(asset: asset)
          generator.appliesPreferredTrackTransform = true
          generator.maximumSize = CGSize(width: 360, height: 360)
          let time = CMTime(seconds: 0.5, preferredTimescale: 600)
          var jpegData: Data? = nil
          if let cgImage = try? generator.copyCGImage(at: time, actualTime: nil) {
            let rep = NSBitmapImageRep(cgImage: cgImage)
            jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
          } else if let cgImage = try? generator.copyCGImage(at: .zero, actualTime: nil) {
            let rep = NSBitmapImageRep(cgImage: cgImage)
            jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.75])
          }
          DispatchQueue.main.async {
            if let data = jpegData {
              result(FlutterStandardTypedData(bytes: data))
            } else {
              result(nil)
            }
          }
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.registerForDraggedTypes([.fileURL])

    let mirrorWinChannel = FlutterMethodChannel(
      name: "dev.sharing.shar_ing/mirror_window",
      binaryMessenger: flutterViewController.engine.binaryMessenger
    )
    self.mirrorWindowChannel = mirrorWinChannel
    mirrorWinChannel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(false)
        return
      }
      let args = call.arguments as? [String: Any]
      switch call.method {
      case "openFloatingWindow":
        let title = args?["title"] as? String ?? "Android"
        let width = (args?["width"] as? NSNumber)?.doubleValue ?? 540.0
        let height = (args?["height"] as? NSNumber)?.doubleValue ?? 1170.0
        DispatchQueue.main.async {
          if self.floatingPhoneWindow == nil {
            self.floatingPhoneWindow = FloatingPhoneWindowController(
              title: title,
              aspectWidth: width,
              aspectHeight: height,
              onRemoteAction: { action in
                self.mirrorWindowChannel?.invokeMethod("remoteAction", arguments: action)
              },
              onClosed: {
                self.floatingPhoneWindow = nil
                self.mirrorWindowChannel?.invokeMethod("windowClosed", arguments: nil)
              }
            )
          }
          self.floatingPhoneWindow?.showWindow(nil)
          self.floatingPhoneWindow?.window?.makeKeyAndOrderFront(nil)
          result(true)
        }
      case "updateFloatingFrame":
        if let typed = args?["bytes"] as? FlutterStandardTypedData {
          DispatchQueue.main.async {
            self.floatingPhoneWindow?.updateFrame(jpegData: typed.data)
          }
        }
        result(true)
      case "closeFloatingWindow":
        DispatchQueue.main.async {
          self.floatingPhoneWindow?.closeWithoutCallback()
          self.floatingPhoneWindow = nil
          result(true)
        }
      case "startAudioPlayer":
        DispatchQueue.main.async {
          if self.audioPlayer == nil {
            self.audioPlayer = MacPcmAudioPlayer()
          }
          self.audioPlayer?.start()
          result(true)
        }
      case "playAudioChunk":
        if let typed = args?["bytes"] as? FlutterStandardTypedData {
          self.audioPlayer?.enqueue(pcm16Mono48k: typed.data)
        }
        result(true)
      case "stopAudioPlayer":
        DispatchQueue.main.async {
          self.audioPlayer?.stop()
          self.audioPlayer = nil
          result(true)
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    super.awakeFromNib()
  }
}

extension MainFlutterWindow: NSDraggingDestination {
  func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    let hasFiles = sender.draggingPasteboard.canReadObject(
      forClasses: [NSURL.self],
      options: [.urlReadingFileURLsOnly: true]
    )
    if hasFiles {
      dropChannel?.invokeMethod("dragEntered", arguments: nil)
      return .copy
    }
    return []
  }

  func draggingExited(_ sender: NSDraggingInfo?) {
    dropChannel?.invokeMethod("dragExited", arguments: nil)
  }

  func draggingEnded(_ sender: NSDraggingInfo) {
    dropChannel?.invokeMethod("dragExited", arguments: nil)
  }

  func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    dropChannel?.invokeMethod("dragExited", arguments: nil)
    guard
      let urls = sender.draggingPasteboard.readObjects(
        forClasses: [NSURL.self],
        options: [.urlReadingFileURLsOnly: true]
      ) as? [URL],
      !urls.isEmpty
    else {
      return false
    }

    var paths: [String] = []
    let fm = FileManager.default
    for url in urls {
      var isDir: ObjCBool = false
      if fm.fileExists(atPath: url.path, isDirectory: &isDir) {
        if isDir.boolValue {
          if let children = try? fm.contentsOfDirectory(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
          ) {
            for child in children {
              var childIsDir: ObjCBool = false
              if fm.fileExists(atPath: child.path, isDirectory: &childIsDir), !childIsDir.boolValue {
                paths.append(child.path)
              }
            }
          }
        } else {
          paths.append(url.path)
        }
      }
    }

    guard !paths.isEmpty else { return false }
    dropChannel?.invokeMethod("filesDropped", arguments: paths)
    return true
  }
}

/// Independent floating macOS window displaying the live mirrored Android phone
/// with native mouse tap/swipe/scroll, navigation buttons, and Always-on-Top toggle.
final class FloatingPhoneWindowController: NSWindowController, NSWindowDelegate {
  private let canvasView: PhoneMirrorCanvasView
  private let onRemoteAction: ([String: Any]) -> Void
  private let onClosed: () -> Void
  private var suppressCloseCallback = false
  private var isPinnedOnTop = true
  private weak var pinButton: NSButton?

  init(
    title: String,
    aspectWidth: Double,
    aspectHeight: Double,
    onRemoteAction: @escaping ([String: Any]) -> Void,
    onClosed: @escaping () -> Void
  ) {
    self.onRemoteAction = onRemoteAction
    self.onClosed = onClosed
    self.canvasView = PhoneMirrorCanvasView(onRemoteAction: onRemoteAction)

    let ratio = max(0.35, min(2.0, aspectWidth / max(1.0, aspectHeight)))
    let navHeight: CGFloat = 44
    let screenHeight: CGFloat = 620
    let screenWidth = (screenHeight * CGFloat(ratio)).rounded()

    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: screenWidth, height: screenHeight + navHeight),
      styleMask: [.titled, .closable, .miniaturizable, .resizable],
      backing: .buffered,
      defer: false
    )
    win.title = "SHAR-ING · \(title)"
    win.isReleasedWhenClosed = false
    win.backgroundColor = NSColor(calibratedWhite: 0.08, alpha: 1.0)
    win.level = .floating
    win.minSize = NSSize(width: 240, height: 420)
    win.center()

    super.init(window: win)
    win.delegate = self

    let root = NSView(frame: NSRect(x: 0, y: 0, width: screenWidth, height: screenHeight + navHeight))
    root.autoresizingMask = [.width, .height]

    canvasView.frame = NSRect(x: 0, y: navHeight, width: screenWidth, height: screenHeight)
    canvasView.autoresizingMask = [.width, .height]
    root.addSubview(canvasView)

    let navBar = NSStackView(frame: NSRect(x: 0, y: 0, width: screenWidth, height: navHeight))
    navBar.orientation = .horizontal
    navBar.distribution = .fillEqually
    navBar.alignment = .centerY
    navBar.spacing = 4
    navBar.edgeInsets = NSEdgeInsets(top: 4, left: 8, bottom: 4, right: 8)
    navBar.autoresizingMask = [.width, .maxYMargin]
    navBar.wantsLayer = true
    navBar.layer?.backgroundColor = NSColor(calibratedWhite: 0.12, alpha: 1.0).cgColor

    let buttons: [(String, String, Selector)] = [
      ("chevron.left", "Back", #selector(tapBack)),
      ("circle", "Home", #selector(tapHome)),
      ("square", "Recents", #selector(tapRecents)),
      ("bell", "Notifications", #selector(tapNotifications)),
      ("lock", "Lock", #selector(tapLock)),
    ]
    for (symbol, tip, action) in buttons {
      let btn = makeNavButton(symbolName: symbol, tooltip: tip, action: action)
      navBar.addArrangedSubview(btn)
    }

    let pin = makeNavButton(symbolName: "pin.fill", tooltip: "Always on top", action: #selector(togglePin))
    pin.contentTintColor = NSColor.systemBlue
    self.pinButton = pin
    navBar.addArrangedSubview(pin)

    root.addSubview(navBar)
    win.contentView = root
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) not supported")
  }

  private func makeNavButton(symbolName: String, tooltip: String, action: Selector) -> NSButton {
    let btn = NSButton(frame: .zero)
    btn.bezelStyle = .recessed
    btn.isBordered = false
    btn.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: tooltip)
    btn.contentTintColor = NSColor.white.withAlphaComponent(0.85)
    btn.toolTip = tooltip
    btn.target = self
    btn.action = action
    return btn
  }

  func updateFrame(jpegData: Data) {
    canvasView.updateImage(jpegData: jpegData)
  }

  func closeWithoutCallback() {
    suppressCloseCallback = true
    window?.close()
  }

  func windowWillClose(_ notification: Notification) {
    if !suppressCloseCallback {
      onClosed()
    }
  }

  @objc private func tapBack() {
    onRemoteAction(["action": "global_action", "kind": "back"])
  }

  @objc private func tapHome() {
    onRemoteAction(["action": "global_action", "kind": "home"])
  }

  @objc private func tapRecents() {
    onRemoteAction(["action": "global_action", "kind": "recents"])
  }

  @objc private func tapNotifications() {
    onRemoteAction(["action": "global_action", "kind": "notifications"])
  }

  @objc private func tapLock() {
    onRemoteAction(["action": "global_action", "kind": "lock"])
  }

  @objc private func togglePin() {
    isPinnedOnTop.toggle()
    window?.level = isPinnedOnTop ? .floating : .normal
    pinButton?.image = NSImage(
      systemSymbolName: isPinnedOnTop ? "pin.fill" : "pin.slash",
      accessibilityDescription: "Always on top"
    )
    pinButton?.contentTintColor = isPinnedOnTop
      ? NSColor.systemBlue
      : NSColor.white.withAlphaComponent(0.55)
  }
}

/// Hardware-backed NSView that renders JPEG screen frames and forwards mouse taps,
/// drags, and trackpad/wheel scrolling as normalized coordinates to Android.
final class PhoneMirrorCanvasView: NSView {
  private let onRemoteAction: ([String: Any]) -> Void
  private var dragStartNorm: CGPoint?
  private var dragStartTime: TimeInterval = 0

  init(onRemoteAction: @escaping ([String: Any]) -> Void) {
    self.onRemoteAction = onRemoteAction
    super.init(frame: .zero)
    wantsLayer = true
    layer?.backgroundColor = NSColor.black.cgColor
    layer?.contentsGravity = .resizeAspect
  }

  @available(*, unavailable)
  required init?(coder: NSCoder) {
    fatalError("init(coder:) not supported")
  }

  func updateImage(jpegData: Data) {
    guard let img = NSImage(data: jpegData) else { return }
    var rect = NSRect(origin: .zero, size: img.size)
    if let cg = img.cgImage(forProposedRect: &rect, context: nil, hints: nil) {
      CATransaction.begin()
      CATransaction.setDisableActions(true)
      layer?.contents = cg
      CATransaction.commit()
    }
  }

  private func normalizedPoint(for event: NSEvent) -> CGPoint {
    let pt = convert(event.locationInWindow, from: nil)
    let w = max(1.0, bounds.width)
    let h = max(1.0, bounds.height)
    let x = max(0.0, min(1.0, pt.x / w))
    let y = max(0.0, min(1.0, 1.0 - (pt.y / h)))
    return CGPoint(x: x, y: y)
  }

  override func mouseDown(with event: NSEvent) {
    dragStartNorm = normalizedPoint(for: event)
    dragStartTime = event.timestamp
  }

  override func mouseUp(with event: NSEvent) {
    guard let start = dragStartNorm else { return }
    let end = normalizedPoint(for: event)
    let dx = end.x - start.x
    let dy = end.y - start.y
    let dist = hypot(dx, dy)
    let durationMs = Int(max(100, min(700, (event.timestamp - dragStartTime) * 1000.0)))

    if dist < 0.025 {
      onRemoteAction([
        "action": "tap",
        "x_norm": Double(end.x),
        "y_norm": Double(end.y),
      ])
    } else {
      onRemoteAction([
        "action": "swipe",
        "start_x": Double(start.x),
        "start_y": Double(start.y),
        "end_x": Double(end.x),
        "end_y": Double(end.y),
        "duration_ms": durationMs,
      ])
    }
    dragStartNorm = nil
  }

  override func scrollWheel(with event: NSEvent) {
    let dy = event.scrollingDeltaY
    if abs(dy) > 3 {
      let startY = dy < 0 ? 0.68 : 0.32
      let endY = dy < 0 ? 0.32 : 0.68
      onRemoteAction([
        "action": "swipe",
        "start_x": 0.5,
        "start_y": startY,
        "end_x": 0.5,
        "end_y": endY,
        "duration_ms": 220,
      ])
    }
  }
}

/// Real-time 48kHz 16-bit mono PCM player backed by AVAudioEngine for Android audio mirroring.
final class MacPcmAudioPlayer {
  private let engine = AVAudioEngine()
  private let playerNode = AVAudioPlayerNode()
  private let format = AVAudioFormat(
    commonFormat: .pcmFormatFloat32,
    sampleRate: 48000,
    channels: 1,
    interleaved: false
  )!
  private var started = false

  func start() {
    if started { return }
    engine.attach(playerNode)
    engine.connect(playerNode, to: engine.mainMixerNode, format: format)
    do {
      try engine.start()
      playerNode.play()
      started = true
    } catch {
      started = false
    }
  }

  func enqueue(pcm16Mono48k: Data) {
    guard started else { return }
    let sampleCount = pcm16Mono48k.count / 2
    guard sampleCount > 0 else { return }
    guard let buffer = AVAudioPCMBuffer(
      pcmFormat: format,
      frameCapacity: AVAudioFrameCount(sampleCount)
    ) else {
      return
    }
    buffer.frameLength = AVAudioFrameCount(sampleCount)
    guard let floatData = buffer.floatChannelData?[0] else { return }

    pcm16Mono48k.withUnsafeBytes { raw in
      let samples = raw.bindMemory(to: Int16.self)
      for i in 0..<sampleCount {
        floatData[i] = Float(samples[i]) / 32768.0
      }
    }
    playerNode.scheduleBuffer(buffer, completionHandler: nil)
  }

  func stop() {
    if !started { return }
    playerNode.stop()
    engine.stop()
    started = false
  }
}
