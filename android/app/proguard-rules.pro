# Regole R8 per la build di release.
# Le regole di Flutter arrivano dal plugin Gradle, quelle di RevenueCat, ML Kit
# e Google Play dai rispettivi AAR: qui solo cio' che non le porta con se'.

# Tracce leggibili in Play Console (con il mapping incluso nel bundle).
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# flutter_local_notifications salva le notifiche programmate in JSON con Gson:
# rinominando i campi si perderebbero quelle gia' salvate dalla versione prima.
-keepattributes Signature,*Annotation*,EnclosingMethod,InnerClasses
-keep class com.dexterous.flutterlocalnotifications.models.** { *; }
-keep class com.google.gson.reflect.TypeToken { *; }
-keep class * extends com.google.gson.reflect.TypeToken
-keepclassmembers,allowobfuscation class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
