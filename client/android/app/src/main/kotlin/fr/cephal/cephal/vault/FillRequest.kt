package fr.cephal.cephal.vault

import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.autofill.Dataset
import android.view.autofill.AutofillId
import android.view.autofill.AutofillValue
import android.widget.RemoteViews
import androidx.annotation.RequiresApi
import fr.cephal.cephal.R
import java.util.UUID

/**
 * What the filling screen is opened for, carried by its intent: who asks, and
 * which fields. What was typed is not in the intent, which leaves this
 * process: see [typed].
 */
@RequiresApi(26)
class FillRequest(
    private val caller: Caller,
    private val host: String,
    private val scheme: String,
    private val page: String,
    private val username: AutofillId? = null,
    private val password: AutofillId? = null,
    private val typedToken: String? = null,
) {
    fun intent(context: Context): Intent = Intent(context, VaultFillActivity::class.java)
        .putExtra("package", caller.packageName)
        .putExtra("label", caller.label)
        .putExtra("cert", caller.cert)
        .putExtra("browser", caller.isBrowser)
        .putExtra("host", host)
        .putExtra("scheme", scheme)
        .putExtra("page", page)
        .putExtra("usernameId", username)
        .putExtra("passwordId", password)
        .putExtra("typed", typedToken)

    /** What the screen reads (`fill_host.dart`), what was typed being given once. */
    fun toMap(): Map<String, Any?> {
        val saved = typedToken?.let { typed.remove(it) }
        return mapOf(
            "mode" to if (typedToken == null) "fill" else "save",
            "package" to caller.packageName,
            "label" to caller.label,
            "cert" to caller.cert,
            "browser" to caller.isBrowser,
            "host" to host,
            "scheme" to scheme,
            "page" to page,
            "wantsUsername" to (username != null),
            "wantsPassword" to (password != null),
            "username" to saved?.first,
            "password" to saved?.second,
        )
    }

    /** What to put in the fields; null when there is nothing for them. */
    fun dataset(context: Context, name: String, secret: String): Dataset? {
        val row = row(context, context.getString(R.string.vault_fill_row), "")
        @Suppress("DEPRECATION")
        val dataset = Dataset.Builder(row)
        var any = false
        if (username != null && name.isNotEmpty()) {
            dataset.setValue(username, AutofillValue.forText(name))
            any = true
        }
        if (password != null && secret.isNotEmpty()) {
            dataset.setValue(password, AutofillValue.forText(secret))
            any = true
        }
        return if (any) dataset.build() else null
    }

    companion object {
        /** What was typed, in this process's memory until the screen takes it. */
        private val typed = LinkedHashMap<String, Pair<String, String>>()

        fun keepTyped(username: String, password: String): String {
            // One left behind by a screen that never opened does not stay.
            typed.clear()
            return UUID.randomUUID().toString().also { typed[it] = username to password }
        }

        fun of(context: Context, intent: Intent): FillRequest? {
            val packageName = intent.getStringExtra("package") ?: return null
            return FillRequest(
                caller = Caller.of(context, packageName),
                host = intent.getStringExtra("host").orEmpty(),
                scheme = intent.getStringExtra("scheme").orEmpty(),
                page = intent.getStringExtra("page").orEmpty(),
                username = intent.autofillId("usernameId"),
                password = intent.autofillId("passwordId"),
                typedToken = intent.getStringExtra("typed"),
            )
        }

        private fun Intent.autofillId(name: String): AutofillId? =
            if (Build.VERSION.SDK_INT >= 33) {
                getParcelableExtra(name, AutofillId::class.java)
            } else {
                @Suppress("DEPRECATION")
                getParcelableExtra(name)
            }

        /** The line Android shows under a field. */
        fun row(context: Context, title: String, detail: String) =
            RemoteViews(context.packageName, R.layout.vault_fill_row).apply {
                setTextViewText(R.id.vault_fill_title, title)
                setTextViewText(R.id.vault_fill_detail, detail)
                setViewVisibility(
                    R.id.vault_fill_detail,
                    if (detail.isEmpty()) android.view.View.GONE else android.view.View.VISIBLE,
                )
            }
    }
}
