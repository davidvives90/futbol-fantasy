package com.futbolfantasy.futbol_fantasy

import android.app.Activity
import android.content.Intent
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendienteContacto: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ff/widget").setMethodCallHandler { call, res ->
            if (call.method == "actualizar") {
                try { ProximoWidget.actualizarTodos(this) } catch (_: Throwable) {}
                res.success(null)
            } else {
                res.notImplemented()
            }
        }
        // 0069: elegir un contacto de la agenda con el selector del sistema. No necesita el permiso
        // READ_CONTACTS: Android da acceso solo al contacto que la persona elige.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ff/contactos").setMethodCallHandler { call, res ->
            if (call.method == "elegir") {
                pendienteContacto?.success(null)
                pendienteContacto = res
                try {
                    val i = Intent(Intent.ACTION_PICK, ContactsContract.CommonDataKinds.Phone.CONTENT_URI)
                    startActivityForResult(i, CODIGO_CONTACTO)
                } catch (e: Throwable) {
                    pendienteContacto = null
                    res.error("sin_agenda", e.message, null)
                }
            } else {
                res.notImplemented()
            }
        }
    }

    @Deprecated("startActivityForResult")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != CODIGO_CONTACTO) return
        val res = pendienteContacto ?: return
        pendienteContacto = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            res.success(null)
            return
        }
        try {
            contentResolver.query(
                uri,
                arrayOf(
                    ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                    ContactsContract.CommonDataKinds.Phone.NUMBER
                ),
                null, null, null
            )?.use { c ->
                if (c.moveToFirst()) {
                    res.success(mapOf("nombre" to (c.getString(0) ?: ""), "telefono" to (c.getString(1) ?: "")))
                    return
                }
            }
            res.success(null)
        } catch (e: Throwable) {
            res.error("contacto", e.message, null)
        }
    }

    companion object {
        private const val CODIGO_CONTACTO = 4711
    }
}
