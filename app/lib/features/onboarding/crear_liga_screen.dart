import 'package:flutter/material.dart';
import '../liga/ubicacion_campo.dart';
import '../../core/ui.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'package:share_plus/share_plus.dart';

import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../data/repos/partidos_repo.dart';
import '../../core/utils.dart';
import '../../core/deportes.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';

/// Alta de liga o edición de la liga activa ([editar]).
class CrearLigaScreen extends ConsumerStatefulWidget {
  const CrearLigaScreen({super.key, this.editar = false});
  final bool editar;

  @override
  ConsumerState<CrearLigaScreen> createState() => _CrearLigaScreenState();
}

class _CrearLigaScreenState extends ConsumerState<CrearLigaScreen> {
  final _form = GlobalKey<FormState>();
  final _nombre = TextEditingController();
  final _descripcion = TextEditingController();
  final _ciudad = TextEditingController();
  final _campo = TextEditingController();
  final _maps = TextEditingController();
  double? _lat, _lon; // 0071: ubicación del campo (para el tiempo)
  final _precio = TextEditingController();
  int _jugadoresPorEquipo = 5;
  int _numEquipos = 2;
  bool _publica = false;
  bool _requiereAprobacion = true;
  bool _guardando = false;
  Liga? _original;

  @override
  void initState() {
    super.initState();
    if (widget.editar) {
      final l = ref.read(ligaActualProvider)?.liga;
      if (l != null) {
        _original = l;
        _nombre.text = l.nombre;
        _descripcion.text = l.descripcion ?? '';
        _ciudad.text = l.ciudad ?? '';
        _campo.text = l.campoNombre ?? '';
        _maps.text = l.campoMapsUrl ?? '';
        _lat = l.campoLat;
        _lon = l.campoLon;
        _precio.text = (l.precioEstimado == null ? null : decimal(l.precioEstimado!, 2)) ?? '';
        _jugadoresPorEquipo = l.jugadoresPorEquipo;
        _numEquipos = l.numEquipos;
        _publica = l.publica;
        _requiereAprobacion = l.requiereAprobacion;
      }
    }
  }

  @override
  void dispose() {
    for (final c in [_nombre, _descripcion, _ciudad, _campo, _maps, _precio]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _nulo(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  Map<String, dynamic> _datos() => {
        'nombre': _nombre.text.trim(),
        'descripcion': _nulo(_descripcion),
        'ciudad': _nulo(_ciudad),
        'campo_nombre': _nulo(_campo),
        'campo_maps_url': _nulo(_maps),
        if (_lat != null) 'campo_lat': _lat,
        if (_lon != null) 'campo_lon': _lon,
        'precio_estimado': double.tryParse(_precio.text.replaceAll(',', '.')),
        'jugadores_por_equipo': _jugadoresPorEquipo,
        'num_equipos': _numEquipos,
        'visibilidad': _publica ? 'publica' : 'privada',
        'requiere_aprobacion': _requiereAprobacion,
      };

  Future<void> _guardar() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      if (widget.editar && _original != null) {
        await LigasRepo.actualizarLiga(_original!.id, _datos());
      } else {
        final id = await LigasRepo.crearLiga(_datos());
        await ref.read(ligaActivaIdProvider.notifier).elegir(id);
      }
      refrescarLigas(ref);
      // Liga nueva: asistente de modalidad, reglas y fijos. Edición: de vuelta a la app.
      if (mounted) context.go(widget.editar ? '/partidos' : '/liga/asistente');
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.editar) return const _NuevaLiga();
    final plazas = _jugadoresPorEquipo * _numEquipos;
    return Scaffold(
      bottomNavigationBar: BarraGuardar(onGuardar: _guardando ? null : _guardar, guardando: _guardando, texto: 'Guardar cambios'),
      appBar: AppBar(title: Tx(widget.editar ? 'Editar liga' : 'Nueva liga')),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(
            controller: _nombre,
            decoration:  InputDecoration(labelText: tr('Nombre de la liga')),
            textCapitalization: TextCapitalization.sentences,
            validator: (v) => (v == null || v.trim().length < 3) ? tr('Mínimo 3 caracteres') : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _descripcion,
            decoration:  InputDecoration(labelText: tr('Descripción (opcional)')),
            maxLines: 2,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _ciudad,
            textCapitalization: TextCapitalization.words,
            decoration: InputDecoration(
                labelText: tr('Ciudad'), helperText: _publica ? tr('Así os encuentra la gente en «Buscar»') : null),
            validator: (v) => _publica && (v == null || v.trim().length < 2)
                ? tr('Una liga pública necesita su ciudad: se busca por ciudad')
                : null,
          ),
          const SizedBox(height: 24),
          Tx('Campo', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextFormField(controller: _campo, decoration:  InputDecoration(labelText: tr('Nombre del campo'))),
          const SizedBox(height: 12),
          TextFormField(
            controller: _maps,
            keyboardType: TextInputType.url,
            decoration: InputDecoration(
              labelText: tr('Enlace de Google Maps'),
              helperText: tr('En Maps: Compartir → Copiar enlace'),
              suffixIcon: IconButton(
                tooltip: tr('Abrir en Maps'),
                icon: const Icon(Icons.map_outlined),
                onPressed: () => abrirUrl(context, _nulo(_maps)),
              ),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return null;
              return esEnlaceMaps(v) || v.trim().startsWith('http') ? null : tr('No parece un enlace de mapas');
            },
          ),
          const SizedBox(height: 8),
          // 0071: desde el móvil: pegar el enlace de «Compartir» de Maps o buscar por nombre → ciudad y coordenadas
          UbicacionCampo(
            maps: _maps,
            campo: _campo,
            ciudad: _ciudad,
            lat: _lat,
            lon: _lon,
            alCambiar: (la, lo) => setState(() {
              _lat = la;
              _lon = lo;
            }),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: _precio,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration:  InputDecoration(labelText: tr('Precio estimado por jugador y partido'), suffixText: '€'),
            validator: (v) {
              if (v == null || v.trim().isEmpty) return null;
              final d = double.tryParse(v.replaceAll(',', '.'));
              return (d == null || d < 0) ? tr('Importe no válido') : null;
            },
          ),
          const SizedBox(height: 24),
          Tx('Formato', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          Text(trf('Jugadores por equipo: {n}', {'n': _jugadoresPorEquipo})),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var n = 3; n <= 11; n++)
              ChoiceChip(
                label: Text('F$n'),
                selected: _jugadoresPorEquipo == n,
                onSelected: (_) => setState(() => _jugadoresPorEquipo = n),
              ),
          ]),
          const SizedBox(height: 16),
          const Tx('Número de equipos'),
          const SizedBox(height: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 3, label: Text('3')),
              ButtonSegment(value: 4, label: Text('4')),
            ],
            selected: {_numEquipos},
            onSelectionChanged: (s) => setState(() => _numEquipos = s.first),
          ),
          const SizedBox(height: 8),
          Text(trf('Plazas por partido: {n}', {'n': plazas}), style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 24),
          Tx('Reglas', style: Theme.of(context).textTheme.titleMedium),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Tx('Liga pública'),
            subtitle: const Tx('Aparece en el buscador'),
            value: _publica,
            onChanged: (v) => setState(() => _publica = v),
          ),
          if (_publica)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Tx('Aprobar a quien llegue del buscador'),
              value: _requiereAprobacion,
              onChanged: (v) => setState(() => _requiereAprobacion = v),
            ),
        ]),
      ),
    );
  }
}


/// Alta de liga: modo (básico · medio · avanzado) · nombre y formato · [opciones, solo avanzado] ·
/// cuándo y dónde · invitar. Todo lo demás, por defecto (se cambia luego en Ajustes de la liga).
class _NuevaLiga extends ConsumerStatefulWidget {
  const _NuevaLiga();

  @override
  ConsumerState<_NuevaLiga> createState() => _NuevaLigaState();
}

class _NuevaLigaState extends ConsumerState<_NuevaLiga> {
  int _paso = 0;
  // 0100: deporte (la clave de la cuadrícula: el fútbol sala es fútbol con formato «sala») y su formato
  String _claveDeporte = 'futbol', _deporte = 'futbol';
  String? _formatoDeporte = 'f7';
  String _nivel = 'medio';
  final _nombre = TextEditingController();
  final _campo = TextEditingController();
  final _ciudad = TextEditingController();
  final _precio = TextEditingController();
  int _jugadores = 7;
  final _dias = <int>{1};
  TimeOfDay _hora = const TimeOfDay(hour: 21, minute: 0);
  bool _programar = true;
  bool _trabajando = false;
  String? _codigo;

  // Opciones del modo avanzado (parten de los valores del nivel)
  bool _fantasy = true, _postDetallado = true, _xg = true, _cesiones = false, _publica = false;
  String _modoEquipos = 'admin';
  int _capitanes = 1;
  // 0063: tipo de mercado y ajustes avanzados (opcionales) del Fantasy
  String _mercado = 'mercado';
  final _valorBase = TextEditingController(text: '50');
  final _comision = TextEditingController(text: '5');

  static const _formatos = <(int, String, String, String)>[
    (5, 'Fútbol sala', '5 contra 5', 'sala'),
    (7, 'Fútbol 7', '7 contra 7', 'f7'),
    (8, 'Fútbol 8', '8 contra 8', 'f8'),
    (11, 'Fútbol 11', '11 contra 11', 'f11'),
    (3, 'Fútbol 3', '3 contra 3', 'f3'),
  ];

  List<String> get _pasos =>
      // Básico y medio: 3 pasos. El avanzado añade sus opciones y el tipo de mercado.
      ['deporte', 'modo', 'liga', if (_nivel == 'avanzado') 'opciones', if (_nivel == 'avanzado' && _fantasy) 'mercado', 'cuando', 'fin'];
  String get _actual => _pasos[_paso];

  @override
  void dispose() {
    for (final c in [_nombre, _campo, _ciudad, _precio, _valorBase, _comision]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _aplicarNivel(_nivel); // valores del modo recomendado
  }

  String get _horaTexto => '${_hora.hour.toString().padLeft(2, '0')}:${_hora.minute.toString().padLeft(2, '0')}';

  void _elegirNivel(String n) => setState(() => _aplicarNivel(n));

  void _aplicarNivel(String n) {
    final a = ajustesNivel(n);
    _nivel = n;
    // 0096: toda liga nueva empieza sin Fantasy (se activa en las opciones o luego en Ajustes)
    _fantasy = false;
    _postDetallado = a['valoracion_avanzada'] as bool;
    _xg = a['prediccion_activa'] as bool;
    _cesiones = a['cesiones_activas'] as bool;
    _modoEquipos = a['modo_equipos'] as String;
    _mercado = (a['modo_inicio'] as String?) ?? 'mercado';
  }

  Future<void> _crear() async {
    setState(() => _trabajando = true);
    final precio = double.tryParse(_precio.text.trim().replaceAll(',', '.'));
    final avanzado = _nivel == 'avanzado';
    final ok = await ejecutar(context, () async {
      final id = await LigasRepo.crearLiga({
        'nombre': _nombre.text.trim(),
        'campo_nombre': _campo.text.trim().isEmpty ? null : _campo.text.trim(),
        'ciudad': _ciudad.text.trim().isEmpty ? null : _ciudad.text.trim(),
        'precio_estimado': precio,
        'jugadores_por_equipo': _jugadores,
        'num_equipos': 2,
        'visibilidad': avanzado && _publica ? 'publica' : 'privada',
        'requiere_aprobacion': true,
      });
      // Nivel elegido y lo que activa (en avanzado, lo que se haya marcado)
      await LigasRepo.actualizarLiga(id, <String, dynamic>{
        ...ajustesNivel(_nivel, avanzado
            ? {
                'fantasy_activo': _fantasy,
                'valoracion_avanzada': _postDetallado,
                'prediccion_activa': _xg,
                'cesiones_activas': _fantasy && _cesiones,
                'modo_equipos': _modoEquipos,
                'capitanes_por_equipo': _capitanes,
              }
            : {'fantasy_activo': _fantasy, 'cesiones_activas': false}),
        if (_deporte == 'futbol') 'modalidad': _formatos.firstWhere((f) => f.$1 == _jugadores).$4,
        if (_deporte != 'futbol') 'deporte': _deporte,
        if (_deporte != 'futbol' && _formatoDeporte != null) 'reglas_deporte': {'formato': _formatoDeporte},
        if (_fantasy) 'modo_inicio': _mercado,
        if (_fantasy && double.tryParse(_valorBase.text.replaceAll(',', '.')) != null)
          'valor_base': double.parse(_valorBase.text.replaceAll(',', '.')).clamp(5, 500),
        if (_fantasy && double.tryParse(_comision.text.replaceAll(',', '.')) != null)
          'comision_venta': (double.parse(_comision.text.replaceAll(',', '.')) / 100).clamp(0, 0.5),
      }..removeWhere((k, _) => k.startsWith('porra_')));
      // La porra aparte: si alguien no pudiera tenerla (p. ej. menores), la liga se crea igual
      final porra = {for (final e in ajustesNivel(_nivel).entries) if (e.key.startsWith('porra_')) e.key: e.value};
      if (hayPorra && _fantasy && porra.isNotEmpty) {
        try {
          await LigasRepo.actualizarLiga(id, porra);
        } catch (_) {}
      }
      await ref.read(ligaActivaIdProvider.notifier).elegir(id);
      // Quien crea la liga juega: queda como fijo
      final yo = await sb.from('miembros').select('id').eq('liga_id', id).eq('perfil_id', uidActual!).maybeSingle();
      if (yo != null) {
        try {
          await LigasRepo.cambiarRango(yo['id'] as String, RangoMiembro.fijo);
        } catch (_) {}
      }
      if (_programar && _dias.isNotEmpty) {
        final hoy = DateTime.now();
        await PartidosRepo.programarTemporada(
          id,
          desde: DateTime(hoy.year, hoy.month, hoy.day),
          hasta: DateTime(hoy.month > 6 ? hoy.year + 1 : hoy.year, 6, 30),
          diasSemana: _dias.toList()..sort(),
          hora: _horaTexto,
          horaFija: true,
          coste: precio == null ? 0 : precio * _jugadores * 2,
        );
      }
      final l = await sb.from('ligas').select('codigo_invitacion').eq('id', id).single();
      _codigo = l['codigo_invitacion'] as String?;
    });
    if (!mounted) return;
    setState(() => _trabajando = false);
    if (ok) {
      refrescarLigas(ref);
      setState(() => _paso = _pasos.length - 1);
    }
  }

  void _compartir() => Share.share(trf(
      '⚽ Únete a «{liga}» en Pachanga Fantasy.\nEntra en {web} (o en la app) y usa el código *{codigo}*.',
      {'liga': _nombre.text.trim(), 'web': Env.webApp, 'codigo': _codigo ?? ''}));

  Widget _interruptor(String titulo, String sub, bool v, ValueChanged<bool> f) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(tr(titulo)),
        subtitle: Text(tr(sub)),
        value: v,
        onChanged: (x) => setState(() => f(x)),
      );

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    final (titulo, cuerpo) = switch (_actual) {
      'deporte' => (
          '¿A qué jugáis?',
          ListView(padding: const EdgeInsets.all(16), children: [
            CuadriculaDeportes(
              elegida: _claveDeporte,
              onElegir: (o) => setState(() {
                _claveDeporte = o.clave;
                _deporte = o.deporte;
                final d = ref.read(deportesProvider).valueOrNull?.where((x) => x.id == o.deporte).firstOrNull;
                final f = d?.formatos.where((x) => x.id == o.formato).firstOrNull ?? d?.formatos.firstOrNull;
                _formatoDeporte = f?.id;
                if (f != null) _jugadores = f.jugadores;
              }),
            ),
            const SizedBox(height: 16),
            Builder(builder: (context) {
              final d = ref.watch(deportesProvider).valueOrNull?.where((x) => x.id == _deporte).firstOrNull;
              if (d == null || d.formatos.length < 2) return const SizedBox.shrink();
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Tx('Formato', style: t.titleSmall),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final f in d.formatos)
                    ChoiceChip(
                      label: Text(tr(f.nombre)),
                      selected: (_formatoDeporte ?? d.formatos.first.id) == f.id,
                      onSelected: (_) => setState(() {
                        _formatoDeporte = f.id;
                        _jugadores = f.jugadores;
                        _claveDeporte = _deporte == 'futbol' && f.id == 'sala' ? 'futbol_sala' : _deporte;
                      }),
                    ),
                ]),
              ]);
            }),
          ]),
        ),
      'modo' => (
          '¿Cómo queréis jugar?',
          ListView(padding: const EdgeInsets.all(16), children: [
            Tx('Elige un modo. Lo puedes cambiar cuando quieras en Ajustes.', style: t.bodyMedium),
            const SizedBox(height: 12),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (final (id, icono, _, _) in nivelesLiga)
                Expanded(
                  child: _BotonNivel(
                    icono: icono,
                    nombre: tr(nombreCortoNivel(id)),
                    recomendado: id == 'medio',
                    elegido: _nivel == id,
                    onTap: () => _elegirNivel(id),
                  ),
                ),
            ]),
            const SizedBox(height: 16),
            QueIncluyeNivel(nivel: _nivel),
          ]),
        ),
      'liga' => (
          'Tu liga',
          ListView(padding: const EdgeInsets.all(16), children: [
            TextField(
              controller: _nombre,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: tr('Nombre de la liga'), hintText: tr('Ej.: Los lunes del barrio')),
              onChanged: (_) => setState(() {}),
            ),
          ]),
        ),
      'opciones' => (
          'Opciones',
          ListView(padding: const EdgeInsets.all(16), children: [
            _interruptor('Fantasy', 'Mercado, plantillas y alineaciones', _fantasy, (v) => _fantasy = v),
            if (_fantasy)
              _interruptor('Cesiones', 'Prestar jugadores entre mánagers', _cesiones, (v) => _cesiones = v),
            _interruptor('Votación detallada', 'Destacados, paradas, penaltis y valoración por aspectos',
                _postDetallado, (v) => _postDetallado = v),
            _interruptor('Pronóstico del partido', 'La app estima goles y probabilidades con los equipos hechos', _xg,
                (v) => _xg = v),
            _interruptor('Liga pública', 'Aparece en el buscador', _publica, (v) => _publica = v),
            if (_publica) ...[
              const SizedBox(height: 4),
              TextField(
                controller: _ciudad,
                textCapitalization: TextCapitalization.words,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: tr('Ciudad'),
                  hintText: tr('Ej.: Barcelona'),
                  helperText: tr('Una liga pública necesita su ciudad: se busca por ciudad'),
                  helperMaxLines: 2,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Tx('¿Quién hace los equipos?', style: t.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'automatico', label: Text(tr('La app'))),
                ButtonSegment(value: 'admin', label: Text(tr('El admin'))),
                ButtonSegment(value: 'capitanes', label: Text(tr('Capitanes'))),
              ],
              selected: {_modoEquipos},
              onSelectionChanged: (x) => setState(() => _modoEquipos = x.first),
            ),
            if (_modoEquipos == 'capitanes') ...[
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: Tx('Capitanes por equipo', style: t.bodyMedium)),
                SegmentedButton<int>(
                  segments: const [ButtonSegment(value: 1, label: Text('1')), ButtonSegment(value: 2, label: Text('2'))],
                  selected: {_capitanes},
                  onSelectionChanged: (x) => setState(() => _capitanes = x.first),
                ),
              ]),
            ],
          ]),
        ),
      'mercado' => (
          '¿Cómo se fichan los jugadores?',
          ListView(padding: const EdgeInsets.all(16), children: [
            Tx('En el Fantasy cada uno es mánager de un equipo con jugadores de la liga. Elige cómo se consiguen:',
                style: t.bodyMedium),
            const SizedBox(height: 12),
            for (final (id, icono, nombre, desc) in tiposMercado)
              Card(
                color: _mercado == id ? cs.primaryContainer : null,
                child: ListTile(
                  leading: Icon(icono, color: _mercado == id ? cs.primary : null),
                  title: Text(tr(nombre), style: t.titleMedium),
                  subtitle: Text(tr(desc)),
                  trailing: Icon(_mercado == id ? Icons.radio_button_checked : Icons.radio_button_off,
                      color: _mercado == id ? cs.primary : null),
                  onTap: () => setState(() => _mercado = id),
                ),
              ),
            const SizedBox(height: 8),
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              leading: const Icon(Icons.tune),
              title: const Tx('Ajustes avanzados (opcional)'),
              subtitle: const Tx('No hace falta tocarlos para empezar'),
              children: [
                TextField(
                  controller: _valorBase,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: tr('Precio base de cada jugador'), suffixText: 'M', helperText: tr('Por defecto, 50 M')),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _comision,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                      labelText: tr('Comisión al vender'), suffixText: '%', helperText: tr('Por defecto, 5 %')),
                ),
                const SizedBox(height: 8),
                Tx('El resto (copias, cláusulas, subastas, puntos por acción…) está en Fantasy › Ajustes.', style: t.bodySmall),
                const SizedBox(height: 8),
              ],
            ),
          ]),
        ),
      'cuando' => (
          '¿Cuándo jugáis?',
          ListView(padding: const EdgeInsets.all(16), children: [
            Tx('Día de partido', style: t.titleMedium),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (var d = 1; d <= 7; d++)
                FilterChip(
                  label: Text(nombresDiasCortos[d - 1]),
                  selected: _dias.contains(d),
                  onSelected: (v) => setState(() => v ? _dias.add(d) : _dias.remove(d)),
                ),
            ]),
            const SizedBox(height: 8),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule),
              title: Text(trf('Hora: {h}', {'h': _horaTexto})),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final r = await showTimePicker(context: context, initialTime: _hora);
                if (r != null) setState(() => _hora = r);
              },
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _campo,
              decoration: InputDecoration(labelText: tr('Campo (opcional)'), prefixIcon: const Icon(Icons.place_outlined)),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _precio,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Precio por jugador (opcional)'), suffixText: '€'),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Tx('Crear ya los partidos de la temporada'),
              subtitle: const Tx('Hasta el 30 de junio. Se pueden cambiar o cancelar uno a uno.'),
              value: _programar,
              onChanged: (v) => setState(() => _programar = v),
            ),
          ]),
        ),
      _ => (
          '¡Liga creada!',
          ListView(padding: const EdgeInsets.all(24), children: [
            Icon(Icons.celebration_outlined, size: 64, color: cs.primary),
            const SizedBox(height: 12),
            Tx('Invita al grupo', style: t.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(trf('Código de la liga: {c}', {'c': _codigo ?? '…'}), style: t.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 20),
            FilledButton.icon(
              onPressed: _compartir,
              icon: const Icon(Icons.share),
              label: const Tx('Compartir por WhatsApp'),
            ),
            const SizedBox(height: 12),
            Tx('Todo lo demás (reglas, fijos, Fantasy…) ya está listo con valores por defecto. '
                'Lo puedes cambiar cuando quieras en Liga › Ajustes.',
                style: t.bodySmall, textAlign: TextAlign.center),
          ]),
        ),
    };

    final puedeSeguir = switch (_actual) {
      'liga' => _nombre.text.trim().length >= 3,
      'opciones' => !_publica || _ciudad.text.trim().length >= 2,
      'cuando' => _dias.isNotEmpty || !_programar,
      _ => true,
    };
    final fin = _actual == 'fin';

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(titulo)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(value: (_paso + 1) / _pasos.length),
        ),
      ),
      body: cuerpo,
      bottomNavigationBar: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(children: [
                  if (!fin && _paso > 0) TextButton(onPressed: () => setState(() => _paso--), child: const Tx('Atrás')),
                  const Spacer(),
                  FilledButton(
                    onPressed: _trabajando || !puedeSeguir
                        ? null
                        : fin
                            ? () => context.go('/partidos')
                            : _actual == 'cuando'
                                ? _crear
                                : () => setState(() => _paso++),
                    child: Text(tr(fin ? 'Ir a mi liga' : _actual == 'cuando' ? 'Crear liga' : 'Siguiente')),
                  ),
                ]),
              ),
            ),
    );
  }
}

/// Botón de un modo (Básico · Medio · Avanzado), en fila de tres.
class _BotonNivel extends StatelessWidget {
  const _BotonNivel({
    required this.icono,
    required this.nombre,
    required this.recomendado,
    required this.elegido,
    required this.onTap,
  });
  final IconData icono;
  final String nombre;
  final bool recomendado, elegido;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Material(
        color: elegido ? cs.primaryContainer : cs.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: elegido ? cs.primary : cs.outlineVariant, width: elegido ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Column(children: [
              Icon(icono, size: 30, color: elegido ? cs.primary : cs.onSurfaceVariant),
              const SizedBox(height: 6),
              Text(nombre,
                  textAlign: TextAlign.center,
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: elegido ? cs.onPrimaryContainer : null)),
              const SizedBox(height: 4),
              SizedBox(
                height: 18,
                child: recomendado
                    ? Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(20)),
                        child: Text(tr('Recomendado'), style: t.labelSmall?.copyWith(color: cs.onPrimary)),
                      )
                    : null,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Qué incluye el modo elegido: lo que sí, con ✓; lo que no, tachado y en gris.
class QueIncluyeNivel extends StatelessWidget {
  const QueIncluyeNivel({super.key, required this.nivel});
  final String nivel;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final (_, _, nombre, desc) = nivelesLiga.firstWhere((n) => n.$1 == nivel, orElse: () => nivelesLiga[1]);
    bool incluye((IconData, String, bool, bool, bool) f) => switch (nivel) {
          'basico' => f.$3,
          'avanzado' => f.$5,
          _ => f.$4,
        };
    return Card(
      margin: EdgeInsets.zero,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 200),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(tr(nombre), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(tr(desc), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 10),
            for (final f in funcionesNivel)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Icon(incluye(f) ? Icons.check_circle : Icons.remove_circle_outline,
                      size: 20, color: incluye(f) ? const Color(0xFF2E7D32) : cs.outline),
                  const SizedBox(width: 10),
                  Icon(f.$1, size: 18, color: incluye(f) ? cs.onSurface : cs.outline),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(f.$2),
                      style: t.bodyMedium?.copyWith(
                        color: incluye(f) ? null : cs.outline,
                        decoration: incluye(f) ? null : TextDecoration.lineThrough,
                      ),
                    ),
                  ),
                ]),
              ),
          ]),
        ),
      ),
    );
  }
}
