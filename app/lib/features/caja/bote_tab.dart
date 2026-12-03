import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/repos/caja_repo.dart';

/// 0068: saldo del bote, objetivos (se llenan por orden) y movimientos.
final boteProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, ligaId) => CajaRepo.boteResumen(ligaId),
);

double _n(Object? v) => (v as num?)?.toDouble() ?? 0;

/// Pestaña «Bote» de Pagos: la hucha del grupo. Todos la ven; el admin la gestiona.
class BoteTab extends ConsumerWidget {
  const BoteTab({super.key, required this.mi});
  final MiLiga mi;

  Future<void> _nuevoObjetivo(BuildContext context, WidgetRef ref) async {
    final nombre = TextEditingController();
    final meta = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Tx('Nuevo objetivo'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
            controller: nombre,
            autofocus: true,
            maxLength: 60,
            decoration: InputDecoration(labelText: tr('Qué queréis comprar'), hintText: tr('Balón nuevo, petos, cena…')),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: meta,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Cuánto cuesta'), suffixText: '€'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Crear')),
        ],
      ),
    );
    final n = nombre.text.trim();
    final m = double.tryParse(meta.text.trim().replaceAll(',', '.'));
    nombre.dispose();
    meta.dispose();
    if (ok != true || !context.mounted) return;
    if (n.isEmpty || m == null || m <= 0) {
      mostrarError(context, 'Escribe el nombre y cuánto cuesta');
      return;
    }
    await ejecutar(context, () => CajaRepo.crearObjetivo(mi.liga.id, n, m), ok: 'Objetivo creado');
    ref.invalidate(boteProvider(mi.liga.id));
  }

  Future<void> _mover(BuildContext context, WidgetRef ref) async {
    final importe = TextEditingController();
    final concepto = TextEditingController();
    var entra = true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Tx('Mover dinero del bote'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(value: true, icon: const Icon(Icons.add), label: Text(tr('Entra'))),
                ButtonSegment(value: false, icon: const Icon(Icons.remove), label: Text(tr('Sale'))),
              ],
              selected: {entra},
              onSelectionChanged: (v) => setD(() => entra = v.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: importe,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: tr('Importe'), suffixText: '€'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: concepto,
              decoration: InputDecoration(
                labelText: tr('Concepto'),
                hintText: tr(entra ? 'Lo que ya tenía el grupo' : 'Agua para el partido'),
              ),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Apuntar')),
          ],
        ),
      ),
    );
    final v = double.tryParse(importe.text.trim().replaceAll(',', '.'));
    final con = concepto.text.trim();
    importe.dispose();
    concepto.dispose();
    if (ok != true || !context.mounted) return;
    if (v == null || v <= 0) {
      mostrarError(context, 'Escribe un importe');
      return;
    }
    await ejecutarConBote(context, (permitir) => CajaRepo.moverBote(mi.liga.id, entra ? v : -v, con, permitirNegativo: permitir),
        ok: 'Apuntado en el bote');
    ref.invalidate(boteProvider(mi.liga.id));
  }

  Future<void> _comprado(BuildContext context, WidgetRef ref, Map<String, dynamic> o) async {
    final gastado = TextEditingController(text: _n(o['meta']).toStringAsFixed(2).replaceAll('.', ','));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(trf('¿Comprado «{o}»?', {'o': o['nombre']})),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Tx('Se descuenta del bote lo que costó y queda en el historial.'),
          const SizedBox(height: 12),
          TextField(
            controller: gastado,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: tr('Lo que costó'), suffixText: '€'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Marcar como comprado')),
        ],
      ),
    );
    final v = double.tryParse(gastado.text.trim().replaceAll(',', '.'));
    gastado.dispose();
    if (ok != true || v == null || v <= 0 || !context.mounted) return;
    await ejecutarConBote(context, (permitir) => CajaRepo.conseguirObjetivo(o['id'] as String, v, permitirNegativo: permitir),
        ok: '¡Comprado!');
    ref.invalidate(boteProvider(mi.liga.id));
  }

  Future<void> _borrar(BuildContext context, WidgetRef ref, Map<String, dynamic> o) async {
    // 8: sin «¿Seguro?»: se borra y se puede deshacer (el dinero nunca se toca)
    final ok = await ejecutar(context, () => CajaRepo.borrarObjetivo(o['id'] as String));
    ref.invalidate(boteProvider(mi.liga.id));
    if (!ok || !context.mounted) return;
    final nombre = '${o['nombre']}';
    final meta = double.tryParse('${o['meta'] ?? 0}') ?? 0;
    avisoDeshacer(context, trf('Objetivo «{o}» borrado', {'o': nombre}), () async {
      await CajaRepo.crearObjetivo(mi.liga.id, nombre, meta);
      ref.invalidate(boteProvider(mi.liga.id));
    });
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final bote = ref.watch(boteProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final admin = mi.soyAdmin;
    return bote.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(boteProvider(mi.liga.id))),
      data: (b) {
        final saldo = _n(b['saldo']);
        final objetivos = List<Map<String, dynamic>>.from((b['objetivos'] as List?) ?? const []);
        final conseguidos = List<Map<String, dynamic>>.from((b['conseguidos'] as List?) ?? const []);
        final movs = List<Map<String, dynamic>>.from((b['movimientos'] as List?) ?? const []);
        final ing = Map<String, dynamic>.from((b['ingresos'] as Map?) ?? const {});
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(boteProvider(mi.liga.id)),
          child: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
            // Saldo del bote
            Card(
              margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              color: cs.tertiaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Row(children: [
                  Icon(Icons.savings_outlined, size: 40, color: cs.onTertiaryContainer),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(tr('Bote del equipo'), style: t.titleSmall?.copyWith(color: cs.onTertiaryContainer)),
                      Text(euros(saldo), style: AppTheme.numero(context, size: 34, color: cs.onTertiaryContainer)),
                    ]),
                  ),
                ]),
              ),
            ),
            // De dónde sale el dinero
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                for (final (k, icono, txt) in const [
                  ('sobrantes', Icons.call_split, 'Sobrantes'),
                  ('invitados', Icons.person_add_alt, 'Invitados'),
                  ('multas', Icons.timer_off_outlined, 'Multas'),
                  ('manual', Icons.add_card, 'Aportaciones'),
                ])
                  if (_n(ing[k]) > 0)
                    Chip(avatar: Icon(icono, size: 16), label: Text('${tr(txt)} ${euros(_n(ing[k]))}')),
              ]),
            ),
            Seccion('Objetivos',
                ayuda: admin
                    ? TextButton.icon(
                        onPressed: () => _nuevoObjetivo(context, ref),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Tx('Nuevo'))
                    : null),
            if (objetivos.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Tx(
                    admin
                        ? 'Crea un objetivo (balón, petos, cena de fin de temporada…) y todos verán cuánto falta.'
                        : 'Todavía no hay objetivos. El administrador puede crear uno (balón, petos, cena…).',
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ),
            for (final o in objetivos)
              Card(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(child: Text(o['nombre'] as String, style: t.titleMedium)),
                      Text('${(o['pct'] as num?)?.round() ?? 0} %',
                          style: t.titleMedium?.copyWith(color: _n(o['pct']) >= 100 ? col.exito : cs.primary)),
                      if (admin)
                        PopupMenuButton<String>(
                          onSelected: (v) => v == 'ok' ? _comprado(context, ref, o) : _borrar(context, ref, o),
                          itemBuilder: (_) => [
                            PopupMenuItem(value: 'ok', child: Tx('Marcar como comprado')),
                            PopupMenuItem(value: 'borrar', child: Tx('Borrar objetivo')),
                          ],
                        ),
                    ]),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: (_n(o['pct']) / 100).clamp(0, 1),
                        minHeight: 10,
                        color: _n(o['pct']) >= 100 ? col.exito : cs.tertiary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(trf('Llevamos {a} de {b}', {'a': euros(_n(o['llevamos'])), 'b': euros(_n(o['meta']))}),
                        style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    if (admin && _n(o['pct']) >= 100) ...[
                      const SizedBox(height: 8),
                      BotonSecundario(
                        icono: Icons.shopping_bag_outlined,
                        texto: 'Marcar como comprado',
                        onPressed: () => _comprado(context, ref, o),
                      ),
                    ],
                  ]),
                ),
              ),
            if (admin)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: BotonSecundario(icono: Icons.swap_vert, texto: 'Apuntar entrada o gasto', onPressed: () => _mover(context, ref)),
              ),
            if (conseguidos.isNotEmpty) ...[
              const Seccion('Ya comprado'),
              for (final c in conseguidos)
                Opcion(
                  icono: Icons.check_circle_outline,
                  color: col.exito,
                  titulo: c['nombre'] as String,
                  texto: c['fecha'] == null ? null : fechaCorta(DateTime.parse(c['fecha'] as String)),
                  trailing: Text(euros(_n(c['gastado'])), style: AppTheme.tabular(t.bodyLarge)),
                ),
            ],
            const Seccion('Movimientos del bote'),
            if (movs.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Tx('Aquí irán los sobrantes de los partidos, lo de los invitados y las compras.',
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              ),
            for (final m in movs.take(30))
              ListTile(
                dense: true,
                leading: Icon(_n(m['importe']) >= 0 ? Icons.arrow_downward : Icons.arrow_upward,
                    color: _n(m['importe']) >= 0 ? col.exito : cs.onSurfaceVariant),
                title: Text(m['concepto'] as String? ?? ''),
                subtitle: Text(fechaCorta(DateTime.parse(m['fecha'] as String))),
                trailing: Text(euros(_n(m['importe'])), style: AppTheme.tabular(t.bodyLarge)),
              ),
          ]),
        );
      },
    );
  }
}

/// 0068: «Cuentas del partido», visible para todos: coste, invitados, cuota y lo que fue al bote.
class DesgloseCobro extends StatelessWidget {
  const DesgloseCobro({super.key, required this.d});
  final Map<String, dynamic> d;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final modo = d['modo'] as String? ?? 'por_partido';
    final coste = _n(d['coste']);
    final inv = (d['invitados'] as num?)?.toInt() ?? 0;
    final fijos = (d['fijos'] as num?)?.toInt() ?? 0;
    final tarifaInv = _n(d['tarifa_invitado']);
    final recInv = _n(d['recaudado_invitados']);
    final exacta = _n(d['cuota_exacta']);
    final cuota = _n(d['cuota']);
    final alBote = _n(d['al_bote']);
    final entreFijos = modo == 'invitados_resto' && recInv > 0 && fijos > 0;
    final n = entreFijos ? fijos : ((d['jugadores'] as num?)?.toInt() ?? 0);

    Widget fila(IconData i, String a, String b, {Color? color, bool fuerte = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Icon(i, size: 18, color: color ?? cs.onSurfaceVariant),
            const SizedBox(width: 10),
            Expanded(child: Text(a, style: fuerte ? t.titleSmall : t.bodyMedium)),
            Text(b, style: AppTheme.tabular(fuerte ? t.titleMedium : t.bodyMedium)?.copyWith(color: color)),
          ]),
        );

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const IconoCuadro(Icons.receipt_long_outlined, tamano: 32),
            const SizedBox(width: 10),
            Expanded(child: Tx('Cuentas del partido', style: t.titleMedium)),
          ]),
          const SizedBox(height: 8),
          if (coste > 0) fila(Icons.stadium_outlined, tr('Coste del campo'), euros(coste)),
          if (recInv > 0)
            fila(Icons.person_add_alt, trf('{n} invitados × {p}', {'n': inv, 'p': euros(tarifaInv)}), euros(recInv)),
          if (modo == 'cuota_mensual')
            fila(Icons.event_repeat, tr('Los fijos pagan con su cuota mensual'), '—')
          else if (modo == 'factura_mensual')
            fila(Icons.receipt_outlined, tr('Los fijos pagan con la factura del mes'), '—')
          else if (modo == 'tarifa_plana')
            fila(Icons.payments_outlined, trf('Tarifa plana × {n}', {'n': n}), euros(cuota),
                fuerte: true)
          else if (cuota > 0) ...[
            fila(Icons.call_split, trf(entreFijos ? 'Resto entre {n} fijos' : 'Entre {n} jugadores', {'n': n}), euros(exacta)),
            if ((cuota - exacta).abs() > 0.004)
              fila(Icons.north_east, tr('Redondeado a'), euros(cuota), fuerte: true)
            else
              fila(Icons.person_outline, tr('Cada uno paga'), euros(cuota), fuerte: true),
          ],
          if (alBote.abs() > 0.004) ...[
            const Divider(height: 16),
            fila(Icons.savings_outlined, tr(alBote > 0 ? 'Al bote del equipo' : 'Puso el bote'),
                '${alBote > 0 ? '+' : ''}${euros(alBote)}',
                color: alBote > 0 ? col.exito : cs.onSurfaceVariant, fuerte: true),
          ],
        ]),
      ),
    );
  }
}
