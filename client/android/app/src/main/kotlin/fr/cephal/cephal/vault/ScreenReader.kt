package fr.cephal.cephal.vault

import android.app.assist.AssistStructure
import android.app.assist.AssistStructure.ViewNode
import android.os.Build
import android.view.View
import android.view.autofill.AutofillId
import androidx.annotation.RequiresApi

/** The fields of a screen, and the site of its page. */
@RequiresApi(26)
class ScreenReader(structure: AssistStructure) {
    val packageName: String = structure.activityComponent.packageName
    val fields = mutableListOf<FormField<AutofillId>>()

    /** The site of the page itself, the first said; empty in an app. */
    var page = ""
        private set

    init {
        for (i in 0 until structure.windowNodeCount) {
            read(structure.getWindowNodeAt(i).rootViewNode, "", "")
        }
    }

    private fun read(node: ViewNode, hostAbove: String, schemeAbove: String) {
        val said = node.webDomain
        val host = if (said.isNullOrEmpty()) hostAbove else said
        val scheme = when {
            said.isNullOrEmpty() -> schemeAbove
            Build.VERSION.SDK_INT >= 28 -> node.webScheme.orEmpty()
            else -> ""
        }
        if (page.isEmpty()) page = host
        add(node, host, scheme)
        for (i in 0 until node.childCount) read(node.getChildAt(i), host, scheme)
    }

    private fun add(node: ViewNode, host: String, scheme: String) {
        val id = node.autofillId ?: return
        if (node.autofillType != View.AUTOFILL_TYPE_TEXT) return
        if (node.visibility != View.VISIBLE || !node.isEnabled) return
        val html = node.htmlInfo
        if (html != null && !html.tag.equals("input", ignoreCase = true)) return
        val attributes = html?.attributes.orEmpty()
            .filter { it.first != null && it.second != null }
            .associate { it.first.lowercase() to it.second }
        val value = node.autofillValue
        fields += FormField(
            id = id,
            hints = node.autofillHints.orEmpty().toList() +
                attributes["autocomplete"].orEmpty().split(' ').filter { it.isNotEmpty() },
            htmlType = attributes["type"].orEmpty(),
            names = listOfNotNull(
                node.idEntry,
                node.hint,
                attributes["name"],
                attributes["id"],
                attributes["label"],
                attributes["placeholder"],
            ),
            inputType = node.inputType,
            focused = node.isFocused,
            host = host,
            scheme = scheme,
            value = if (value != null && value.isText) value.textValue.toString() else "",
        )
    }
}
