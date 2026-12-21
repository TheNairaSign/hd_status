import Flutter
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
    // HD path: probe, photo prep, video encode, storage (Media/).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "HdMediaPlugin") {
      HdMediaPlugin.register(with: registrar)
    }
    // Share to HD Status (files from ios/ShareExtension).
    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "IncomingSharePlugin") {
      IncomingSharePlugin.register(with: registrar)
    }
  }
}
