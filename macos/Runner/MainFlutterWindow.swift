import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  /// Full-screen control for the Dart side (lib/ui/platform/window_control.dart).
  private var windowChannel: FlutterMethodChannel?

  override func awakeFromNib() {
    // Forward command-line arguments (e.g. a book path) to Dart's main().
    let project = FlutterDartProject()
    project.dartEntrypointArguments = Array(CommandLine.arguments.dropFirst())
    let flutterViewController = FlutterViewController(project: project)
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    self.minSize = NSSize(width: 480, height: 360)
    self.collectionBehavior.insert(.fullScreenPrimary)
    setUpWindowChannel(messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()

    // FlutterAppDelegate.applicationWillFinishLaunching renames the window to
    // the product name ("image_viewer") after this point, so the display
    // title is set once launching has finished.
    titleObserver = NotificationCenter.default.addObserver(
      forName: NSApplication.didFinishLaunchingNotification, object: nil, queue: .main
    ) { [weak self] _ in
      self?.title = Self.appTitle
    }
  }

  static let appTitle = "[项目名]"
  private var titleObserver: NSObjectProtocol?

  private func setUpWindowChannel(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "image_viewer/window", binaryMessenger: messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "isFullScreen":
        result(self.styleMask.contains(.fullScreen))
#if DEBUG
      // Used by the debug-only test hooks (lib/ui/debug/debug_hooks.dart).
      case "debugMiniaturize":
        self.miniaturize(nil)
        result(nil)
      case "debugDeminiaturize":
        self.deminiaturize(nil)
        result(nil)
#endif
      case "setFullScreen":
        let wanted = (call.arguments as? Bool) ?? false
        if wanted != self.styleMask.contains(.fullScreen) {
          self.toggleFullScreen(nil)
        }
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    windowChannel = channel

    // Also report changes made with the green button or the menu.
    let center = NotificationCenter.default
    center.addObserver(
      forName: NSWindow.didEnterFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in
      self?.windowChannel?.invokeMethod("fullScreenChanged", arguments: true)
    }
    center.addObserver(
      forName: NSWindow.didExitFullScreenNotification, object: self, queue: .main
    ) { [weak self] _ in
      self?.windowChannel?.invokeMethod("fullScreenChanged", arguments: false)
    }
    // Auto-play pauses when the window is minimized (decision Q4).
    center.addObserver(
      forName: NSWindow.didMiniaturizeNotification, object: self, queue: .main
    ) { [weak self] _ in
      self?.windowChannel?.invokeMethod("windowMinimized", arguments: nil)
    }
  }
}
