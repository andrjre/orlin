import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {

  // Single-instance guard: if another copy is already running, activate it
  // and quit immediately — before Flutter even starts.
  override func applicationWillFinishLaunching(_ notification: Notification) {
    guard let bundleId = Bundle.main.bundleIdentifier else { return }
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
      .filter { $0 != NSRunningApplication.current }
    if let other = others.first {
      other.activate(options: .activateIgnoringOtherApps)
      NSApp.terminate(nil)
    }
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Clicking the dock icon while already running brings the window to front.
  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    if !hasVisibleWindows {
      sender.windows.first?.makeKeyAndOrderFront(nil)
    }
    sender.activate(ignoringOtherApps: true)
    return true
  }
}
