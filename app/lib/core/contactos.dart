import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// 0069: elegir un contacto de la agenda (solo Android) con el selector del sistema.
/// La app no lee la agenda: Android solo le da el nombre y el teléfono del contacto que la persona toca.
/// Si algún móvil no da ese acceso, Android pide el permiso de contactos en ese momento.
class Contactos {
  static const _canal = MethodChannel('ff/contactos');

  static bool get disponible => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Devuelve null si la persona cancela.
  static Future<({String nombre, String telefono})?> elegir() async {
    if (!disponible) return null;
    final Map<Object?, Object?>? r;
    try {
      r = await _canal.invokeMethod<Map<Object?, Object?>>('elegir');
    } on PlatformException catch (e) {
      // Mensajes claros (mostrarError traduce los String)
      throw switch (e.code) {
        'sin_permiso' => 'Sin permiso para ver ese contacto. Actívalo en Ajustes › Aplicaciones › Pachanga Fantasy › Permisos › Contactos.',
        'sin_agenda' => 'No hay una app de contactos en este móvil.',
        _ => 'No se ha podido leer ese contacto. Prueba con otro.',
      };
    }
    if (r == null) return null;
    final nombre = (r['nombre'] as String? ?? '').trim();
    final tel = (r['telefono'] as String? ?? '').trim();
    if (tel.isEmpty) return null;
    return (nombre: nombre.isEmpty ? tel : nombre, telefono: tel);
  }

  /// Número en formato internacional sin «+» para wa.me (los móviles españoles de 9 cifras llevan 34 delante).
  static String internacional(String telefono) {
    var t = telefono.replaceAll(RegExp(r'[^0-9+]'), '');
    if (t.startsWith('+')) return t.substring(1);
    if (t.startsWith('00')) return t.substring(2);
    if (t.length == 9 && RegExp(r'^[6789]').hasMatch(t)) return '34$t';
    return t;
  }

  /// Abre WhatsApp con el mensaje ya escrito para ese número (si no hay WhatsApp, el navegador).
  static Future<bool> whatsapp(String telefono, String texto) => launchUrl(
        Uri.parse('https://wa.me/${internacional(telefono)}?text=${Uri.encodeComponent(texto)}'),
        mode: LaunchMode.externalApplication,
      );
}
