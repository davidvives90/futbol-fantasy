import 'package:flutter/material.dart';
import '../../core/analitica.dart';
import '../../core/idioma.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/caja_repo.dart';
import '../shell/home_shell.dart';
import '../../core/avatar.dart';
import '../../core/guias.dart';
import 'bote_tab.dart';
import 'caja_meses.dart';

final _movimientosProvider = FutureProvider.autoDispose.family<List<Movimiento>, String>(
  (ref, miembroId) => CajaRepo.movimientos(miembroId),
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
      length: 2,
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
          // 0080: todo lo de cada mes (partidos, asistencias, factura, recaudaciones especiales, importes a mano) en «Meses»
          bottom: TabBar(tabs: [Tab(text: tr('Meses')), Tab(text: tr('Quién debe'))]),
        ),
        body: TabBarView(children: [CajaMesesLista(mi: m), _Deudores(mi: m)]),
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
    final importe = TextEditingController(text: decimal(deuda, 2));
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
                ChoiceChip(label: Text(tr(e.value)), selected: metodo == e.key, onSelected: (_) => setD(() => metodo = e.key)),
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
    final importe = '${decimal(deuda, 2).replaceAll('.', ',')} €';
    final concepto = '${mi.liga.nombre} · ${mi.yo.nombre}';
    final r = await showModalBottomSheet<String>(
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
            // 0084: un toque avisa al admin del pago completo; otro importe, aparte
            FilledButton.icon(
              onPressed: () => Navigator.pop(c, 'todo'),
              icon: const Icon(Icons.check),
              label: Text(trf('Ya he pagado {x}', {'x': importe})),
            ),
            const SizedBox(height: 8),
            TextButton(onPressed: () => Navigator.pop(c, 'otro'), child: const Tx('He pagado otro importe')),
          ]),
        ),
      ),
    );
    if (!context.mounted || r == null) return;
    final metodo = tel != null ? 'bizum' : 'efectivo';
    if (r == 'otro') {
      await _yaHePagado(context, ref, metodoInicial: metodo);
      return;
    }
    final hecho = await ejecutar(context, () => CajaRepo.avisarPago(mi.liga.id, deuda, metodo),
        ok: tr('Avisado: el administrador lo confirmará'));
    if (hecho) ref.invalidate(avisosPagoProvider(mi.liga.id));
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
        const SizedBox(height: 20),
        // Una frase, sin signo menos: «Debes 5,00 €»
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: CifraAnimada(
                saldo < -0.005
                    ? trf('Debes {e}', {'e': euros(-saldo)})
                    : saldo > 0.005
                        ? trf('{e} a tu favor', {'e': euros(saldo)})
                        : tr('Estás al día'),
                style: AppTheme.numero(context, size: 36, color: color)),
          ),
        ),
        if (saldo < -0.005) _Pagar(mi: mi, deuda: -saldo),
        const SizedBox(height: 16),
        _ResumenBote(mi: mi),
        // 0080: cualquiera puede ver cómo se ha repartido cada mes. El admin lo tiene en Gestionar › Meses
        if (!mi.soyAdmin) Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ListTile(
            leading: const IconoCuadro(Icons.calendar_month_outlined, tamano: 36),
            title: const Tx('Cuentas por mes'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => Scaffold(appBar: AppBar(title: const Tx('Cuentas por mes')), body: CajaMesesLista(mi: mi)),
            )),
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Tx('Tus movimientos', style: Theme.of(context).textTheme.titleMedium),
        ),
        ...movs.when(
          loading: () => [const Padding(padding: EdgeInsets.all(24), child: Cargando())],
          error: (e, _) => [ErrorVista(e)],
          data: (lista) => lista.isEmpty
              ? [const Padding(padding: EdgeInsets.all(24), child: Tx('Sin movimientos todavía.'))]
              : [
                  for (final m in lista)
                    _FilaMovimiento(m),
                ],
        ),
      ]),
    );
  }
}

/// Qué fue y cuánto: «Partido del jue 24 dic  −5,00 €», «Has pagado · Bizum  +45,00 €».
class _FilaMovimiento extends StatelessWidget {
  const _FilaMovimiento(this.m);
  final Movimiento m;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final concepto = m.concepto ?? m.tipo;
    final dia = diaDelPartido(concepto, m.fecha);
    final formato = DateFormat('EEE d MMM', idiomaActual);
    final entra = m.importe > 0;
    final titulo = dia != null
        ? trf('Partido del {f}', {'f': formato.format(dia)})
        : m.tipo == 'pago' && entra
            ? [tr('Has pagado'), if (concepto.toLowerCase() != 'pago') tr(concepto)].join(' · ')
            : tr(concepto);
    return ListTile(
      title: Text(titulo),
      // En los partidos el día ya va en el título
      subtitle: dia != null ? null : Text(formato.format(m.fecha.toLocal())),
      trailing: Text('${entra ? '+' : ''}${euros(m.importe)}',
          style: AppTheme.tabular(t.bodyLarge)?.copyWith(color: entra ? AppColores.of(context).exito : null, fontWeight: FontWeight.w600)),
    );
  }
}

/// El día de «Partido 24/12», con el año del apunte (si cae en el futuro, el anterior). null si no es de un partido.
DateTime? diaDelPartido(String concepto, DateTime apunte) {
  final r = RegExp(r'^Partido (\d{1,2})/(\d{1,2})$').firstMatch(concepto.trim());
  if (r == null) return null;
  final d = DateTime(apunte.year, int.parse(r.group(2)!), int.parse(r.group(1)!));
  return d.isAfter(apunte.add(const Duration(days: 31))) ? DateTime(d.year - 1, d.month, d.day) : d;
}

class _Deudores extends ConsumerWidget {
  const _Deudores({required this.mi});
  final MiLiga mi;

  Future<void> _registrar(BuildContext context, WidgetRef ref, Miembro m, double sugerido) async {
    final importe = TextEditingController(text: sugerido > 0 ? decimal(sugerido, 2) : '');
    final concepto = TextEditingController(text: tr('Pago'));
    var tipo = 'pago';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setD) => AlertDialog(
          title: Text(trf('Movimiento de {n}', {'n': m.nombre})),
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
                helperText: tipo == 'ajuste' ? tr('Negativo = cargo, positivo = abono') : null,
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
        concepto: textoConcepto.isEmpty ? null : (textoConcepto == tr('Pago') ? 'Pago' : textoConcepto),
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
                          if (context.mounted) mostrarOk(context, n == 1 ? 'Aviso enviado a 1 jugador' : trf('Avisos enviados a {a} jugadores', {'a': n}));
                        });
                      },
                icon: const Icon(Icons.notifications_active_outlined),
                label: const Tx('Recordar a todos los que deben'),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(trf('Toca a un jugador para registrar un pago o un ajuste. Recordatorio automático: {a} (se cambia en Ajustes › Pagos).', {'a': tr(const {'nunca': 'desactivado', 'semanal': 'cada semana', 'mensual': 'cada mes', 'trimestral': 'cada trimestre'}[mi.liga.recordatorioDeudas] ?? mi.liga.recordatorioDeudas)})),
            ),
          ]),
        );
      },
    );
  }
}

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
              IconButton.filled(
                  tooltip: tr('Confirmar'),
                  icon: Icon(Icons.check, color: Theme.of(context).colorScheme.onPrimary),
                  onPressed: () => resolver(a['id'] as String, true)),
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
