import FirebaseCore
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
    #if DEBUG
      configureEmulatorApp()
    #endif
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
  }

  #if DEBUG
    /// With --dart-define=USE_EMULATORS=true, the default Firebase app is the demo one
    /// from the start. Must run before the plugins register: they would set up the real
    /// app from GoogleService-Info.plist, and Firebase Auth then keeps using the real
    /// app's saved sign-in for the whole run, even if the app is replaced.
    /// The values must match lib/services/emulators.dart (checked there).
    private func configureEmulatorApp() {
      let defines = Bundle.main.object(forInfoDictionaryKey: "EmulatorDartDefines") as? String ?? ""
      let wanted = defines.split(separator: ",").contains { item in
        Data(base64Encoded: String(item)).flatMap { String(data: $0, encoding: .utf8) }
          == "USE_EMULATORS=true"
      }
      guard wanted, FirebaseApp.app() == nil else { return }
      let options = FirebaseOptions(
        googleAppID: "1:30164116362:ios:00000000000000000000de", gcmSenderID: "30164116362")
      options.apiKey = "AIzaSyDemoDemoDemoDemoDemoDemoDemoDemo0"
      options.projectID = "demo-ispapp"
      options.storageBucket = "demo-ispapp.appspot.com"
      options.databaseURL = "https://demo-ispapp-default-rtdb.firebaseio.com"
      FirebaseApp.configure(options: options)
    }
  #endif
}
