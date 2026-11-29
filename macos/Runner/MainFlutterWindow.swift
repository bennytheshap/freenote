import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  private var fileWriter: FileWriterChannel?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    var windowFrame = self.frame
    if windowFrame.width < 1280 || windowFrame.height < 800 {
      windowFrame.size = NSSize(width: 1280, height: 800)
    }
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    fileWriter = FileWriterChannel(
      messenger: flutterViewController.engine.binaryMessenger)

    super.awakeFromNib()
  }

  /// The red close button closes the app's only window, which would quit
  /// with the window already gone, leaving any Keep/Delete sheet or error
  /// alert invisible. Run the quit flow instead, with the window still on
  /// screen; Flutter's exit request then saves, asks or cancels.
  ///
  /// Overriding this (rather than `windowShouldClose`) leaves the window
  /// delegate that macos_window_utils installs untouched.
  override func performClose(_ sender: Any?) {
    NSApp.terminate(sender)
  }
}

/// Saves documents for the Dart `MacAtomicWriter`. Under the App Sandbox
/// the app may write a user-chosen file but not create files beside it, so
/// the bytes go to the system's item replacement directory and are then
/// swapped in with `replaceItemAt` (or moved into place for a new file).
final class FileWriterChannel {
  private let channel: FlutterMethodChannel

  init(messenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "org.getdown.freenote/file_writer", binaryMessenger: messenger)
    channel.setMethodCallHandler { call, result in
      guard call.method == "writeAtomically",
        let args = call.arguments as? [String: Any],
        let path = args["path"] as? String,
        let bytes = args["bytes"] as? FlutterStandardTypedData
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      DispatchQueue.global(qos: .userInitiated).async {
        var error: FlutterError?
        do {
          try FileWriterChannel.write(bytes.data, to: path)
        } catch let e {
          error = FlutterError(
            code: "write_failed", message: e.localizedDescription, details: nil)
        }
        DispatchQueue.main.async { result(error) }
      }
    }
  }

  static func write(_ data: Data, to path: String) throws {
    let fm = FileManager.default
    let target = URL(fileURLWithPath: path).standardizedFileURL
    let exists = fm.fileExists(atPath: target.path)
    // Only the volume matters here; a new file has no item to ask about.
    let near = exists ? target : target.deletingLastPathComponent()
    let tempDir = try fm.url(
      for: .itemReplacementDirectory, in: .userDomainMask,
      appropriateFor: near, create: true)
    defer { try? fm.removeItem(at: tempDir) }
    let temp = tempDir.appendingPathComponent(target.lastPathComponent)
    try data.write(to: temp)
    if exists {
      _ = try fm.replaceItemAt(target, withItemAt: temp)
    } else {
      try fm.moveItem(at: temp, to: target)
    }
  }
}
