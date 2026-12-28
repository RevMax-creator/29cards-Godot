# R8 rules for the 29 Cards Godot Android release build.
# Godot's native engine calls into Java through JNI by class/method name, and
# loads plugins through reflection, so its Java layer must not be renamed or
# stripped. R8 still shrinks unused AndroidX/Kotlin library code.
-keep class org.godotengine.** { *; }
-keep class com.godot.game.** { *; }
-keepclasseswithmembernames,includedescriptorclasses class * { native <methods>; }
-keep class * extends org.godotengine.godot.plugin.GodotPlugin { *; }
-keepattributes *Annotation*,Signature,InnerClasses,EnclosingMethod,SourceFile,LineNumberTable
-dontwarn org.godotengine.**
-dontwarn javax.annotation.**
