# Compilador de APK no aparelho: não remover nada do ECJ, D8 e apksig
-keep class org.eclipse.jdt.** { *; }
-keep class com.android.tools.r8.** { *; }
-keep class com.android.apksig.** { *; }
-keep class com.criadorappsia.build.** { *; }
-dontwarn **
-dontoptimize
-keep class javax.lang.model.** { *; }
