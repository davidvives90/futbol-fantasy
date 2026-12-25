import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import '../../data/repos/fantasy_repo.dart';
import 'fantasy_dialogs.dart';
import 'fantasy_providers.dart';
import 'tarjetas_jugador.dart';
import 'subastas_draft.dart';
import 'acciones_ficha.dart';
import 'widgets_fantasy.dart';
import '../../core/info.dart';
import '../stats/datos_estadisticas.dart';
import '../stats/estadisticas_screen.dart';

final _copiasProvider = FutureProvider.autoDispose.family<List<CopiaLibre>, (String, String)>(
  (ref, k) => FantasyRepo.copiasLibres(k.$1, k.$2),
);

/// Ficha de mercado de un jugador: precio, valoración por atributos, historial y comprar/vender.
class JugadorMercadoScreen extends ConsumerWidget {
  const JugadorMercadoScreen({super.key, required this.miembroId});
  final String miembroId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final ligaId = mi.liga.id;
    final kJugador = (ligaId: ligaId, miembroId: miembroId);
    final kYo = (ligaId: ligaId, miembroId: mi.yo.id);
    final p = mi.liga.fantasy;

    final miembro = ref.watch(miembrosPorIdProvider(ligaId))[miembroId];
    final mercado = ref.watch(mercadoProvider(ligaId)).valueOrNull ?? const <JugadorMercado>[];
    final fila = mercado.where((j) => j.miembroId == miembroId).firstOrNull;
    final valoracion = ref.watch(valoracionProvider(kJugador));
    final historial = ref.watch(historialPreciosProvider(kJugador));
    final resumen = (ref.watch(resumenFantasyProvider(ligaId)).valueOrNull ?? const <String, ResumenFantasy>{})[miembroId];
    final plantillaTodo = ref.watch(miPlantillaProvider(kYo)).valueOrNull ?? const <JugadorPlantilla>[];
    // La ficha recibida en cesión ocupa una plaza extra: no cuenta para el límite.
    final plantilla = plantillaTodo.where((j) => j.propia).toList();
    final saldo = ref.watch(miManagerProvider(kYo)).valueOrNull?.saldo;
    final abierto = ref.watch(mercadoAbiertoProvider(ligaId)).valueOrNull ?? false;
    final enPlantilla = plantillaTodo.where((j) => j.jugadorId == miembroId).firstOrNull;
    final t = Theme.of(context).textTheme;

    // Validaciones locales (el backend las repite y su mensaje es el que se muestra si falla).
    String? motivoNoCompra;
    if (fila != null && (enPlantilla == null || !enPlantilla.propia)) {
      if (!abierto) {
        motivoNoCompra = 'El mercado está cerrado.';
      } else if (!p.autoFichaje && miembroId == mi.yo.id) {
        motivoNoCompra = tr('En esta liga no puedes ficharte a ti mismo.');
      } else if (plantilla.length >= p.maxPlantilla) {
        motivoNoCompra = trf('Tu plantilla ya tiene {a} jugadores: vende uno antes.', {'a': p.maxPlantilla});
      } else if (fila.noHabitual && plantilla.any((j) => j.noHabitual)) {
        motivoNoCompra = 'Solo 1 invitado por plantilla.';
      } else if (fila.hayLibres && saldo != null && saldo < fila.precio) {
        motivoNoCompra = trf('Saldo insuficiente ({a}).', {'a': millones(saldo)});
      }
    }

    return Scaffold(
      appBar: AppBar(title: Text(miembro?.nombre ?? tr('Jugador')), actions: [
        // Sus estadísticas en la liga (gráficas, partidos, notas)
        IconButton(
          tooltip: tr('Ver estadísticas del jugador'),
          icon: const Icon(Icons.query_stats),
          onPressed: () => context.push('/clasificacion/jugador/$miembroId'),
        ),
      ]),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        // Carta del jugador: media, foto, rango, posición, valor y números clave
        CartaJugador(
          miembro: miembro,
          precio: fila?.precio,
          variacion: fila?.variacion,
          resumen: resumen,
          valoracion: fila?.rating,
        ),
        const SizedBox(height: 12),
        // 0084: lo que importa para fichar, de un vistazo: su valor y su cláusula
        _ValorYClausula(
          precio: fila?.precio,
          variacion: fila?.variacion,
          miClausula: enPlantilla != null && enPlantilla.propia ? enPlantilla.clausula : null,
          clausulaMinima: fila?.clausulaMinima,
          libres: fila?.fichasLibres ?? 0,
        ),
        const SizedBox(height: 8),
        Wrap(spacing: 8, runSpacing: 4, children: [
          if (fila?.noHabitual ?? false) InsigniaNoHabitual(bonus: p.bonusNoHabitual),
          if (fila?.pctFichado != null) Chip(label: Text(trf('En el {n} % de plantillas', {'n': fila!.pctFichado!.round()}))),
          if (enPlantilla != null && enPlantilla.cedidaAMi) const Chip(label: Tx('Cedido a ti esta jornada')),
        ]),
        const SizedBox(height: 16),
        _Seccion(
          icono: Icons.bar_chart,
          titulo: 'Últimas 5 puntuaciones',
          child: UltimasPuntuaciones(resumen),
        ),
        // 0100: más datos para fichar: sus números en la liga y sus gráficas (mismo periodo que en Estadísticas)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
          child: Row(children: [
            Icon(Icons.insights_outlined, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(tr('Sus estadísticas en la liga'), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ]),
        ),
        Consumer(builder: (context, ref, _) {
            final est = ref.watch(estadisticasProvider(ligaId));
            return est.when(
              loading: () => const SizedBox(height: 60, child: Cargando()),
              error: (e, _) => Text(mensajeError(e)),
              data: (d) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const SelectorPeriodo(),
                PanelJugador(datos: d, miembroId: miembroId, fantasy: true, esYo: miembroId == mi.yo.id, compacto: true),
              ]),
            );
          }),
        _Seccion(
          icono: Icons.show_chart,
          titulo: 'Evolución del valor',
          ayuda: Ayuda.valorMercado,
          child: historial.when(
            loading: () => const SizedBox(height: 60, child: Cargando()),
            error: (e, _) => Text(mensajeError(e)),
            data: (h) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                _Cifra(tr('Desde el inicio'), h.isEmpty || fila == null ? '–' : variacionM(fila.precio - h.first.precio),
                    color: h.isEmpty || fila == null ? null : colorVariacion(context, fila.precio - h.first.precio)),
                _Cifra(tr('Máximo'), h.isEmpty ? '–' : millones(h.map((x) => x.precio).reduce((a, b) => a > b ? a : b))),
                _Cifra(tr('Mínimo'), h.isEmpty ? '–' : millones(h.map((x) => x.precio).reduce((a, b) => a < b ? a : b))),
              ]),
              const SizedBox(height: 12),
              GraficoPrecios(puntos: h, alto: 160),
            ]),
          ),
        ),
        // Un único indicador de calidad (1–100): mezcla el rendimiento en los partidos y, si la hay,
        // la opinión de los compañeros. Es el mismo número que mueve el valor de mercado.
        if (p.verCalidad)
        _Seccion(
          icono: Icons.workspace_premium_outlined,
          titulo: 'Calidad',
          ayuda: Ayuda.calidad,
          child: _Calidad(
            rating: fila?.rating,
            evaluadores: valoracion.valueOrNull?.numEvaluadores ?? 0,
          ),
        ),
        const SizedBox(height: 24),
        if (enPlantilla != null && enPlantilla.propia)
          AccionesMiJugador(
            mi: mi,
            jugador: enPlantilla,
            nombre: miembro?.nombre ?? tr('jugador'),
            saldo: saldo,
            abierto: abierto,
          )
        else if (fila != null) ...[
          Row(children: [Tx('Fichas', style: t.titleMedium), const InfoBoton(Ayuda.fichas)]),
          Text(
            fila.hayLibres
                ? trf('Quedan {l} de {t} copias libres. Comprar una no se la quita a nadie.',
                    {'l': fila.fichasLibres, 't': fila.fichasTotales})
                : trf('Las {t} copias tienen dueño. Para tenerlo, paga la cláusula de uno (lo pierde) o hazle una oferta.',
                    {'t': fila.fichasTotales}),
            style: t.bodySmall,
          ),
          const SizedBox(height: 8),
          if (fila.hayLibres)
            _ComprarCopias(
              mi: mi,
              jugadorId: miembroId,
              nombre: miembro?.nombre ?? tr('Jugador'),
              motivoNoCompra: motivoNoCompra,
              saldo: saldo,
            ),
          if (motivoNoCompra != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(tr(motivoNoCompra), style: TextStyle(color: AppColores.of(context).aviso)),
            ),
          const SizedBox(height: 8),
          _DuenosFichas(
            mi: mi,
            jugadorId: miembroId,
            jugadorNombre: miembro?.nombre ?? 'jugador',
            precio: fila.precio,
            saldo: saldo,
            bloqueado: motivoNoCompra != null,
          ),
        ],
        if (p.autoFichaje && miembroId == mi.yo.id && (enPlantilla == null || !enPlantilla.propia) && fila != null)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Tx('Sí, puedes ficharte a ti mismo.'),
          ),
      ]),
    );
  }
}

/// Dueños de las fichas del jugador: pagar su cláusula o hacerles una oferta.
/// 0078: el día de partido no hay clausulazos hasta que acaba (null = se puede).
final clausulasBloqueadasProvider = FutureProvider.autoDispose.family<DateTime?, String>((ref, ligaId) async {
  final r = await sb.rpc('clausulas_bloqueadas_hasta', params: {'p_liga': ligaId});
  return r == null ? null : DateTime.parse(r as String).toLocal();
});

class _DuenosFichas extends ConsumerWidget {
  const _DuenosFichas({
    required this.mi,
    required this.jugadorId,
    required this.jugadorNombre,
    required this.precio,
    required this.saldo,
    required this.bloqueado,
  });
  final MiLiga mi;
  final String jugadorId, jugadorNombre;
  final double precio;
  final double? saldo;

  /// Mercado cerrado, plantilla llena o límite de no habituales.
  final bool bloqueado;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final k = (ligaId: mi.liga.id, miembroId: jugadorId);
    final kYo = (ligaId: mi.liga.id, miembroId: mi.yo.id);
    final fichas = ref.watch(fichasJugadorProvider(k));
    final t = Theme.of(context).textTheme;
    final p = mi.liga.fantasy;

    return fichas.when(
      loading: () => const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
      error: (e, _) => Text(mensajeError(e)),
      data: (lista) {
        final conDueno = lista.where((f) => !f.libre && !f.esMia).toList()
          ..sort((a, b) => (a.clausula ?? 0).compareTo(b.clausula ?? 0));
        if (conDueno.isEmpty) return const SizedBox.shrink();
        final diaPartido = ref.watch(clausulasBloqueadasProvider(mi.liga.id)).valueOrNull;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Tx('Dueños', style: t.titleSmall)),
            const IconoAyuda('Si pagas la cláusula de uno, él lo pierde y cobra lo que pagas. '
                'El día de partido no hay clausulazos hasta que acaba.'),
          ]),
          if (diaPartido != null)
            Container(
              margin: const EdgeInsets.only(bottom: 4),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: AppColores.of(context).aviso.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(children: [
                Icon(Icons.lock_clock, size: 18, color: AppColores.of(context).aviso),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(trf('Hoy hay partido: clausulazos a partir de las {h}',
                      {'h': '${diaPartido.hour.toString().padLeft(2, '0')}:${diaPartido.minute.toString().padLeft(2, '0')}'})),
                ),
              ]),
            ),
          for (final f in conDueno)
            Card(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text(f.propietarioNombre ?? '…', style: t.titleSmall)),
                    Text(trf('Cláusula {a}', {'a': millones(f.clausula)})),
                  ]),
                  if (f.protegida || f.cedida)
                    Tx(
                      f.cedida
                          ? 'Cedida esta jornada: no se puede clausular ni ofertar.'
                          : 'Protegida hasta que se cierre el próximo partido.',
                      style: t.bodySmall,
                    ),
                  Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                    OutlinedButton.icon(
                      icon: const Icon(Icons.handshake_outlined),
                      label: const Tx('Hacer oferta'),
                      onPressed: f.cedida
                          ? null
                          : () async {
                              final importe = await dialogoOferta(context,
                                  jugador: jugadorNombre,
                                  propietario: f.propietarioNombre ?? tr('su dueño'),
                                  precioMercado: precio,
                                  clausula: f.clausula,
                                  saldo: saldo,
                                  horasCaducidad: p.horasCaducidadOferta);
                              if (importe == null || !context.mounted) return;
                              final ok = await ejecutar(context, () => FantasyRepo.hacerOferta(f.fichaId, importe),
                                  ok: trf('Oferta enviada a {a}', {'a': f.propietarioNombre ?? tr('su dueño')}));
                              if (ok) refrescarFantasy(ref, kYo);
                            },
                    ),
                    const SizedBox(width: 4),
                    FilledButton.icon(
                      style: AppButtons.premium(context),
                      icon: const Icon(Icons.gavel),
                      label: const Tx('Pagar cláusula'),
                      onPressed: !f.clausulable || bloqueado || diaPartido != null || (saldo != null && saldo! < (f.clausula ?? 0))
                          ? null
                          : () async {
                              if (!await confirmar(
                                context,
                                'Pagar la cláusula',
                                trf('Pagas {c} a {d}, que pierde a {j} al instante y no puede negarse. Quedará protegido para ti hasta que se cierre el próximo partido.',
                                    {'c': millones(f.clausula), 'd': f.propietarioNombre ?? tr('su dueño'), 'j': jugadorNombre}),
                                accion: 'Pagar',
                                tipo: TipoConfirmacion.premium,
                              )) {
                                return;
                              }
                              if (!context.mounted) return;
                              final ok = await ejecutar(context, () => FantasyRepo.pagarClausula(f.fichaId),
                                  ok: trf('¡{a} es tuyo!', {'a': jugadorNombre}));
                              if (ok) refrescarFantasy(ref, kYo);
                            },
                    ),
                  ]),
                ]),
              ),
            ),
          if (saldo != null && conDueno.any((f) => f.clausulable && (f.clausula ?? 0) > saldo!))
            Text(trf('Tu saldo ({a}) no llega para alguna cláusula.', {'a': millones(saldo)}), style: t.bodySmall),
        ]);
      },
    );
  }
}


/// Sección de la ficha: título con icono y contenido en una tarjeta.
class _Seccion extends StatelessWidget {
  const _Seccion({required this.icono, required this.titulo, required this.child, this.ayuda});
  final IconData icono;
  final String titulo;
  final Widget child;
  final (String, String)? ayuda;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icono, size: 20, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(tr(titulo), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            if (ayuda != null) InfoBoton(ayuda!),
          ]),
          const SizedBox(height: 10),
          child,
        ]),
      ),
    );
  }
}

class _Cifra extends StatelessWidget {
  const _Cifra(this.etiqueta, this.valor, {this.color});
  final String etiqueta, valor;
  final Color? color;

  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(valor, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800, color: color)),
          Text(tr(etiqueta), style: Theme.of(context).textTheme.labelSmall),
        ]),
      );
}

/// Barra única de calidad 1–100 con su lectura en palabras.
class _Calidad extends StatelessWidget {
  const _Calidad({required this.rating, required this.evaluadores});
  final double? rating;
  final int evaluadores;

  static (String, Color) _nivel(int v) => switch (v) {
        >= 80 => ('Figura', const Color(0xFF1B5E20)),
        >= 65 => ('Muy bueno', const Color(0xFF2E7D32)),
        >= 50 => ('Bueno', const Color(0xFF7A8B2A)),
        >= 35 => ('Regular', const Color(0xFFB26A00)),
        _ => ('Por mejorar', const Color(0xFF8A5A00)),
      };

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (rating == null) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Tx('Aún sin datos: se calcula al jugar partidos.'));
    }
    final v = rating!.round().clamp(1, 100);
    final (etiqueta, color) = _nivel(v);
    return Semantics(
      label: trf('Calidad {v} de 100, {e}', {'v': v, 'e': tr(etiqueta)}),
      excludeSemantics: true,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text('$v', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w700, color: color)),
          Padding(padding: const EdgeInsets.only(bottom: 6, left: 4), child: Text('/100', style: t.titleMedium)),
          const SizedBox(width: 12),
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Row(children: [
              Icon(Icons.circle, size: 10, color: color),
              const SizedBox(width: 6),
              Tx(etiqueta, style: t.titleMedium),
            ]),
          ),
        ]),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: v / 100,
            minHeight: 10,
            color: color,
            backgroundColor: cs.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          evaluadores > 0
              ? trf('Según sus partidos y la opinión de {n} compañeros.', {'n': evaluadores})
              : tr('Según sus partidos.'),
          style: t.bodySmall,
        ),
      ]),
    );
  }
}


/// Comprar una copia libre (0054): en modo rareza se elige cuál (única, titular o base); en subasta o draft,
/// se explica dónde se consiguen los jugadores libres.
class _ComprarCopias extends ConsumerWidget {
  const _ComprarCopias({
    required this.mi,
    required this.jugadorId,
    required this.nombre,
    required this.motivoNoCompra,
    required this.saldo,
  });
  final MiLiga mi;
  final String jugadorId, nombre;
  final String? motivoNoCompra;
  final double? saldo;

  Future<void> _comprar(BuildContext context, WidgetRef ref, CopiaLibre c) async {
    final ok = await ejecutar(context, () => FantasyRepo.comprar(mi.liga.id, jugadorId, numero: c.numero),
        ok: trf('{n} fichado', {'n': nombre}));
    if (ok) {
      refrescarFantasy(ref, (ligaId: mi.liga.id, miembroId: mi.yo.id));
      if (context.mounted) context.pop();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = mi.liga.fantasy;
    final t = Theme.of(context).textTheme;
    if (p.modoInicio == 'subasta') {
      return Tx('En esta liga los jugadores libres salen en subasta: puja en la pestaña Mercado.', style: t.bodyMedium);
    }
    if (p.modoInicio == 'draft') {
      final d = ref.watch(draftProvider(mi.liga.id)).valueOrNull;
      if (d == null || d.enCurso) {
        return Tx('Primero se hace el draft: los jugadores se eligen por turnos en la pestaña Mercado.', style: t.bodyMedium);
      }
    }
    final copias = ref.watch(_copiasProvider((mi.liga.id, jugadorId)));
    return copias.when(
      loading: () => const LinearProgressIndicator(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(_copiasProvider((mi.liga.id, jugadorId)))),
      data: (l) {
        if (l.isEmpty) return const SizedBox.shrink();
        Widget boton(CopiaLibre c, {String? texto}) => FilledButton.icon(
              style: AppButtons.premium(context),
              icon: const Icon(Icons.add_shopping_cart),
              label: Text(texto ?? trf('Comprar copia libre · {p}', {'p': millones(c.precio)})),
              onPressed: motivoNoCompra != null || (saldo != null && saldo! < c.precio)
                  ? null
                  : () => _comprar(context, ref, c),
            );
        if (p.modoCopias != 'rareza') {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            boton(l.first),
            if (p.inflacionEscasez)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Tx('Con escasez: cada copia que se ficha encarece la siguiente un 10 %.', style: t.bodySmall),
              ),
          ]);
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Tx('Ediciones: la Única puntúa ×1,25, las Titulares ×1,10 y las Base ×1.', style: t.bodySmall),
          const SizedBox(height: 6),
          for (final c in l)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: boton(c, texto: '#${c.numero} ${tr(c.edicion)} · ×${c.puntos.toStringAsFixed(2).replaceAll('.', ',')} · ${millones(c.precio)}'),
            ),
        ]);
      },
    );
  }
}

/// 0084: valor de mercado y cláusula, grandes y claros. La cláusula es fija: se explica en una línea.
class _ValorYClausula extends StatelessWidget {
  const _ValorYClausula({
    required this.precio,
    required this.variacion,
    required this.miClausula,
    required this.clausulaMinima,
    required this.libres,
  });
  final double? precio, variacion, miClausula, clausulaMinima;
  final int libres;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    // Qué cláusula enseñar: la mía si es mío; si no, la más baja para quitárselo a alguien
    final (String titulo, double? clausula, String nota) = miClausula != null
        ? ('Tu cláusula', miClausula, 'Lo que tendrían que pagarte para quitártelo. Es fija: solo cambia si la subes.')
        : clausulaMinima != null
            ? ('Cláusula más baja', clausulaMinima, 'Págala y es tuyo: su dueño lo pierde y cobra ese dinero.')
            : ('Cláusula', null, 'Nadie lo tiene todavía.');
    Widget bloque(String etiqueta, String cifra, {Widget? extra, Color? color}) => Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Tx(etiqueta, style: t.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 2),
            Text(cifra, style: AppTheme.tabular(t.headlineSmall)?.copyWith(fontWeight: FontWeight.w800, color: color)),
            if (extra != null) extra,
          ]),
        );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            bloque(
              'Valor',
              millones(precio),
              extra: variacion == null || variacion == 0
                  ? null
                  : Text(variacionM(variacion!), style: t.labelLarge?.copyWith(color: colorVariacion(context, variacion))),
            ),
            const SizedBox(width: 12),
            bloque(titulo, clausula == null ? '–' : millones(clausula), color: AppTheme.oro),
          ]),
          const SizedBox(height: 10),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.gavel, size: 16, color: cs.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(child: Tx(nota, style: t.bodySmall)),
          ]),
          if (libres > 0) ...[
            const SizedBox(height: 4),
            Row(children: [
              Icon(Icons.shopping_bag_outlined, size: 16, color: cs.onSurfaceVariant),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                    trf(libres == 1 ? 'Queda {n} copia libre a su valor' : 'Quedan {n} copias libres a su valor', {'n': libres}),
                    style: t.bodySmall),
              ),
            ]),
          ],
        ]),
      ),
    );
  }
}
