import UIKit
import Flutter
import PushKit
import flutter_callkit_incoming

/// iOS incoming calls while the app is in the background or closed:
/// the `call` Edge Function sends an APNs VoIP push → PushKit wakes the app
/// here → we report the call to CallKit immediately (Apple requires it for
/// every VoIP push) → the user answers on the native call screen →
/// Dart receives Event.actionCallAccept and joins the LiveKit room.
@main
@objc class AppDelegate: FlutterAppDelegate, PKPushRegistryDelegate {
  private var voipRegistry: PKPushRegistry?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)

    let registry = PKPushRegistry(queue: DispatchQueue.main)
    registry.delegate = self
    registry.desiredPushTypes = [.voIP]
    voipRegistry = registry

    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  // VoIP token → read by Dart via FlutterCallkitIncoming.getDevicePushTokenVoIP()
  func pushRegistry(_ registry: PKPushRegistry, didUpdate credentials: PKPushCredentials, for type: PKPushType) {
    let token = credentials.token.map { String(format: "%02x", $0) }.joined()
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP(token)
  }

  func pushRegistry(_ registry: PKPushRegistry, didInvalidatePushTokenFor type: PKPushType) {
    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.setDevicePushTokenVoIP("")
  }

  func pushRegistry(
    _ registry: PKPushRegistry,
    didReceiveIncomingPushWith payload: PKPushPayload,
    for type: PKPushType,
    completion: @escaping () -> Void
  ) {
    guard type == .voIP else { completion(); return }
    let p = payload.dictionaryPayload
    let id = p["id"] as? String ?? UUID().uuidString
    let isVideo = p["isVideo"] as? Bool ?? false

    let data = flutter_callkit_incoming.Data(
      id: id,
      nameCaller: p["nameCaller"] as? String ?? "Asim Call",
      handle: p["handle"] as? String ?? "",
      type: isVideo ? 1 : 0
    )
    data.appName = "Asim Call"
    data.avatar = p["avatar"] as? String ?? ""
    data.duration = 45000
    data.supportsVideo = true
    data.iconName = "CallKitLogo"
    data.extra = (p["extra"] as? NSDictionary) ?? NSDictionary()

    SwiftFlutterCallkitIncomingPlugin.sharedInstance?.showCallkitIncoming(data, fromPushKit: true)

    // Give CallKit time to present the call before telling PushKit we're done.
    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
      completion()
    }
  }
}
