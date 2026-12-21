package com.futbolfantasy.pachanga_reloj

import android.content.Intent
import android.os.VibrationEffect
import android.os.Vibrator
import android.view.InputDevice
import android.view.MotionEvent
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Reloj: pantalla siempre encendida durante el partido, vibración, bisel giratorio y compartir el resumen.
class MainActivity : FlutterActivity() {
    private var bisel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        bisel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reloj/bisel")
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
                    // 0 = toque corto · 1 = aviso largo (cambio de portero, fin) · 2 = selección en la rueda
                    val tipo = (call.arguments as? Number)?.toInt() ?: 0
                    try {
                        @Suppress("DEPRECATION")
                        val v = getSystemService(VIBRATOR_SERVICE) as Vibrator
                        val patron = when (tipo) {
                            1 -> longArrayOf(0, 600, 250, 600, 250, 800)
                            2 -> longArrayOf(0, 25)
                            else -> longArrayOf(0, 120)
                        }
                        v.vibrate(VibrationEffect.createWaveform(patron, -1))
                    } catch (_: Exception) {
                    }
                    result.success(null)
                }
                "compartir" -> {
                    try {
                        val i = Intent(Intent.ACTION_SEND).apply {
                            type = "text/plain"
                            putExtra(Intent.EXTRA_TEXT, call.arguments as? String ?: "")
                        }
                        startActivity(Intent.createChooser(i, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    // Bisel (físico o táctil) y corona: cada «clic» llega a Flutter como un paso +1 / -1
    override fun dispatchGenericMotionEvent(ev: MotionEvent): Boolean {
        if (ev.action == MotionEvent.ACTION_SCROLL && ev.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)) {
            bisel?.invokeMethod("girar", -ev.getAxisValue(MotionEvent.AXIS_SCROLL).toDouble())
            return true
        }
        return super.dispatchGenericMotionEvent(ev)
    }
}
