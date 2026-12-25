package br.minhasfinancas.minhas_financas

import android.app.Activity
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.api.Scope
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/** Além do Flutter: pedir à pessoa o acesso ao Drive dela (só os arquivos que o próprio app criar). */
class MainActivity : FlutterFragmentActivity() {
    private var esperando: MethodChannel.Result? = null
    private val pedido = 7302

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "minhasfinancas/google").setMethodCallHandler { call, result ->
            if (call.method == "token") token(call.argument<Boolean>("interativo") == true, result)
            else result.notImplemented()
        }
    }

    private fun token(interativo: Boolean, result: MethodChannel.Result) {
        val pedidoDeAcesso = AuthorizationRequest.builder()
            .setRequestedScopes(listOf(Scope("https://www.googleapis.com/auth/drive.file")))
            .build()
        Identity.getAuthorizationClient(this).authorize(pedidoDeAcesso)
            .addOnSuccessListener { r ->
                val tela = r.pendingIntent
                if (!r.hasResolution()) {
                    result.success(r.accessToken)
                } else if (!interativo || tela == null) {
                    result.success(null)
                } else {
                    esperando?.success(null)
                    esperando = result
                    startIntentSenderForResult(tela.intentSender, pedido, null, 0, 0, 0)
                }
            }
            .addOnFailureListener { e -> result.error("google", e.message, null) }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != pedido) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = esperando ?: return
        esperando = null
        if (resultCode != Activity.RESULT_OK) {
            result.success(null)
            return
        }
        try {
            result.success(Identity.getAuthorizationClient(this).getAuthorizationResultFromIntent(data).accessToken)
        } catch (e: Exception) {
            result.error("google", e.message, null)
        }
    }
}
