# قواعد ProGuard لحماية الحزم الإضافية عند التصغير (R8)
# Flutter engine
-keep class io.flutter.** { *; }
-dontwarn io.flutter.**

# flutter_inappwebview
-keep class com.pichillilorenzo.flutter_inappwebview_android.** { *; }
-dontwarn com.pichillilorenzo.flutter_inappwebview_android.**

# flutter_foreground_task
-keep class com.pravera.flutter_foreground_task.** { *; }
-dontwarn com.pravera.flutter_foreground_task.**

# flutter_local_notifications
-keep class com.dexterous.** { *; }
-dontwarn com.dexterous.**

# shared_preferences / path_provider / file_picker / share_plus / permission_handler
-keep class io.flutter.plugins.** { *; }
-keep class com.mr.flutter.plugin.filepicker.** { *; }
-keep class dev.fluttercommunity.plus.share.** { *; }
-keep class com.baseflow.permissionhandler.** { *; }

# Play core (desugaring)
-dontwarn java.lang.**
-dontwarn javax.annotation.**

# الحفاظ على أسماء الأصناف المطلوبة للانعكاس (JSON)
-keepattributes Signature
-keepattributes *Annotation*
-keepattributes EnclosingMethod
