package fr.cephal.cephal.vault

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Which fields of a screen are a login (vault design §8.2). */
class LoginFormTest {
    private var next = 0

    private fun web(
        type: String,
        name: String = "",
        auto: String = "",
        host: String = "example.com",
        value: String = "",
        focused: Boolean = false,
    ) = FormField(
        id = next++,
        hints = listOf(auto).filter { it.isNotEmpty() },
        htmlType = type,
        names = listOf(name),
        host = host,
        scheme = "https",
        value = value,
        focused = focused,
    )

    private fun app(
        inputType: Int,
        name: String = "",
        hint: String = "",
        value: String = "",
        focused: Boolean = false,
    ) = FormField(
        id = next++,
        hints = listOf(hint).filter { it.isNotEmpty() },
        names = listOf(name),
        inputType = inputType,
        value = value,
        focused = focused,
    )

    private fun ids(vararg fields: FormField<Int>, asked: Boolean = false): Pair<Int?, Int?>? =
        LoginForm.find(fields.toList(), asked)?.let { it.username?.id to it.password?.id }

    @Test
    fun `a page that names its fields`() {
        assertEquals(
            1 to 2,
            ids(web("text", "q"), web("text", "u", "username"), web("password", "p", "current-password")),
        )
    }

    @Test
    fun `a page that names nothing takes the field before the password`() {
        assertEquals(1 to 2, ids(web("text", "a"), web("text", "b"), web("password")))
    }

    @Test
    fun `the search of the page is not a name`() {
        assertEquals(null to 1, ids(web("text", "search"), web("password")))
        assertEquals(3 to 4, ids(web("text", "recherche"), web("email", "x"), web("password")))
    }

    @Test
    fun `an app says it with the kind of its keyboard`() {
        // TYPE_TEXT_VARIATION_EMAIL_ADDRESS, then TYPE_TEXT_VARIATION_PASSWORD.
        assertEquals(0 to 1, ids(app(0x21), app(0x81)))
        // A PIN: TYPE_NUMBER_VARIATION_PASSWORD.
        assertEquals(2 to 3, ids(app(0x01, "client_id"), app(0x12)))
        // A password shown while it is typed is one too.
        assertEquals(4 to 5, ids(app(0x01), app(0x91)))
    }

    @Test
    fun `an app says it with its hints`() {
        assertEquals(0 to 1, ids(app(0x01, hint = "emailAddress"), app(0x01, hint = "password")))
    }

    @Test
    fun `the name alone, when it says so`() {
        assertEquals(0 to null, ids(web("email", "identifier", "username webauthn")))
        assertEquals(1 to null, ids(web("text", "login")))
        // The field of a newsletter is not a login.
        assertNull(ids(web("email", "email")))
        assertNull(ids(web("text", "city")))
    }

    @Test
    fun `asked for by hand, the field the user is in is taken`() {
        assertNull(ids(web("text", "x", focused = true)))
        assertEquals(1 to null, ids(web("text", "x", focused = true), asked = true))
        assertNull(ids(web("text", "otp", focused = true), asked = true))
    }

    @Test
    fun `a one-time code and a card are no passwords`() {
        assertNull(ids(web("password", "cvv")))
        assertNull(ids(web("text", "code", "one-time-code")))
        assertNull(ids(web("password", "x", "cc-csc")))
        assertNull(ids(web("checkbox", "username")))
    }

    @Test
    fun `signing up fills nothing and saves the password typed`() {
        val form = LoginForm.find(
            listOf(
                web("email", "email", value = "me@example.com"),
                web("password", "p", "new-password", value = "secret"),
                web("password", "p2", "new-password", value = "secret"),
            ),
        )!!
        assertNull(form.password)
        assertEquals("me@example.com", form.username?.value)
        assertEquals("secret", form.typedPassword)
    }

    @Test
    fun `changing it saves the new one`() {
        val form = LoginForm.find(
            listOf(
                web("password", "old", "current-password", value = "before"),
                web("password", "new", "new-password", value = "after"),
                web("password", "again", "new-password", value = "after"),
            ),
        )!!
        assertEquals("old", form.password?.names?.single())
        assertEquals("after", form.typedPassword)
    }

    @Test
    fun `only the part of the page the user is in`() {
        val form = LoginForm.find(
            listOf(
                web("text", "user"),
                web("password"),
                web("text", "user", host = "other.net", focused = true),
                web("password", host = "other.net"),
            ),
        )!!
        assertEquals("other.net", form.host)
        assertEquals(2 to 3, form.username?.id to form.password?.id)
    }

    @Test
    fun `nothing to read`() {
        assertNull(ids())
    }

    @Test
    fun `a browser is known by its signature`() {
        val chrome = "f0fd6c5b410f25cb25c3b53346c8972fae30f8ee7411df910480ad6b2d60db83"
        assertEquals(true, KnownBrowsers.has("com.android.chrome", chrome))
        assertEquals(false, KnownBrowsers.has("com.android.chrome", chrome.replace('f', 'e')))
        assertEquals(false, KnownBrowsers.has("com.android.chrome", ""))
        assertEquals(false, KnownBrowsers.has("com.example", chrome))
    }
}
