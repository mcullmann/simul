import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  // Beim Schließen verschwindet nur das Fenster.
  private(set) var keepRunning = false
  private var channel: FlutterMethodChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    let channel = FlutterMethodChannel(
      name: "app.simul/window",
      binaryMessenger: flutterViewController.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "keepRunning":
        self?.keepRunning = call.arguments as? Bool ?? false
        result(nil)
      case "show":
        self?.bringToFront()
        result(nil)
      case "quit":
        result(nil)
        NSApp.terminate(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    self.channel = channel

    super.awakeFromNib()
  }

  override func close() {
    guard keepRunning else {
      super.close()
      return
    }
    orderOut(nil)
    channel?.invokeMethod("hidden", arguments: nil)
  }

  func bringToFront() {
    if isMiniaturized { deminiaturize(nil) }
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
}
