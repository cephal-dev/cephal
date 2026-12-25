package fr.cephal.cephal

import android.content.ClipData
import android.content.ClipboardManager
import android.os.PersistableBundle
import android.view.WindowManager
import fr.cephal.cephal.vault.VaultFillSettings
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// A FragmentActivity, as local_auth needs for the biometric prompt (FR-11.11).
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // While the app lock is on, FLAG_SECURE hides the app in the recent
        // apps screen and blocks screenshots.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cephal/secure_window")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // Passwords filled in apps and pages from the vault (FR-11.18).
        VaultFillSettings(this).attach(flutterEngine.dartExecutor.binaryMessenger)
        // A password copied from the vault (FR-11.17): Android does not show
        // it in its preview of the clipboard. Dart erases it later.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cephal/clipboard")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copySecret" -> {
                        val clip = ClipData.newPlainText("", call.argument<String>("text") ?: "")
                        clip.description.extras = PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                        getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        // While a voice note is recorded (FR-9.7) the screen stays on: the
        // microphone is not used in the background.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cephal/screen_awake")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "keepOn" -> {
                        if (call.arguments == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
