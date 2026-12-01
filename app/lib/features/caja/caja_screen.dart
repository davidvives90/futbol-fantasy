import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../core/analitica.dart';
import '../../core/idioma.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/caja_repo.dart';
import '../shell/home_shell.dart';
import '../../core/avatar.dart';
import '../../core/guias.dart';
import 'bote_tab.dart';

final _movimientosProvider = FutureProvider.autoDispose.family<List<Movimiento>, String>(
  (ref, miembroId) => CajaRepo.movimientos(miembroId),
);

final _facturasProvider = FutureProvider.autoDispose.family<List<Factura>, String>(
  (ref, ligaId) => CajaRepo.facturas(ligaId),
);

class CajaScreen extends ConsumerWidget {
  const CajaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());

    // 4: una sola vista sin pestañas: lo que debes (o tienes a favor), el bote y tus movimientos.
    // 3: el admin tiene «Gestionar» (cobros y facturas); el jugador no ve nada de gestión.
    final avisos = mi.soyAdmin ? (ref.watch(avisosPagoProvider(mi.liga.id)).valueOrNull?.length ?? 0) : 0;
    return Scaffold(
      appBar: LigaAppBar(actions: [
        if (mi.soyAdmin)
          BotonGestionar(
            pendientes: avisos,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _GestionCaja(mi: mi))),
          ),
        const BotonGuia('caja'),
      ]),
      body: _MiSaldo(mi: mi),
    );
  }
}

/// Gestión de la caja (admin): quién debe y facturas.
class _GestionCaja extends ConsumerWidget {
  const _GestionCaja({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(ligaActualProvider) ?? mi;
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        // 0076: lo de cada mes aquí (costes, quién debe, facturas); lo que se configura una vez, en «Ajustes de pagos»
        appBar: AppBar(
          title: const Tx('Gestionar la caja'),
          actions: [
            IconButton(
              tooltip: tr('Ajustes de pagos'),
              icon: const Icon(Icons.settings_outlined),
              onPressed: () => context.push('/liga/pagos'),
            ),
          ],
          bottom: TabBar(tabs: [Tab(text: tr('Este mes')), Tab(text: tr('Quién debe')), Tab(text: tr('Facturas'))]),
        ),
        body: TabBarView(children: [_Costes(mi: m), _Deudores(mi: m), _Facturas(mi: m)]),
      ),
    );
  }
}

final avisosPagoProvider = FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>(
  (ref, ligaId) => CajaRepo.avisosPago(ligaId),
);

/// «Pagar con Bizum» (copia teléfono, importe y concepto) y «Ya he pagado» (aviso al admin para que lo confirme).
class _Pagar extends ConsumerWidget {
  const _Pagar({required this.mi, required this.deuda});
  final MiLiga mi;
  final double deuda;

  Future<void> _yaHePagado(BuildContext context, WidgetRef ref, {String metodoInicial = 'bizum'}) async {
    final importe = TextEditingController(text: deuda.toStringAsFixed(2));
    var metodo = metodoInicial;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: const Tx('Ya he pagado'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            const Tx('El administrador recibirá un aviso para confirmarlo; cuando lo haga, quedará apuntado.'),
            const SizedBox(height: 12),
            TextField(
              controller: importe,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration:  InputDecoration(labelText: tr('Importe'), suffixText: '€'),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 6, children: [
              for (final e in const {'bizum': 'Bizum', 'efectivo': 'Efectivo', 'transferencia': 'Transferencia'}.entries)
                ChoiceChip(label: Text(e.value), selected: metodo == e.key, onSelected: (_) => setD(() => metodo = e.key)),
            ]),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Avisar')),
          ],
        ),
      ),
    );
    final valor = double.tryParse(importe.text.replaceAll(',', '.'));
    importe.dispose();
    if (ok != true || valor == null || !context.mounted) return;
    final hecho = await ejecutar(context, () => CajaRepo.avisarPago(mi.liga.id, valor, metodo),
        ok: 'Aviso enviado al administrador');
    if (hecho) ref.invalidate(avisosPagoProvider(mi.liga.id));
  }

  Future<void> _hojaPagar(BuildContext context, WidgetRef ref) async {
    Analitica.evento('pagar_abrir');
    final tel = mi.liga.bizumTelefono;
    final importe = '${deuda.toStringAsFixed(2).replaceAll('.', ',')} €';
    final concepto = '${mi.liga.nombre} · ${mi.yo.nombre}';
    final r = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(trf('Pagar {x}', {'x': importe}), style: Theme.of(c).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (tel != null) ...[
              const Tx('1. Envía un Bizum con estos datos (toca para copiar):'),
              _DatoCopiable('Teléfono', tel),
              _DatoCopiable('Importe', importe),
              _DatoCopiable('Concepto', concepto),
              const SizedBox(height: 4),
              const Tx('2. Cuando lo hayas enviado, avisa:'),
            ] else
              const Tx('Paga al administrador como soléis hacerlo (efectivo, Bizum, transferencia) y avisa aquí:'),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => Navigator.pop(c, true),
              icon: const Icon(Icons.check),
              label: const Tx('Ya lo he pagado'),
            ),
          ]),
        ),
      ),
    );
    if (r == true && context.mounted) await _yaHePagado(context, ref, metodoInicial: tel != null ? 'bizum' : 'efectivo');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pendiente = (ref.watch(avisosPagoProvider(mi.liga.id)).valueOrNull ?? const [])
        .where((a) => a['miembro_id'] == mi.yo.id)
        .firstOrNull;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: pendiente != null
          ? Card(
              child: ListTile(
                leading: const Icon(Icons.hourglass_top),
                title: Text(trf('Has avisado de un pago de {x}', {'x': euros((pendiente['importe'] as num).toDouble())})),
                subtitle: const Tx('Pendiente de que lo confirme el administrador'),
              ),
            )
          : SizedBox(
              width: double.infinity,
              height: 52,
              child: FilledButton.icon(
                onPressed: () => _hojaPagar(context, ref),
                icon: const Icon(Icons.payments_outlined),
                label: Text(trf('Pagar {x}', {'x': euros(deuda)}), style: const TextStyle(fontSize: 16)),
              ),
            ),
    );
  }
}

class _DatoCopiable extends StatelessWidget {
  const _DatoCopiable(this.etiqueta, this.valor);
  final String etiqueta, valor;

  @override
  Widget build(BuildContext context) => ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(tr(etiqueta)),
        subtitle: Text(valor, style: Theme.of(context).textTheme.titleMedium),
        trailing: IconButton(
          tooltip: tr('Copiar'),
          icon: const Icon(Icons.copy, size: 20),
          onPressed: () {
            Clipboard.setData(ClipboardData(text: valor));
            mostrarOk(context, trf('{x} copiado', {'x': tr(etiqueta)}));
          },
        ),
      );
}

class _MiSaldo extends ConsumerWidget {
  const _MiSaldo({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saldos = ref.watch(saldosProvider(mi.liga.id));
    final movs = ref.watch(_movimientosProvider(mi.yo.id));
    final saldo = saldos.valueOrNull?.where((s) => s.miembroId == mi.yo.id).firstOrNull?.saldo ?? 0;
    final colores = AppColores.of(context);
    // Verde: a tu favor · ámbar: debes · gris: al día
    final color = saldo < -0.005 ? colores.aviso : (saldo > 0.005 ? colores.exito : Theme.of(context).colorScheme.onSurfaceVariant);

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(saldosProvider(mi.liga.id));
        ref.invalidate(_movimientosProvider(mi.yo.id));
      },
      child: ListView(children: [
        const SizedBox(height: 24),
        Center(child: CifraAnimada(euros(saldo), style: AppTheme.numero(context, size: 44, color: color))),
        Center(child: Text(tr(saldo < 0 ? 'Tienes pagos pendientes' : (saldo > 0 ? 'A tu favor' : 'Estás al día')))),
        if (saldo < -0.005) _Pagar(mi: mi, deuda: -saldo),
        const SizedBox(height: 16),
        _ResumenBote(mi: mi),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Tx('Movimientos', style: Theme.of(context).textTheme.titleMedium),
        ),
        ...movs.when(
          loading: () => [const Padding(padding: EdgeInsets.all(24), child: Cargando())],
          error: (e, _) => [ErrorVista(e)],
          data: (lista) => lista.isEmpty
              ? [const Padding(padding: EdgeInsets.all(24), child: Tx('Sin movimientos todavía.'))]
              : [
                  for (final m in lista)
                    ListTile(
                      leading: Icon(m.importe < 0 ? Icons.arrow_upward : Icons.arrow_downward,
                          color: m.importe < 0 ? colores.aviso : colores.exito),
                      title: Text(m.concepto ?? m.tipo),
                      subtitle: Text(fechaCorta(m.fecha)),
                      trailing: Text(euros(m.importe), style: AppTheme.tabular(Theme.of(context).textTheme.bodyLarge)),
                    ),
                ],
        ),
      ]),
    );
  }
}

class _Deudores extends ConsumerWidget {
  const _Deudores({required this.mi});
  final MiLiga mi;

  Future<void> _registrar(BuildContext context, WidgetRef ref, Miembro m, double sugerido) async {
    final importe = TextEditingController(text: sugerido > 0 ? sugerido.toStringAsFixed(2) : '');
    final concepto = TextEditingController(text: 'Pago');
    var tipo = 'pago';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text('Movimiento de ${m.nombre}'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'pago', label: Tx('Pago')),
                ButtonSegment(value: 'ajuste', label: Tx('Ajuste')),
              ],
              selected: {tipo},
              onSelectionChanged: (s) => setD(() => tipo = s.first),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: importe,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: InputDecoration(
                labelText: tr('Importe'),
                suffixText: '€',
                helperText: tipo == 'ajuste' ? 'Negativo = cargo, positivo = abono' : null,
              ),
            ),
            const SizedBox(height: 12),
            TextField(controller: concepto, decoration:  InputDecoration(labelText: tr('Concepto'))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Registrar')),
          ],
        ),
      ),
    );
    final valor = double.tryParse(importe.text.replaceAll(',', '.'));
    importe.dispose();
    final textoConcepto = concepto.text.trim();
    concepto.dispose();
    if (ok != true || valor == null || !context.mounted) return;

    await ejecutar(
      context,
      () => CajaRepo.registrarMovimiento(
        miembroId: m.id,
        tipo: tipo,
        importe: tipo == 'pago' ? valor.abs() : valor,
        concepto: textoConcepto.isEmpty ? null : textoConcepto,
      ),
      ok: 'Movimiento registrado',
    );
    ref.invalidate(saldosProvider(mi.liga.id));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final saldos = ref.watch(saldosProvider(mi.liga.id));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));

    return saldos.when(
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(saldosProvider(mi.liga.id))),
      data: (lista) {
        final ordenados = [...lista]..sort((a, b) => a.saldo.compareTo(b.saldo));
        final pendiente = lista.where((s) => s.saldo < 0).fold<double>(0, (a, s) => a + s.saldo);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(saldosProvider(mi.liga.id)),
          child: ListView(children: [
            _AvisosPendientes(mi: mi),
            ListTile(
              title: const Tx('Total pendiente de cobro'),
              trailing: Text(euros(-pendiente), style: AppTheme.numero(context, size: 22)),
            ),
            const Divider(),
            for (final s in ordenados)
              if (miembros[s.miembroId] != null)
                ListTile(
                  leading: AvatarMiembro(miembros[s.miembroId]),
                  title: Text(miembros[s.miembroId]!.nombre),
                  trailing: Text(euros(s.saldo),
                      style: AppTheme.tabular(Theme.of(context).textTheme.bodyLarge)
                          ?.copyWith(
                              color: s.saldo < -0.005
                                  ? AppColores.of(context).aviso
                                  : (s.saldo > 0.005 ? AppColores.of(context).exito : Theme.of(context).colorScheme.onSurfaceVariant))),
                  onTap: () => _registrar(context, ref, miembros[s.miembroId]!, -s.saldo),
                ),
            if (mi.liga.modoCobro == 'cuota_mensual')
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: FilledButton.icon(
                  onPressed: () async {
                    if (!await confirmar(context, 'Cuota del mes',
                        trf('Se apunta {c} a cada fijo como cuota de este mes.', {'c': euros(mi.liga.cuotaMensual ?? 0)}),
                        accion: 'Apuntar')) {
                      return;
                    }
                    if (!context.mounted) return;
                    await ejecutar(context, () async {
                      final r = await CajaRepo.cobrarCuotaMensual(mi.liga.id);
                      if (context.mounted) mostrarOk(context, trf('Cuota apuntada a {n} fijos', {'n': r['fijos']}));
                    });
                    ref.invalidate(saldosProvider(mi.liga.id));
                  },
                  icon: const Icon(Icons.event_repeat),
                  label: const Tx('Apuntar la cuota de este mes'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: OutlinedButton.icon(
                onPressed: pendiente.abs() < 0.005
                    ? null
                    : () {
                        final lineas = [
                          for (final s in ordenados)
                            if (s.saldo < -0.005 && miembros[s.miembroId] != null)
                              '• ${miembros[s.miembroId]!.nombre}: ${euros(-s.saldo)}',
                        ];
                        final texto = '${tr('Pendiente de pago')} (${mi.liga.nombre}):\n${lineas.join('\n')}'
                            '${mi.liga.bizumTelefono == null ? '' : '\n\nBizum: ${mi.liga.bizumTelefono}'}';
                        Clipboard.setData(ClipboardData(text: texto));
                        mostrarOk(context, 'Lista copiada: pégala en WhatsApp');
                      },
                icon: const Icon(Icons.copy_all_outlined),
                label: const Tx('Copiar lista para WhatsApp'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OutlinedButton.icon(
                onPressed: pendiente.abs() < 0.005
                    ? null
                    : () async {
                        if (!await confirmar(context, 'Recordar a los que deben',
                            'Cada jugador con deuda recibirá un aviso con su importe.', accion: 'Enviar')) {
                          return;
                        }
                        if (!context.mounted) return;
                        await ejecutar(context, () async {
                          final n = await CajaRepo.recordarDeudas(mi.liga.id);
                          if (context.mounted) mostrarOk(context, n == 1 ? 'Aviso enviado a 1 jugador' : 'Avisos enviados a $n jugadores');
                        });
                      },
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Tx('Recordar a todos los que deben'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Toca a un jugador para registrar un pago o un ajuste. '
                  'Recordatorio automático: ${const {'nunca': 'desactivado', 'semanal': 'cada semana', 'mensual': 'cada mes', 'trimestral': 'cada trimestre'}[mi.liga.recordatorioDeudas] ?? mi.liga.recordatorioDeudas} '
                  '(se cambia en Ajustes › Pagos).'),
            ),
          ]),
        );
      },
    );
  }
}

class _Facturas extends ConsumerWidget {
  const _Facturas({required this.mi});
  final MiLiga mi;

  Future<void> _subir(BuildContext context, WidgetRef ref) async {
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      withData: true,
    );
    final f = res?.files.single;
    if (f == null || f.bytes == null || !context.mounted) return;

    final importe = TextEditingController();
    final notas = TextEditingController();
    // v0.3: en ligas con factura mensual, por defecto la factura es del mes anterior (llega a mes vencido).
    var mensual = mi.liga.facturaMensual;
    final hoy = DateTime.now();
    var desde = DateTime(hoy.year, hoy.month - 1, 1);
    var hasta = DateTime(hoy.year, hoy.month, 0); // día 0 = último día del mes anterior
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(f.name, overflow: TextOverflow.ellipsis),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: importe,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration:  InputDecoration(labelText: tr('Importe total'), suffixText: '€'),
              ),
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: mensual,
                onChanged: (v) => setD(() => mensual = v),
                title: const Tx('Factura de un periodo'),
                subtitle: const Tx('Se reparte entre los fijos según los partidos jugados'),
              ),
              if (mensual)
                OutlinedButton.icon(
                  icon: const Icon(Icons.date_range),
                  label: Text('${fechaCorta(desde)} – ${fechaCorta(hasta)}'),
                  onPressed: () async {
                    final r = await showDateRangePicker(
                      context: c,
                      firstDate: DateTime(2024),
                      lastDate: DateTime(hoy.year + 1, 12, 31),
                      initialDateRange: DateTimeRange(start: desde, end: hasta),
                      helpText: 'Periodo de la factura',
                    );
                    if (r != null) {
                      setD(() {
                        desde = r.start;
                        hasta = r.end;
                      });
                    }
                  },
                ),
              const SizedBox(height: 12),
              TextField(controller: notas, decoration:  InputDecoration(labelText: tr('Notas (opcional)'))),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Subir')),
          ],
        ),
      ),
    );
    final valor = double.tryParse(importe.text.replaceAll(',', '.'));
    final textoNotas = notas.text.trim();
    importe.dispose();
    notas.dispose();
    if (ok != true || !context.mounted) return;

    await ejecutar(
      context,
      () => CajaRepo.subirFactura(
        ligaId: mi.liga.id,
        bytes: f.bytes!,
        extension: f.extension ?? 'pdf',
        nombreArchivo: f.name,
        importe: valor,
        notas: textoNotas.isEmpty ? null : textoNotas,
        periodoDesde: mensual ? desde : null,
        periodoHasta: mensual ? hasta : null,
        subidaPor: mi.yo.id,
      ),
      ok: mensual ? 'Factura subida: ahora puedes liquidarla' : 'Factura subida',
    );
    ref.invalidate(_facturasProvider(mi.liga.id));
  }

  /// v0.3: muestra el reparto calculado por `simular_factura` y, si el admin confirma, `liquidar_factura`.
  Future<void> _liquidar(BuildContext context, WidgetRef ref, Factura f) async {
    LiquidacionFactura sim;
    try {
      sim = await CajaRepo.simularFactura(f.id);
    } catch (e) {
      if (context.mounted) mostrarError(context, e);
      return;
    }
    if (!context.mounted) return;
    final miembros = ref.read(miembrosPorIdProvider(mi.liga.id));
    final cargos = [...sim.cargos]..sort((a, b) => b.importe.compareTo(a.importe));
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Tx('Liquidar factura'),
        content: SizedBox(
          width: double.maxFinite,
          child: ListView(shrinkWrap: true, children: [
            _filaDesglose('Importe de la factura', euros(sim.importe)),
            _filaDesglose('Pagado por reservas e invitados', '− ${euros(sim.pagadoInvitados)}'),
            _filaDesglose('A repartir entre fijos', euros(sim.resto), negrita: true),
            _filaDesglose('Partidos jugados por fijos', '${sim.partidos}'),
            _filaDesglose('Cuota por partido', euros(sim.cuota), negrita: true),
            const Divider(),
            for (final cg in cargos)
              _filaDesglose(
                '${miembros[cg.miembroId]?.nombre ?? '…'} · ${cg.partidos} partido${cg.partidos == 1 ? '' : 's'}',
                euros(cg.importe),
              ),
            if (cargos.isEmpty) const Tx('No hay partidos de fijos en ese periodo: no se cargará nada.'),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
          FilledButton(onPressed: cargos.isEmpty ? null : () => Navigator.pop(c, true), child: const Tx('Cargar a los fijos')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await ejecutar(context, () => CajaRepo.liquidarFactura(f.id), ok: 'Factura liquidada: cargos generados');
    ref.invalidate(_facturasProvider(mi.liga.id));
    ref.invalidate(saldosProvider(mi.liga.id));
  }

  static Widget _filaDesglose(String etiqueta, String valor, {bool negrita = false}) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(etiqueta)),
          Text(valor, style: negrita ? const TextStyle(fontWeight: FontWeight.bold) : null),
        ]),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final facturas = ref.watch(_facturasProvider(mi.liga.id));
    return Scaffold(
      floatingActionButton: mi.soyAdmin
          ? FloatingActionButton.extended(
              onPressed: () => _subir(context, ref),
              icon: const Icon(Icons.upload_file),
              label: const Tx('Subir factura'),
            )
          : null,
      body: facturas.when(
        loading: () => const Cargando(),
        error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(_facturasProvider(mi.liga.id))),
        data: (lista) => lista.isEmpty
            ? const Vacio('Sube aquí la factura del campo (foto o PDF) y la app reparte el importe.', titulo: 'Sin facturas', icono: Icons.receipt_long_outlined)
            : ListView(padding: const EdgeInsets.only(bottom: 96), children: [
                for (final f in lista)
                  ListTile(
                    leading: Icon(f.archivoPath.endsWith('.pdf') ? Icons.picture_as_pdf : Icons.image_outlined),
                    title: Text(f.nombreArchivo ?? 'Factura'),
                    subtitle: Text([
                      if (f.esMensual) 'Periodo ${fechaCorta(f.periodoDesde!)} – ${fechaCorta(f.periodoHasta!)}' else fechaCorta(f.fecha),
                      if (f.esMensual) f.liquidada ? 'Liquidada' : 'Pendiente de liquidar',
                      if (f.notas != null) f.notas!,
                    ].join(' · ')),
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(euros(f.importe)),
                      if (f.esMensual && f.liquidada)
                        Padding(
                            padding: const EdgeInsets.only(left: 6),
                            child: Icon(Icons.check_circle, color: AppColores.of(context).exito, size: 20)),
                      if (mi.soyAdmin && f.esMensual && !f.liquidada)
                        Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: FilledButton.tonal(
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
                            onPressed: () => _liquidar(context, ref, f),
                            child: const Tx('Liquidar'),
                          ),
                        ),
                    ]),
                    onTap: () async {
                      try {
                        final url = await CajaRepo.urlFactura(f.archivoPath);
                        if (context.mounted) await abrirUrl(context, url);
                      } catch (e) {
                        if (context.mounted) mostrarError(context, e);
                      }
                    },
                  ),
              ]),
      ),
    );
  }
}

/// Avisos de «Ya he pagado» pendientes de confirmar (admin).
class _AvisosPendientes extends ConsumerWidget {
  const _AvisosPendientes({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avisos = ref.watch(avisosPagoProvider(mi.liga.id)).valueOrNull ?? const [];
    if (avisos.isEmpty) return const SizedBox.shrink();
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    Future<void> resolver(String id, bool ok) async {
      final hecho = await ejecutar(context, () => CajaRepo.resolverAviso(id, ok), ok: ok ? 'Pago apuntado' : 'Aviso rechazado');
      if (hecho) {
        ref.invalidate(avisosPagoProvider(mi.liga.id));
        ref.invalidate(saldosProvider(mi.liga.id));
      }
    }

    return Card(
      margin: const EdgeInsets.all(12),
      color: Theme.of(context).colorScheme.tertiaryContainer,
      child: Column(children: [
        const ListTile(leading: Icon(Icons.payments_outlined), title: Tx('Pagos por confirmar')),
        for (final a in avisos)
          ListTile(
            leading: AvatarMiembro(miembros[a['miembro_id']], radio: 16),
            title: Text('${miembros[a['miembro_id']]?.nombre ?? '…'} · ${euros((a['importe'] as num).toDouble())}'),
            subtitle: Text('${a['metodo']} · ${fechaCorta(DateTime.parse(a['creado_en'] as String))}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(tooltip: tr('No lo encuentro'), icon: const Icon(Icons.close), onPressed: () => resolver(a['id'] as String, false)),
              IconButton.filled(tooltip: tr('Confirmar'), icon: const Icon(Icons.check), onPressed: () => resolver(a['id'] as String, true)),
            ]),
          ),
      ]),
    );
  }
}

/// El bote del equipo en una línea; al tocar, el detalle (objetivos, de dónde sale el dinero…).
class _ResumenBote extends ConsumerWidget {
  const _ResumenBote({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final b = ref.watch(boteProvider(mi.liga.id)).valueOrNull;
    final cs = Theme.of(context).colorScheme;
    final saldo = double.tryParse('${b?['saldo'] ?? 0}') ?? 0;
    final objetivos = (b?['objetivos'] as List?) ?? const [];
    final obj = objetivos.isEmpty ? null : Map<String, dynamic>.from(objetivos.first as Map);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      color: cs.tertiaryContainer,
      child: ListTile(
        leading: Icon(Icons.savings_outlined, color: cs.onTertiaryContainer, size: 32),
        title: Text(tr('Bote del equipo'), style: TextStyle(color: cs.onTertiaryContainer)),
        subtitle: obj == null
            ? null
            : Text(trf('Objetivo: {o}', {'o': obj['nombre']}), style: TextStyle(color: cs.onTertiaryContainer)),
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(euros(saldo), style: AppTheme.numero(context, size: 22, color: cs.onTertiaryContainer)),
          Icon(Icons.chevron_right, color: cs.onTertiaryContainer),
        ]),
        onTap: () => Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => Scaffold(appBar: AppBar(title: const Tx('Bote del equipo')), body: BoteTab(mi: mi)),
        )),
      ),
    );
  }
}

/// 0074: lo que cuesta el campo: estimado (precio de la pista + luz + extras) frente a la factura real, mes a mes,
/// y la previsión de los meses que vienen con la media real.
final costesLigaProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, ligaId) async {
  final r = await sb.rpc('costes_liga', params: {'p_liga': ligaId});
  return Map<String, dynamic>.from(r as Map);
});

class _Costes extends ConsumerWidget {
  const _Costes({required this.mi});
  final MiLiga mi;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final v = ref.watch(costesLigaProvider(mi.liga.id));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return v.when(
      skipLoadingOnReload: true,
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(costesLigaProvider(mi.liga.id))),
      data: (d) {
        double? n(dynamic x) => x == null ? null : double.tryParse('$x');
        final todos = [for (final x in (d['meses'] as List? ?? const [])) Map<String, dynamic>.from(x as Map)];
        // El mes en curso, el primero
        final meses = [
          ...todos.where((m) => _esEsteMes(m['mes'] as String)),
          ...todos.where((m) => !_esEsteMes(m['mes'] as String)),
        ];
        final media = n(d['media_real_partido']);
        final pista = n(d['pista_importe']);
        final luz = n(d['luz_importe']);
        final mesTxt = DateFormat('MMMM yyyy', idiomaActual);
        return RefreshIndicator(
          onRefresh: () async => ref.invalidate(costesLigaProvider(mi.liga.id)),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 12, 16, 96), children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.stadium_outlined),
                title: Text(pista == null
                    ? tr('Sin precio de la pista')
                    : trf(d['pista_periodo'] == 'mes' ? 'Pista: {e} al mes' : 'Pista: {e} por partido', {'e': euros(pista)})),
                subtitle: Text(luz == null ? tr('Sin suplemento de luz') : trf('Luz: +{e} por partido', {'e': euros(luz)})),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => context.push('/liga/pagos'),
              ),
            ),
            if (media != null)
              Card(
                color: cs.secondaryContainer,
                child: ListTile(
                  leading: Icon(Icons.query_stats, color: cs.onSecondaryContainer),
                  title: Text(trf('Coste real medio: {e} por partido', {'e': euros(media)})),
                  subtitle: const Tx('Según las facturas apuntadas. Sirve para prever los próximos meses.'),
                ),
              ),
            const SizedBox(height: 8),
            if (meses.isEmpty) const Tx('Aún no hay partidos.'),
            for (final m in meses)
              Card(
                color: _esEsteMes(m['mes'] as String) ? cs.primaryContainer.withValues(alpha: 0.35) : null,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      Expanded(
                        child: Text(
                          () {
                            final s = mesTxt.format(DateTime.parse(m['mes'] as String));
                            return '${s[0].toUpperCase()}${s.substring(1)}';
                          }(),
                          style: t.titleMedium,
                        ),
                      ),
                      if (m['futuro'] == true) Chip(label: Text(tr('Previsión')), visualDensity: VisualDensity.compact),
                    ]),
                    Text(
                      [
                        trf('{n} partidos', {'n': m['partidos']}),
                        if ((m['con_luz'] as num? ?? 0) > 0) trf('{n} con luz', {'n': m['con_luz']}),
                      ].join(' · '),
                      style: t.bodySmall,
                    ),
                    const SizedBox(height: 8),
                    Row(children: [
                      Expanded(child: _Cifra(etiqueta: 'Estimado', valor: euros(n(m['estimado']) ?? 0))),
                      Expanded(
                        child: _Cifra(
                          etiqueta: m['real'] == null && media != null && m['futuro'] == true ? 'Con la media real' : 'Factura',
                          valor: m['real'] != null
                              ? euros(n(m['real'])!)
                              : (media != null && m['futuro'] == true
                                  ? '≈ ${euros(media * (m['partidos'] as num))}'
                                  : '—'),
                        ),
                      ),
                      Expanded(
                        child: _Cifra(
                          etiqueta: 'Diferencia',
                          valor: m['diferencia'] == null
                              ? '—'
                              : '${(n(m['diferencia'])! > 0) ? '+' : ''}${euros(n(m['diferencia'])!)}',
                          color: m['diferencia'] == null
                              ? null
                              : (n(m['diferencia'])! > 0 ? AppColores.of(context).aviso : AppColores.of(context).exito),
                        ),
                      ),
                    ]),
                    if (_esEsteMes(m['mes'] as String) && m['real'] == null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          icon: const Icon(Icons.receipt_long_outlined, size: 18),
                          label: const Tx('Apuntar la factura'),
                          onPressed: () => DefaultTabController.of(context).animateTo(2),
                        ),
                      ),
                  ]),
                ),
              ),
            const SizedBox(height: 8),
            const AyudaTexto('Estimado = precio de la pista + luz + extras de cada partido. Al apuntar la factura del mes en «Facturas», '
                'se compara con lo estimado.'),
          ]),
        );
      },
    );
  }
}

bool _esEsteMes(String mes) {
  final d = DateTime.parse(mes);
  final h = DateTime.now();
  return d.year == h.year && d.month == h.month;
}

class _Cifra extends StatelessWidget {
  const _Cifra({required this.etiqueta, required this.valor, this.color});
  final String etiqueta, valor;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr(etiqueta), style: t.labelSmall),
      Text(valor, style: AppTheme.tabular(t.titleMedium)?.copyWith(color: color, fontWeight: FontWeight.w700)),
    ]);
  }
}
