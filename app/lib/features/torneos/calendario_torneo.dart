import 'package:flutter/material.dart';

import '../../core/calendario.dart';
import '../../core/idioma.dart';
import '../../core/tabla_clasificacion.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';

String nombreRonda(int r) => switch (r) {
      0 => 'Partido por el 3.er puesto',
      2 => 'Final',
      4 => 'Semifinales',
      8 => 'Cuartos de final',
      16 => 'Octavos de final',
      _ => 'Dieciseisavos de final',
    };

/// «2 · 1», con los penaltis si los hubo.
String marcador(Map<String, dynamic> p) {
  if (p['goles_local'] == null) return tr('vs');
  final base = '${p['goles_local']} · ${p['goles_visitante']}';
  return p['penaltis_local'] == null ? base : '$base\n(${p['penaltis_local']}-${p['penaltis_visitante']} ${tr('pen.')})';
}

DateTime? _fecha(Map<String, dynamic> p) => p['fecha_hora'] == null ? null : DateTime.parse(p['fecha_hora'] as String).toLocal();

/// «Jornada 3» · «Promoción» · «Semifinales»
String fasePartidoTorneo(Map<String, dynamic> p) => switch (p['fase']) {
      'playoff' => tr(nombreRonda((p['ronda'] as num?)?.toInt() ?? 0)),
      'promocion' => tr('Promoción'),
      _ => trf('Jornada {n}', {'n': p['jornada']}),
    };

/// Un partido: local, marcador (o la hora) y visitante; debajo, el día y el campo.
class FilaPartidoTorneo extends StatelessWidget {
  const FilaPartidoTorneo(
      {super.key, required this.partido, required this.nombres, this.mios = const {}, this.onTap, this.conFase = false, this.idaVuelta = false, this.resaltar = true});
  final Map<String, dynamic> partido;
  final Map<Object?, String> nombres;
  final Set<Object?> mios;
  final VoidCallback? onTap;
  final bool conFase, idaVuelta, resaltar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final p = partido;
    final jugado = p['goles_local'] != null;
    final f = _fecha(p);
    final mio = mios.contains(p['local']) || mios.contains(p['visitante']);
    Widget nombre(Object? id, TextAlign al) => Expanded(
          child: Text(nombres[id] ?? '—',
              textAlign: al,
              style: t.bodyMedium?.copyWith(fontWeight: mios.contains(id) ? FontWeight.w800 : FontWeight.w600)),
        );
    return InkWell(
      onTap: onTap,
      child: Container(
        color: mio && resaltar ? cs.primary.withValues(alpha: 0.06) : null,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(children: [
          Row(children: [
            nombre(p['local'], TextAlign.right),
            Container(
              constraints: const BoxConstraints(minWidth: 72),
              margin: const EdgeInsets.symmetric(horizontal: 10),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 6),
              decoration: BoxDecoration(
                  color: jugado ? cs.primary : cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(10)),
              child: Text(jugado || f == null ? marcador(p) : horaCorta(f),
                  textAlign: TextAlign.center,
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: jugado ? cs.onPrimary : cs.onSurface)),
            ),
            nombre(p['visitante'], TextAlign.left),
          ]),
          const SizedBox(height: 4),
          Text(
            [
              if (conFase) fasePartidoTorneo(p),
              if (p['vuelta'] == true) tr('Vuelta') else if (idaVuelta && p['fase'] == 'playoff' && ((p['ronda'] as num?) ?? 0) > 2) tr('Ida'),
              if (f != null) (jugado ? fechaHora(f) : fechaCorta(f)) else tr('Sin fecha'),
              if (p['campo'] != null) p['campo'] as String,
            ].join(' · '),
            textAlign: TextAlign.center,
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ]),
      ),
    );
  }
}

Widget _tarjeta(List<Widget> filas) => Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        for (final (i, f) in filas.indexed) ...[if (i > 0) const Divider(height: 1), f],
      ]),
    );

/// 0130: el calendario de un torneo, jornada a jornada (con todos los partidos) o solo el de un equipo.
/// El mismo dentro de la app y en el enlace público.
class CalendarioTorneo extends StatefulWidget {
  const CalendarioTorneo({
    super.key,
    required this.torneo,
    required this.partidos,
    required this.equipos,
    this.mios = const {},
    this.divisiones = const [],
    this.exentos = const [],
    this.onPartido,
  });
  final String torneo;
  final List<Map<String, dynamic>> partidos, equipos, divisiones, exentos;
  final Set<Object?> mios;
  final ValueChanged<Map<String, dynamic>>? onPartido;

  @override
  State<CalendarioTorneo> createState() => _CalendarioTorneoState();
}

class _CalendarioTorneoState extends State<CalendarioTorneo> {
  bool _porEquipo = false;
  String? _div, _equipo;
  int? _paso;

  Map<Object?, String> get _nombres => {for (final e in widget.equipos) e['id']: e['nombre'] as String};
  List<Map<String, dynamic>> get _inscritos =>
      [for (final e in widget.equipos) if (e['estado'] == null || e['estado'] == 'inscrito') e]
        ..sort((a, b) => compararNombres(a['nombre'] as String, b['nombre'] as String));

  /// Las jornadas de la división y, después, la promoción y cada ronda del cuadro.
  List<({String titulo, String corto, bool liga, List<Map<String, dynamic>> partidos})> _pasos(String? div) {
    final j = <int, List<Map<String, dynamic>>>{}, r = <int, List<Map<String, dynamic>>>{};
    final promo = <Map<String, dynamic>>[];
    for (final p in widget.partidos) {
      if (p['fase'] == 'playoff') {
        r.putIfAbsent((p['ronda'] as num).toInt(), () => []).add(p);
      } else if (p['fase'] == 'promocion') {
        promo.add(p);
      } else if (div == null || p['division_id'] == div) {
        j.putIfAbsent((p['jornada'] as num).toInt(), () => []).add(p);
      }
    }
    int llave(Map<String, dynamic> p) =>
        ((p['ronda'] as num?)?.toInt() ?? 0) * 1000 + ((p['llave'] as num?)?.toInt() ?? 0) * 2 + (p['vuelta'] == true ? 1 : 0);
    int porFecha(Map<String, dynamic> a, Map<String, dynamic> b) =>
        (a['fecha_hora'] as String? ?? '9').compareTo(b['fecha_hora'] as String? ?? '9');
    return [
      for (final n in j.keys.toList()..sort())
        (titulo: trf('Jornada {n}', {'n': n}), corto: '$n', liga: true, partidos: j[n]!..sort(porFecha)),
      if (promo.isNotEmpty)
        (titulo: tr('Promoción'), corto: tr('Promoción'), liga: false, partidos: promo..sort((a, b) => llave(a).compareTo(llave(b)))),
      for (final n in r.keys.toList()..sort((a, b) => (b == 0 ? 3 : b).compareTo(a == 0 ? 3 : a)))
        (titulo: tr(nombreRonda(n)), corto: tr(nombreRonda(n)), liga: false, partidos: r[n]!..sort((a, b) => llave(a).compareTo(llave(b)))),
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (widget.partidos.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SegmentedButton<bool>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: false, label: Text(tr('Por jornadas'))),
            ButtonSegment(value: true, label: Text(tr(widget.mios.isNotEmpty ? 'Mi equipo' : 'Un equipo'))),
          ],
          selected: {_porEquipo},
          onSelectionChanged: (s) => setState(() => _porEquipo = s.first),
        ),
        const SizedBox(height: 12),
        if (_porEquipo) ..._vistaEquipo() else ..._vistaJornada(),
      ]),
    );
  }

  List<Widget> _vistaJornada() {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final conLiga = widget.partidos.any((p) => p['fase'] == null || p['fase'] == 'liga');
    final divs = widget.divisiones;
    // De entrada, la división de mi equipo
    final miDiv = widget.equipos.where((e) => widget.mios.contains(e['id'])).firstOrNull?['division_id'];
    final div = divs.length < 2
        ? null
        : (divs.where((d) => d['id'] == (_div ?? miDiv)).firstOrNull ?? divs.first)['id'] as String;
    final pasos = _pasos(div);
    if (pasos.isEmpty) return const [];
    final pendiente = pasos.indexWhere((x) => x.partidos.any((p) => p['goles_local'] == null));
    final actual = pendiente < 0 ? pasos.length - 1 : pendiente;
    final i = (_paso ?? actual).clamp(0, pasos.length - 1);
    final x = pasos[i];
    final fechas = [for (final p in x.partidos) if (_fecha(p) != null) _fecha(p)!]..sort();
    final juegan = {for (final p in x.partidos) ...[p['local'], p['visitante']]};
    final descansan = !x.liga
        ? const <String>[]
        : [for (final e in _inscritos) if ((div == null || e['division_id'] == div) && !juegan.contains(e['id'])) e['nombre'] as String];
    final exentos = x.liga || x.partidos.first['fase'] != 'playoff'
        ? const <String>[]
        : [
            for (final e in widget.exentos)
              if (e['ronda'] == x.partidos.first['ronda']) _nombres[e['equipo']] ?? ''
          ];
    Widget flecha(IconData ic, String texto, int a) => IconButton.outlined(
        tooltip: tr(texto), icon: Icon(ic), onPressed: a < 0 || a >= pasos.length ? null : () => setState(() => _paso = a));

    return [
      if (divs.length > 1 && conLiga)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (final d in divs)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(d['nombre'] as String),
                    selected: div == d['id'],
                    onSelected: (_) => setState(() {
                      _div = d['id'] as String;
                      _paso = null;
                    }),
                  ),
                ),
            ]),
          ),
        ),
      Row(children: [
        flecha(Icons.chevron_left, 'Anterior', i - 1),
        Expanded(
          child: Column(children: [
            Text(x.titulo, textAlign: TextAlign.center, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            Text(
              [
                if (fechas.isNotEmpty)
                  DateUtils.isSameDay(fechas.first, fechas.last)
                      ? fechaCorta(fechas.first)
                      : '${fechaCorta(fechas.first)} – ${fechaCorta(fechas.last)}'
                else
                  tr('Sin fecha'),
                if (pendiente == i) tr('la próxima') else if (x.partidos.every((p) => p['goles_local'] != null)) tr('jugada'),
              ].join(' · '),
              textAlign: TextAlign.center,
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ]),
        ),
        flecha(Icons.chevron_right, 'Siguiente', i + 1),
      ]),
      const SizedBox(height: 10),
      _tarjeta([
        for (final p in x.partidos)
          FilaPartidoTorneo(
            partido: p,
            nombres: _nombres,
            mios: widget.mios,
            idaVuelta: x.partidos.any((q) => q['vuelta'] == true),
            onTap: widget.onPartido == null ? null : () => widget.onPartido!(p),
          ),
      ]),
      if (descansan.isNotEmpty || exentos.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
          child: Text(
              exentos.isNotEmpty
                  ? trf('Pasa directo: {e}', {'e': exentos.join(', ')})
                  : trf('Descansa: {e}', {'e': descansan.join(', ')}),
              style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
      if (pasos.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Wrap(alignment: WrapAlignment.center, spacing: 6, runSpacing: 6, children: [
            for (final (k, y) in pasos.indexed)
              Semantics(
                button: true,
                selected: k == i,
                label: y.titulo,
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => setState(() => _paso = k),
                  child: Container(
                    constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    alignment: y.liga ? Alignment.center : null,
                    width: y.liga ? 40 : null,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: k == i ? cs.primary : cs.outlineVariant),
                      color: k == i
                          ? cs.primary
                          : (y.partidos.every((p) => p['goles_local'] != null) ? cs.surfaceContainerHighest : cs.surface),
                    ),
                    child: y.liga
                        ? FittedBox(child: Text(y.corto, style: t.labelLarge?.copyWith(color: k == i ? cs.onPrimary : cs.onSurface)))
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            Text(y.corto, style: t.labelLarge?.copyWith(color: k == i ? cs.onPrimary : cs.onSurface)),
                          ]),
                  ),
                ),
              ),
          ]),
        ),
    ];
  }

  List<Widget> _vistaEquipo() {
    final eqs = _inscritos;
    if (eqs.isEmpty) return const [];
    final id = (eqs.where((e) => e['id'] == _equipo).firstOrNull ?? eqs.where((e) => widget.mios.contains(e['id'])).firstOrNull ?? eqs.first)['id']
        as String;
    return [
      DropdownButtonFormField<String>(
        key: ValueKey(id),
        initialValue: id,
        isExpanded: true,
        decoration: InputDecoration(labelText: tr('Equipo')),
        items: [
          for (final e in eqs)
            DropdownMenuItem(
              value: e['id'] as String,
              child: Row(children: [
                EscudoIniciales(e['nombre'] as String, tamano: 26),
                const SizedBox(width: 10),
                Expanded(child: Text(e['nombre'] as String, overflow: TextOverflow.ellipsis)),
              ]),
            ),
        ],
        onChanged: (v) => setState(() => _equipo = v),
      ),
      PartidosDeEquipo(torneo: widget.torneo, equipo: id, partidos: widget.partidos, nombres: _nombres, onPartido: widget.onPartido),
    ];
  }
}

/// Próximos partidos y resultados de un equipo, con el botón para llevarlos al calendario.
class PartidosDeEquipo extends StatelessWidget {
  const PartidosDeEquipo({super.key, required this.torneo, required this.equipo, required this.partidos, required this.nombres, this.onPartido});
  final String torneo, equipo;
  final List<Map<String, dynamic>> partidos;
  final Map<Object?, String> nombres;
  final ValueChanged<Map<String, dynamic>>? onPartido;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final suyos = [for (final p in partidos) if (p['local'] == equipo || p['visitante'] == equipo) p]
      ..sort((a, b) {
        final c = (a['fecha_hora'] as String? ?? '9').compareTo(b['fecha_hora'] as String? ?? '9');
        return c != 0 ? c : ((a['jornada'] as num?) ?? 0).compareTo((b['jornada'] as num?) ?? 0);
      });
    final prox = [for (final p in suyos) if (p['goles_local'] == null) p];
    final hechos = [for (final p in suyos.reversed) if (p['goles_local'] != null) p];
    final conFecha = [for (final p in prox) if (_fecha(p) != null && _fecha(p)!.isAfter(DateTime.now())) p];
    Widget grupo(List<Map<String, dynamic>> ps) => _tarjeta([
          for (final p in ps)
            FilaPartidoTorneo(
                partido: p, nombres: nombres, mios: {equipo}, conFase: true, resaltar: false, onTap: onPartido == null ? null : () => onPartido!(p)),
        ]);
    Widget titulo(String s) => Padding(
        padding: const EdgeInsets.fromLTRB(8, 18, 8, 8), child: Tx(s, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      titulo('Próximos partidos'),
      if (prox.isEmpty)
        Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Tx('No le quedan partidos en el calendario.', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)))
      else
        grupo(prox),
      if (conFecha.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: BotonPrincipal(
            texto: 'Añadir a mi calendario',
            icono: Icons.event_available_outlined,
            onPressed: () => exportarCitas(context, [
              for (final p in conFecha)
                (
                  id: p['id'] as String,
                  inicio: _fecha(p)!,
                  titulo: '${nombres[p['local']] ?? ''} – ${nombres[p['visitante']] ?? ''}',
                  detalle: '$torneo · ${fasePartidoTorneo(p)}',
                  lugar: p['campo'] as String?,
                ),
            ]),
          ),
        ),
      if (hechos.isNotEmpty) ...[titulo('Ya jugados'), grupo(hechos)],
    ]);
  }
}

/// Al tocar un equipo en la tabla.
void abrirPartidosDeEquipo(BuildContext context,
        {required String torneo,
        required String equipo,
        required List<Map<String, dynamic>> partidos,
        required Map<Object?, String> nombres}) =>
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(nombres[equipo] ?? '')),
        body: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
            children: [PartidosDeEquipo(torneo: torneo, equipo: equipo, partidos: partidos, nombres: nombres)]),
      ),
    ));
