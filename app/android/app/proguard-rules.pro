# WebRTC / LiveKit
-keep class org.webrtc.** { *; }
-keep class io.livekit.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }
-dontwarn org.webrtc.**

# flutter_callkit_incoming (uses reflection / Gson for its payloads)
-keep class com.hiennv.flutter_callkit_incoming.** { *; }
-keep class com.google.gson.** { *; }
-keepattributes Signature
-keepattributes *Annotation*

# Firebase Messaging
-keep class com.google.firebase.** { *; }
-dontwarn com.google.firebase.**

# Play Core (referenced by Flutter deferred components)
-dontwarn com.google.android.play.core.**
