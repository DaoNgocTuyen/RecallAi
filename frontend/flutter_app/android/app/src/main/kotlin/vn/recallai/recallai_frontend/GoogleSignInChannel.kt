package vn.recallai.recallai_frontend

import android.app.Activity
import android.os.CancellationSignal
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import com.google.android.libraries.identity.googleid.GoogleIdTokenParsingException
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.concurrent.Executor

internal class GoogleSignInChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "vn.recallai/google_sign_in")
    private var pendingRequest: CancellationSignal? = null

    init {
        channel.setMethodCallHandler { call, result ->
            if (call.method == "getCredential") {
                getCredential(call.argument<String>("webClientId"), result)
            } else {
                result.notImplemented()
            }
        }
    }

    private fun getCredential(webClientId: String?, result: MethodChannel.Result) {
        if (webClientId.isNullOrBlank()) {
            result.error("google_not_configured", null, null)
            return
        }
        if (pendingRequest != null) {
            result.error("google_sign_in_failed", null, null)
            return
        }

        // Google receives the hash; Supabase receives the original per-attempt nonce.
        val randomBytes = ByteArray(32).also { SecureRandom().nextBytes(it) }
        val nonce = randomBytes.joinToString("") { "%02x".format(it) }
        val hashedNonce = MessageDigest.getInstance("SHA-256")
            .digest(nonce.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        val option = GetSignInWithGoogleOption.Builder(webClientId)
            .setNonce(hashedNonce)
            .build()
        val request = GetCredentialRequest.Builder().addCredentialOption(option).build()
        val cancellation = CancellationSignal()
        pendingRequest = cancellation

        CredentialManager.create(activity).getCredentialAsync(
            activity,
            request,
            cancellation,
            Executor { activity.runOnUiThread(it) },
            object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                override fun onResult(response: GetCredentialResponse) {
                    if (pendingRequest !== cancellation) return
                    pendingRequest = null
                    val credential = response.credential
                    if (credential !is CustomCredential ||
                        credential.type != GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
                    ) {
                        result.error("google_sign_in_failed", null, null)
                        return
                    }
                    try {
                        val token = GoogleIdTokenCredential.createFrom(credential.data).idToken
                        result.success(mapOf("idToken" to token, "nonce" to nonce))
                    } catch (_: GoogleIdTokenParsingException) {
                        result.error("google_sign_in_failed", null, null)
                    }
                }

                override fun onError(error: GetCredentialException) {
                    if (pendingRequest !== cancellation) return
                    pendingRequest = null
                    when (error) {
                        is GetCredentialCancellationException -> result.success(null)
                        is NoCredentialException -> result.error("google_no_account", null, null)
                        is GetCredentialProviderConfigurationException ->
                            result.error("google_not_available", null, null)
                        else -> result.error("google_sign_in_failed", null, null)
                    }
                }
            },
        )
    }

    fun dispose() {
        val cancellation = pendingRequest
        pendingRequest = null
        cancellation?.cancel()
        channel.setMethodCallHandler(null)
    }
}
