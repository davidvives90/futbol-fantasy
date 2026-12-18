package com.futbolfantasy.pachanga_reloj

import android.os.VibrationEffect
import android.os.Vibrator
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Reloj: pantalla siempre encendida durante el partido y vibración al acabar cada parte / al apuntar un gol.
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reloj/sistema").setMethodCallHandler { call, result ->
            when (call.method) {
                "pantallaEncendida" -> {
                    val on = call.arguments as? Boolean ?: false
                    runOnUiThread {
                        if (on) window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                        else window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                    }
                    result.success(null)
                }
                "vibrar" -> {
                    val largo = call.arguments as? Boolean ?: false
                    try {
                        @Suppress("DEPRECATION")
                        val v = getSystemService(VIBRATOR_SERVICE) as Vibrator
                        val patron = if (largo) longArrayOf(0, 500, 250, 500, 250, 700) else longArrayOf(0, 120)
                        v.vibrate(VibrationEffect.createWaveform(patron, -1))
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }
}
