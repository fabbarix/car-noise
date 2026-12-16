# Keep ONNX Runtime JNI classes & native methods for release builds (R8)
-keep class ai.onnxruntime.** { *; }
-dontwarn ai.onnxruntime.**
-keep class com.masicai.flutteronnxruntime.** { *; }
-keepclasseswithmembernames class * {
    native <methods>;
}
