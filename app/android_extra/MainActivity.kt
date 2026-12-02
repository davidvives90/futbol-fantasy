package com.futbolfantasy.futbol_fantasy

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendienteContacto: MethodChannel.Result? = null
    private var uriPendiente: Uri? = null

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
        // 0069: elegir un contacto de la agenda con el selector del sistema. Normalmente no hace falta el permiso
        // READ_CONTACTS: Android da acceso solo al contacto que la persona elige. Si algún móvil no lo da,
        // se pide el permiso en ese momento (con el aviso del sistema) y se vuelve a leer ese contacto.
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
        leerContacto(uri, res)
    }

    private fun leerContacto(uri: Uri, res: MethodChannel.Result) {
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
        } catch (e: SecurityException) {
            if (Build.VERSION.SDK_INT >= 23 &&
                checkSelfPermission(Manifest.permission.READ_CONTACTS) != PackageManager.PERMISSION_GRANTED) {
                pendienteContacto = res
                uriPendiente = uri
                requestPermissions(arrayOf(Manifest.permission.READ_CONTACTS), CODIGO_PERMISO)
            } else {
                res.error("sin_permiso", e.message, null)
            }
        } catch (e: Throwable) {
            res.error("contacto", e.message, null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != CODIGO_PERMISO) return
        val res = pendienteContacto ?: return
        val uri = uriPendiente
        pendienteContacto = null
        uriPendiente = null
        if (uri != null && grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED) {
            leerContacto(uri, res)
        } else {
            res.error("sin_permiso", "Permiso de contactos denegado", null)
        }
    }

    companion object {
        private const val CODIGO_CONTACTO = 4711
        private const val CODIGO_PERMISO = 4712
    }
}
