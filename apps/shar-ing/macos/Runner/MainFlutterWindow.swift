import AVFoundation
import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var dropChannel: FlutterMethodChannel?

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
