package fr.cephal.cephal.vault

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.view.autofill.AutofillManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * Whether Cephal fills and saves passwords on this phone, and the two places
 * where the user turns it on: Android's settings, and Chrome's.
 */
class VaultFillSettings(private val activity: Activity) {
    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "cephal/vault_fill_settings")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(status())
                    "choose" -> result.success(choose())
                    "chrome" -> result.success(openChrome())
                    "stop" -> {
                        if (Build.VERSION.SDK_INT >= 26) manager()?.disableAutofillServices()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun manager(): AutofillManager? =
        if (Build.VERSION.SDK_INT >= 26) {
            activity.getSystemService(AutofillManager::class.java)
        } else {
            null
        }

    /** `chrome` is left out when it is not there, or too old to say. */
    private fun status(): Map<String, Boolean> {
        val manager = manager()
        if (Build.VERSION.SDK_INT < 26 || manager == null || !manager.isAutofillSupported) {
            return mapOf("supported" to false)
        }
        val chrome = chromeAllows()
        return mapOf("supported" to true, "on" to manager.hasEnabledAutofillServices()) +
            if (chrome == null) emptyMap() else mapOf("chrome" to chrome)
    }

    private fun start(intent: Intent) = try {
        activity.startActivity(intent)
        true
    } catch (e: ActivityNotFoundException) {
        false
    }

    private fun choose() = Build.VERSION.SDK_INT >= 26 && start(
        Intent(
            Settings.ACTION_REQUEST_SET_AUTOFILL_SERVICE,
            Uri.parse("package:${activity.packageName}"),
        ),
    )

    // Both as Chrome documents them:
    // https://android-developers.googleblog.com/2025/02/chrome-3p-autofill-services-update.html
    private fun openChrome() = start(
        Intent(Intent.ACTION_APPLICATION_PREFERENCES)
            .addCategory(Intent.CATEGORY_DEFAULT)
            .addCategory(Intent.CATEGORY_APP_BROWSER)
            .addCategory(Intent.CATEGORY_PREFERENCE)
            .setPackage(CHROME),
    )

    private fun chromeAllows(): Boolean? = try {
        val column = "autofill_third_party_state"
        activity.contentResolver.query(
            Uri.parse("content://$CHROME.AutofillThirdPartyModeContentProvider/autofill_third_party_mode"),
            arrayOf(column), null, null, null,
        )?.use { rows ->
            val at = rows.getColumnIndex(column)
            if (at >= 0 && rows.moveToFirst()) rows.getInt(at) == 1 else null
        }
    } catch (e: RuntimeException) {
        // A Chrome that does not let it be read.
        null
    }

    private companion object {
        const val CHROME = "com.android.chrome"
    }
}
