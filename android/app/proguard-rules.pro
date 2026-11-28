# Optional Flutter deferred components
-dontwarn com.google.android.play.core.**

# Keep Android AppWidget providers & MainActivity referenced by AndroidManifest.xml
-keep class com.navlinlabs.xpenzi.MainActivity { *; }
-keep class com.navlinlabs.xpenzi.PlusWidgetProvider { *; }
-keep class com.navlinlabs.xpenzi.TransferWidgetProvider { *; }
-keep class com.navlinlabs.xpenzi.XpenziNotificationListenerService { *; }

# Gson @SerializedName fields
-keepclassmembers class * {
    @com.google.gson.annotations.SerializedName <fields>;
}
