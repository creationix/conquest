import Flutter
import StoreKit
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "ConquestInstall") {
      InstallChannel.register(with: registrar)
    }
  }
}

/// The `conquest/install` channel (lib/platform/platform_io.dart): where this
/// copy came from. "test" for a development or ad hoc install, which carries
/// its provisioning profile, and for TestFlight, whose App Store environment
/// isn't production. "store" from the App Store, and for any doubt: an older
/// iOS, or no answer from StoreKit.
final class InstallChannel: NSObject, FlutterPlugin {
  static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "conquest/install", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(InstallChannel(), channel: channel)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard call.method == "channel" else {
      result(FlutterMethodNotImplemented)
      return
    }
    if Bundle.main.path(forResource: "embedded", ofType: "mobileprovision") != nil {
      result("test")
      return
    }
    guard #available(iOS 16.0, *) else {
      result("store")
      return
    }
    Task {
      // `shared` reads what the system already has. Never `refresh()`, which
      // can ask the person to sign in.
      var answer = "store"
      if let shared = try? await AppTransaction.shared, case .verified(let app) = shared,
        app.environment != .production
      {
        answer = "test"
      }
      DispatchQueue.main.async { result(answer) }
    }
  }
}
