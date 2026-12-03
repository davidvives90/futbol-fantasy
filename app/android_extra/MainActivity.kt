package com.futbolfantasy.futbol_fantasy

import android.Manifest
import android.app.Activity
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.content.ContentValues
import android.provider.CalendarContract
import android.provider.ContactsContract
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var pendienteContacto: MethodChannel.Result? = null
    private var uriPendiente: Uri? = null
    private var accionCalendario: (() -> Unit)? = null
    private var resCalendario: MethodChannel.Result? = null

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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ff/calendario").setMethodCallHandler { call, res ->
            when (call.method) {
                "calendarios" -> conPermisoCalendario(res) {
                    try { res.success(calendarios()) } catch (e: Throwable) { res.error("calendario", e.message, null) }
                }
                "guardar" -> conPermisoCalendario(res) {
                    try {
                        val calId = (call.argument<Number>("calendario")!!).toLong()
                        @Suppress("UNCHECKED_CAST")
                        val eventos = (call.argument<List<Map<String, Any?>>>("eventos") ?: emptyList())
                        val borrar = call.argument<List<String>>("borrar") ?: emptyList()
                        res.success(guardarEventos(calId, eventos, borrar))
                    } catch (e: Throwable) {
                        res.error("calendario", e.message, null)
                    }
                }
                else -> res.notImplemented()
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

    // Calendario del móvil: los partidos se escriben directamente en el calendario que elija la persona
    // (si es el de su cuenta de Google, aparecen en Google Calendar). Pide permiso de calendario la primera vez.
    private fun conPermisoCalendario(res: MethodChannel.Result, accion: () -> Unit) {
        val faltan = arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR)
            .filter { checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED }
        if (faltan.isEmpty()) { accion(); return }
        resCalendario?.error("sin_permiso", "Otra petición en curso", null)
        resCalendario = res
        accionCalendario = accion
        requestPermissions(faltan.toTypedArray(), CODIGO_CALENDARIO)
    }

    private fun calendarios(): List<Map<String, Any?>> {
        val l = mutableListOf<Map<String, Any?>>()
        contentResolver.query(
            CalendarContract.Calendars.CONTENT_URI,
            arrayOf(
                CalendarContract.Calendars._ID,
                CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
                CalendarContract.Calendars.ACCOUNT_NAME,
                CalendarContract.Calendars.ACCOUNT_TYPE,
                CalendarContract.Calendars.IS_PRIMARY
            ),
            "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ${CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR} AND ${CalendarContract.Calendars.VISIBLE} = 1",
            null, null
        )?.use { c ->
            while (c.moveToNext()) {
                l.add(mapOf(
                    "id" to c.getLong(0), "nombre" to (c.getString(1) ?: ""), "cuenta" to (c.getString(2) ?: ""),
                    "google" to (c.getString(3) == "com.google"), "principal" to (c.getInt(4) == 1)
                ))
            }
        }
        return l
    }

    /** Crea o actualiza cada partido (por su UID) y borra los que ya no están. Devuelve cuántos ha escrito. */
    private fun guardarEventos(calId: Long, eventos: List<Map<String, Any?>>, borrar: List<String>): Int {
        var n = 0
        fun buscar(uid: String): Long? {
            contentResolver.query(
                CalendarContract.Events.CONTENT_URI, arrayOf(CalendarContract.Events._ID),
                "${CalendarContract.Events.CALENDAR_ID} = ? AND ${CalendarContract.Events.UID_2445} = ? AND ${CalendarContract.Events.DELETED} = 0",
                arrayOf(calId.toString(), uid), null
            )?.use { c -> if (c.moveToFirst()) return c.getLong(0) }
            return null
        }
        for (e in eventos) {
            val uid = e["uid"] as String
            val v = ContentValues().apply {
                put(CalendarContract.Events.CALENDAR_ID, calId)
                put(CalendarContract.Events.TITLE, e["titulo"] as String)
                put(CalendarContract.Events.DESCRIPTION, (e["descripcion"] as String?) ?: "")
                put(CalendarContract.Events.EVENT_LOCATION, (e["lugar"] as String?) ?: "")
                put(CalendarContract.Events.DTSTART, (e["inicio"] as Number).toLong())
                put(CalendarContract.Events.DTEND, (e["fin"] as Number).toLong())
                put(CalendarContract.Events.EVENT_TIMEZONE, "Europe/Madrid")
                put(CalendarContract.Events.UID_2445, uid)
                put(CalendarContract.Events.HAS_ALARM, 1)
            }
            val existente = buscar(uid)
            if (existente != null) {
                contentResolver.update(
                    android.content.ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, existente), v, null, null)
            } else {
                val uri = contentResolver.insert(CalendarContract.Events.CONTENT_URI, v) ?: continue
                val id = uri.lastPathSegment?.toLongOrNull() ?: continue
                contentResolver.insert(CalendarContract.Reminders.CONTENT_URI, ContentValues().apply {
                    put(CalendarContract.Reminders.EVENT_ID, id)
                    put(CalendarContract.Reminders.MINUTES, 120)
                    put(CalendarContract.Reminders.METHOD, CalendarContract.Reminders.METHOD_ALERT)
                })
            }
            n++
        }
        for (uid in borrar) {
            val id = buscar(uid) ?: continue
            contentResolver.delete(android.content.ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, id), null, null)
        }
        return n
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
        if (requestCode == CODIGO_CALENDARIO) {
            val res = resCalendario
            val accion = accionCalendario
            resCalendario = null
            accionCalendario = null
            if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) accion?.invoke()
            else res?.error("sin_permiso", "Permiso de calendario denegado", null)
            return
        }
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
        private const val CODIGO_CALENDARIO = 4713
    }
}
