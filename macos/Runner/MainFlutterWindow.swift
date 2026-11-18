import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var enteredFullScreen = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()

    self.setFrameAutosaveName("")
    self.isRestorable = false
    self.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling]

    if let screen = NSScreen.main {
      self.setFrame(screen.visibleFrame, display: true)
    }
  }

  override func makeKeyAndOrderFront(_ sender: Any?) {
    super.makeKeyAndOrderFront(sender)
    if !enteredFullScreen {
      enteredFullScreen = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
        self.toggleFullScreen(nil)
      }
    }
  }
}
