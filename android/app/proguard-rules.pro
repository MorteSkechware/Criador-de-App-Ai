# Compilador de APK no aparelho: não remover nada do ECJ, D8 e apksig
-keep class org.eclipse.jdt.** { *; }
-keep class com.android.tools.r8.** { *; }
-keep class com.android.apksig.** { *; }
-keep class com.criadorappsia.build.** { *; }
-dontwarn **
-dontoptimize
-keep class javax.lang.model.** { *; }
# AdMob traz o WorkManager, que abre o banco dele junto com o app e cria a classe pelo nome (reflexão).
# Sem isto o R8 tira o construtor de WorkDatabase_Impl e o app fecha antes de abrir (24/12).
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class * extends androidx.work.ListenableWorker { <init>(...); }
-keep class * extends androidx.work.InputMerger { <init>(); }
