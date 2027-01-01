import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/equipaciones.dart';
import '../../core/info.dart';
import '../../core/utils.dart';
import '../equipos/prediccion_card.dart' show ayudaXg;
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';

/// El admin escribe las normas acordadas (texto libre). Se ven en Reglas.
Future<void> editarNormas(BuildContext context, WidgetRef ref, String ligaId, String? actuales) async {
  final c = TextEditingController(text: actuales ?? '');
  final texto = await showDialog<String>(
    context: context,
    builder: (d) => AlertDialog(
      title: const Tx('Normas de la liga'),
      content: SizedBox(
        width: 520,
        child: TextField(
          controller: c,
          autofocus: true,
          minLines: 8,
          maxLines: 16,
          maxLength: 6000,
          decoration: InputDecoration(
            hintText: tr('Ej.:\n• Llegar 10 min antes.\n• Darse de baja antes del domingo a las 20:00.\n'
                '• Pagar antes del siguiente partido.\n• Equipación: blanco y color.'),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Tx('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(d, c.text.trim()), child: const Tx('Guardar')),
      ],
    ),
  );
  if (texto == null || !context.mounted) return;
  if (await ejecutar(context, () => LigasRepo.actualizarLiga(ligaId, {'normas': texto.isEmpty ? null : texto}),
      ok: 'Normas guardadas')) {
    refrescarLigas(ref);
  }
}

/// Cómo funciona: las palabras de la app, cómo está configurada la liga y las explicaciones. Lo acordado está en Reglas.
class GuiaScreen extends ConsumerWidget {
  const GuiaScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    final l = mi.liga;
    final f = l.fantasy;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    Widget seccion(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Text(tr(texto).toUpperCase(), style: t.labelMedium?.copyWith(letterSpacing: 1, color: cs.onSurfaceVariant)),
        );
    Widget dato(IconData i, String titulo, String valor) => ListTile(
          dense: true,
          leading: Icon(i, size: 20),
          title: Tx(titulo),
          trailing: Tx(valor, style: t.labelLarge),
        );
    Widget tema((String, String) a, IconData i) => ExpansionTile(
          leading: Icon(i),
          title: Tx(a.$1),
          childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [Tx(a.$2, style: t.bodyMedium)],
        );

    return Scaffold(
      appBar: AppBar(title: const Tx('Cómo funciona')),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        // ───── Palabras de la app, en una línea cada una
        seccion('Palabras de la app'),
        for (final (palabra, significado) in [
          ('Fijo', 'Juega todas las semanas: ya está en la lista y solo dice si no puede ir.'),
          ('Reserva', 'Juega cuando hay hueco: se apunta como suplente y entra por orden.'),
          ('Invitado', 'Alguien de fuera que viene de vez en cuando.'),
          if (l.fantasyActivo) ...[
            ('Mánager', 'Cada jugador en el Fantasy, con su equipo y su dinero.'),
            ('Disponibles', 'Cuántos mánagers más pueden fichar a ese jugador.'),
            ('Cláusula', 'Precio por el que otro mánager te lo puede quitar sin preguntarte.'),
            if (f.cesionesActivas) ('Cesión', 'Prestar un jugador una jornada a cambio de dinero.'),
          ],
          if (l.prediccionActiva) ('Pronóstico', 'Lo que la app espera del partido con los equipos hechos.'),
        ])
          ListTile(
            dense: true,
            title: Text(tr(palabra), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            subtitle: Text(tr(significado), style: t.bodyMedium),
          ),

        // ───── Cómo está configurada esta liga
        seccion('Cómo está configurada'),
        dato(Icons.sports_soccer, 'Formato', trf('{a} contra {a} · {b} equipos', {'a': l.jugadoresPorEquipo, 'b': l.numEquipos})),
        dato(Icons.groups, 'Plazas por partido', '${l.plazas}${l.plazasFijas != null ? ' (${trf('{n} fijos', {'n': l.plazasFijas!})})' : ''}'),
        ListTile(
          dense: true,
          leading: const Icon(Icons.checkroom, size: 20),
          title: const Tx('Equipaciones'),
          trailing: Wrap(spacing: 10, children: [for (var i = 1; i <= l.numEquipos.clamp(2, 4); i++) EtiquetaEquipo(i)]),
        ),
        dato(Icons.payments_outlined, 'Cobro', l.facturaMensual ? 'Factura mensual' : 'Por partido'),
        if (l.precioEstimado != null) dato(Icons.euro, 'Precio aproximado', trf('{a} por jugador', {'a': euros(l.precioEstimado)})),
        if (l.precioInvitado != null) dato(Icons.person_add_alt, 'Reservas e invitados', trf('{a} por partido', {'a': euros(l.precioInvitado)})),
        dato(Icons.lock_clock, 'Convocatoria',
            tr(modosConvocatoria.firstWhere((m) => m.$1 == l.modoConvocatoria, orElse: () => modosConvocatoria.first).$2)),
        if (l.modoConvocatoria == 'apertura' || l.modoConvocatoria == 'turnos')
          dato(Icons.schedule, 'Se abre',
              l.aperturaAleatoria ? tr('En las 3 horas siguientes al partido anterior, a una hora al azar') : trf('{a} h tras el partido anterior', {'a': l.horasAperturaConvocatoria})),
        if (l.modoConvocatoria == 'turnos')
          dato(Icons.timelapse, 'Turnos', trf('Fijos → reservas → invitados, cada {a} h', {'a': l.horasTurno})),
        if (l.modoConvocatoria == 'minimo')
          dato(Icons.groups_outlined, 'Mínimo de jugadores',
              trf('{a} · se decide {b} h antes', {'a': l.minimoJugadores ?? l.plazas, 'b': l.horasDecision})),
        dato(Icons.format_list_numbered, 'Lista de espera', l.fijosPrimero ? 'Los fijos primero' : 'Por orden de apuntarse'),
        dato(Icons.assignment_outlined, 'Acta del partido',
            tr(modosActa.firstWhere((m) => m.$1 == l.quienRellena, orElse: () => modosActa.first).$2)),
        dato(Icons.how_to_vote_outlined, 'Valoración', l.votaPodio ? 'Podio Top 3 (1.º, 2.º y 3.º)' : l.valoracionDetallada ? 'Detallada (por aspectos)' : 'Rápida (1 a 5)'),
        dato(Icons.shield_outlined, 'Fantasy', l.fantasyActivo ? trf('Plantillas de hasta {a} jugadores', {'a': f.maxPlantilla}) : 'Desactivado'),
        if (l.fantasyActivo) dato(Icons.verified_user_outlined, 'Protección tras fichar', trf('{a} días', {'a': f.proteccionDias})),
        dato(Icons.lock_clock, 'Cierre de alineación', trf('{a} h antes', {'a': f.horasCierreAlineacion.toStringAsFixed(0)})),
        dato(Icons.star_half, 'Multiplicador de invitados',
            f.bonusNoHabitual > 1 ? '×${f.bonusNoHabitual.toStringAsFixed(1).replaceAll('.', ',')}' : 'Desactivado'),
        dato(Icons.sports_handball, 'Bonus por rol', f.bonusRoles ? 'Activado' : 'Desactivado'),

        // ───── Una semana normal
        seccion('Una semana normal'),
        for (final (n, texto) in [
          ('1', switch (l.modoConvocatoria) {
            'apertura' => 'Los fijos ya están en la lista y confirman. El resto se apunta cuando se abre, tras el partido anterior.',
            'clasica' => 'Se abre la convocatoria. Los fijos ya están dentro; el resto pulsa «Voy» y espera plaza.',
            'libre' => 'Se abre la convocatoria y todos pulsan «Voy»: entra quien antes llega.',
            'turnos' => 'Se apuntan primero los fijos; después, las reservas; y al final, los invitados.',
            _ => 'Todos pulsan «Voy». Si a la hora límite no se llega al mínimo, el partido se cancela solo.',
          }),
          ('2', 'El admin hace equipos equilibrados con las estadísticas de cada uno.'),
          if (l.fantasyActivo) ('3', 'Antes del cierre, cada mánager prepara su alineación del Fantasy.'),
          ('4', l.abrirSolo ? 'Se juega. Al acabar se abre sola la votación.' : 'Se juega. El admin pulsa «Partido jugado» y se abre la votación.'),
          if (l.quienRellena == 'jugadores') ...[
            ('5', 'Cada jugador envía el resultado, quién marcó y sus notas (1 minuto).'),
            ('6', 'La app junta lo que ha puesto cada uno; si algo no cuadra, el admin lo resuelve.'),
          ] else ...[
            ('5', l.quienRellena == 'arbitro'
                ? 'El árbitro pone el resultado y quién marcó; los jugadores, sus notas.'
                : 'Los capitanes ponen el resultado y quién marcó; los jugadores, sus notas.'),
            ('6', l.quienRellena == 'arbitro'
                ? 'Vale lo que ponga el árbitro y se calculan los puntos.'
                : 'Si los capitanes no coinciden, el admin lo resuelve.'),
          ],
          ('7', 'Se publican los puntos, el MVP, la clasificación y los nuevos precios del mercado.'),
        ])
          ListTile(
            leading: CircleAvatar(radius: 14, child: Text(n, style: const TextStyle(fontSize: 13))),
            title: Tx(texto),
          ),

        // ───── Explicaciones
        seccion('Partidos'),
        if (l.modoConvocatoria == 'apertura') tema(Ayuda.apertura, Icons.lock_clock),
        tema(Ayuda.rangos, Icons.badge_outlined),
        tema(Ayuda.listaEspera, Icons.hourglass_top),
        if (l.facturaMensual) tema(Ayuda.facturaMensual, Icons.receipt_long_outlined),
        seccion('Votación y puntos'),
        tema(Ayuda.puntos, Icons.calculate_outlined),
        tema(Ayuda.notas, Icons.how_to_vote_outlined),
        tema(Ayuda.mvp, Icons.star_outline),
        tema(Ayuda.destacados, Icons.local_fire_department_outlined),
        tema(Ayuda.noMeFije, Icons.visibility_off_outlined),
        tema(Ayuda.disputas, Icons.report_outlined),
        if (l.prediccionActiva) tema(ayudaXg, Icons.insights),
        if (l.fantasyActivo) ...[
        seccion('Fantasy'),
        tema(Ayuda.repartoInicial, Icons.casino_outlined),
        tema(Ayuda.valorMercado, Icons.trending_up),
        tema(Ayuda.fichas, Icons.style_outlined),
        tema(Ayuda.clausula, Icons.gavel_outlined),
        tema(Ayuda.cesion, Icons.swap_horiz),
        tema(Ayuda.alineacion, Icons.sports),
        tema(Ayuda.rolesBonus, Icons.sports_handball),
        tema(Ayuda.multiplicadorInvitado, Icons.star_half),
        ],
      ]),
    );
  }
}
