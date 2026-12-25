import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/torneos_repo.dart';

double _n(Object? x) => x == null ? 0 : double.tryParse('$x') ?? 0;

double? _leerEuros(String s) => double.tryParse(s.trim().replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.'));

String _campo(double x) => x == x.roundToDouble() ? x.toStringAsFixed(0) : x.toStringAsFixed(2).replaceAll('.', ',');

/// 0116: las cuentas de la organización. Solo por equipos: cuánto ha pagado cada uno y cuánto falta.
/// Cómo lo reparte cada equipo entre los suyos no se ve aquí.
class CuentasTorneoScreen extends ConsumerWidget {
  const CuentasTorneoScreen({super.key, required this.torneoId});
  final String torneoId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final datos = ref.watch(torneoProvider(torneoId));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Cuentas del torneo')),
      body: datos.when(
        skipLoadingOnReload: true,
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(torneoProvider(torneoId))),
        data: (d) {
          final cuota = _n((d['torneo'] as Map)['cuota_equipo']);
          final equipos = [
            for (final e in d['equipos'] as List)
              if ((e as Map)['estado'] == 'inscrito') Map<String, dynamic>.from(e),
          ];
          final cobrado = equipos.fold(0.0, (s, e) => s + _n(e['pagado_importe']));
          final total = cuota * equipos.length;
          final fondo = fondoDestacado(cs), letra = textoSobre(fondo);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(color: fondo, borderRadius: BorderRadius.circular(20)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr('Cobrado'), style: t.bodyMedium?.copyWith(color: letra)),
                Text(euros(cobrado), style: AppTheme.tabular(t.headlineMedium)?.copyWith(color: letra, fontWeight: FontWeight.w800)),
                Text(trf('de {e}', {'e': euros(total)}), style: t.bodyMedium?.copyWith(color: letra)),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                      value: total > 0 ? (cobrado / total).clamp(0.0, 1.0) : 0,
                      minHeight: 8,
                      color: letra,
                      backgroundColor: letra.withValues(alpha: .25)),
                ),
              ]),
            ),
            const SizedBox(height: 16),
            if (equipos.isEmpty)
              Text(tr('Aún no hay equipos inscritos'), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant))
            else
              Text(tr('Toca un equipo para apuntar lo que ha pagado.'), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 8),
            for (final e in equipos)
              Card(
                margin: const EdgeInsets.only(bottom: 8),
                child: ListTile(
                  title: Text(e['nombre'] as String, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  subtitle: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Align(alignment: Alignment.centerLeft, child: ChipPagoTorneo(equipo: e, cuota: cuota)),
                  ),
                  trailing: Text(euros(_n(e['pagado_importe'])), style: AppTheme.tabular(t.titleSmall)),
                  onTap: () => apuntarPagoEquipo(context, ref, torneoId, e, cuota),
                ),
              ),
          ]);
        },
      ),
    );
  }
}

/// «Pagado» o «Faltan 40 €».
class ChipPagoTorneo extends StatelessWidget {
  const ChipPagoTorneo({super.key, required this.equipo, required this.cuota});
  final Map<String, dynamic> equipo;
  final double cuota;

  @override
  Widget build(BuildContext context) {
    final c = AppColores.of(context);
    final ya = equipo['pagado'] == true;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: ya ? c.exitoClaro : c.avisoClaro, borderRadius: BorderRadius.circular(10)),
      child: Text(ya ? tr('Pagado') : trf('Falta por pagar: {e}', {'e': euros(cuota - _n(equipo['pagado_importe']))}),
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: ya ? c.exito : textoNoVoy, fontWeight: FontWeight.w700)),
    );
  }
}

/// La organización apunta lo que ha pagado un equipo: todo (lo normal), una parte o nada.
Future<void> apuntarPagoEquipo(BuildContext context, WidgetRef ref, String torneoId, Map<String, dynamic> e, double cuota) async {
  final importe = await showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _HojaPago(equipo: e, cuota: cuota),
  );
  if (importe == null || !context.mounted) return;
  if (await ejecutar(context, () => TorneosRepo.pagoEquipo(e['id'] as String, importe), ok: tr('Pago apuntado'))) {
    ref.invalidate(torneoProvider(torneoId));
  }
}

class _HojaPago extends StatefulWidget {
  const _HojaPago({required this.equipo, required this.cuota});
  final Map<String, dynamic> equipo;
  final double cuota;

  @override
  State<_HojaPago> createState() => _HojaPagoState();
}

class _HojaPagoState extends State<_HojaPago> {
  late final double _ya = _n(widget.equipo['pagado_importe']);
  late final _c = TextEditingController(text: _ya > 0 && _ya < widget.cuota ? _campo(_ya) : '');
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _guardar() {
    final v = _leerEuros(_c.text);
    if (v == null || v < 0 || v > widget.cuota) {
      setState(() => _error = trf('Pon un importe entre 0 y {e}', {'e': euros(widget.cuota)}));
      return;
    }
    Navigator.pop(context, v);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final pagado = widget.equipo['pagado'] == true;
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 24 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(widget.equipo['nombre'] as String, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
        const SizedBox(height: 4),
        Text(trf('Ha pagado {a} de {b}', {'a': euros(_ya), 'b': euros(widget.cuota)}), style: t.bodyMedium),
        const SizedBox(height: 16),
        if (!pagado) ...[
          BotonPrincipal(texto: 'Ha pagado todo', icono: Icons.check, onPressed: () => Navigator.pop(context, widget.cuota)),
          const SizedBox(height: 20),
        ],
        Text(tr('Si ha pagado solo una parte'), style: t.titleSmall),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: TextField(
              controller: _c,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Pagado en total'), suffixText: '€', errorText: _error, errorMaxLines: 2),
              onSubmitted: (_) => _guardar(),
            ),
          ),
          const SizedBox(width: 12),
          Padding(padding: const EdgeInsets.only(top: 6), child: OutlinedButton(onPressed: _guardar, child: const Tx('Guardar'))),
        ]),
        if (_ya > 0) ...[
          const SizedBox(height: 12),
          TextButton(onPressed: () => Navigator.pop(context, 0.0), child: const Tx('Marcar como no pagado')),
        ],
      ]),
    );
  }
}

const _metodos = {
  'iguales': ('A partes iguales', 'La cuota entre los que marques. Quita a quien no participe en el torneo.'),
  'partidos': ('Por partido', 'Todos los partidos cuestan lo mismo y cada uno lo pagan los que jugaron. Solo cuentan los ya jugados: cuando se jueguen más, vuelve a pasarlo a las cuentas.'),
  'fijos': ('Solo los fijos', 'La cuota entre los fijos de la liga, a partes iguales.'),
  'mano': ('A mano', 'Escribe lo que paga cada uno. Tiene que sumar la cuota.'),
  'bote': ('Con el bote', 'La cuota sale del bote de la liga. Los jugadores no pagan nada.'),
};

/// 0116: las cuentas del equipo dentro de su liga. El admin decide cómo se reparte la cuota y lo pasa a las cuentas de cada uno;
/// los demás ven lo que toca a cada uno. La organización del torneo no lo ve.
class CuentasEquipoScreen extends ConsumerStatefulWidget {
  const CuentasEquipoScreen({super.key, required this.equipoId});
  final String equipoId;

  @override
  ConsumerState<CuentasEquipoScreen> createState() => _CuentasEquipoScreenState();
}

class _CuentasEquipoScreenState extends ConsumerState<CuentasEquipoScreen> {
  Map<String, dynamic>? _d;
  Object? _error;
  String _metodo = 'iguales';
  Set<String> _marcados = {};
  final Map<String, TextEditingController> _mano = {};
  int _pedido = 0;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void dispose() {
    for (final c in _mano.values) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> get _jugadores => [for (final j in (_d?['jugadores'] as List? ?? const [])) Map<String, dynamic>.from(j as Map)];

  /// Lo apuntado; con [probar], cómo quedaría con lo elegido en pantalla (sin guardar nada).
  Future<void> _cargar({bool probar = false}) async {
    final n = ++_pedido;
    try {
      final d = await TorneosRepo.cuentasEquipo(widget.equipoId,
          metodo: probar ? _metodo : null, miembros: probar && _metodo == 'iguales' ? _marcados.toList() : null);
      if (!mounted || n != _pedido) return;
      setState(() {
        _d = d;
        _error = null;
        if (!probar) {
          _metodo = d['metodo'] as String;
          _marcados = {for (final j in _jugadores) if (_metodo != 'iguales' || _n(j['importe']) > 0) j['miembro_id'] as String};
          _rellenarMano();
        }
      });
    } catch (e) {
      if (!mounted || n != _pedido) return;
      if (_d == null) {
        setState(() => _error = e);
      } else {
        mostrarError(context, e);
      }
    }
  }

  void _rellenarMano() {
    for (final j in _jugadores) {
      final v = _n(j['importe']);
      (_mano[j['miembro_id'] as String] ??= TextEditingController()).text = v > 0 ? _campo(v) : '';
    }
  }

  void _elegir(String m) {
    if (m == _metodo) return;
    setState(() {
      // A mano se empieza con lo que se estaba viendo
      if (m == 'mano') _rellenarMano();
      _metodo = m;
    });
    if (m != 'mano') _cargar(probar: true);
  }

  double get _suma => _metodo == 'mano'
      ? _mano.values.fold(0.0, (s, c) => s + (_leerEuros(c.text) ?? 0))
      : _jugadores.fold(0.0, (s, j) => s + _n(j['importe']));

  Future<void> _aplicar() async {
    if (!await confirmar(context, 'Pasar a las cuentas',
        _metodo == 'bote'
            ? 'La cuota se apunta como gasto del bote. Si luego lo cambias y lo vuelves a pasar, sustituye a lo anterior.'
            : 'A cada jugador se le apunta su parte de la cuota en sus cuentas de la liga. Si luego lo cambias y lo vuelves a pasar, sustituye a lo anterior.',
        accion: 'Pasar a las cuentas')) {
      return;
    }
    if (!mounted) return;
    setState(() => _guardando = true);
    final ok = await ejecutarConBote(
        context,
        (permitir) => TorneosRepo.repartoAplicar(widget.equipoId, _metodo,
            permitirNegativo: permitir,
            miembros: _metodo == 'iguales' ? _marcados.toList() : null,
            manual: _metodo == 'mano' ? {for (final e in _mano.entries) if ((_leerEuros(e.value.text) ?? 0) != 0) e.key: _leerEuros(e.value.text)!} : null),
        ok: tr(_metodo == 'bote' ? 'Pagado con el bote' : 'Cada uno lo tiene ya en sus cuentas'));
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) await _cargar();
  }

  Future<void> _quitar() async {
    if (!await confirmar(context, 'Quitar el reparto', 'Se borra lo que se apuntó por este torneo a los jugadores o al bote.', accion: 'Quitar')) return;
    if (!mounted) return;
    if (await ejecutar(context, () => TorneosRepo.repartoQuitar(widget.equipoId), ok: tr('Reparto quitado'))) await _cargar();
  }

  @override
  Widget build(BuildContext context) {
    final d = _d;
    if (d == null) {
      return Scaffold(
        appBar: AppBar(title: const Tx('Cuentas del equipo')),
        body: _error == null ? const Cargando() : ErrorVista(_error!, onRetry: _cargar),
      );
    }
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final colores = AppColores.of(context);
    final suave = t.bodyMedium?.copyWith(color: cs.onSurfaceVariant);
    final admin = d['admin'] == true, guardado = d['guardado'] == true;
    final cuota = _n(d['cuota']);
    final jugadores = _jugadores;
    final bote = _metodo == 'bote';
    final saldoBote = _n(d['bote_saldo']);
    final falta = double.parse((cuota - _suma).toStringAsFixed(2));
    final malo = _metodo == 'mano' && _mano.values.any((c) => c.text.trim().isNotEmpty && (_leerEuros(c.text) ?? -1) < 0);
    final vale = bote ? cuota > 0 : !malo && _suma > 0 && (_metodo == 'partidos' || falta == 0);
    final cambios = guardado && ((_n(d['bote_ya']) - (bote ? cuota : 0)).abs() >= .005 ||
        jugadores.any((j) => ((_metodo == 'mano' ? _leerEuros(_mano[j['miembro_id']]?.text ?? '') ?? 0 : _n(j['importe'])) - _n(j['ya'])).abs() >= .005));

    Widget fila(Map<String, dynamic> j) {
      final id = j['miembro_id'] as String;
      final nombre = Text(j['nombre'] as String, style: t.bodyLarge?.copyWith(fontWeight: j['yo'] == true ? FontWeight.w800 : null));
      final importe = Text(euros(admin ? _n(j['importe']) : _n(j['ya'])), style: AppTheme.tabular(t.titleSmall));
      final detalle = _metodo == 'fijos'
          ? Text(tr(j['fijo'] == true ? 'Fijo' : 'Reserva'), style: t.bodySmall)
          : _metodo == 'partidos'
              ? Text(trf('Partidos: {n}', {'n': j['partidos']}), style: t.bodySmall)
              : null;
      if (admin && _metodo == 'iguales') {
        return CheckboxListTile(
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.fromLTRB(4, 0, 16, 0),
          value: _marcados.contains(id),
          onChanged: (v) {
            setState(() => v == true ? _marcados.add(id) : _marcados.remove(id));
            _cargar(probar: true);
          },
          title: nombre,
          secondary: importe,
        );
      }
      if (admin && _metodo == 'mano') {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Row(children: [
            Expanded(child: nombre),
            const SizedBox(width: 12),
            SizedBox(
              width: 112,
              child: TextField(
                controller: _mano[id] ??= TextEditingController(),
                textAlign: TextAlign.end,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(isDense: true, suffixText: '€', hintText: '0'),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ]),
        );
      }
      return ListTile(dense: true, title: nombre, subtitle: admin ? detalle : null, trailing: importe);
    }

    // Siempre a la vista, encima del botón: al escribir a mano hace falta verlo
    final resumen = Text(
        bote
            ? trf('En el bote hay {a}. Quedarían {b}.', {'a': euros(saldoBote), 'b': euros(saldoBote - cuota)})
            : malo
            ? tr('Hay un importe no válido')
            : falta == 0
                ? trf('Suma {e}: cuadra', {'e': euros(cuota)})
                : _metodo == 'partidos'
                    ? trf('Repartido {a}. Queda {b} de los partidos sin jugar.', {'a': euros(_suma), 'b': euros(falta)})
                    : falta > 0
                        ? trf('Por repartir: {e}', {'e': euros(falta)})
                        : trf('Te pasas en {e}', {'e': euros(-falta)}),
        style: t.titleSmall?.copyWith(color: (bote ? saldoBote >= cuota : falta == 0 && !malo) ? colores.exito : colores.aviso),
      );

    final visibles = admin ? jugadores : [for (final j in jugadores) if (_n(j['ya']) > 0) j];
    return Scaffold(
      appBar: AppBar(title: const Tx('Cuentas del equipo')),
      bottomNavigationBar: !admin || cuota <= 0
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  resumen,
                  const SizedBox(height: 8),
                  BotonPrincipal(
                      texto: 'Pasar a las cuentas', cargando: _guardando, onPressed: vale && (!guardado || cambios) ? _aplicar : null),
                ]),
              ),
            ),
      body: RefreshIndicator(
        onRefresh: _cargar,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(d['torneo'] as String, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(trf('Cuota del equipo: {e}', {'e': euros(cuota)}), style: t.bodyLarge),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(tr('Según la organización:'), style: suave),
                  ChipPagoTorneo(equipo: d, cuota: cuota),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 20),
          if (admin) ...[
            const TituloSeccion('Cómo se reparte',
                ayuda: 'La organización solo sabe si tu equipo ha pagado. Cómo os lo repartís lo decides tú y solo lo ve tu liga. '
                    'Al pasarlo a las cuentas, cada jugador ve su parte en su caja y la paga como siempre.'),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 4, children: [
              for (final m in _metodos.entries)
                ChoiceChip(label: Tx(m.value.$1), selected: _metodo == m.key, onSelected: (_) => _elegir(m.key)),
            ]),
            const SizedBox(height: 8),
            Text(tr(_metodos[_metodo]!.$2), style: suave),
            if (_metodo == 'partidos') ...[
              const SizedBox(height: 4),
              Text(trf('Partidos jugados: {a} de {b}', {'a': d['jugados'], 'b': d['partidos']}), style: t.bodyMedium?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ] else
            const TituloSeccion('Lo que paga cada uno'),
          const SizedBox(height: 12),
          if (admin && bote)
            const SizedBox.shrink()
          else if (visibles.isEmpty)
            Text(
                tr(admin
                    ? 'Tu liga aún no tiene jugadores'
                    : guardado && bote
                        ? 'Se ha pagado con el bote de la liga: no tienes que pagar nada'
                        : 'El administrador aún no ha repartido la cuota'),
                style: suave)
          else
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(children: [for (final j in visibles) fila(j)]),
              ),
            ),
          if (admin) ...[
            if (guardado) ...[
              const SizedBox(height: 12),
              Text(
                  cambios
                      ? tr('Hay cambios sin pasar a las cuentas')
                      : trf('Pasado a las cuentas el {f}', {'f': fechaCorta(DateTime.parse('${d['aplicado_en']}').toLocal())}),
                  style: suave),
              Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: _quitar, child: const Tx('Quitar el reparto'))),
            ],
          ],
        ]),
      ),
    );
  }
}
