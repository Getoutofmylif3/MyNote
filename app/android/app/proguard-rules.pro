# Keep Flutter & pdfrx JNI/reflection classes intact while R8 shrinks unused code
-keep class io.flutter.app.** { *; }
-keep class io.flutter.plugin.** { *; }
-keep class io.flutter.util.** { *; }
-keep class io.flutter.view.** { *; }
-keep class io.flutter.** { *; }
-keep class io.flutter.plugins.** { *; }
-keep class jp.espresso3389.pdfrx.** { *; }
-dontwarn java.lang.invoke.StringConcatFactory
-dontwarn com.google.android.play.core.**
