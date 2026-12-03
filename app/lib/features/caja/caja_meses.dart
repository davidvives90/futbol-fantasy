import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/repos/caja_repo.dart';

/// 0080: la caja, mes a mes.
/// Cada mes es una hoja: partidos con quién vino, lo que toca a cada uno y, si hace falta, cambios solo para ese mes
/// (otro reparto, la factura real, recaudaciones especiales, importes a mano). Nada se apunta en las cuentas hasta
/// «Pasar a las cuentas», que solo apunta la diferencia con lo que ya había (se puede repetir sin duplicar).

final cajaMesesProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
  (ref, ligaId) => CajaRepo.meses(ligaId),
);

final cajaMesProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, (String, DateTime)>(
  (ref, k) => CajaRepo.mes(k.$1, k.$2),
);

DateTime _mesDe(dynamic s) {
  final d = DateTime.parse('$s');
  return DateTime(d.year, d.month);
}

double _n(dynamic x) => x == null ? 0 : double.tryParse('$x') ?? 0;

String _nombreMes(DateTime m) {
  final s = DateFormat('MMMM yyyy', idiomaActual).format(m);
  return s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

double? _leerEuros(String s) {
  final t = s.trim().replaceAll('€', '').replaceAll(' ', '').replaceAll(',', '.');
  if (t.isEmpty) return null;
  return double.tryParse(t);
}

/// 0087: formas de repartir la pista del mes (título, explicación). {t} = tarifa de reservas e invitados.
const _textosReparto = {
  'fijos_iguales': ('Invitados pagan su tarifa; el resto, entre los fijos a partes iguales',
      'Reservas e invitados pagan {t} por partido. Lo que falte hasta el coste se divide a partes iguales entre todos los fijos, jueguen lo que jueguen.'),
  'fijos_partidos': ('Invitados pagan su tarifa; el resto, entre los fijos según partidos',
      'Reservas e invitados pagan {t} por partido. Lo que falte se divide entre los fijos según los partidos que ha jugado cada uno.'),
  'iguales': ('Todos a partes iguales', 'El coste del mes entre todos los que han jugado, a partes iguales.'),
  'partidos': ('Todos según partidos', 'El coste del mes según los partidos que ha jugado cada uno, fijos o no.'),
  'normal': ('Con las reglas de cobro de Ajustes', 'Como esté configurado el cobro en Ajustes de la liga.'),
};

const _textosExtra = {
  'jugadores': 'Entre los que jugaron',
  'partidos': 'Según partidos jugados',
  'fijos': 'Entre los fijos',
};

/// Lista de meses (pestaña «Meses» de Gestionar la caja, y vista de solo lectura para los jugadores).
class CajaMesesLista extends ConsumerWidget {
  const CajaMesesLista({super.key, required this.mi});
  final MiLiga mi;

  Future<void> _otroMes(BuildContext context) async {
    final hoy = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: DateTime(hoy.year, hoy.month - 1, 1),
      firstDate: DateTime(2015),
      lastDate: hoy,
      initialDatePickerMode: DatePickerMode.year,
      helpText: tr('Elige un día del mes'),
    );
    if (d == null || !context.mounted) return;
    abrirHojaMes(context, mi, DateTime(d.year, d.month));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(cajaMesesProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    final col = AppColores.of(context);
    final cs = Theme.of(context).colorScheme;
    return v.when(
      skipLoadingOnReload: true,
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(cajaMesesProvider(mi.liga.id))),
      data: (meses) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(cajaMesesProvider(mi.liga.id)),
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 96), children: [
          const TituloSeccion(
            'Cuentas por mes',
            ayuda: 'Cada mes muestra sus partidos, quién vino a cada uno y lo que le toca pagar a cada jugador. '
                'Entra en un mes para corregir asistencias, apuntar la factura real, añadir una recaudación especial '
                '(un balón, una cena…) o cambiar a mano lo de un jugador. Los cambios no cuentan hasta que pulsas '
                '«Pasar a las cuentas», y puedes repetirlo las veces que quieras: solo se apunta la diferencia.',
          ),
          const SizedBox(height: 8),
          for (final m in meses) ...[
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.fromLTRB(16, 6, 12, 6),
                title: Text(_nombreMes(_mesDe(m['mes'])), style: t.titleMedium),
                subtitle: Text([
                  _plural(m['partidos'] as int? ?? 0, '{n} partido', '{n} partidos'),
                  euros(_n(m['a_recaudar'])),
                  if (m['especial'] == true) tr('Especial'),
                ].join(' · ')),
                trailing: _EstadoMes(m: m, col: col, cs: cs),
                onTap: () => abrirHojaMes(context, mi, _mesDe(m['mes'])),
              ),
            ),
          ],
          if (mi.soyAdmin) ...[
            const SizedBox(height: 8),
            BotonSecundario(
              texto: 'Rellenar un mes anterior',
              icono: Icons.history,
              onPressed: () => _otroMes(context),
            ),
          ],
        ]),
      ),
    );
  }
}

class _EstadoMes extends StatelessWidget {
  const _EstadoMes({required this.m, required this.col, required this.cs});
  final Map<String, dynamic> m;
  final AppColores col;
  final ColorScheme cs;

  @override
  Widget build(BuildContext context) {
    final pendiente = _n(m['pendiente']) >= 0.01;
    final aplicado = m['aplicado_en'] != null;
    final (icono, color, texto) = pendiente
        ? (Icons.pending_outlined, col.aviso, 'Por pasar')
        : aplicado
            ? (Icons.check_circle, col.exito, 'Cuadrado')
            : (Icons.check_circle_outline, cs.onSurfaceVariant, 'Al día');
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Tx(texto, style: Theme.of(context).textTheme.labelMedium?.copyWith(color: color)),
      const SizedBox(width: 6),
      Icon(icono, color: color, size: 20),
      const Icon(Icons.chevron_right),
    ]);
  }
}

void abrirHojaMes(BuildContext context, MiLiga mi, DateTime mes) =>
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => HojaMesScreen(mi: mi, mes: mes)));

/// La hoja de un mes.
class HojaMesScreen extends ConsumerStatefulWidget {
  const HojaMesScreen({super.key, required this.mi, required this.mes});
  final MiLiga mi;
  final DateTime mes;

  @override
  ConsumerState<HojaMesScreen> createState() => _HojaMesScreenState();
}

class _HojaMesScreenState extends ConsumerState<HojaMesScreen> {
  late DateTime _mes = widget.mes;
  bool _aplicando = false;

  String get _liga => widget.mi.liga.id;
  bool get _admin => widget.mi.soyAdmin;

  void _recargar() {
    ref.invalidate(cajaMesProvider((_liga, _mes)));
    ref.invalidate(cajaMesesProvider(_liga));
  }

  Future<void> _hacer(Future<void> Function() f, {String? ok}) async {
    if (await ejecutar(context, f, ok: ok)) _recargar();
  }

  void _cambiarMes(int delta) => setState(() => _mes = DateTime(_mes.year, _mes.month + delta));

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(cajaMesProvider((_liga, _mes)));
    final hoy = DateTime.now();
    final esFuturo = !_mes.isBefore(DateTime(hoy.year, hoy.month + 1));
    final d = v.valueOrNull;
    final pendiente = _n(d?['pendiente']);
    final nunca = d != null && d['aplicado_en'] == null;
    final puedeAplicar = _admin && d != null && !esFuturo && (pendiente >= 0.01 || (nunca && d['hay_datos'] == true));
    return Scaffold(
      appBar: AppBar(
        title: Text(_nombreMes(_mes)),
        actions: [
          IconButton(tooltip: tr('Mes anterior'), icon: const Icon(Icons.chevron_left), onPressed: () => _cambiarMes(-1)),
          IconButton(
            tooltip: tr('Mes siguiente'),
            icon: const Icon(Icons.chevron_right),
            onPressed: DateTime(_mes.year, _mes.month + 1).isAfter(hoy) ? null : () => _cambiarMes(1),
          ),
        ],
      ),
      bottomNavigationBar: puedeAplicar
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: BotonPrincipal(
                  texto: 'Pasar a las cuentas',
                  icono: Icons.playlist_add_check,
                  cargando: _aplicando,
                  onPressed: _aplicando ? null : () => _aplicar(d),
                ),
              ),
            )
          : null,
      body: v.when(
        skipLoadingOnReload: true,
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e, onRetry: _recargar),
        data: (d) => RefreshIndicator(
          onRefresh: () async => _recargar(),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            _Resumen(d: d),
            const SizedBox(height: 20),
            _seccionPartidos(d),
            if (_admin) ...[
              const SizedBox(height: 20),
              _seccionMes(d),
            ],
            if (_admin || (d['extras'] as List).isNotEmpty) ...[
              const SizedBox(height: 20),
              _seccionExtras(d),
            ],
            const SizedBox(height: 20),
            _seccionJugadores(d),
          ]),
        ),
      ),
    );
  }

  // ───────── Resumen y aplicar

  Future<void> _aplicar(Map<String, dynamic> d) async {
    final cambios = [for (final j in d['jugadores'] as List) if (_n((j as Map)['diferencia']).abs() >= 0.01) j];
    final ok = await confirmar(
      context,
      'Pasar a las cuentas',
      trf('Se apunta a {n} jugadores la diferencia entre lo que les toca este mes y lo que ya tenían apuntado. '
          'Lo que sobre o falte para pagar la pista va al bote. Si luego cambias algo, vuelve a pulsarlo: no se duplica.',
          {'n': '${cambios.length}'}),
      accion: 'Pasar a las cuentas',
    );
    if (!ok || !mounted) return;
    setState(() => _aplicando = true);
    if (await ejecutarConBote(context, (permitir) => CajaRepo.aplicarMes(_liga, _mes, permitirNegativo: permitir),
        ok: 'Cuentas del mes al día')) {
      _recargar();
    }
    if (mounted) setState(() => _aplicando = false);
  }

  // ───────── Partidos

  Widget _seccionPartidos(Map<String, dynamic> d) {
    final partidos = [for (final p in d['partidos'] as List) Map<String, dynamic>.from(p as Map)];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final dia = DateFormat('EEE d MMM', idiomaActual);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const TituloSeccion(
        'Partidos',
        ayuda: 'Los partidos jugados este mes y quién vino a cada uno. Toca un partido para corregir quién vino o lo que '
            'costó: solo cambia las cuentas, no las estadísticas ni el Fantasy. Si un partido no está en la app '
            '(por ejemplo, de antes de usarla), añádelo aquí.',
      ),
      const SizedBox(height: 8),
      if (partidos.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Tx('Ningún partido jugado este mes', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        ),
      for (final p in partidos)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: IconoCuadro(p['extra'] == true ? Icons.edit_calendar_outlined : Icons.sports_soccer, tamano: 36),
            title: Text(_capital(dia.format(DateTime.parse('${p['fecha']}')))),
            subtitle: Text([
              _plural((p['asistentes'] as List).length, '{n} jugador', '{n} jugadores'),
              if (p['extra'] == true) tr('Fuera de la app'),
              if (p['corregido'] == true && p['extra'] != true) tr('Corregido'),
            ].join(' · ')),
            trailing: Text(euros(_n(p['coste'])), style: AppTheme.tabular(t.titleSmall)),
            onTap: _admin ? () => _editarPartido(d, p) : null,
          ),
        ),
      if (_admin)
        BotonSecundario(texto: 'Añadir partido', icono: Icons.add, onPressed: () => _editarPartido(d, null)),
    ]);
  }

  Future<void> _editarPartido(Map<String, dynamic> d, Map<String, dynamic>? p) async {
    final miembros = [for (final m in d['miembros'] as List) Map<String, dynamic>.from(m as Map)];
    // Los que vinieron aunque ya no estén activos en la liga también se pueden quitar
    final nombres = {for (final m in miembros) m['id'] as String: m['nombre'] as String};
    for (final j in d['jugadores'] as List) {
      nombres.putIfAbsent((j as Map)['miembro_id'] as String, () => j['nombre'] as String);
    }
    final antes = {for (final a in (p?['asistentes'] as List? ?? const [])) '$a'};
    final marcados = {...antes};
    final extra = p == null || p['extra'] == true;
    var fecha = p == null
        ? DateTime(_mes.year, _mes.month, _mes.month == DateTime.now().month && _mes.year == DateTime.now().year ? DateTime.now().day : 1)
        : DateTime.parse('${p['fecha']}');
    final coste = TextEditingController(text: p == null ? '' : _n(p['coste']).toStringAsFixed(2).replaceAll('.', ','));
    final r = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => StatefulBuilder(builder: (c, set) {
        final t = Theme.of(c).textTheme;
        return Padding(
          padding: EdgeInsets.only(bottom: MediaQuery.of(c).viewInsets.bottom),
          child: SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.85),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: [
                Tx(p == null ? 'Añadir partido' : 'Partido', style: t.titleLarge),
                const SizedBox(height: 16),
                if (extra)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.event),
                    label: Text(DateFormat('EEEE d MMMM', idiomaActual).format(fecha)),
                    onPressed: () async {
                      final x = await showDatePicker(
                        context: c,
                        initialDate: fecha,
                        firstDate: _mes,
                        lastDate: DateTime(_mes.year, _mes.month + 1, 0),
                      );
                      if (x != null) set(() => fecha = x);
                    },
                  ),
                const SizedBox(height: 12),
                TextField(
                  controller: coste,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Coste del partido'), suffixText: '€'),
                ),
                const SizedBox(height: 16),
                Row(children: [
                  Expanded(child: Text(_plural(marcados.length, '{n} jugador', '{n} jugadores'), style: t.titleSmall)),
                  TextButton(
                    onPressed: () => set(() => marcados.length == nombres.length ? marcados.clear() : marcados.addAll(nombres.keys)),
                    child: Tx(marcados.length == nombres.length ? 'Ninguno' : 'Todos'),
                  ),
                ]),
                for (final e in nombres.entries)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    value: marcados.contains(e.key),
                    title: Text(e.value),
                    onChanged: (v) => set(() => v == true ? marcados.add(e.key) : marcados.remove(e.key)),
                  ),
                const SizedBox(height: 12),
                FilledButton(onPressed: () => Navigator.pop(c, 'guardar'), child: const Tx('Guardar')),
                if (p != null && extra) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Theme.of(c).colorScheme.error),
                    icon: const Icon(Icons.delete_outline),
                    label: const Tx('Quitar este partido'),
                    onPressed: () => Navigator.pop(c, 'borrar'),
                  ),
                ],
              ]),
            ),
          ),
        );
      }),
    );
    final valor = _leerEuros(coste.text) ?? 0;
    coste.dispose();
    if (r == null || !mounted) return;
    if (r == 'borrar') {
      await _hacer(() => CajaRepo.borrarPartidoExtra(p!['id'] as String), ok: 'Partido quitado');
      return;
    }
    await _hacer(() async {
      if (extra) {
        await CajaRepo.partidoExtra(_liga, fecha, valor, marcados.toList(), id: p?['id'] as String?);
        return;
      }
      if ((valor - _n(p['coste'])).abs() >= 0.01) await CajaRepo.costePartido(p['id'] as String, valor);
      for (final id in {...antes, ...marcados}) {
        final ahora = marcados.contains(id);
        if (ahora != antes.contains(id)) await CajaRepo.asistencia(_liga, p['id'] as String, id, ahora);
      }
    });
  }

  // ───────── Configuración del mes

  Widget _seccionMes(Map<String, dynamic> d) {
    final actual = d['reparto'] as String? ?? 'normal';
    final deLaLiga = d['reparto_liga'] as String? ?? 'normal';
    final costeReal = d['coste_real'] == null ? null : _n(d['coste_real']);
    final cubrir = d['cubrir_faltante'] != false;
    final tarifa = euros(_n(widget.mi.liga.precioInvitado));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Future<void> elegir(String r) => _hacer(() => CajaRepo.configMes(_liga, _mes, reparto: r, costeReal: costeReal));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const TituloSeccion('Cómo se reparte este mes', opciones: [
        ('Reparto', 'Elige cómo se divide el coste de la pista. «Usar siempre» lo deja como el reparto habitual de la liga.'),
        ('Si falta dinero', 'Si con lo que paga cada uno no llega para la pista (por ejemplo, porque has puesto un importe a mano), lo que falta se reparte entre los fijos. Así el bote no queda en negativo.'),
        ('Coste real', 'Lo que ha cobrado de verdad el campo este mes (la factura). Sustituye a lo estimado.'),
      ]),
      const SizedBox(height: 8),
      Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          for (final e in _textosReparto.entries)
            ListTile(
              leading: Icon(actual == e.key ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: actual == e.key ? cs.primary : cs.onSurfaceVariant),
              title: Tx(e.value.$1),
              subtitle: actual == e.key ? Text(trf(e.value.$2, {'t': tarifa})) : null,
              trailing: e.key == deLaLiga ? Chip(label: const Tx('Habitual'), visualDensity: VisualDensity.compact) : null,
              onTap: actual == e.key ? null : () => elegir(e.key),
            ),
        ]),
      ),
      if (actual != deLaLiga) ...[
        const SizedBox(height: 8),
        BotonSecundario(
          texto: 'Usar siempre este reparto',
          icono: Icons.push_pin_outlined,
          onPressed: () => _hacer(() => CajaRepo.repartoLiga(_liga, actual), ok: 'Reparto habitual guardado'),
        ),
      ],
      const SizedBox(height: 12),
      _Explicacion(d: d),
      const SizedBox(height: 12),
      Card(
        margin: EdgeInsets.zero,
        child: SwitchListTile(
          value: cubrir,
          title: const Tx('Si falta dinero, repartirlo entre los fijos'),
          subtitle: Tx(cubrir ? 'El bote no se queda en negativo' : 'Lo que falte lo pone el bote (pedirá confirmación)',
              style: t.bodySmall),
          onChanged: (v) => _hacer(() => CajaRepo.configMes(_liga, _mes, reparto: actual, costeReal: costeReal, cubrirFaltante: v)),
        ),
      ),
      const SizedBox(height: 12),
      Card(
        margin: EdgeInsets.zero,
        child: ListTile(
          leading: const Icon(Icons.receipt_long_outlined),
          title: Text(costeReal == null
              ? trf('Coste estimado: {e}', {'e': euros(_n(d['coste']))})
              : trf('Coste real: {e}', {'e': euros(costeReal)})),
          subtitle: Tx(costeReal == null ? 'Toca para apuntar la factura real' : 'Toca para cambiarlo'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: () => _editarCosteReal(actual, costeReal, _n(d['coste_estimado'])),
        ),
      ),
    ]);
  }

  Future<void> _editarCosteReal(String reparto, double? actual, double estimado) async {
    final c = TextEditingController(text: actual == null ? '' : actual.toStringAsFixed(2).replaceAll('.', ','));
    final r = await showDialog<String>(
      context: context,
      builder: (x) => AlertDialog(
        title: const Tx('Coste real del mes'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            controller: c,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: tr('Importe de la factura'),
              suffixText: '€',
              helperText: trf('Estimado: {e}', {'e': euros(estimado)}),
            ),
          ),
          if (actual != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: () => Navigator.pop(x, 'quitar'), child: const Tx('Volver al estimado')),
          ],
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(x, 'ok'), child: const Tx('Guardar')),
        ],
      ),
    );
    final v = _leerEuros(c.text);
    c.dispose();
    if (r == null || !mounted) return;
    await _hacer(() => CajaRepo.configMes(_liga, _mes, reparto: reparto, costeReal: r == 'quitar' ? null : v));
  }

  // ───────── Recaudaciones especiales

  Widget _seccionExtras(Map<String, dynamic> d) {
    final extras = [for (final e in d['extras'] as List) Map<String, dynamic>.from(e as Map)];
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const TituloSeccion(
        'Recaudaciones especiales',
        ayuda: 'Dinero extra solo de este mes, por ejemplo para un balón o unas camisetas. Eliges cuánto y cómo se reparte: '
            'a partes iguales entre los que jugaron, según los partidos de cada uno o entre los fijos. '
            'Al pasar el mes a las cuentas, lo recaudado entra en el bote con su nombre.',
      ),
      const SizedBox(height: 8),
      for (final e in extras)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const IconoCuadro(Icons.savings_outlined, tamano: 36),
            title: Text(e['concepto'] as String),
            subtitle: Tx(_textosExtra[e['reparto']] ?? ''),
            trailing: Text(euros(_n(e['importe'])), style: AppTheme.tabular(t.titleSmall)),
            onTap: _admin ? () => _editarExtra(e) : null,
          ),
        ),
      if (_admin)
        BotonSecundario(texto: 'Añadir recaudación', icono: Icons.add, onPressed: () => _editarExtra(null)),
    ]);
  }

  Future<void> _editarExtra(Map<String, dynamic>? e) async {
    final concepto = TextEditingController(text: e?['concepto'] as String? ?? '');
    final importe = TextEditingController(text: e == null ? '' : _n(e['importe']).toStringAsFixed(2).replaceAll('.', ','));
    var reparto = e?['reparto'] as String? ?? 'jugadores';
    final r = await showDialog<String>(
      context: context,
      builder: (x) => StatefulBuilder(
        builder: (x, set) => AlertDialog(
          title: Tx(e == null ? 'Recaudación especial' : 'Cambiar recaudación'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                controller: concepto,
                autofocus: e == null,
                maxLength: 80,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(labelText: tr('Para qué'), hintText: tr('Ej.: balón nuevo')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: importe,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: tr('Importe total'), suffixText: '€'),
              ),
              const SizedBox(height: 16),
              Tx('Cómo se reparte', style: Theme.of(x).textTheme.titleSmall),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final o in _textosExtra.entries)
                  ChoiceChip(label: Tx(o.value), selected: reparto == o.key, onSelected: (_) => set(() => reparto = o.key)),
              ]),
              if (e != null) ...[
                const SizedBox(height: 16),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Theme.of(x).colorScheme.error),
                  icon: const Icon(Icons.delete_outline),
                  label: const Tx('Quitar recaudación'),
                  onPressed: () => Navigator.pop(x, 'borrar'),
                ),
              ],
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(x), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(x, 'ok'), child: const Tx('Guardar')),
          ],
        ),
      ),
    );
    final txt = concepto.text.trim();
    final valor = _leerEuros(importe.text);
    concepto.dispose();
    importe.dispose();
    if (r == null || !mounted) return;
    if (r == 'borrar') {
      await _hacer(() => CajaRepo.borrarExtra(e!['id'] as String), ok: 'Recaudación quitada');
      return;
    }
    if (txt.isEmpty || valor == null || valor <= 0) {
      mostrarError(context, tr('Pon para qué es y un importe mayor que 0'));
      return;
    }
    await _hacer(() => CajaRepo.extra(_liga, _mes, txt, valor, reparto, id: e?['id'] as String?));
  }

  // ───────── Por jugador

  Widget _seccionJugadores(Map<String, dynamic> d) {
    final jugadores = [for (final j in d['jugadores'] as List) Map<String, dynamic>.from(j as Map)];
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const TituloSeccion(
        'Por jugador',
        ayuda: 'Lo que le toca a cada uno este mes: su parte de la pista, de las recaudaciones especiales y sus multas. '
            'El lápiz indica un importe puesto a mano. El número en color es lo que falta por pasar a sus cuentas '
            '(lo que le toca menos lo que ya tenía apuntado de este mes).',
      ),
      const SizedBox(height: 8),
      if (jugadores.isEmpty)
        Tx('Nadie ha jugado este mes', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      Card(
        margin: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, j) in jugadores.indexed) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            ListTile(
              title: Row(children: [
                Flexible(child: Text(j['nombre'] as String, overflow: TextOverflow.ellipsis)),
                if (j['manual'] != null) ...[
                  const SizedBox(width: 6),
                  Icon(Icons.edit, size: 14, color: cs.primary),
                ],
              ]),
              subtitle: Text(_desglose(j)),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(euros(_n(j['total'])), style: AppTheme.tabular(t.titleMedium)),
                if (_n(j['diferencia']).abs() >= 0.01)
                  Text(
                    '${_n(j['diferencia']) > 0 ? '+' : '−'}${euros(_n(j['diferencia']).abs())}',
                    style: AppTheme.tabular(t.labelSmall)?.copyWith(color: col.aviso),
                  ),
              ]),
              onTap: _admin ? () => _editarJugador(j) : null,
            ),
          ],
        ]),
      ),
    ]);
  }

  String _desglose(Map<String, dynamic> j) {
    final partes = <String>[_plural(j['partidos'] as int? ?? 0, '{n} partido', '{n} partidos')];
    final inv = j['invitado_en'] as int? ?? 0;
    if (inv > 0) partes.add(_plural(inv, '{n} como invitado', '{n} como invitado'));
    if (_n(j['reajuste']).abs() >= 0.01) partes.add(trf('+{e} de lo que faltaba', {'e': euros(_n(j['reajuste']))}));
    if (_n(j['extras']) > 0) partes.add(trf('especial {e}', {'e': euros(_n(j['extras']))}));
    if (_n(j['multas']) > 0) partes.add(trf('multas {e}', {'e': euros(_n(j['multas']))}));
    return partes.join(' · ');
  }

  Future<void> _editarJugador(Map<String, dynamic> j) async {
    final manual = j['manual'] != null;
    final c = TextEditingController(text: _n(j['total']).toStringAsFixed(2).replaceAll('.', ','));
    final t = Theme.of(context).textTheme;
    Widget fila(String a, double v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(children: [Expanded(child: Tx(a)), Text(euros(v), style: AppTheme.tabular(t.bodyMedium))]),
        );
    final r = await showDialog<String>(
      context: context,
      builder: (x) => AlertDialog(
        title: Text(j['nombre'] as String),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            fila('Pista', _n(j['pista'])),
            if (_n(j['reajuste']).abs() >= 0.01) fila('Parte de lo que faltaba', _n(j['reajuste'])),
            if (_n(j['extras']) > 0) fila('Recaudaciones especiales', _n(j['extras'])),
            if (_n(j['multas']) > 0) fila('Multas', _n(j['multas'])),
            const Divider(),
            fila('Calculado', _n(j['calculado'])),
            fila('Ya apuntado de este mes', _n(j['ya'])),
            const SizedBox(height: 16),
            TextField(
              controller: c,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Lo que paga este mes'), suffixText: '€'),
            ),
            if (manual) ...[
              const SizedBox(height: 12),
              OutlinedButton(onPressed: () => Navigator.pop(x, 'calculo'), child: const Tx('Volver al calculado')),
            ],
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(x), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(x, 'ok'), child: const Tx('Guardar')),
        ],
      ),
    );
    final v = _leerEuros(c.text);
    c.dispose();
    if (r == null || !mounted) return;
    if (r == 'calculo') {
      await _hacer(() => CajaRepo.ajuste(_liga, _mes, j['miembro_id'] as String, null));
      return;
    }
    if (v == null || v < 0) {
      mostrarError(context, tr('Pon un importe válido'));
      return;
    }
    // Si coincide con el calculado, no hace falta guardarlo a mano
    final igual = (v - _n(j['calculado'])).abs() < 0.01;
    await _hacer(() => CajaRepo.ajuste(_liga, _mes, j['miembro_id'] as String, igual ? null : v));
  }
}

String _plural(int n, String uno, String varios) => trf(n == 1 ? uno : varios, {'n': n});

String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Lo principal del mes de un vistazo: cuánto se recauda, cuánto cuesta y qué va al bote.
class _Resumen extends StatelessWidget {
  const _Resumen({required this.d});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final recaudar = _n(d['a_recaudar']);
    final coste = _n(d['coste']);
    final extras = _n(d['total_extras']);
    final multas = _n(d['multas']);
    final alBote = recaudar - coste;
    final pendiente = _n(d['pendiente']);
    final aplicado = d['aplicado_en'] == null ? null : DateTime.parse('${d['aplicado_en']}');
    Widget dato(String a, String b) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tx(a, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(b, style: AppTheme.tabular(t.titleMedium)),
          ]),
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Tx('A recaudar este mes', style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
          CifraAnimada(euros(recaudar), style: AppTheme.tabular(t.headlineMedium)),
          const SizedBox(height: 12),
          Row(children: [
            dato('Pista', euros(coste)),
            if (extras > 0) dato('Especial', euros(extras)),
            if (multas > 0) dato('Multas', euros(multas)),
            dato('Al bote', '${alBote >= 0 ? '+' : '−'}${euros(alBote.abs())}'),
          ]),
          const SizedBox(height: 12),
          if (pendiente >= 0.01)
            _Aviso(
              icono: Icons.pending_outlined,
              color: col.aviso,
              texto: trf('Hay {e} en cambios sin pasar a las cuentas', {'e': euros(pendiente)}),
            )
          else if (aplicado != null)
            _Aviso(
              icono: Icons.check_circle,
              color: col.exito,
              texto: trf('En las cuentas desde el {f}', {'f': fechaCorta(aplicado)}),
            )
          else
            _Aviso(icono: Icons.check_circle_outline, color: cs.onSurfaceVariant, texto: tr('Las cuentas de este mes están al día')),
        ]),
      ),
    );
  }
}

class _Aviso extends StatelessWidget {
  const _Aviso({required this.icono, required this.color, required this.texto});
  final IconData icono;
  final Color color;
  final String texto;

  @override
  Widget build(BuildContext context) => Row(children: [
        Icon(icono, size: 18, color: color),
        const SizedBox(width: 8),
        Expanded(child: Text(texto, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color))),
      ]);
}


/// 0087: cómo sale lo de cada uno, en dos o tres frases con números.
class _Explicacion extends StatelessWidget {
  const _Explicacion({required this.d});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final e = Map<String, dynamic>.from(d['explicacion'] as Map? ?? const {});
    final reparto = d['reparto'] as String? ?? 'normal';
    final coste = _n(d['coste']);
    final lineas = <String>[trf('Coste de la pista: {e}', {'e': euros(coste)})];
    final invN = e['invitados_partidos'] as int? ?? 0;
    if (invN > 0) {
      lineas.add(trf('Reservas e invitados: {n} × {t} = {x}',
          {'n': '$invN', 't': euros(_n(e['tarifa'])), 'x': euros(_n(e['invitados_total']))}));
    }
    final fijos = e['fijos'] as int? ?? 0;
    if (reparto == 'fijos_iguales' && fijos > 0) {
      lineas.add(trf('El resto, {r}, entre {n} fijos: {c} cada uno',
          {'r': euros(_n(e['resto'])), 'n': '$fijos', 'c': euros(_n(e['resto']) / fijos)}));
    } else if (reparto == 'fijos_partidos' || (reparto == 'normal' && d['modo'] == 'factura_mensual')) {
      lineas.add(trf('El resto, {r}, entre los fijos según los partidos jugados', {'r': euros(_n(e['resto']))}));
    }
    final falta = _n(d['faltante_repartido']);
    if (falta >= 0.01) lineas.add(trf('Faltaban {e}: se reparten entre los fijos', {'e': euros(falta)}));
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final l in lineas)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(Icons.arrow_right, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 4),
              Expanded(child: Text(l, style: t.bodyMedium)),
            ]),
          ),
      ]),
    );
  }
}
