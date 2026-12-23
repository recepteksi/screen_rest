import Flutter
import Testing
import UIKit

@testable import screen_rest

final class Lamp: Backlight {
  var brightness: CGFloat = 0.7
}

@MainActor @Suite(.serialized)
struct RunnerTests {
  let plugin = ScreenRestPlugin()

  func ask(_ method: String) -> Any? {
    var answer: Any?
    plugin.handle(FlutterMethodCall(methodName: method, arguments: nil)) { answer = $0 }
    return answer
  }

  @Test func darkDuringTheRestAndAsItWasAfter() {
    #expect(plugin.screen === UIScreen.main)
    let device = Lamp()
    plugin.screen = device
    let app = UIApplication.shared
    let was = device.brightness
    #expect(ask("undim") == nil)
    #expect(device.brightness == was)
    #expect(ask("dim") == nil)
    #expect(ask("dim") == nil)  // Twice must not remember the dark as the old value.
    #expect(app.isIdleTimerDisabled)
    #expect(device.brightness == 0)
    #expect(ask("undim") == nil)
    #expect(device.brightness == was)
    #expect(!app.isIdleTimerDisabled)
    #expect(ask("sing") as? NSObject == FlutterMethodNotImplemented)
  }
}
