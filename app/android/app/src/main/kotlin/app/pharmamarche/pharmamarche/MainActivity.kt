package app.pharmamarche.pharmamarche

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Real notifications on Android too (owner 2026-12-20: «أضف Firebase لإشعارات
 * الأندرويد»): the phone's Firebase token for the app, as the iPhone gives its
 * Apple one. The project's values are in res/values/firebase.xml; without
 * that file Firebase stays off and the app says why.
 */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "pharmamarche/push").setMethodCallHandler { call, result ->
            if (call.method != "token") return@setMethodCallHandler result.notImplemented()
            if (FirebaseApp.getApps(this).isEmpty()) return@setMethodCallHandler result.error("off", "firebase not set up", null)
            // Android 13 and later asks the person once
            if (Build.VERSION.SDK_INT >= 33 && checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 7)
            }
            FirebaseMessaging.getInstance().token.addOnCompleteListener { t ->
                if (t.isSuccessful) result.success(t.result) else result.error("token", t.exception?.message ?: "no token", null)
            }
        }
    }
}
