import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    self.contentViewController = flutterViewController
    // A 16:9 window, as on a TV; the game scales to whatever size it is given.
    self.title = "Lords of Llewsac"
    self.setContentSize(NSSize(width: 1280, height: 720))
    self.contentMinSize = NSSize(width: 640, height: 360)
    self.backgroundColor = NSColor(red: 0x09 / 255.0, green: 0x1d / 255.0, blue: 0x27 / 255.0, alpha: 1)
    self.center()

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
