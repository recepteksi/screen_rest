import Flutter
import UIKit

/// iOS lets no app switch the screen off: the backlight goes to its lowest and
/// the device is kept from locking until the rest is over.
public class ScreenRestPlugin: NSObject, FlutterPlugin {
  private var before: (brightness: CGFloat, idleTimerDisabled: Bool)?

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(name: "screen_rest", binaryMessenger: registrar.messenger())
    let plugin = ScreenRestPlugin()
    registrar.addMethodCallDelegate(plugin, channel: channel)
    // Brightness is the whole device's: another app must not inherit the dark.
    NotificationCenter.default.addObserver(
      plugin, selector: #selector(undim), name: UIApplication.willResignActiveNotification,
      object: nil)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "dim":
      dim()
      result(nil)
    case "undim":
      undim()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func dim() {
    if before == nil {
      before = (UIScreen.main.brightness, UIApplication.shared.isIdleTimerDisabled)
    }
    UIApplication.shared.isIdleTimerDisabled = true
    UIScreen.main.brightness = 0
  }

  @objc private func undim() {
    guard let was = before else { return }
    before = nil
    UIScreen.main.brightness = was.brightness
    UIApplication.shared.isIdleTimerDisabled = was.idleTimerDisabled
  }
}
