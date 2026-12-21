import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var windowControlsChannel: FlutterMethodChannel?
  private var observers: [NSObjectProtocol] = []
  private var settingsWindowController: SettingsWindowHolder?

  deinit {
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
    observers.removeAll()
  }

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    self.minSize = NSSize(width: 960, height: 620)

    // Enable Client-Side Decorations (full-size content view with transparent
    // hidden titlebar) so macOS renders native traffic lights over Flutter.
    self.styleMask.insert(.fullSizeContentView)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.isMovableByWindowBackground = false

    RegisterGeneratedPlugins(registry: flutterViewController)
    setupWindowControlsChannel(messenger: flutterViewController.engine.binaryMessenger)
    observeWindowState()

    super.awakeFromNib()
  }

  private func setupWindowControlsChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "smart_git_client/window_controls",
      binaryMessenger: messenger
    )
    self.windowControlsChannel = channel

    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "getWindowCapabilities":
        result(Self.buildCapabilities(for: self))
      case "startDrag":
        if let event = NSApp.currentEvent {
          self.performDrag(with: event)
        }
        result(nil)
      case "startResize":
        result(nil)
      case "minimize":
        self.miniaturize(nil)
        result(nil)
      case "toggleMaximize":
        self.zoom(nil)
        result(nil)
      case "close":
        self.performClose(nil)
        result(nil)
      case "setWindowBrightness":
        if let args = call.arguments as? [String: Any],
           let isDark = args["isDark"] as? Bool {
          self.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        }
        result(nil)
      case "setNativeTrafficLightsVisible":
        if let args = call.arguments as? [String: Any],
           let visible = args["visible"] as? Bool {
          self.standardWindowButton(.closeButton)?.isHidden = !visible
          self.standardWindowButton(.miniaturizeButton)?.isHidden = !visible
          self.standardWindowButton(.zoomButton)?.isHidden = !visible
        }
        result(nil)
      case "openSettingsWindow":
        self.openOrFocusSettingsWindow()
        result(true)
      case "notifySettingsChanged":
        self.windowControlsChannel?.invokeMethod("onSettingsChanged", arguments: nil)
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func openOrFocusSettingsWindow() {
    if let existing = settingsWindowController {
      existing.window.makeKeyAndOrderFront(nil)
      return
    }
    let holder = SettingsWindowHolder(onSettingsChanged: { [weak self] in
      self?.windowControlsChannel?.invokeMethod("onSettingsChanged", arguments: nil)
    }, onClose: { [weak self] in
      self?.settingsWindowController = nil
    })
    self.settingsWindowController = holder
    holder.window.makeKeyAndOrderFront(nil)
  }

  static func buildCapabilities(for window: NSWindow) -> [String: Any] {
    let uiFont = NSFont.systemFont(ofSize: 0).familyName ?? ""
    let monoFont = NSFont.monospacedSystemFont(ofSize: 0, weight: .regular).familyName ?? ""
    return [
      "platform": "macos",
      "desktopEnvironment": "Aqua",
      "decorationLayout": "close,minimize,maximize:",
      "isMaximized": window.isZoomed,
      "isFullScreen": window.styleMask.contains(.fullScreen),
      "isFocused": window.isKeyWindow,
      "systemUiFont": uiFont,
      "systemMonospaceFont": monoFont,
    ]
  }

  private func emitWindowStateChanged() {
    windowControlsChannel?.invokeMethod(
      "onWindowStateChanged",
      arguments: Self.buildCapabilities(for: self)
    )
  }

  private func observeWindowState() {
    let center = NotificationCenter.default
    let names: [Notification.Name] = [
      NSWindow.didBecomeKeyNotification,
      NSWindow.didResignKeyNotification,
      NSWindow.didEnterFullScreenNotification,
      NSWindow.didExitFullScreenNotification,
      NSWindow.didResizeNotification,
    ]
    for name in names {
      let observer = center.addObserver(forName: name, object: self, queue: .main) { [weak self] _ in
        self?.emitWindowStateChanged()
      }
      observers.append(observer)
    }
  }
}

private final class SettingsWindowHolder: NSObject, NSWindowDelegate {
  let window: NSWindow
  private let channel: FlutterMethodChannel
  private let onSettingsChanged: () -> Void
  private let onClose: () -> Void

  init(onSettingsChanged: @escaping () -> Void, onClose: @escaping () -> Void) {
    self.onSettingsChanged = onSettingsChanged
    self.onClose = onClose

    let project = FlutterDartProject()
    project.dartEntrypointArguments = ["--window=settings"]
    let vc = FlutterViewController(project: project)
    RegisterGeneratedPlugins(registry: vc)

    let win = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    win.center()
    win.minSize = NSSize(width: 760, height: 520)
    win.title = "Settings — Smart Git Client"
    win.titlebarAppearsTransparent = true
    win.titleVisibility = .hidden
    win.isMovableByWindowBackground = false
    win.isReleasedWhenClosed = false
    win.contentViewController = vc
    self.window = win

    let ch = FlutterMethodChannel(
      name: "smart_git_client/window_controls",
      binaryMessenger: vc.engine.binaryMessenger
    )
    self.channel = ch

    super.init()
    win.delegate = self

    ch.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "getWindowCapabilities":
        result(MainFlutterWindow.buildCapabilities(for: self.window))
      case "startDrag":
        if let event = NSApp.currentEvent {
          self.window.performDrag(with: event)
        }
        result(nil)
      case "minimize":
        self.window.miniaturize(nil)
        result(nil)
      case "toggleMaximize":
        self.window.zoom(nil)
        result(nil)
      case "close":
        self.window.close()
        result(nil)
      case "setWindowBrightness":
        if let args = call.arguments as? [String: Any],
           let isDark = args["isDark"] as? Bool {
          self.window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        }
        result(nil)
      case "setNativeTrafficLightsVisible":
        if let args = call.arguments as? [String: Any],
           let visible = args["visible"] as? Bool {
          self.window.standardWindowButton(.closeButton)?.isHidden = !visible
          self.window.standardWindowButton(.miniaturizeButton)?.isHidden = !visible
          self.window.standardWindowButton(.zoomButton)?.isHidden = !visible
        }
        result(nil)
      case "notifySettingsChanged":
        self.onSettingsChanged()
        result(nil)
      default:
        result(nil)
      }
    }
  }

  func windowWillClose(_ notification: Notification) {
    onClose()
  }
}
