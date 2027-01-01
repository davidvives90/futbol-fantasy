import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:flutter/material.dart';
import 'idioma.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import 'supabase.dart';
import 'utils.dart';

String _utc(DateTime d) {
  final u = d.toUtc();
  String dos(int n) => n.toString().padLeft(2, '0');
  return '${u.year}${dos(u.month)}${dos(u.day)}T${dos(u.hour)}${dos(u.minute)}${dos(u.second)}Z';
}

String _esc(String s) => s.replaceAll('\\', '\\\\').replaceAll(';', '\;').replaceAll(',', '\\,').replaceAll('\n', '\\n');

String _titulo(Liga l) => '⚽ ${l.nombre}';
String? _lugar(Partido p, Liga l) => l.campoNombre ?? p.campoMapsUrl ?? l.campoMapsUrl;
String _detalle(Partido p, Liga l) => [
      if (!p.horaConfirmada) tr('Hora pendiente de confirmar.'),
      if ((p.campoMapsUrl ?? l.campoMapsUrl) != null) 'Mapa: ${p.campoMapsUrl ?? l.campoMapsUrl}',
      'Convocatoria: ${Env.webApp}#/partidos/${p.id}',
    ].join('\n');

/// Calendario .ics (RFC 5545) con uno o varios partidos, con aviso 2 h antes.
String icsDePartidos(List<Partido> partidos, Liga l) {
  final b = StringBuffer()
    ..writeln('BEGIN:VCALENDAR')
    ..writeln('VERSION:2.0')
    ..writeln('PRODID:-//Pachanga Fantasy//ES')
    ..writeln('CALSCALE:GREGORIAN')
    ..writeln('METHOD:PUBLISH');
  for (final p in partidos) {
    final fin = p.fechaHora.add(Duration(minutes: l.duracionPartidoMin));
    final lugar = _lugar(p, l);
    b
      ..writeln('BEGIN:VEVENT')
      ..writeln('UID:${p.id}@futbolfantasy')
      ..writeln('DTSTAMP:${_utc(DateTime.now())}')
      ..writeln('DTSTART:${_utc(p.fechaHora)}')
      ..writeln('DTEND:${_utc(fin)}')
      ..writeln('SUMMARY:${_esc(_titulo(l))}')
      ..writeln('DESCRIPTION:${_esc(_detalle(p, l))}');
    if (lugar != null) b.writeln('LOCATION:${_esc(lugar)}');
    b
      ..writeln('BEGIN:VALARM')
      ..writeln('TRIGGER:-PT2H')
      ..writeln('ACTION:DISPLAY')
      ..writeln('DESCRIPTION:${_esc(_titulo(l))}')
      ..writeln('END:VALARM')
      ..writeln('END:VEVENT');
  }
  b.writeln('END:VCALENDAR');
  return b.toString().replaceAll('\n', '\r\n');
}

Uri enlaceGoogleCalendar(Partido p, Liga l) {
  final fin = p.fechaHora.add(Duration(minutes: l.duracionPartidoMin));
  return Uri.https('calendar.google.com', '/calendar/render', {
    'action': 'TEMPLATE',
    'text': _titulo(l),
    'dates': '${_utc(p.fechaHora)}/${_utc(fin)}',
    'details': _detalle(p, l),
    if (_lugar(p, l) != null) 'location': _lugar(p, l)!,
  });
}

Future<void> _compartirIcs(BuildContext context, String ics, String nombre) async {
  final datos = Uint8List.fromList(utf8.encode(ics));
  await Share.shareXFiles([XFile.fromData(datos, mimeType: 'text/calendar', name: nombre)], fileNameOverrides: [nombre]);
}

/// 0130: citas sueltas (los partidos de un equipo en un torneo) en un archivo .ics, con aviso 2 h antes.
typedef CitaCalendario = ({String id, DateTime inicio, String titulo, String detalle, String? lugar});

Future<void> exportarCitas(BuildContext context, List<CitaCalendario> citas, {Duration duracion = const Duration(hours: 1)}) async {
  final b = StringBuffer()
    ..writeln('BEGIN:VCALENDAR')
    ..writeln('VERSION:2.0')
    ..writeln('PRODID:-//Pachanga Fantasy//ES')
    ..writeln('CALSCALE:GREGORIAN')
    ..writeln('METHOD:PUBLISH');
  for (final c in citas) {
    b
      ..writeln('BEGIN:VEVENT')
      ..writeln('UID:${c.id}@futbolfantasy')
      ..writeln('DTSTAMP:${_utc(DateTime.now())}')
      ..writeln('DTSTART:${_utc(c.inicio)}')
      ..writeln('DTEND:${_utc(c.inicio.add(duracion))}')
      ..writeln('SUMMARY:${_esc(c.titulo)}')
      ..writeln('DESCRIPTION:${_esc(c.detalle)}');
    if (c.lugar != null) b.writeln('LOCATION:${_esc(c.lugar!)}');
    b
      ..writeln('BEGIN:VALARM')
      ..writeln('TRIGGER:-PT2H')
      ..writeln('ACTION:DISPLAY')
      ..writeln('DESCRIPTION:${_esc(c.titulo)}')
      ..writeln('END:VALARM')
      ..writeln('END:VEVENT');
  }
  b.writeln('END:VCALENDAR');
  await _compartirIcs(context, b.toString(), 'partidos.ics');
}

/// Añadir un partido al calendario del móvil: Google Calendar o archivo .ics (Samsung, Outlook, Apple…).
Future<void> anadirAlCalendario(BuildContext context, Partido p, Liga l) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          title: Text(trf('Partido del {a}', {'a': fechaHora(p.fechaHora)})),
          subtitle: Tx(p.horaConfirmada ? 'Con aviso 2 horas antes' : 'Con aviso 2 horas antes · la hora aún no está confirmada'),
        ),
        if (CalendarioMovil.disponible)
          ListTile(
            leading: const Icon(Icons.event_available),
            title: const Tx('Guardar en el calendario del móvil'),
            subtitle: const Tx('Google Calendar u otro calendario de este móvil'),
            onTap: () {
              Navigator.pop(ctx);
              CalendarioMovil.activar(context, l, [p]);
            },
          )
        else
          ListTile(
            leading: const Icon(Icons.event),
            title: const Tx('Google Calendar'),
            onTap: () {
              Navigator.pop(ctx);
              launchUrl(enlaceGoogleCalendar(p, l), mode: LaunchMode.externalApplication);
            },
          ),
        ListTile(
          leading: const Icon(Icons.calendar_month_outlined),
          title: const Tx('Otro calendario (archivo .ics)'),
          subtitle: const Tx('Samsung, Outlook, Apple…'),
          onTap: () {
            Navigator.pop(ctx);
            _compartirIcs(context, icsDePartidos([p], l), 'partido.ics');
          },
        ),
      ]),
    ),
  );
}

/// Todos los próximos partidos (no cancelados) en un solo archivo .ics.
Future<void> exportarProximos(BuildContext context, List<Partido> todos, Liga l) async {
  final proximos = todos
      .where((p) => p.fechaHora.isAfter(DateTime.now()) && p.estado != EstadoPartido.cancelado)
      .toList()
    ..sort((a, b) => a.fechaHora.compareTo(b.fechaHora));
  if (proximos.isEmpty) {
    mostrarError(context, 'No hay partidos programados');
    return;
  }
  await _compartirIcs(context, icsDePartidos(proximos, l), 'partidos.ics');
  if (context.mounted) mostrarOk(context, trf('{a} partidos listos para tu calendario', {'a': proximos.length}));
}

/// Calendario suscrito: el móvil lo consulta solo cada pocas horas y recoge partidos nuevos, cambios de hora y cancelaciones.
Future<void> suscribirCalendario(BuildContext context, Liga l, List<Partido> todos) async {
  String url;
  try {
    final token = await sb.rpc('mi_calendario', params: {'p_liga': l.id}) as String;
    url = '${Env.supabaseUrl}/functions/v1/calendario?t=$token';
  } catch (e) {
    if (context.mounted) mostrarError(context, e);
    return;
  }
  final activo = CalendarioMovil.disponible && await CalendarioMovil.calendarioElegido(l.id) != null;
  if (!context.mounted) return;
  final webcal = url.replaceFirst(RegExp('^https?://'), 'webcal://');
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const ListTile(
            title: Tx('Partidos en tu calendario'),
            subtitle: Tx('Se actualiza solo: partidos nuevos, cambios de hora y cancelaciones.'),
          ),
          if (CalendarioMovil.disponible) ...[
            ListTile(
              leading: const Icon(Icons.event_available),
              title: Tx(activo ? 'Actualizar ahora mi calendario' : 'Guardar en el calendario del móvil'),
              subtitle: const Tx('Google Calendar u otro calendario de este móvil'),
              onTap: () {
                Navigator.pop(ctx);
                CalendarioMovil.activar(context, l, todos);
              },
            ),
            if (activo)
              ListTile(
                leading: const Icon(Icons.event_busy_outlined),
                title: const Tx('Dejar de actualizar mi calendario'),
                onTap: () {
                  Navigator.pop(ctx);
                  CalendarioMovil.desactivar(context, l);
                },
              ),
            const Divider(),
          ],
          if (!CalendarioMovil.disponible)
          ListTile(
            leading: const Icon(Icons.event),
            title: const Tx('Google Calendar'),
            subtitle: const Tx('Desde el ordenador'),
            onTap: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse('https://calendar.google.com/calendar/r?cid=${Uri.encodeComponent(webcal)}'),
                  mode: LaunchMode.externalApplication);
            },
          ),
          ListTile(
            leading: const Icon(Icons.phone_iphone),
            title: const Tx('iPhone, Mac u Outlook'),
            subtitle: const Tx('Suscripción: se actualiza sola'),
            onTap: () {
              Navigator.pop(ctx);
              launchUrl(Uri.parse(webcal), mode: LaunchMode.externalApplication);
            },
          ),
          ListTile(
            leading: const Icon(Icons.link),
            title: const Tx('Copiar enlace'),
            subtitle: const Tx('Para otros calendarios: «Añadir calendario desde URL». Es personal, no lo compartas.'),
            onTap: () {
              Clipboard.setData(ClipboardData(text: url));
              Navigator.pop(ctx);
              mostrarOk(context, 'Enlace copiado');
            },
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.download_outlined),
            title: const Tx('Solo descargar los próximos (.ics)'),
            subtitle: const Tx('No se actualiza si cambia algo'),
            onTap: () {
              Navigator.pop(ctx);
              exportarProximos(context, todos, l);
            },
          ),
        ]),
      ),
    ),
  );
}


/// Calendario del móvil (Android): los partidos se escriben directamente en el calendario que elijas.
/// Si eliges el de tu cuenta de Google, salen en Google Calendar en todos tus dispositivos.
/// Una vez activado, se actualiza solo cada vez que abres la app (partidos nuevos, cambios de hora y cancelaciones).
class CalendarioMovil {
  static const _canal = MethodChannel('ff/calendario');
  static bool get disponible => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  static String _clave(String ligaId) => 'calendario_movil_$ligaId';
  static final _sincronizadas = <String>{};

  static String _mensaje(PlatformException e) => e.code == 'sin_permiso'
      ? 'Sin permiso para usar el calendario. Actívalo en Ajustes › Aplicaciones › Pachanga Fantasy › Permisos › Calendario.'
      : 'No se ha podido guardar en el calendario.';

  static Future<int?> calendarioElegido(String ligaId) async =>
      (await SharedPreferences.getInstance()).getInt(_clave(ligaId));

  static Future<List<Map<String, dynamic>>> calendarios() async {
    try {
      final r = await _canal.invokeListMethod<Map<Object?, Object?>>('calendarios') ?? [];
      return [for (final c in r) Map<String, dynamic>.from(c)];
    } on PlatformException catch (e) {
      throw _mensaje(e);
    }
  }

  static Future<int> guardar(int calendario, List<Partido> todos, Liga l) async {
    final ahora = DateTime.now().subtract(const Duration(hours: 3));
    final proximos = todos.where((p) => p.fechaHora.isAfter(ahora)).toList();
    final eventos = [
      for (final p in proximos)
        if (p.estado != EstadoPartido.cancelado)
          {
            'uid': '${p.id}@futbolfantasy',
            'titulo': _titulo(l),
            'descripcion': _detalle(p, l),
            'lugar': _lugar(p, l) ?? '',
            'inicio': p.fechaHora.millisecondsSinceEpoch,
            'fin': p.fechaHora.add(Duration(minutes: l.duracionPartidoMin)).millisecondsSinceEpoch,
          },
    ];
    final borrar = [for (final p in proximos) if (p.estado == EstadoPartido.cancelado) '${p.id}@futbolfantasy'];
    try {
      return await _canal.invokeMethod<int>('guardar', {'calendario': calendario, 'eventos': eventos, 'borrar': borrar}) ?? 0;
    } on PlatformException catch (e) {
      throw _mensaje(e);
    }
  }

  /// Al abrir la lista de partidos: si está activado, actualiza el calendario (una vez por sesión y liga).
  static Future<void> sincronizar(Liga l, List<Partido> todos) async {
    if (!disponible || _sincronizadas.contains(l.id)) return;
    final cal = await calendarioElegido(l.id);
    if (cal == null) return;
    _sincronizadas.add(l.id);
    try {
      await guardar(cal, todos, l);
    } catch (_) {
      _sincronizadas.remove(l.id);
    }
  }

  /// Elegir calendario, guardar los partidos y dejarlo activado.
  static Future<void> activar(BuildContext context, Liga l, List<Partido> todos) async {
    List<Map<String, dynamic>> cals;
    try {
      cals = await calendarios();
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
      return;
    }
    if (!context.mounted) return;
    if (cals.isEmpty) {
      mostrarError(context, 'No hay ningún calendario en este móvil. Añade tu cuenta de Google en Ajustes del móvil.');
      return;
    }
    cals.sort((a, b) {
      int peso(Map<String, dynamic> c) => (c['google'] == true ? 0 : 2) + (c['principal'] == true ? 0 : 1);
      return peso(a).compareTo(peso(b));
    });
    final elegido = cals.length == 1
        ? cals.first
        : await showModalBottomSheet<Map<String, dynamic>>(
            context: context,
            showDragHandle: true,
            builder: (c) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
                const ListTile(title: Tx('¿En qué calendario?')),
                for (final cal in cals)
                  ListTile(
                    leading: Icon(cal['google'] == true ? Icons.event : Icons.calendar_today_outlined),
                    title: Text('${cal['nombre']}'),
                    subtitle: Text('${cal['cuenta']}'),
                    onTap: () => Navigator.pop(c, cal),
                  ),
              ]),
            ),
          );
    if (elegido == null || !context.mounted) return;
    final id = (elegido['id'] as num).toInt();
    try {
      final n = await guardar(id, todos, l);
      (await SharedPreferences.getInstance()).setInt(_clave(l.id), id);
      _sincronizadas.add(l.id);
      if (context.mounted) {
        mostrarOk(context, trf('{n} partidos guardados en tu calendario. Se actualiza solo al abrir la app.', {'n': '$n'}));
      }
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
    }
  }

  static Future<void> desactivar(BuildContext context, Liga l) async {
    (await SharedPreferences.getInstance()).remove(_clave(l.id));
    _sincronizadas.remove(l.id);
    if (context.mounted) mostrarOk(context, 'Ya no se actualizan los partidos en tu calendario');
  }
}
