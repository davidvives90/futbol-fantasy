import 'package:flutter/material.dart';
import '../../core/ui.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';

/// Ajustes del admin (v0.3): orden de la lista de espera, modo de cobro y precio de reservas/invitados.
/// 0076: la misma pantalla en dos: «Convocatoria y equipos» y «Pagos» (precio de la pista y reparto).
class ConvocatoriaCobroScreen extends ConsumerStatefulWidget {
  const ConvocatoriaCobroScreen({super.key, this.seccion = 'convocatoria'});

  /// 'convocatoria' | 'pagos'
  final String seccion;

  @override
  ConsumerState<ConvocatoriaCobroScreen> createState() => _ConvocatoriaCobroScreenState();
}

class _ConvocatoriaCobroScreenState extends ConsumerState<ConvocatoriaCobroScreen> {
  String _ordenEspera = 'prioridad';
  String _modoCobro = 'por_partido';
  bool _precioFijo = true;
  final _precio = TextEditingController(text: '5');
  final _tarifa = TextEditingController(text: '5');
  final _cuota = TextEditingController(text: '20');
  double _redondeo = 0, _multa = 0;
  bool _cargado = false;
  bool _guardando = false;
  String _modo = 'apertura';
  bool _aleatoria = true;
  int _duracion = 60, _horasApertura = 2, _horasReserva = 24, _horasTurno = 24, _horasDecision = 24;
  int? _minimo;
  String _recordatorio = 'mensual';
  String _modoEquipos = 'admin';
  int _capitanes = 1;
  final _bizum = TextEditingController();
  // 0074: precio de la pista
  String _pistaPeriodo = 'partido';
  final _pista = TextEditingController();
  final _luz = TextEditingController();

  bool get _usaTarifaInvitado => const {'invitados_resto', 'cuota_mensual', 'factura_mensual'}.contains(_modoCobro);

  @override
  void dispose() {
    _precio.dispose();
    _tarifa.dispose();
    _cuota.dispose();
    _bizum.dispose();
    _pista.dispose();
    _luz.dispose();
    super.dispose();
  }

  Future<void> _guardar(String ligaId) async {
    double? precio;
    double? num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
    final tarifa = num(_tarifa), cuota = num(_cuota);
    if (_modoCobro == 'tarifa_plana' && (tarifa == null || tarifa <= 0)) {
      mostrarError(context, 'Escribe la tarifa plana por partido');
      return;
    }
    if (_modoCobro == 'cuota_mensual' && (cuota == null || cuota <= 0)) {
      mostrarError(context, 'Escribe la cuota mensual de los fijos');
      return;
    }
    // Tarifa de invitados: obligatoria en «invitados con tarifa» y «cuota mensual»; en factura mensual, vacía = pagan como los fijos
    if (_usaTarifaInvitado) {
      final txt = _precio.text.trim();
      precio = txt.isEmpty ? null : num(_precio);
      if ((txt.isNotEmpty && (precio == null || precio < 0)) ||
          (precio == null && _modoCobro != 'factura_mensual')) {
        mostrarError(context, 'Escribe la tarifa de reservas e invitados');
        return;
      }
    } else {
      precio = _precioFijo ? num(_precio) : null;
    }
    final pista = _pista.text.trim().isEmpty ? null : num(_pista);
    final luz = _luz.text.trim().isEmpty ? null : num(_luz);
    if ((_pista.text.trim().isNotEmpty && (pista == null || pista < 0)) ||
        (_luz.text.trim().isNotEmpty && (luz == null || luz < 0))) {
      mostrarError(context, 'Revisa el precio de la pista y de la luz');
      return;
    }
    setState(() => _guardando = true);
    final ok = await ejecutar(
      context,
      () => LigasRepo.actualizarLiga(ligaId, {
        'orden_espera': _ordenEspera,
        'modo_convocatoria': _modo,
        'horas_turno': _horasTurno,
        'horas_decision': _horasDecision,
        if (_modo == 'minimo') 'minimo_jugadores': _minimo,
        'duracion_partido_min': _duracion,
        'horas_apertura_convocatoria': _horasApertura,
        'apertura_aleatoria': _aleatoria,
        'horas_reserva_fijos': _horasReserva,
        'pista_importe': pista,
        'pista_periodo': _pistaPeriodo,
        'luz_importe': luz,
        'modo_cobro': _modoCobro,
        'precio_invitado': precio,
        if (_modoCobro == 'tarifa_plana') 'tarifa_plana': tarifa,
        if (_modoCobro == 'cuota_mensual') 'cuota_mensual': cuota,
        'redondeo': _redondeo,
        'multa_baja_tarde': _multa,
        'recordatorio_deudas': _recordatorio,
        'modo_equipos': _modoEquipos,
        'capitanes_por_equipo': _capitanes,
        'bizum_telefono': _bizum.text.trim().isEmpty ? null : _bizum.text.trim(),
      }),
      ok: 'Ajustes guardados',
    );
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) refrescarLigas(ref);
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    if (!_cargado) {
      _cargado = true;
      _ordenEspera = l.ordenEspera;
      _modoCobro = l.modoCobro;
      _precioFijo = l.precioInvitado != null;
      _modo = l.modoConvocatoria;
      _horasTurno = l.horasTurno;
      _horasDecision = l.horasDecision;
      _minimo = l.minimoJugadores;
      _duracion = l.duracionPartidoMin;
      _horasApertura = l.horasAperturaConvocatoria;
      _aleatoria = l.aperturaAleatoria;
      _horasReserva = l.horasReservaFijos;
      _precio.text = (l.precioInvitado == null ? null : decimal(l.precioInvitado!, 2)) ?? (l.facturaMensual ? '' : '5');
      if (l.tarifaPlana != null) _tarifa.text = decimal(l.tarifaPlana!, 2);
      if (l.cuotaMensual != null) _cuota.text = decimal(l.cuotaMensual!, 2);
      _redondeo = l.redondeo;
      _multa = l.multaBajaTarde;
      _recordatorio = l.recordatorioDeudas;
      _modoEquipos = l.modoEquipos;
      _capitanes = l.capitanesPorEquipo;
      _bizum.text = l.bizumTelefono ?? '';
      _pistaPeriodo = l.pistaPeriodo;
      _pista.text = (l.pistaImporte == null ? null : decimal(l.pistaImporte!, 2)) ?? '';
      _luz.text = (l.luzImporte == null ? null : decimal(l.luzImporte!, 2)) ?? '';
    }
    final t = Theme.of(context).textTheme;

    return Scaffold(
      bottomNavigationBar: BarraGuardar(onGuardar: _guardando ? null : () => _guardar(l.id), guardando: _guardando),
      appBar: AppBar(title: Tx(widget.seccion == 'pagos' ? 'Pagos' : 'Convocatoria y equipos')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        if (widget.seccion != 'pagos') ...[
        const TituloSeccion('Cómo se apunta la gente'),
        const SizedBox(height: 8),
        _Opciones(modosConvocatoria, _modo, (v) => setState(() {
              _modo = v;
              if (v == 'minimo') _minimo ??= (mi.liga.plazas * 0.8).round().clamp(4, 60);
            })),
        const SizedBox(height: 8),
        if (_modo == 'apertura' || _modo == 'turnos' || _modo == 'libre' || _modo == 'minimo') ...[
          _Selector(
            titulo: tr('Duración del partido'),
            valor: _duracion,
            opciones: const [45, 60, 75, 90, 120],
            texto: (v) => v % 60 == 0 ? '${v ~/ 60} h' : '${v ~/ 60} h ${v % 60} min',
            onCambio: (v) => setState(() => _duracion = v),
          ),
          // 0098: a una hora al azar en las 3 horas siguientes (así los reservas no esperan a una hora fija)
          if (_modo == 'apertura' || _modo == 'turnos')
            SwitchListTile(
              value: _aleatoria,
              onChanged: (v) => setState(() => _aleatoria = v),
              title: Text(tr('Abrir a una hora al azar')),
              subtitle: Text(tr('En las 3 horas siguientes al partido anterior. Así nadie espera a una hora fija.')),
            ),
          if (!_aleatoria || !(_modo == 'apertura' || _modo == 'turnos'))
          _Selector(
            titulo: tr(_modo == 'apertura' || _modo == 'turnos'
                ? 'Se abre después de acabar el anterior'
                : 'Aviso de «convocatoria abierta» tras el anterior'),
            valor: _horasApertura,
            opciones: const [0, 1, 2, 3, 6, 12, 24],
            texto: (v) => v == 0 ? tr('Al acabar') : '$v h',
            onCambio: (v) => setState(() => _horasApertura = v),
          ),
        ],
        if (_modo == 'turnos')
          _Selector(
            titulo: tr('Tiempo entre turnos'),
            valor: _horasTurno,
            opciones: const [1, 2, 6, 12, 24, 48],
            texto: (v) => '$v h',
            onCambio: (v) => setState(() => _horasTurno = v),
          ),
        if (_modo == 'minimo') ...[
          _Selector(
            titulo: tr('Mínimo de jugadores'),
            valor: _minimo ?? mi.liga.plazas,
            opciones: [for (var n = 4; n <= mi.liga.plazas; n += 2) n],
            texto: (v) => '$v',
            onCambio: (v) => setState(() => _minimo = v),
          ),
          _Selector(
            titulo: tr('Se decide antes del partido'),
            valor: _horasDecision,
            opciones: const [2, 4, 6, 12, 24, 48],
            texto: (v) => '$v h',
            onCambio: (v) => setState(() => _horasDecision = v),
          ),
        ],
        const SizedBox(height: 20),
        const TituloSeccion('Quién hace los equipos'),
        const SizedBox(height: 8),
        _Opciones(_modosEquipos, _modoEquipos, (v) => setState(() => _modoEquipos = v)),
        if (_modoEquipos == 'capitanes')
          _Selector(
            titulo: 'Capitanes por equipo',
            valor: _capitanes,
            opciones: const [1, 2],
            texto: (v) => '$v',
            onCambio: (v) => setState(() => _capitanes = v),
          ),
        ],
        if (widget.seccion == 'pagos') ...[
        // 0074: primero lo que cuesta el campo; después, cómo se reparte
        const TituloSeccion('Precio de la pista',
            ayuda: 'Lo que cobra el campo, sin luz ni extras. Con esto la app calcula el coste de cada partido y lo que paga cada uno. '
                'Si es al mes, se reparte entre los partidos del mes; cuando llegue la factura, la apuntas en Caja › Gestionar. '
                'La luz se suma a los partidos marcados «con luz» (en el partido › Gestionar › Coste del partido).'),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 'partido', label: Text(tr('Por partido'))),
            ButtonSegment(value: 'mes', label: Text(tr('Al mes'))),
          ],
          selected: {_pistaPeriodo},
          onSelectionChanged: (v) => setState(() => _pistaPeriodo = v.first),
        ),
        const SizedBox(height: 12),
        _CampoEuros(
          controller: _pista,
          etiqueta: _pistaPeriodo == 'mes' ? 'Precio de la pista al mes' : 'Precio de la pista por partido',
        ),
        const SizedBox(height: 12),
        _CampoEuros(
          controller: _luz,
          etiqueta: 'Suplemento de luz por partido',
        ),
        const SizedBox(height: 20),
        const TituloSeccion('Cómo se reparte la pista'),
        const SizedBox(height: 8),
        _Opciones(modosCobro, _modoCobro, (v) => setState(() => _modoCobro = v)),
        if (_modoCobro == 'tarifa_plana') ...[
          const SizedBox(height: 12),
          _CampoEuros(controller: _tarifa, etiqueta: 'Tarifa por jugador y partido'),
        ],
        if (_modoCobro == 'cuota_mensual') ...[
          const SizedBox(height: 12),
          _CampoEuros(controller: _cuota, etiqueta: 'Cuota mensual de cada fijo',
              ayuda: 'En Pagos › Cobros tendrás el botón «Apuntar la cuota de este mes».'),
        ],
        if (_usaTarifaInvitado) ...[
          const SizedBox(height: 12),
          _CampoEuros(
              controller: _precio,
              etiqueta: 'Tarifa de reservas e invitados por partido',
              ayuda: _modoCobro == 'factura_mensual' ? 'Déjalo vacío si pagan lo mismo que los fijos.' : null),
        ],
        // Con sus números: se entiende antes que con palabras
        if (_pistaPeriodo == 'partido' && (_modoCobro == 'por_partido' || _modoCobro == 'tarifa_plana'))
          ListenableBuilder(
            listenable: Listenable.merge([_pista, _tarifa]),
            builder: (context, _) {
              double? n(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));
              final cuenta = cuentaEjemplo(
                  modo: _modoCobro, pista: n(_pista), tarifa: n(_tarifa), jugadores: l.plazas, redondeo: _redondeo);
              if (cuenta == null) return const SizedBox.shrink();
              Widget fila(String texto, String valor) => ListTile(
                    dense: true,
                    title: Text(tr(texto), style: t.bodyLarge),
                    trailing: Text(valor, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                  );
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SizedBox(height: 20),
                const TituloSeccion('Con tus datos'),
                const SizedBox(height: 8),
                Card(
                  margin: EdgeInsets.zero,
                  child: Column(children: [
                    fila(tr('Pista'), euros(n(_pista))),
                    fila(trf('Entre {n} jugadores', {'n': l.plazas}), trf('{e} cada uno', {'e': euros(cuenta.cada)})),
                    if (cuenta.bote.abs() >= 0.01)
                      fila(tr(cuenta.bote > 0 ? 'Sobra, al bote' : 'Falta, lo pone el bote'), euros(cuenta.bote.abs())),
                  ]),
                ),
              ]);
            },
          ),
        const SizedBox(height: 24),
        // Un «?» para todo el bloque: los textos de cada opción van dentro
        TituloSeccion('Redondeo y multa', opciones: const [
          ('Redondeo de la cuota',
              'Exacto: se cobra al céntimo (6,25 €). Con 0,50 € o 1 € se redondea al alza (6,25 € → 6,50 €) y la diferencia va al bote.'),
          ('Multa por borrarse el mismo día', 'Si alguien que iba se borra el mismo día del partido, paga la multa y va al bote.'),
        ]),
        if (_modoCobro == 'por_partido' || _modoCobro == 'invitados_resto') ...[
          const SizedBox(height: 8),
          Tx('Redondeo de la cuota', style: t.titleSmall),
          const SizedBox(height: 8),
          SegmentedButton<double>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: Text(tr('Exacto'))),
              const ButtonSegment(value: 0.5, label: Text('0,50 €')),
              const ButtonSegment(value: 1, label: Text('1 €')),
            ],
            selected: {_redondeo},
            onSelectionChanged: (v) => setState(() => _redondeo = v.first),
          ),
        ],
        const SizedBox(height: 16),
        Tx('Multa por borrarse el mismo día', style: t.titleSmall),
        const SizedBox(height: 8),
        SegmentedButton<double>(
          showSelectedIcon: false,
          segments: [
            ButtonSegment(value: 0, label: Text(tr('No'))),
            const ButtonSegment(value: 1, label: Text('1 €')),
            const ButtonSegment(value: 2, label: Text('2 €')),
            const ButtonSegment(value: 5, label: Text('5 €')),
          ],
          selected: {_multa},
          onSelectionChanged: (v) => setState(() => _multa = v.first),
        ),
        const SizedBox(height: 28),
        const TituloSeccion('Cobro a los jugadores',
            ayuda: 'Con un teléfono de Bizum, los jugadores verán «Pagar con Bizum» con este número, el importe y el concepto. '
                'El recordatorio avisa a cada uno de lo que debe (siempre entre las 10:00 y las 21:00).'),
        const SizedBox(height: 12),
        TextField(
          controller: _bizum,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: tr('Teléfono para Bizum (opcional)')),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          value: _recordatorio,
          isExpanded: true,
          decoration: InputDecoration(labelText: tr('Recordatorio a los que deben')),
          items: const [
            DropdownMenuItem(value: 'nunca', child: Tx('Nunca')),
            DropdownMenuItem(value: 'semanal', child: Tx('Semanal')),
            DropdownMenuItem(value: 'mensual', child: Tx('Mensual')),
            DropdownMenuItem(value: 'trimestral', child: Tx('Trimestral')),
          ],
          onChanged: (v) => setState(() => _recordatorio = v ?? _recordatorio),
        ),
        ],
      ]),
    );
  }
}

/// Lo que pagaría cada uno con el partido lleno, y lo que sobra (+) o falta (−) para la pista. Null si faltan datos.
({double cada, double bote})? cuentaEjemplo(
    {required String modo, required double? pista, required double? tarifa, required int jugadores, double redondeo = 0}) {
  if (pista == null || pista <= 0 || jugadores <= 0) return null;
  if (modo == 'tarifa_plana') {
    if (tarifa == null || tarifa <= 0) return null;
    return (cada: tarifa, bote: tarifa * jugadores - pista);
  }
  var cada = pista / jugadores;
  // Con redondeo, al alza; el margen evita subir un escalón por los decimales
  if (redondeo > 0) cada = ((cada / redondeo) - 1e-9).ceil() * redondeo;
  return (cada: cada, bote: redondeo > 0 ? cada * jugadores - pista : 0);
}

/// Opciones con su explicación en una línea, en una tarjeta.
class _Opciones extends StatelessWidget {
  const _Opciones(this.opciones, this.valor, this.onCambio);
  final List<(String, String, String)> opciones;
  final String valor;
  final ValueChanged<String> onCambio;

  @override
  Widget build(BuildContext context) => Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (final (v, titulo, texto) in opciones)
            RadioListTile<String>(
              value: v,
              groupValue: valor,
              onChanged: (x) => onCambio(x!),
              title: Tx(titulo),
              subtitle: Tx(texto),
            ),
        ]),
      );
}

class _Selector extends StatelessWidget {
  const _Selector({required this.titulo, required this.valor, required this.opciones, required this.texto, required this.onCambio});
  final String titulo;
  final int valor;
  final List<int> opciones;
  final String Function(int) texto;
  final ValueChanged<int> onCambio;

  @override
  Widget build(BuildContext context) {
    final lista = {...opciones, valor}.toList()..sort();
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(tr(titulo)),
      trailing: DropdownButton<int>(
        value: valor,
        items: [for (final v in lista) DropdownMenuItem(value: v, child: Text(texto(v)))],
        onChanged: (v) => v == null ? null : onCambio(v),
      ),
    );
  }
}

/// Campo de importe en euros (mismo aspecto en todos los ajustes de cobro).
class _CampoEuros extends StatelessWidget {
  const _CampoEuros({required this.controller, required this.etiqueta, this.ayuda});
  final TextEditingController controller;
  final String etiqueta;
  final String? ayuda;

  @override
  // El hueco de encima (para la etiqueta flotante) lo pone quien lo usa, igual que con los demás campos
  Widget build(BuildContext context) => TextField(
        controller: controller,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr(etiqueta), suffixText: '€', helperText: ayuda == null ? null : tr(ayuda!)),
      );
}

const _modosEquipos = [
  ('admin', 'El administrador', 'La app los propone y él los confirma.'),
  ('automatico', 'La app', 'Los hace sola cuando la lista está cerrada.'),
  ('capitanes', 'Capitanes', 'Se sortean entre los que van y eligen ellos.'),
];
