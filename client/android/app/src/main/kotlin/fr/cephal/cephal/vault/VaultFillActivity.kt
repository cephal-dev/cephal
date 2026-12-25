package fr.cephal.cephal.vault

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.view.autofill.AutofillManager
import android.widget.Toast
import androidx.annotation.RequiresApi
import com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin
import com.tekartik.sqflite.SqflitePlugin
import io.flutter.FlutterInjector
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor.DartEntrypoint
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.sharedpreferences.SharedPreferencesPlugin

/**
 * The vault over an app or a browser, to fill a login or save the one just
 * typed (vault design §8.2). Its screen is `VaultFillPage`, in an engine of
 * its own that has the vault and nothing else of Cephal: no sync, no notes.
 */
@RequiresApi(26)
class VaultFillActivity : FlutterFragmentActivity() {
    private var request: FillRequest? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // The passwords on screen are in no screenshot, nor in the recent apps.
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        request = FillRequest.of(this, intent)
        current = this
        releaseWhenGone = false
        // The engine was kept, the vault still open: its screen is told.
        if (engine == null) start(applicationContext) else channel?.invokeMethod("request", request?.toMap())
        super.onCreate(savedInstanceState)
    }

    override fun getCachedEngineId() = ENGINE

    override fun shouldDestroyEngineWithHost() = false

    // Not super, which adds every plugin of the app: see [start].
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) = Unit

    private fun fill(username: String, password: String) {
        val dataset = request?.dataset(this, username, password)
        if (dataset != null) {
            setResult(
                Activity.RESULT_OK,
                Intent().putExtra(AutofillManager.EXTRA_AUTHENTICATION_RESULT, dataset),
            )
        }
        finish()
    }

    override fun onDestroy() {
        super.onDestroy()
        if (current === this) current = null
        if (releaseWhenGone) release()
    }

    companion object {
        private const val ENGINE = "cephal/vault_fill"

        /** Kept while the vault is open: the next page needs no fingerprint. */
        private var engine: FlutterEngine? = null
        private var channel: MethodChannel? = null
        private var current: VaultFillActivity? = null
        private var releaseWhenGone = false

        private fun start(context: Context) {
            val made = FlutterEngine(context, null, false)
            // Those the vault needs; the others are the app's, and some allow one engine only.
            made.plugins.add(FlutterSecureStoragePlugin())
            made.plugins.add(SqflitePlugin())
            made.plugins.add(SharedPreferencesPlugin())
            val messenger = made.dartExecutor.binaryMessenger
            channel = MethodChannel(messenger, "cephal/vault_fill").apply {
                setMethodCallHandler(::onCall)
            }
            // The window is always secure here.
            MethodChannel(messenger, "cephal/secure_window")
                .setMethodCallHandler { _, result -> result.success(null) }
            made.dartExecutor.executeDartEntrypoint(
                DartEntrypoint(
                    FlutterInjector.instance().flutterLoader().findAppBundlePath(),
                    "vaultFill",
                ),
            )
            FlutterEngineCache.getInstance().put(ENGINE, made)
            engine = made
        }

        private fun onCall(call: MethodCall, result: MethodChannel.Result) {
            val screen = current
            when (call.method) {
                "first" -> result.success(screen?.request?.toMap())
                "fill" -> {
                    screen?.fill(
                        call.argument<String>("username").orEmpty(),
                        call.argument<String>("password").orEmpty(),
                    )
                    result.success(null)
                }
                "close" -> {
                    val message = call.arguments as? String
                    if (screen != null && message != null) {
                        Toast.makeText(screen.applicationContext, message, Toast.LENGTH_SHORT).show()
                    }
                    screen?.finish()
                    result.success(null)
                }
                "openApp" -> {
                    screen?.packageManager?.getLaunchIntentForPackage(screen.packageName)?.let {
                        screen.startActivity(it.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    result.success(null)
                }
                "release" -> {
                    result.success(null)
                    // Not from within a call of the engine that goes.
                    Handler(Looper.getMainLooper()).post { release() }
                }
                else -> result.notImplemented()
            }
        }

        /** The vault is locked: its memory goes, once no screen shows it. */
        private fun release() {
            if (current != null) {
                releaseWhenGone = true
                return
            }
            releaseWhenGone = false
            FlutterEngineCache.getInstance().remove(ENGINE)
            engine?.destroy()
            engine = null
            channel = null
        }
    }
}
