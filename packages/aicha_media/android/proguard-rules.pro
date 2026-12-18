# Appels (WebRTC) : ne pas supprimer ces classes dans la version finale.
-keep class org.webrtc.** { *; }
-keep class com.cloudwebrtc.webrtc.** { *; }
-dontwarn org.webrtc.**
-keep class com.google.ar.** { *; }
-dontwarn com.google.ar.**
