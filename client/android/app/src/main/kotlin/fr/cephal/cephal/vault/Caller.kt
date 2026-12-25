package fr.cephal.cephal.vault

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import java.security.MessageDigest

/** The app that asks for a password, or in which one was typed. */
data class Caller(val packageName: String, val label: String, val cert: String) {
    val isBrowser get() = KnownBrowsers.has(packageName, cert)

    companion object {
        /** The signature is empty when Android does not give it: nothing is then offered by itself. */
        fun of(context: Context, packageName: String): Caller {
            val manager = context.packageManager
            val label = try {
                manager.getApplicationLabel(manager.getApplicationInfo(packageName, 0)).toString()
            } catch (e: PackageManager.NameNotFoundException) {
                ""
            }
            return Caller(packageName, label, certOf(manager, packageName))
        }

        /** SHA-256 of each certificate, in small letters, sorted, a comma between. */
        private fun certOf(manager: PackageManager, packageName: String): String = try {
            val signatures = if (Build.VERSION.SDK_INT >= 28) {
                manager.getPackageInfo(packageName, PackageManager.GET_SIGNING_CERTIFICATES)
                    .signingInfo?.apkContentsSigners
            } else {
                @Suppress("DEPRECATION", "PackageManagerGetSignatures")
                manager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
            }
            signatures.orEmpty().map { signature ->
                MessageDigest.getInstance("SHA-256").digest(signature.toByteArray())
                    .joinToString("") { "%02x".format(it) }
            }.sorted().joinToString(",")
        } catch (e: PackageManager.NameNotFoundException) {
            ""
        }
    }
}
