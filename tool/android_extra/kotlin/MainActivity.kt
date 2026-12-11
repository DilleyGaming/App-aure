package PAQUETE

import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Auré como asistente del móvil: Android la abre con el botón o el gesto del asistente
// (ACTION_ASSIST) y la app se pone a escuchar al momento.
class MainActivity : FlutterFragmentActivity() {
    private var canal: MethodChannel? = null
    private var abiertaComoAsistente = false

    private fun esAsistente(i: Intent?): Boolean =
        i?.action == Intent.ACTION_ASSIST || i?.action == Intent.ACTION_VOICE_COMMAND

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        abiertaComoAsistente = esAsistente(intent)
        canal = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "aure/asistente").apply {
            setMethodCallHandler { llamada, resultado ->
                if (llamada.method == "abiertoComoAsistente") {
                    resultado.success(abiertaComoAsistente)
                    abiertaComoAsistente = false
                } else {
                    resultado.notImplemented()
                }
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (esAsistente(intent)) canal?.invokeMethod("escuchar", null)
    }
}
