# Media3 Transformer/ExoPlayer use reflection for codec/extractor lookup;
# stripping those classes produces release-only crashes that don't repro in
# debug builds. Verify a real release build specifically once Phase 11 is
# reached (plan §Phase 11) — this is a starting point, not a verified set.
-keep class androidx.media3.decoder.** { *; }
-keep class androidx.media3.exoplayer.** { *; }
-keep class androidx.media3.transformer.** { *; }
-keep class androidx.media3.effect.** { *; }
-dontwarn androidx.media3.**

# Room creates each database's generated *_Impl class by name through its
# no-arg constructor. WorkManager 2.7.0 (pulled in by the AdMob/RevenueCat
# SDKs) ships Room 2.2.5, whose consumer rules don't stop R8's full mode
# from deleting that constructor, so release builds crashed at launch with
# "Failed to create an instance of androidx.work.impl.WorkDatabase"
# (WorkManager initialises from a startup ContentProvider, before any app
# code runs). Debug builds don't shrink, so it never showed there.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }

# Room creates each database's generated *_Impl class by name through its
# no-arg constructor. WorkManager 2.7.0 (pulled in by the AdMob/RevenueCat
# SDKs) ships Room 2.2.5, whose consumer rules don't stop R8's full mode
# from deleting that constructor, so release builds crashed at launch with
# "Failed to create an instance of androidx.work.impl.WorkDatabase"
# (WorkManager initialises from a startup ContentProvider, before any app
# code runs). Debug builds don't shrink, so it never showed there.
-keep class * extends androidx.room.RoomDatabase { <init>(); }
-keep class androidx.work.impl.WorkDatabase_Impl { <init>(); }
