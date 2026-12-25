import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/repos/fantasy_repo.dart';
import 'fantasy_dialogs.dart';
import 'fantasy_providers.dart';
import 'subastas_draft.dart';

/// Todo lo que puedes hacer con un jugador tuyo, en la ficha del jugador y con una explicación corta:
/// subir la cláusula, venderlo ya al mercado, ponerlo en subasta (tú fijas el precio) o cederlo una jornada.
class AccionesMiJugador extends ConsumerWidget {
  const AccionesMiJugador({
    super.key,
    required this.mi,
    required this.jugador,
    required this.nombre,
    required this.saldo,
    required this.abierto,
  });
  final MiLiga mi;
  final JugadorPlantilla jugador;
  final String nombre;
  final double? saldo;
  final bool abierto;

  LigaMiembro get _k => (ligaId: mi.liga.id, miembroId: mi.yo.id);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = mi.liga.fantasy;
    final j = jugador;
    final fichaId = j.fichaId;
    final t = Theme.of(context).textTheme;
    final proximo = ref.watch(proximoPartidoProvider(mi.liga.id));
    final subasta = (ref.watch(subastasProvider(mi.liga.id)).valueOrNull ?? const <Subasta>[])
        .where((s) => s.abierta && s.fichaId != null && s.fichaId == fichaId && s.vendedorId == mi.yo.id)
        .firstOrNull;
    final ocupada = j.cedidaAOtro || j.enCesionOfrecida || subasta != null;
    final motivoCerrado = !abierto ? tr('El mercado está cerrado hasta que se calculen los puntos del partido.') : null;

    void refrescar() {
      refrescarFantasy(ref, _k);
      ref.invalidate(subastasProvider(mi.liga.id));
    }

    Future<void> subirClausula() async {
      if (fichaId == null) return;
      final nueva = await dialogoClausula(context,
          jugador: nombre, params: p, actual: j.clausula ?? j.precio, precioMercado: j.precio, saldo: saldo);
      if (nueva == null || !context.mounted) return;
      final ok = await ejecutar(context, () => FantasyRepo.fijarClausula(fichaId, nueva),
          ok: trf('Cláusula de {n}: {x}', {'n': nombre, 'x': millones(nueva)}));
      if (ok) refrescar();
    }

    Future<void> venderYa() async {
      final recibes = p.precioVenta(j.precio);
      if (!await confirmar(
        context,
        trf('Vender a {n}', {'n': nombre}),
        trf('Vuelve al mercado al momento. Precio {p} − {c} % de comisión: recibes {r}.', {
          'p': millones(j.precio),
          'c': (p.comisionVenta * 100).toStringAsFixed(0),
          'r': millones(recibes),
        }),
        accion: 'Vender',
        tipo: TipoConfirmacion.peligro,
      )) {
        return;
      }
      if (!context.mounted) return;
      final ok = await ejecutar(context, () => FantasyRepo.vender(mi.liga.id, j.jugadorId, fichaId: fichaId),
          ok: trf('{n} vendido', {'n': nombre}));
      if (ok) refrescar();
    }

    Future<void> subastar() async {
      if (fichaId == null) return;
      final r = await showDialog<(double, int)>(context: context, builder: (_) => _DialogoSubasta(nombre: nombre, precio: j.precio));
      if (r == null || !context.mounted) return;
      final ok = await ejecutar(context, () => FantasyRepo.ponerEnSubasta(fichaId, r.$1, r.$2),
          ok: trf('{n} está en subasta', {'n': nombre}));
      if (ok) refrescar();
    }

    Future<void> cancelarSubasta(Subasta s) async {
      // Se puede retirar siempre; si ya hay pujas, se anulan (avisando a quien pujó)
      if (s.numPujas > 0 &&
          !await confirmar(
            context,
            trf('Retirar a {n} de la subasta', {'n': nombre}),
            trf('Hay {p} pujas: se anulan y el dinero vuelve a quien pujó. {n} sigue siendo tuyo.', {'p': s.numPujas, 'n': nombre}),
            accion: 'Retirar',
          )) {
        return;
      }
      if (!context.mounted) return;
      final ok = await ejecutar(context, () => FantasyRepo.cancelarSubasta(s.id), ok: tr('Retirado de la subasta'));
      if (ok) refrescar();
    }

    Future<void> ceder() async {
      if (fichaId == null) return;
      final pct = await dialogoCesion(context, jugador: nombre, params: p, precioMercado: j.precio);
      if (pct == null || !context.mounted) return;
      final ok = await ejecutar(context, () => FantasyRepo.ofrecerCesion(fichaId, pct),
          ok: trf('{n} ofrecido en cesión al {x}', {'n': nombre, 'x': pctTexto(pct)}));
      if (ok) refrescar();
    }

    Future<void> retirarCesion() async {
      if (fichaId == null) return;
      final ok = await ejecutar(context, () async {
        final id = await FantasyRepo.miCesionOfrecida(mi.liga.id, fichaId);
        if (id == null) throw tr('La cesión ya no está disponible (aceptada o cerrada).');
        await FantasyRepo.cancelarCesion(id);
      }, ok: tr('Cesión retirada'));
      if (ok) refrescar();
    }

    // Cada fila: qué es, su dato principal grande y un botón del mismo tamaño en todas
    Widget accion({
      required IconData icono,
      required String titulo,
      required String valor,
      required String boton,
      required VoidCallback? onPressed,
      bool peligro = false,
      bool candado = false,
    }) {
      final cs = Theme.of(context).colorScheme;
      final estilo = peligro ? AppButtons.peligro(context) : null;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(children: [
          Icon(icono, color: peligro ? AppColores.of(context).aviso : cs.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr(titulo), style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              Row(children: [
                if (candado) ...[Icon(Icons.lock, size: 16, color: cs.onSurface), const SizedBox(width: 4)],
                Flexible(child: Text(valor, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis)),
              ]),
            ]),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 140,
            height: 44,
            child: peligro
                ? OutlinedButton(style: estilo, onPressed: onPressed, child: Text(boton, textAlign: TextAlign.center))
                : FilledButton.tonal(onPressed: onPressed, child: Text(boton, textAlign: TextAlign.center)),
          ),
        ]),
      );
    }

    void ayuda() => showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Tx('Tu jugador'),
            content: SingleChildScrollView(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (a, b) in [
                  ('Cláusula', trf('Lo que tiene que pagar otro mánager para llevárselo sin preguntarte. Se fija al comprarlo y solo puede subir. Al subirla pagas el {c} % de la subida.',
                      {'c': (p.costeSubidaClausula * 100).toStringAsFixed(0)})),
                  ('Vender', trf('Vuelve al mercado al momento y cobras su valor menos un {c} % de comisión.',
                      {'c': (p.comisionVenta * 100).toStringAsFixed(0)})),
                  ('Subasta', tr('Tú fijas el precio de salida y se lo lleva la puja más alta. Si nadie puja, sigue siendo tuyo. Puedes retirarlo cuando quieras.')),
                  if (p.cesionesActivas)
                    ('Cesión', tr('Otro mánager lo alinea en el próximo partido y te paga un % de su valor. Después vuelve contigo.')),
                  ('Mercado cerrado', tr('Mientras se calculan los puntos de un partido no se puede comprar ni vender.')),
                ]) ...[
                  Tx(a, style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(b, style: t.bodyMedium),
                  const SizedBox(height: 12),
                ],
              ]),
            ),
            actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Entendido'))],
          ),
        );

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Tx('Tu jugador', style: t.titleMedium)),
            IconButton(tooltip: tr('Cómo funciona'), icon: const Icon(Icons.help_outline), onPressed: ayuda),
          ]),
          if (motivoCerrado != null) Tx('Mercado cerrado hasta que se calculen los puntos', style: t.bodySmall),
          if (j.cedidaAOtro) Tx('Cedido esta jornada', style: t.bodySmall),
          accion(
            icono: Icons.shield_outlined,
            titulo: tr('Cláusula'),
            valor: millones(j.clausula ?? j.precio),
            candado: true,
            boton: tr('Subir cláusula'),
            onPressed: !abierto || j.cedidaAOtro ? null : subirClausula,
          ),
          const Divider(height: 1),
          accion(
            icono: Icons.sell_outlined,
            titulo: tr('Vender ya'),
            valor: trf('Recibes {x}', {'x': millones(p.precioVenta(j.precio))}),
            boton: tr('Vender'),
            peligro: true,
            onPressed: !abierto || ocupada ? null : venderYa,
          ),
          const Divider(height: 1),
          if (subasta == null)
            accion(
              icono: Icons.gavel,
              titulo: tr('Subasta'),
              valor: tr('No está en subasta'),
              boton: tr('Subastar'),
              onPressed: !abierto || ocupada ? null : subastar,
            )
          else
            accion(
              icono: Icons.gavel,
              titulo: trf('En subasta · {n} pujas', {'n': subasta.numPujas}),
              valor: subasta.mejor != null
                  ? trf('Mejor puja {x}', {'x': millones(subasta.mejor)})
                  : trf('Salida {x}', {'x': millones(subasta.precioSalida)}),
              boton: tr('Retirar'),
              onPressed: () => cancelarSubasta(subasta),
            ),
          if (p.cesionesActivas) ...[
            const Divider(height: 1),
            j.enCesionOfrecida
                ? accion(
                    icono: Icons.swap_horiz,
                    titulo: tr('Cesión'),
                    valor: tr('Ofrecido'),
                    boton: tr('Retirar'),
                    onPressed: retirarCesion,
                  )
                : accion(
                    icono: Icons.swap_horiz,
                    titulo: tr('Cesión'),
                    valor: proximo == null ? tr('Sin partido convocado') : tr('Una jornada'),
                    boton: tr('Ceder'),
                    onPressed: j.cedidaAOtro || subasta != null || proximo == null ? null : ceder,
                  ),
          ],
        ]),
      ),
    );
  }
}

class _DialogoSubasta extends StatefulWidget {
  const _DialogoSubasta({required this.nombre, required this.precio});
  final String nombre;
  final double precio;

  @override
  State<_DialogoSubasta> createState() => _DialogoSubastaState();
}

class _DialogoSubastaState extends State<_DialogoSubasta> {
  late final _c = TextEditingController(text: decimal(widget.precio, 1));
  int _horas = 24;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final precio = double.tryParse(_c.text.trim().replaceAll(',', '.'));
    return AlertDialog(
      title: Text(trf('Subastar a {n}', {'n': widget.nombre})),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(trf('Valor de mercado: {x}. Pon el precio mínimo al que lo vendes.', {'x': millones(widget.precio)})),
        const SizedBox(height: 12),
        TextField(
          controller: _c,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: tr('Precio de salida'), suffixText: 'M'),
        ),
        const SizedBox(height: 12),
        Text(tr('Duración'), style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 6),
        SegmentedButton<int>(
          segments: const [
            ButtonSegment(value: 12, label: Text('12 h')),
            ButtonSegment(value: 24, label: Text('24 h')),
            ButtonSegment(value: 48, label: Text('48 h')),
          ],
          selected: {_horas},
          onSelectionChanged: (s) => setState(() => _horas = s.first),
        ),
      ]),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Tx('Cancelar')),
        FilledButton(
          onPressed: precio == null || precio <= 0 ? null : () => Navigator.pop(context, (precio, _horas)),
          child: const Tx('Subastar'),
        ),
      ],
    );
  }
}
