package br.minhasfinancas.minhas_financas

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

/** Além do Flutter: escolher o arquivo de sincronização (ex.: no Drive) e poder gravar nele depois. */
class MainActivity : FlutterFragmentActivity() {
    private var esperando: MethodChannel.Result? = null
    private val pedido = 7301

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "minhasfinancas/arquivo").setMethodCallHandler { call, result ->
            when (call.method) {
                "escolher" -> {
                    esperando?.success(null)
                    esperando = result
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                    intent.addCategory(Intent.CATEGORY_OPENABLE)
                    intent.type = "*/*"
                    intent.addFlags(
                        Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION or
                            Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION
                    )
                    startActivityForResult(intent, pedido)
                }
                "ler" -> emSegundoPlano(result) {
                    contentResolver.openInputStream(Uri.parse(call.argument<String>("uri")))!!.use { it.readBytes() }
                }
                "gravar" -> emSegundoPlano(result) {
                    val bytes = call.argument<ByteArray>("bytes")!!
                    contentResolver.openOutputStream(Uri.parse(call.argument<String>("uri")), "wt")!!.use { it.write(bytes) }
                    true
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun emSegundoPlano(result: MethodChannel.Result, f: () -> Any) {
        thread {
            try {
                val r = f()
                runOnUiThread { result.success(r) }
            } catch (e: Exception) {
                runOnUiThread { result.error("arquivo", e.message, null) }
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != pedido) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = esperando ?: return
        esperando = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            contentResolver.takePersistableUriPermission(
                uri, Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
            )
        } catch (e: SecurityException) {
            // o provedor não deixa guardar a permissão: vale enquanto o app estiver aberto
        }
        var nome = uri.lastPathSegment ?: ""
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            if (it.moveToFirst()) nome = it.getString(0) ?: nome
        }
        result.success(mapOf("uri" to uri.toString(), "nome" to nome))
    }
}
