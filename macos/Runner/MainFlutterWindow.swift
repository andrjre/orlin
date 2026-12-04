import Cocoa
import FlutterMacOS

// Opens as a normal window filling the screen (not macOS full screen), so it
// can be tiled. The green button still goes full screen. The Window menu also
// gets Left Half / Right Half / Fill Screen, which work even when macOS's own
// tiling doesn't.
class MainFlutterWindow: NSWindow {
  private var placed = false

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    RegisterGeneratedPlugins(registry: flutterViewController)
    super.awakeFromNib()

    self.setFrameAutosaveName("")
    self.isRestorable = false
    self.collectionBehavior = [.fullScreenPrimary, .fullScreenAllowsTiling]
    // Small enough that half (or a third) of the screen always fits.
    self.contentMinSize = NSSize(width: 420, height: 320)
    self.minSize = NSSize(width: 420, height: 320)
    // Title bar in the app's own near-black (Palette.bg), no title text.
    self.appearance = NSAppearance(named: .darkAqua)
    self.titlebarAppearsTransparent = true
    self.titleVisibility = .hidden
    self.backgroundColor = NSColor(srgbRed: 0x0A / 255.0, green: 0x0B / 255.0, blue: 0x0D / 255.0, alpha: 1)

    NotificationCenter.default.addObserver(
      self, selector: #selector(windowMoved(_:)),
      name: NSWindow.didMoveNotification, object: self)
  }

  // macOS's drag-to-edge tiling ignores this window, so do it here: while the
  // title bar is being dragged, wait for the mouse to be released, then tile
  // if the pointer is at the left/right edge (half) or the top edge (fill).
  private var watchingDrag = false

  @objc private func windowMoved(_ note: Notification) {
    guard !watchingDrag, NSEvent.pressedMouseButtons & 1 != 0 else { return }
    watchingDrag = true
    Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
      guard let self = self else { timer.invalidate(); return }
      if NSEvent.pressedMouseButtons & 1 != 0 { return }  // still dragging
      timer.invalidate()
      self.watchingDrag = false
      let p = NSEvent.mouseLocation
      guard let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) })
              ?? self.screen else { return }
      let f = screen.frame, edge: CGFloat = 6
      if p.x <= f.minX + edge { self.tile(.left, on: screen) }
      else if p.x >= f.maxX - edge { self.tile(.right, on: screen) }
      else if p.y >= screen.visibleFrame.maxY - 2 { self.tile(.fill, on: screen) }
    }
  }

  // Place the window once it is on screen; setting the frame earlier was
  // overridden, leaving the window half off the right edge.
  override func makeKeyAndOrderFront(_ sender: Any?) {
    super.makeKeyAndOrderFront(sender)
    if !placed {
      placed = true
      tile(.fill)
      addTileMenuItems()
    }
  }

  enum Tile { case left, right, fill }

  func tile(_ t: Tile, on screen: NSScreen? = nil) {
    guard let s = (screen ?? self.screen ?? NSScreen.main)?.visibleFrame else { return }
    if styleMask.contains(.fullScreen) { toggleFullScreen(nil) }
    var f = s
    if t != .fill {
      f.size.width = (s.width / 2).rounded(.down)
      if t == .right { f.origin.x = s.maxX - f.size.width }
    }
    setFrame(f, display: true, animate: placed && isVisible)
  }

  @objc func tileLeft(_ sender: Any?)  { tile(.left) }
  @objc func tileRight(_ sender: Any?) { tile(.right) }
  @objc func tileFill(_ sender: Any?)  { tile(.fill) }

  private func addTileMenuItems() {
    guard let menu = NSApp.windowsMenu, menu.item(withTitle: "Orlin: Left Half") == nil else { return }
    func key(_ c: Int) -> String { String(Character(UnicodeScalar(c)!)) }
    let items: [(String, Selector, Int)] = [
      ("Orlin: Left Half", #selector(tileLeft(_:)), NSLeftArrowFunctionKey),
      ("Orlin: Right Half", #selector(tileRight(_:)), NSRightArrowFunctionKey),
      ("Orlin: Fill Screen", #selector(tileFill(_:)), NSUpArrowFunctionKey),
    ]
    menu.insertItem(.separator(), at: 0)
    for (i, (title, sel, c)) in items.enumerated().reversed() {
      let item = NSMenuItem(title: title, action: sel, keyEquivalent: key(c))
      item.keyEquivalentModifierMask = [.control, .option]
      item.target = self
      menu.insertItem(item, at: 0)
      _ = i
    }
  }
}
