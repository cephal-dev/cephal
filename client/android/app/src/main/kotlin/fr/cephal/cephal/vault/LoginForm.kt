package fr.cephal.cephal.vault

/**
 * One field of a screen or a page, as Android describes it. [I] is how the
 * system names it: the rest of this file knows nothing of Android, and is
 * tested without a phone.
 */
data class FormField<I>(
    val id: I,
    /** What the app or the page says it is: `autofillHints`, `autocomplete`. */
    val hints: List<String> = emptyList(),
    /** `type` of a page's `<input>`; empty in an app. */
    val htmlType: String = "",
    /** The names given by who wrote it, and the text shown in it when empty. */
    val names: List<String> = emptyList(),
    /** `android.text.InputType`. */
    val inputType: Int = 0,
    val focused: Boolean = false,
    /** The site of the part of the page it is in; empty in an app. */
    val host: String = "",
    val scheme: String = "",
    /** What was typed in it. */
    val value: String = "",
)

/** The fields of a screen that ask who the user is (vault design §8.2). */
class LoginForm<I>(
    val username: FormField<I>?,
    /** The one to fill; null on a page that asks for the name first. */
    val password: FormField<I>?,
    /** Every field that takes a password: signing up asks for it twice. */
    val passwords: List<FormField<I>>,
) {
    private val first get() = (password ?: passwords.firstOrNull() ?: username)!!
    val host get() = first.host
    val scheme get() = first.scheme

    /** The password typed: the last one, which is the new one when it is being changed. */
    val typedPassword get() = passwords.lastOrNull { it.value.isNotEmpty() }?.value ?: ""

    companion object {
        /**
         * The login form in [fields], in their order on the screen; null when
         * there is none. [asked] is a user who asks for it by hand: the field
         * they are in is then taken for a name if nothing else is found.
         */
        fun <I> find(fields: List<FormField<I>>, asked: Boolean = false): LoginForm<I>? {
            val focused = fields.firstOrNull { it.focused }
            // A page may hold parts of other sites: only the one the user is in.
            val host = focused?.host
                ?: fields.firstOrNull { kindOf(it).isPassword }?.host
                ?: fields.firstOrNull()?.host
                ?: return null
            val here = fields.filter { it.host == host }.map { it to kindOf(it) }

            val passwords = here.filter { it.second.isPassword }.map { it.first }
            if (passwords.isNotEmpty()) {
                val current = here.filter { it.second == FieldKind.PASSWORD }.map { it.first }
                val toFill = current.firstOrNull { it.focused } ?: current.firstOrNull()
                val at = here.indexOfFirst { it.first === (toFill ?: passwords.first()) }
                val before = here.subList(0, at)
                val username =
                    before.lastOrNull { it.second == FieldKind.USERNAME }
                        ?: here.firstOrNull { it.second == FieldKind.USERNAME }
                        // Nothing says it is the name, but it is just before.
                        ?: before.lastOrNull { it.second == FieldKind.TEXT }
                return LoginForm(username?.first, toFill, passwords)
            }

            // A page that asks for the name alone: only when it says so, or
            // any field for an e-mail address would be taken for one.
            val username =
                here.firstOrNull { it.second == FieldKind.USERNAME && saysUsername(it.first) }?.first
                    ?: focused?.takeIf { asked && kindOf(it) != FieldKind.OTHER }
                    ?: return null
            return LoginForm(username, null, emptyList())
        }

        fun kindOf(field: FormField<*>): FieldKind {
            for (hint in field.hints) {
                val said = HINTS[hint.lowercase().filter { it.isLetterOrDigit() }]
                if (said != null) return said
                if (hint.lowercase().startsWith("cc-") ||
                    hint.startsWith("creditCard")
                ) return FieldKind.OTHER
            }
            val names = field.names.joinToString(" ").lowercase()
            val type = field.htmlType.lowercase()
            if (type.isNotEmpty() && type !in TEXT_TYPES) return FieldKind.OTHER
            if (NOT_LOGIN.containsMatchIn(names)) return FieldKind.OTHER
            if (type == "password" || isPassword(field.inputType)) return FieldKind.PASSWORD
            if (type == "email" || isEmail(field.inputType) || USERNAME.containsMatchIn(names)) {
                return FieldKind.USERNAME
            }
            return FieldKind.TEXT
        }

        private fun saysUsername(field: FormField<*>) =
            field.hints.any { hint ->
                HINTS[hint.lowercase().filter { it.isLetterOrDigit() }] == FieldKind.USERNAME
            } || SAYS_USERNAME.containsMatchIn(field.names.joinToString(" ").lowercase())

        /** Letters and digits only, in small letters: `new-password` is `newPassword`. */
        private val HINTS = mapOf(
            "username" to FieldKind.USERNAME,
            "newusername" to FieldKind.USERNAME,
            "email" to FieldKind.USERNAME,
            "emailaddress" to FieldKind.USERNAME,
            "password" to FieldKind.PASSWORD,
            "currentpassword" to FieldKind.PASSWORD,
            "passwordauto" to FieldKind.PASSWORD,
            "newpassword" to FieldKind.NEW_PASSWORD,
            "onetimecode" to FieldKind.OTHER,
            "smsotpcode" to FieldKind.OTHER,
            "2faappotpcode" to FieldKind.OTHER,
            "emailotpcode" to FieldKind.OTHER,
        )

        private val TEXT_TYPES = setOf("text", "email", "password", "tel", "number", "url")

        /** A search, a one-time code, a payment card. */
        private val NOT_LOGIN = Regex(
            "search|recherche|captcha|one.?time|\\botp|totp|\\bcvc|\\bcvv|card.?number|" +
                "security.?code|verification.?code|code.?de.?(verification|vérification)",
        )
        private val SAYS_USERNAME = Regex(
            "user.?(name|id)|\\blogin|log.?in.?id|identifi(er|ant)|nom.?d.?utilisateur",
        )
        private val USERNAME = Regex("${SAYS_USERNAME.pattern}|e.?mail|courriel|\\buser")

        // android.text.InputType, written here to be tested without Android.
        private const val CLASS = 0x0f
        private const val VARIATION = 0xff0

        private fun isPassword(type: Int) = when (type and CLASS) {
            1 -> (type and VARIATION) in setOf(0x80, 0x90, 0xe0)
            2 -> (type and VARIATION) == 0x10
            else -> false
        }

        private fun isEmail(type: Int) =
            (type and CLASS) == 1 && (type and VARIATION) in setOf(0x20, 0xd0)
    }
}

enum class FieldKind {
    USERNAME, PASSWORD, NEW_PASSWORD, TEXT, OTHER;

    val isPassword get() = this == PASSWORD || this == NEW_PASSWORD
}
