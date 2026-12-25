package fr.cephal.cephal.vault

import android.app.PendingIntent
import android.content.Intent
import android.os.Build
import android.os.CancellationSignal
import android.service.autofill.AutofillService
import android.service.autofill.Dataset
import android.service.autofill.FillCallback
import android.service.autofill.FillResponse
import android.service.autofill.SaveCallback
import android.service.autofill.SaveInfo
import android.service.autofill.SaveRequest
import android.util.Log
import android.view.autofill.AutofillId
import androidx.annotation.RequiresApi
import fr.cephal.cephal.R

/**
 * Cephal as the phone's password service (FR-11.18, vault design §8.2):
 * Android asks it what to fill in a screen, and gives it what was typed there
 * when the user agrees to save it.
 *
 * It never opens the vault and knows nothing of it: it answers with a line
 * that opens [VaultFillActivity], where the vault is.
 */
@RequiresApi(26)
class VaultAutofillService : AutofillService() {
    override fun onFillRequest(
        request: android.service.autofill.FillRequest,
        cancellationSignal: CancellationSignal,
        callback: FillCallback,
    ) {
        val response = try {
            respond(request)
        } catch (e: RuntimeException) {
            // A screen described in a way that was not expected: no line.
            Log.w(TAG, "Reading a screen failed: ${e.javaClass.simpleName}")
            null
        }
        callback.onSuccess(response)
    }

    private fun respond(request: android.service.autofill.FillRequest): FillResponse? {
        val screen = ScreenReader(request.fillContexts.last().structure)
        if (screen.packageName == packageName || screen.packageName in SYSTEM) return null
        val asked = request.flags and android.service.autofill.FillRequest.FLAG_MANUAL_REQUEST != 0
        val form = LoginForm.find(screen.fields, asked) ?: return null
        val response = FillResponse.Builder()
        addFill(response, screen, form)
        response.setSaveInfo(saveInfo(form))
        return response.build()
    }

    private fun addFill(
        response: FillResponse.Builder,
        screen: ScreenReader,
        form: LoginForm<AutofillId>,
    ) {
        val ids = listOfNotNull(form.username?.id, form.password?.id)
        // Signing up: there is nothing to fill yet, only to save.
        if (form.password == null && form.passwords.isNotEmpty()) return
        val fill = FillRequest(
            caller = Caller.of(this, screen.packageName),
            host = form.host,
            scheme = form.scheme,
            page = screen.page,
            username = form.username?.id,
            password = form.password?.id,
        )
        val row = FillRequest.row(this, getString(R.string.vault_fill_row), form.host)
        @Suppress("DEPRECATION")
        val line = Dataset.Builder(row)
        for (id in ids) line.setValue(id, null)
        line.setAuthentication(open(fill).intentSender)
        response.addDataset(line.build())
    }

    private fun saveInfo(form: LoginForm<AutofillId>): SaveInfo {
        val username = form.username?.id
        val passwords = form.passwords.map { it.id }.toTypedArray()
        if (passwords.isEmpty()) {
            // The password comes on the next page: Android keeps the name till then.
            val info = SaveInfo.Builder(SaveInfo.SAVE_DATA_TYPE_USERNAME, arrayOf(username!!))
            if (Build.VERSION.SDK_INT >= 29) info.setFlags(SaveInfo.FLAG_DELAY_SAVE)
            return info.build()
        }
        val info = SaveInfo.Builder(
            SaveInfo.SAVE_DATA_TYPE_PASSWORD or SaveInfo.SAVE_DATA_TYPE_USERNAME,
            arrayOf(passwords.last()),
        )
        val others = listOfNotNull(username) + passwords.dropLast(1)
        if (others.isNotEmpty()) info.setOptionalIds(others.toTypedArray())
        // An app that shows its next screen in the same window.
        info.setFlags(SaveInfo.FLAG_SAVE_ON_ALL_VIEWS_INVISIBLE)
        return info.build()
    }

    override fun onSaveRequest(request: SaveRequest, callback: SaveCallback) {
        val save = try {
            typed(request)
        } catch (e: RuntimeException) {
            Log.w(TAG, "Reading what was typed failed: ${e.javaClass.simpleName}")
            null
        }
        if (save == null) return callback.onFailure(getString(R.string.vault_save_failed))
        if (Build.VERSION.SDK_INT >= 28) {
            callback.onSuccess(open(save).intentSender)
        } else {
            startActivity(save.intent(this).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            callback.onSuccess()
        }
    }

    /** What was typed on the last screen, with the name typed on one before. */
    private fun typed(request: SaveRequest): FillRequest? {
        var found: Pair<ScreenReader, LoginForm<AutofillId>>? = null
        var username = ""
        for (context in request.fillContexts) {
            val screen = ScreenReader(context.structure)
            val form = LoginForm.find(screen.fields) ?: continue
            // Another site or app than the one before: its name is not this one's.
            val before = found
            if (before != null && (before.second.host != form.host ||
                    before.first.packageName != screen.packageName)
            ) username = ""
            form.username?.value?.takeIf { it.isNotEmpty() }?.let { username = it }
            if (form.typedPassword.isNotEmpty() || before == null ||
                before.second.typedPassword.isEmpty()
            ) found = screen to form
        }
        val (screen, form) = found ?: return null
        if (form.typedPassword.isEmpty()) return null
        return FillRequest(
            caller = Caller.of(this, screen.packageName),
            host = form.host,
            scheme = form.scheme,
            page = screen.page,
            typedToken = FillRequest.keepTyped(username, form.typedPassword),
        )
    }

    /** The app being filled holds this and starts it: it must not be able to change it. */
    private fun open(request: FillRequest): PendingIntent = PendingIntent.getActivity(
        this,
        next++,
        request.intent(this),
        PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private companion object {
        const val TAG = "CephalVault"
        val SYSTEM = setOf("android", "com.android.systemui")
        var next = 1
    }
}
