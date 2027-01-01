import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/deportes.dart';
import '../../core/tabla_clasificacion.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';

const nombresDesempate = {
  'directo': 'Enfrentamiento directo',
  'diferencia': 'Diferencia (a favor menos en contra)',
  'goles_favor': 'Más tantos a favor',
  'juego_limpio': 'Juego limpio (tarjetas)',
};

class _Division {
  _Division(String nombre) : ctrl = TextEditingController(text: nombre);
  final TextEditingController ctrl;
  int suben = 0, bajan = 0;
}

/// 0103: nuevo torneo en una pantalla: formato, divisiones y puntos, e inscripción.
class CrearTorneoScreen extends ConsumerStatefulWidget {
  const CrearTorneoScreen({super.key});

  @override
  ConsumerState<CrearTorneoScreen> createState() => _CrearTorneoScreenState();
}

class _CrearTorneoScreenState extends ConsumerState<CrearTorneoScreen> {
  final _nombre = TextEditingController();
  final _cuota = TextEditingController(text: '0');
  String _deporte = 'futbol';
  String _formato = 'liga';
  int _vueltas = 1, _victoria = 3, _empate = 1, _derrota = 0, _min = 8, _max = 14;
  final _desempates = ['directo', 'diferencia', 'goles_favor', 'juego_limpio'];
  final _divisiones = [_Division('Primera')];
  DateTime? _hasta;
  bool _guardando = false, _ajustado = true;

  Future<void> _crear() async {
    if (_nombre.text.trim().length < 3) {
      mostrarError(context, tr('Ponle un nombre al torneo (mínimo 3 letras)'));
      return;
    }
    setState(() => _guardando = true);
    String? id;
    final ok = await ejecutar(context, () async {
      id = await TorneosRepo.crear({
        'nombre': _nombre.text.trim(),
        'deporte': _deporte,
        'vueltas': _vueltas,
        'pts_victoria': _victoria,
        'pts_empate': _empate,
        'pts_derrota': _derrota,
        'desempates': _desempates,
        'pts_ajustado': _deporte == 'voleibol' && _ajustado,
        'cuota_equipo': double.tryParse(_cuota.text.replaceAll(',', '.')) ?? 0,
        'jugadores_min': _min,
        'jugadores_max': _max,
        'inscripcion_hasta': _hasta?.toIso8601String().substring(0, 10),
        'formato': _formato,
        'divisiones': _formato == 'eliminatoria'
            ? [
                {'nombre': tr('Cuadro')}
              ]
            : [
                for (final (i, d) in _divisiones.indexed)
                  {
                    'nombre': d.ctrl.text.trim().isEmpty
                        ? (_formato == 'grupos' ? trf('Grupo {g}', {'g': String.fromCharCode(65 + i)}) : trf('División {n}', {'n': i + 1}))
                        : d.ctrl.text.trim(),
                    'suben': i == 0 || _formato != 'liga' ? 0 : d.suben,
                    'bajan': i == _divisiones.length - 1 || _formato != 'liga' ? 0 : d.bajan,
                  },
              ],
      });
    });
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) Navigator.pop(context, id);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final deportes = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
    return Scaffold(
      appBar: AppBar(title: const Tx('Nuevo torneo')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
        TextField(
          controller: _nombre,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: tr('Nombre'), hintText: tr('Ej.: Copa de Primavera')),
        ),
        DropdownButtonFormField<String>(
          initialValue: _deporte,
          decoration: InputDecoration(labelText: tr('Deporte')),
          items: [
            for (final d in deportes)
              DropdownMenuItem(
                value: d.id,
                child: Row(children: [Icon(d.icono, size: 20), const SizedBox(width: 10), Text(tr(d.nombre))]),
              ),
            if (deportes.isEmpty) DropdownMenuItem(value: 'futbol', child: Text(tr('Fútbol'))),
          ],
          onChanged: (v) => setState(() {
            _deporte = v ?? 'futbol';
            // 0130: los puntos habituales de cada deporte (se pueden cambiar abajo)
            final d = TablaDeporte.de(_deporte);
            _victoria = d.victoria;
            _empate = d.puntosEmpate;
            _derrota = d.derrota;
          }),
        ),
        const Seccion('Formato'),
        for (final (f, titulo, texto, icono) in [
          ('liga', 'Liga', 'Todos contra todos, con divisiones, ascensos y descensos', Icons.table_rows_outlined),
          ('grupos', 'Grupos + eliminatorias', 'Como un Mundial: los mejores de cada grupo pasan al cuadro', Icons.grid_view_outlined),
          ('eliminatoria', 'Eliminatoria', 'Pierdes y fuera, desde el principio', Icons.account_tree_outlined),
        ])
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            color: _formato == f ? cs.primaryContainer : null,
            child: ListTile(
              leading: Icon(icono, color: _formato == f ? cs.onPrimaryContainer : cs.primary),
              title: Text(tr(titulo), style: TextStyle(fontWeight: FontWeight.w700, color: _formato == f ? cs.onPrimaryContainer : null)),
              subtitle: Text(tr(texto), style: TextStyle(color: _formato == f ? cs.onPrimaryContainer : null)),
              trailing: _formato == f ? Icon(Icons.check_circle, color: cs.onPrimaryContainer) : null,
              onTap: () => setState(() {
                _formato = f;
                if (f == 'grupos') {
                  for (final (i, d) in _divisiones.indexed) {
                    d.ctrl.text = trf('Grupo {g}', {'g': String.fromCharCode(65 + i)});
                  }
                  if (_divisiones.length < 2) _divisiones.add(_Division(trf('Grupo {g}', {'g': 'B'})));
                }
              }),
            ),
          ),
        if (_formato != 'eliminatoria') ...[
        const SizedBox(height: 4),
        SegmentedButton<int>(
          segments: [
            ButtonSegment(value: 1, label: Text(tr('Solo ida'))),
            ButtonSegment(value: 2, label: Text(tr('Ida y vuelta'))),
          ],
          selected: {_vueltas},
          onSelectionChanged: (s) => setState(() => _vueltas = s.first),
        ),
        Seccion(_formato == 'grupos' ? 'Grupos' : 'Divisiones'),
        for (final (i, d) in _divisiones.indexed)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 4, 8),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: d.ctrl,
                      decoration: InputDecoration(labelText: trf('División {n}', {'n': i + 1}), border: InputBorder.none),
                    ),
                  ),
                  if (_divisiones.length > 1)
                    IconButton(
                      tooltip: tr('Quitar'),
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() => _divisiones.removeAt(i)),
                    ),
                ]),
                if (i > 0 && _formato == 'liga')
                  _Contador(
                      texto: trf('Suben a {d}', {'d': _divisiones[i - 1].ctrl.text}),
                      valor: d.suben,
                      max: 6,
                      onCambio: (v) => setState(() => d.suben = v)),
                if (i < _divisiones.length - 1 && _formato == 'liga')
                  _Contador(
                      texto: trf('Bajan a {d}', {'d': _divisiones[i + 1].ctrl.text}),
                      valor: d.bajan,
                      max: 6,
                      onCambio: (v) => setState(() => d.bajan = v)),
              ]),
            ),
          ),
        if (_divisiones.length < 6)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              icon: const Icon(Icons.add),
              label: Tx(_formato == 'grupos' ? 'Añadir grupo' : 'Añadir división'),
              onPressed: () => setState(() {
                if (_formato == 'grupos') {
                  _divisiones.add(_Division(trf('Grupo {g}', {'g': String.fromCharCode(65 + _divisiones.length)})));
                  return;
                }
                final nombres = ['Primera', 'Segunda', 'Tercera', 'Cuarta', 'Quinta', 'Sexta'];
                final n = tr(nombres[_divisiones.length]);
                if (_divisiones.length == 1) _divisiones.first.bajan = 2;
                _divisiones.add(_Division(n)..suben = 2);
              }),
            ),
          ),
        const Seccion('Puntos y desempates'),
        _Contador(texto: tr('Por ganar'), valor: _victoria, max: 10, onCambio: (v) => setState(() => _victoria = v)),
        if (TablaDeporte.de(_deporte).empate) _Contador(texto: tr('Por empatar'), valor: _empate, max: 10, onCambio: (v) => setState(() => _empate = v)),
        _Contador(texto: tr('Por perder'), valor: _derrota, max: 10, onCambio: (v) => setState(() => _derrota = v)),
        if (_deporte == 'voleibol')
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Tx('Partidos ajustados (3-2)'),
            subtitle: const Tx('Un punto menos para quien gana y uno más para quien pierde'),
            value: _ajustado,
            onChanged: (v) => setState(() => _ajustado = v),
          ),
        if (TablaDeporte.de(_deporte).porcentaje)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr('En este deporte la tabla se ordena por porcentaje de victorias.'),
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
          ),
        const SizedBox(height: 8),
        Text(tr('Si empatan a puntos (arrastra para ordenar)'), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ReorderableListView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          buildDefaultDragHandles: false,
          onReorder: (a, b) => setState(() {
            if (b > a) b--;
            _desempates.insert(b, _desempates.removeAt(a));
          }),
          children: [
            for (final (i, d) in _desempates.indexed)
              ListTile(
                key: ValueKey(d),
                contentPadding: EdgeInsets.zero,
                leading: CircleAvatar(radius: 14, child: Text('${i + 1}', style: t.labelLarge)),
                title: Text(tr(nombresDesempate[d]!)),
                trailing: ReorderableDragStartListener(index: i, child: const Icon(Icons.drag_handle)),
              ),
          ],
        ),
        ],
        const Seccion('Inscripción'),
        TextField(
          controller: _cuota,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: tr('Cuota por equipo'), suffixText: '€'),
        ),
        const SizedBox(height: 8),
        _Contador(texto: tr('Jugadores por equipo: mínimo'), valor: _min, max: _max, min: 1, onCambio: (v) => setState(() => _min = v)),
        _Contador(texto: tr('Jugadores por equipo: máximo'), valor: _max, max: 60, min: _min, onCambio: (v) => setState(() => _max = v)),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.event_outlined),
          title: const Tx('Inscripción hasta'),
          subtitle: Text(_hasta == null ? tr('Sin fecha límite') : fechaCorta(_hasta!)),
          trailing: _hasta == null
              ? const Icon(Icons.chevron_right)
              : IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _hasta = null)),
          onTap: () async {
            final hoy = DateTime.now();
            final d = await showDatePicker(
                context: context, firstDate: hoy, lastDate: hoy.add(const Duration(days: 365)), initialDate: _hasta ?? hoy.add(const Duration(days: 14)));
            if (d != null) setState(() => _hasta = d);
          },
        ),
      ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: BotonPrincipal(texto: 'Crear torneo', cargando: _guardando, onPressed: _crear),
        ),
      ),
    );
  }
}

class _Contador extends StatelessWidget {
  const _Contador({required this.texto, required this.valor, required this.onCambio, this.min = 0, this.max = 99});
  final String texto;
  final int valor, min, max;
  final ValueChanged<int> onCambio;

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(tr(texto))),
        IconButton(
            tooltip: tr('Menos'), icon: const Icon(Icons.remove_circle_outline), onPressed: valor > min ? () => onCambio(valor - 1) : null),
        SizedBox(width: 32, child: Text('$valor', textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: tr('Más'), icon: const Icon(Icons.add_circle_outline), onPressed: valor < max ? () => onCambio(valor + 1) : null),
      ]);
}
