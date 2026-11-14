import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()

    self.setFrameAutosaveName("")
    self.isRestorable = false

    if let screen = NSScreen.main {
      self.setFrame(screen.visibleFrame, display: true)
    }
  }
}
