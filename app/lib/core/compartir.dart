import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'idioma.dart';
import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import 'supabase.dart';
import 'utils.dart';

final _diaHora = DateFormat("EEEE d 'de' MMMM · HH:mm", 'es');

/// Texto para WhatsApp de un partido, según en qué punto esté:
/// convocatoria (quién va y cuántos faltan) → equipos hechos → resultado con goleadores y MVP.
/// 0070: titular de la crónica a partir del resultado (goleada, empate, por la mínima, hat-trick…).
String? fraseJornada(Map<String, dynamic> r, Liga liga) {
  final encuentros = [for (final e in (r['encuentros'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)]
      .where((e) => e['goles_local'] != null && e['goles_visitante'] != null)
      .toList();
  if (encuentros.isEmpty) return null;
  String equipo(dynamic n) {
    final i = int.parse('$n') - 1;
    return i >= 0 && i < liga.equipaciones.length ? liga.equipaciones[i].nombre : trf('Equipo {n}', {'n': n});
  }

  final goleadores = [for (final g in (r['goleadores'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
  final hat = goleadores.where((g) => ((g['goles'] as num?) ?? 0) >= 3).firstOrNull;
  if (hat != null) return trf('¡Hat-trick de {n}!', {'n': hat['nombre']});
  final e = encuentros.first;
  final gl = (e['goles_local'] as num).toInt(), gv = (e['goles_visitante'] as num).toInt();
  final ganador = gl > gv ? equipo(e['local']) : equipo(e['visitante']);
  final dif = (gl - gv).abs();
  if (dif == 0) return gl == 0 ? tr('Empate sin goles: ganaron las defensas') : trf('Empate a {g}: nadie quiso perder', {'g': gl});
  if (dif >= 5) return trf('Paliza de {e}', {'e': ganador});
  if (dif >= 3) return trf('Goleada de {e}', {'e': ganador});
  if (dif == 1 && gl + gv >= 9) return trf('Partidazo: {e} gana por la mínima', {'e': ganador});
  if (dif == 1) return trf('{e} gana por la mínima', {'e': ganador});
  return trf('Victoria de {e}', {'e': ganador});
}

/// Compartir la crónica de un partido por su id (resumen de la jornada, resultado…).
Future<void> compartirPartidoId(BuildContext context, String partidoId, Liga liga) async {
  try {
    final r = Map<String, dynamic>.from(await sb.rpc('resumen_compartir', params: {'p_partido': partidoId}) as Map);
    if (!context.mounted) return;
    await compartirTexto(context, textoPartido(r, liga, partidoId), tarjeta: TarjetaPartido(r: r, liga: liga));
  } catch (e) {
    if (context.mounted) mostrarError(context, e);
  }
}

String textoPartido(Map<String, dynamic> r, Liga liga, String partidoId) {
  final b = StringBuffer();
  final fecha = DateTime.parse(r['fecha'] as String).toLocal();
  String equipo(dynamic n) {
    final i = int.parse('$n') - 1;
    return i >= 0 && i < liga.equipaciones.length ? liga.equipaciones[i].nombre : 'Equipo $n';
  }

  final encuentros = [for (final e in (r['encuentros'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
  final jugados = encuentros.where((e) => e['goles_local'] != null && e['goles_visitante'] != null).toList();
  final equipos = Map<String, dynamic>.from((r['equipos'] as Map?) ?? const {});
  final confirmados = [for (final n in (r['confirmados'] as List? ?? const [])) '$n'];
  final espera = [for (final n in (r['espera'] as List? ?? const [])) '$n'];
  final plazas = (r['plazas'] as num?)?.toInt() ?? 0;
  final cap = _diaHora.format(fecha);

  b.writeln('⚽ *${r['liga']}*');
  b.writeln('🗓️ ${cap[0].toUpperCase()}${cap.substring(1)}');
  if (r['campo'] != null) b.writeln('📍 ${r['campo']}');
  b.writeln();

  if (jugados.isNotEmpty) {
    final frase = fraseJornada(r, liga);
    if (frase != null) {
      b.writeln('📰 *${tr('Crónica de la jornada')}*: $frase');
      b.writeln();
    }
    for (final e in jugados) {
      b.writeln('🏁 *${equipo(e['local'])} ${e['goles_local']} – ${e['goles_visitante']} ${equipo(e['visitante'])}*');
    }
    final goleadores = [for (final g in (r['goleadores'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
    if (goleadores.isNotEmpty) {
      b.writeln();
      b.writeln('⚽ ${goleadores.map((g) => '${g['nombre']}${(g['goles'] as num) > 1 ? ' (${g['goles']})' : ''}').join(', ')}');
    }
    final mvp = [for (final m in (r['mvp'] as List? ?? const [])) '$m'];
    if (mvp.isNotEmpty) b.writeln('⭐ MVP: ${mvp.join(' y ')}');
    final mn = r['mejor_nota'] as Map?, ft = r['fantasy_top'] as Map?, fr = r['farolillo'] as Map?;
    if (mn != null) b.writeln('🌟 ${tr('Mejor nota')}: ${mn['nombre']} (${mn['nota']})');
    if (ft != null) b.writeln('🏆 ${tr('Fantasy')}: ${ft['nombre']} (${ft['puntos']} pts)');
    if (fr != null) b.writeln('🏮 ${tr('Farolillo rojo')}: ${fr['nombre']} (${fr['nota']})');
  } else if (equipos.isNotEmpty) {
    final claves = equipos.keys.toList()..sort();
    for (final k in claves) {
      b.writeln('*${equipo(k)}*: ${(equipos[k] as List).join(', ')}');
    }
  } else if (r['abre_en'] != null) {
    // 0098: con apertura aleatoria no hay hora exacta
    b.writeln(r['apertura_aleatoria'] == true
        ? '🔒 ${tr('La convocatoria se abrirá en las 3 horas siguientes al partido anterior')}'
        : '🔒 La convocatoria se abre el ${fechaHora(DateTime.parse(r['abre_en'] as String))}');
  } else {
    b.writeln('✅ *${confirmados.length}/$plazas confirmados*');
    for (var i = 0; i < confirmados.length; i++) {
      b.writeln('${i + 1}. ${confirmados[i]}');
    }
    if (espera.isNotEmpty) b.writeln('⏳ En espera: ${espera.join(', ')}');
    final faltan = plazas - confirmados.length;
    if (faltan > 0) {
      b.writeln();
      b.writeln(faltan == 1 ? '🙋 *¡Falta 1!*' : '🙋 *¡Faltan $faltan!*');
    }
  }
  b.writeln();
  b.write('👉 ${Env.webApp}#/partidos/$partidoId');
  return b.toString();
}

/// Convocatoria para pegar en el grupo de WhatsApp (0042), con *negritas* de WhatsApp:
/// liga, día y hora, campo, convocados numerados, dudas, pendientes, suplentes por orden y quién no va.
/// [nombres]: id de miembro → nombre. [suplentes] ya viene ordenada (orden de entrada).
String textoConvocatoria({
  required Liga liga,
  required Partido partido,
  required List<Inscripcion> lista,
  required List<Inscripcion> suplentes,
  required String Function(String) nombre,
}) {
  final b = StringBuffer();
  final f = partido.fechaHora.toLocal();
  final dia = DateFormat('EEEE d MMMM', idiomaActual).format(f);
  final hora = DateFormat('HH:mm').format(f);
  List<String> de(EstadoInscripcion e) => [for (final i in lista) if (i.estado == e) nombre(i.miembroId)];
  final van = de(EstadoInscripcion.confirmado);
  final duda = de(EstadoInscripcion.duda);
  final pend = de(EstadoInscripcion.pendiente);
  final no = de(EstadoInscripcion.baja);
  final ocupadas = van.length + duda.length + pend.length;

  b.writeln('⚽ *${liga.nombre}*');
  b.writeln('📅 *${dia[0].toUpperCase()}${dia.substring(1)}* · ⏰ *$hora*');
  if ((liga.campoNombre ?? '').isNotEmpty) b.writeln('📍 ${liga.campoNombre}');
  b.writeln();
  b.writeln('✅ *${tr('Convocados')} (${van.length}/${partido.plazas})*');
  for (var i = 0; i < van.length; i++) {
    b.writeln('${i + 1}. ${van[i]}');
  }
  if (duda.isNotEmpty) {
    b.writeln();
    b.writeln('🤔 *${tr('En duda')}*');
    for (final n in duda) {
      b.writeln('- $n');
    }
  }
  if (pend.isNotEmpty) {
    b.writeln();
    b.writeln('⏳ *${tr('Sin confirmar')}*');
    for (final n in pend) {
      b.writeln('- $n');
    }
  }
  if (suplentes.isNotEmpty) {
    b.writeln();
    b.writeln('🔄 *${tr('Suplentes')}*');
    for (var i = 0; i < suplentes.length; i++) {
      b.writeln('${i + 1}. ${nombre(suplentes[i].miembroId)}');
    }
  }
  if (no.isNotEmpty) {
    b.writeln();
    b.writeln('❌ *${tr('No van')}*: ${no.join(', ')}');
  }
  final faltan = partido.plazas - ocupadas;
  if (faltan > 0) {
    b.writeln();
    b.writeln(faltan == 1 ? '🙋 *${tr('¡Falta 1!')}*' : '🙋 *${trf('¡Faltan {n}!', {'n': faltan})}*');
  }
  // Recordatorio: quién tiene que contestar todavía
  if (pend.isNotEmpty || duda.isNotEmpty) {
    b.writeln();
    b.writeln('👉 *${tr('Confirmad en la app')}*: ${[...pend, ...duda].join(', ')}');
  }
  return b.toString().trimRight();
}

/// Equipos para pegar en WhatsApp (los manda el capitán o el admin), con la (C) del capitán.
String textoEquipos({
  required Liga liga,
  required Partido partido,
  required List<Inscripcion> lista,
  required String Function(String) nombre,
}) {
  final b = StringBuffer();
  final f = partido.fechaHora.toLocal();
  final dia = DateFormat('EEEE d MMMM', idiomaActual).format(f);
  b.writeln('⚽ *${liga.nombre}*');
  b.writeln('📅 *${dia[0].toUpperCase()}${dia.substring(1)}* · ⏰ *${DateFormat('HH:mm').format(f)}*');
  if ((liga.campoNombre ?? '').isNotEmpty) b.writeln('📍 ${liga.campoNombre}');
  for (var e = 1; e <= partido.numEquipos; e++) {
    final eq = [for (final i in lista) if (i.equipo == e && i.estado.ocupaPlaza) i];
    if (eq.isEmpty) continue;
    final nombreEq = e - 1 < liga.equipaciones.length ? liga.equipaciones[e - 1].nombre : trf('Equipo {n}', {'n': e});
    b.writeln();
    b.writeln('👕 *$nombreEq*');
    for (final i in eq) {
      b.writeln('- ${nombre(i.miembroId)}${i.capitan ? ' (C)' : ''}');
    }
  }
  return b.toString().trimRight();
}

/// Elegir dónde compartir: WhatsApp directamente o el menú del sistema.
Future<void> compartirTexto(BuildContext context, String texto, {String asunto = 'Pachanga Fantasy', Widget? tarjeta}) async {
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          padding: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxHeight: 260),
          decoration: BoxDecoration(
            color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
          ),
          child: SingleChildScrollView(child: Text(texto)),
        ),
        ListTile(
          leading: const Icon(Icons.chat, color: Color(0xFF25D366)),
          title: const Tx('Enviar por WhatsApp'),
          onTap: () async {
            Navigator.pop(ctx);
            final ok = await launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(texto)}'),
                mode: LaunchMode.externalApplication);
            if (!ok) await Share.share(texto, subject: asunto);
          },
        ),
        if (tarjeta != null)
          ListTile(
            leading: const Icon(Icons.image_outlined),
            title: const Tx('Como imagen'),
            subtitle: const Tx('Para el grupo o Instagram'),
            onTap: () {
              Navigator.pop(ctx);
              compartirImagen(context, tarjeta);
            },
          ),
        ListTile(
          leading: const Icon(Icons.share),
          title: const Tx('Otras apps'),
          onTap: () {
            Navigator.pop(ctx);
            Share.share(texto, subject: asunto);
          },
        ),
      ]),
    ),
  );
}

Future<void> compartirPartido(BuildContext context, Partido p, Liga liga) async {
  try {
    final r = Map<String, dynamic>.from(await sb.rpc('resumen_compartir', params: {'p_partido': p.id}) as Map);
    if (!context.mounted) return;
    await compartirTexto(context, textoPartido(r, liga, p.id), tarjeta: TarjetaPartido(r: r, liga: liga));
  } catch (e) {
    if (context.mounted) mostrarError(context, e);
  }
}

/// Vista previa de una tarjeta y botón para compartirla como PNG.
Future<void> compartirImagen(BuildContext context, Widget tarjeta, {String nombre = 'futbol-fantasy.png'}) async {
  final clave = GlobalKey();
  await showDialog<void>(
    context: context,
    builder: (c) => Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(padding: const EdgeInsets.all(12), child: RepaintBoundary(key: clave, child: tarjeta)),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: FilledButton.icon(
              onPressed: () async {
                try {
                  final b = clave.currentContext!.findRenderObject() as RenderRepaintBoundary;
                  final img = await b.toImage(pixelRatio: 3);
                  final png = await img.toByteData(format: ui.ImageByteFormat.png);
                  await Share.shareXFiles(
                    [XFile.fromData(png!.buffer.asUint8List(), mimeType: 'image/png', name: nombre)],
                    fileNameOverrides: [nombre],
                  );
                } catch (e) {
                  if (c.mounted) mostrarError(c, e);
                }
              },
              icon: const Icon(Icons.share),
              label: const Tx('Compartir imagen'),
            ),
          ),
        ]),
      ),
    ),
  );
}

/// Tarjeta visual del partido: resultado (marcador, goleadores, MVP), equipos o convocatoria.
class TarjetaPartido extends StatelessWidget {
  const TarjetaPartido({super.key, required this.r, required this.liga});
  final Map<String, dynamic> r;
  final Liga liga;

  static const _verde = Color(0xFF1E3A5F); // azul noche
  static const _verdeOscuro = Color(0xFF0F2238);
  static const _oro = Color(0xFFF2A229);
  static const _crema = Color(0xFFF4F1E8);

  Equipacion _eq(dynamic n) {
    final i = int.parse('$n') - 1;
    return i >= 0 && i < liga.equipaciones.length ? liga.equipaciones[i] : Equipacion('Equipo $n');
  }

  Color _color(Equipacion e) {
    final h = e.colorHex;
    if (h == null || h.length != 7) return _oro;
    return Color(int.parse('FF${h.substring(1)}', radix: 16));
  }

  @override
  Widget build(BuildContext context) {
    final fecha = DateTime.parse(r['fecha'] as String).toLocal();
    final encuentros = [for (final e in (r['encuentros'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)];
    final jugados = encuentros.where((e) => e['goles_local'] != null && e['goles_visitante'] != null).toList();
    final equipos = Map<String, dynamic>.from((r['equipos'] as Map?) ?? const {});
    final confirmados = [for (final n in (r['confirmados'] as List? ?? const [])) '$n'];
    final plazas = (r['plazas'] as num?)?.toInt() ?? 0;
    const blanco = TextStyle(color: _crema, fontFamilyFallback: ['Roboto']);

    Widget contenido;
    if (jugados.isNotEmpty) {
      final goleadores = [for (final g in (r['goleadores'] as List? ?? const [])) Map<String, dynamic>.from(g as Map)];
      final mvp = [for (final m in (r['mvp'] as List? ?? const [])) '$m'];
      final frase = fraseJornada(r, liga);
      contenido = Column(children: [
        Text(tr('CRÓNICA DE LA JORNADA'),
            style: const TextStyle(color: _oro, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 2.5)),
        if (frase != null) ...[
          const SizedBox(height: 6),
          Text(frase,
              textAlign: TextAlign.center,
              style: blanco.copyWith(fontSize: 22, fontWeight: FontWeight.w900, height: 1.15)),
        ],
        const SizedBox(height: 10),
        for (final e in jugados)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Expanded(child: _Equipo(_eq(e['local']).nombre, _color(_eq(e['local'])), alinear: TextAlign.right)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Text('${e['goles_local']} – ${e['goles_visitante']}',
                    style: blanco.copyWith(fontSize: 40, fontWeight: FontWeight.w800, letterSpacing: 1)),
              ),
              Expanded(child: _Equipo(_eq(e['visitante']).nombre, _color(_eq(e['visitante'])))),
            ]),
          ),
        if (goleadores.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text('⚽ ${goleadores.map((g) => '${g['nombre']}${(g['goles'] as num) > 1 ? ' ×${g['goles']}' : ''}').join('  ·  ')}',
              textAlign: TextAlign.center, style: blanco.copyWith(fontSize: 14)),
        ],
        if (mvp.isNotEmpty) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            decoration: BoxDecoration(color: _oro, borderRadius: BorderRadius.circular(24)),
            child: Text('⭐ MVP · ${mvp.join(' y ')}',
                style: const TextStyle(color: _verdeOscuro, fontWeight: FontWeight.w800, fontSize: 16)),
          ),
        ],
        // 0060: mejor nota, mejor mánager del Fantasy y, con humor, el farolillo rojo
        ...() {
          Map<String, dynamic>? m(String k) => r[k] == null ? null : Map<String, dynamic>.from(r[k] as Map);
          final filas = <String>[
            if (m('mejor_nota') != null) '🌟 ${tr('Mejor nota')}: ${m('mejor_nota')!['nombre']} (${m('mejor_nota')!['nota']})',
            if (m('fantasy_top') != null) '🏆 ${tr('Fantasy')}: ${m('fantasy_top')!['nombre']} (${m('fantasy_top')!['puntos']} pts)',
            if (m('farolillo') != null) '🏮 ${tr('Farolillo rojo')}: ${m('farolillo')!['nombre']} (${m('farolillo')!['nota']})',
          ];
          if (filas.isEmpty) return const <Widget>[];
          return <Widget>[
            const SizedBox(height: 12),
            for (final f in filas)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(f, textAlign: TextAlign.center, style: blanco.copyWith(fontSize: 13)),
              ),
          ];
        }(),
      ]);
    } else if (equipos.isNotEmpty) {
      final claves = equipos.keys.toList()..sort();
      contenido = Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final k in claves)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Column(children: [
                _Equipo(_eq(k).nombre, _color(_eq(k)), alinear: TextAlign.center),
                const SizedBox(height: 6),
                for (final n in (equipos[k] as List))
                  Text('$n', textAlign: TextAlign.center, style: blanco.copyWith(fontSize: 14, height: 1.5)),
              ]),
            ),
          ),
      ]);
    } else {
      final faltan = plazas - confirmados.length;
      contenido = Column(children: [
        Text('${confirmados.length}/$plazas', style: blanco.copyWith(fontSize: 44, fontWeight: FontWeight.w800)),
        Tx('confirmados', style: blanco.copyWith(fontSize: 14)),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final n in confirmados)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
                child: Text(n, style: blanco.copyWith(fontSize: 13)),
              ),
          ],
        ),
        if (faltan > 0) ...[
          const SizedBox(height: 14),
          Text(faltan == 1 ? '¡Falta 1!' : '¡Faltan $faltan!',
              style: const TextStyle(color: _oro, fontSize: 22, fontWeight: FontWeight.w800)),
        ],
      ]);
    }

    final cap = DateFormat("EEEE d MMM · HH:mm", idiomaActual).format(fecha);
    // Con color propio, la tarjeta lleva el de la liga (oscurecido para que el texto se lea)
    final base = liga.colorPropio == null ? _verde : Color.lerp(liga.colorPropio, Colors.black, 0.35)!;
    return Container(
      width: 360,
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
      decoration: BoxDecoration(
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [base, _verdeOscuro]),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          if (liga.logoUrl != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.network(liga.logoUrl!, width: 26, height: 26, fit: BoxFit.cover,
                  errorBuilder: (_, __, ___) => const Text('⚽', style: TextStyle(fontSize: 18))),
            )
          else
            const Text('⚽', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 8),
          Expanded(
            child: Text('${r['liga']}', overflow: TextOverflow.ellipsis,
                style: blanco.copyWith(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: Text('${cap[0].toUpperCase()}${cap.substring(1)}${r['campo'] == null ? '' : ' · ${r['campo']}'}',
              style: blanco.copyWith(fontSize: 12, color: _crema.withValues(alpha: 0.75))),
        ),
        const SizedBox(height: 18),
        contenido,
        const SizedBox(height: 18),
        Tx('Pachanga Fantasy', style: TextStyle(color: _oro.withValues(alpha: 0.9), fontSize: 11, letterSpacing: 2)),
      ]),
    );
  }
}

class _Equipo extends StatelessWidget {
  const _Equipo(this.nombre, this.color, {this.alinear = TextAlign.left});
  final String nombre;
  final Color color;
  final TextAlign alinear;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisAlignment: switch (alinear) {
          TextAlign.right => MainAxisAlignment.end,
          TextAlign.center => MainAxisAlignment.center,
          _ => MainAxisAlignment.start,
        },
        children: [
          Container(width: 12, height: 12, decoration: BoxDecoration(color: color, shape: BoxShape.circle,
              border: Border.all(color: Colors.white54))),
          const SizedBox(width: 6),
          Flexible(
            child: Text(nombre.toUpperCase(), overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Color(0xFFF4F1E8), fontWeight: FontWeight.w700, fontSize: 13, letterSpacing: 1)),
          ),
        ],
      );
}
