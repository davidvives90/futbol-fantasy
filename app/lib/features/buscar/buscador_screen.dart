import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/avatar.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';

/// 0069: buscador global (lupa de la barra superior): jugadores, partidos y ajustes de la liga activa.
class BuscadorScreen extends ConsumerStatefulWidget {
  const BuscadorScreen({super.key});

  @override
  ConsumerState<BuscadorScreen> createState() => _BuscadorScreenState();
}

/// Pantallas y ajustes que se pueden encontrar: (icono, título, palabras clave, ruta, solo admin).
const _destinos = <(IconData, String, String, String, bool)>[
  (Icons.home_outlined, 'Inicio', 'partidos próximo convocatoria voy', '/partidos', false),
  (Icons.insights_outlined, 'Estadísticas', 'estadísticas goles asistencias tabla gráficas ficha jugador', '/clasificacion', false),
  (Icons.payments_outlined, 'Pagos', 'caja deuda pagar bizum saldo cobros', '/caja', false),
  (Icons.savings_outlined, 'Bote del equipo', 'hucha objetivos balón petos cena', '/caja', false),
  (Icons.shield_outlined, 'Fantasy', 'mercado fichar equipo alineación', '/fantasy', false),
  (Icons.gavel_outlined, 'Reglas', 'normas reglamento cesión saques calzado modalidad', '/liga/normas', false),
  (Icons.how_to_vote_outlined, 'Votaciones', 'votar decidir encuesta', '/votaciones', false),
  (Icons.event_busy_outlined, 'Quién viene y bajas', 'lesionado ausencia historial faltas', '/asistencia', false),
  (Icons.menu_book_outlined, 'Cómo funciona', 'ayuda guía palabras puntos', '/guia', false),
  (Icons.emoji_events_outlined, 'Palmarés', 'campeón temporadas trofeos', '/palmares', false),
  (Icons.celebration_outlined, 'Gala de la temporada', 'premios fin temporada resumen mi temporada química pareja', '/gala', false),
  (Icons.person_outline, 'Mi perfil', 'foto nombre apodo posición dorsal', '/liga?tab=perfil', false),
  (Icons.key_outlined, 'Contraseña', 'cuenta clave entrar', '/contrasena', false),
  (Icons.policy_outlined, 'Privacidad y datos', 'borrar cuenta permisos', '/privacidad', false),
  (Icons.block, 'Personas bloqueadas', 'bloquear desbloquear reportar denunciar', '/bloqueados', false),
  (Icons.help_outline, 'Ayuda', 'soporte preguntas', '/ayuda', false),
  (Icons.groups_outlined, 'Invitar a la liga', 'código enlace amigos whatsapp contactos agenda', '/liga', false),
  (Icons.settings_outlined, 'Ajustes de la liga', 'configuración administrador modo', '/liga/ajustes', true),
  (Icons.edit_outlined, 'Datos de la liga', 'nombre campo plazas precio equipos', '/liga/editar', true),
  (Icons.palette_outlined, 'Color y logotipo', 'imagen escudo marca', '/liga/marca', true),
  (Icons.checkroom, 'Equipaciones', 'camisetas petos colores equipos', '/liga/equipaciones', true),
  (Icons.how_to_reg_outlined, 'Convocatoria y equipos', 'lista de espera apertura turnos capitanes', '/liga/convocatoria', true),
  (Icons.payments_outlined, 'Pagos', 'precio pista luz bizum multa redondeo tarifa cuota invitados factura', '/liga/pagos', true),
  (Icons.event_repeat, 'Programar temporada', 'partidos recurrentes calendario todos los lunes', '/temporada', true),
  (Icons.add_circle_outline, 'Nuevo partido', 'crear partido suelto', '/partidos/nuevo', true),
  (Icons.rule, 'Puntuación y valoraciones', 'puntos podio top 3 notas', '/liga/reglas', true),
  (Icons.history_edu_outlined, 'Importar historial', 'excel csv temporadas anteriores', '/liga/historial', true),
  (Icons.storefront_outlined, 'Ajustes del Fantasy', 'presupuesto bonus mercado reiniciar', '/liga/fantasy', true),
];

String _norm(String s) {
  const de = 'áàäâéèëêíìïîóòöôúùüûñç';
  const a = 'aaaaeeeeiiiioooouuuunc';
  final b = StringBuffer();
  for (final c in s.toLowerCase().split('')) {
    final i = de.indexOf(c);
    b.write(i < 0 ? c : a[i]);
  }
  return b.toString();
}

class _BuscadorScreenState extends ConsumerState<BuscadorScreen> {
  final _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    final q = _norm(_q.text.trim());
    final t = Theme.of(context).textTheme;

    final miembros = mi == null
        ? const <Miembro>[]
        : (ref.watch(miembrosProvider(mi.liga.id)).valueOrNull ?? const <Miembro>[])
            .where((m) => m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)
            .toList();
    final partidos = mi == null ? const <Partido>[] : (ref.watch(partidosProvider(mi.liga.id)).valueOrNull ?? const <Partido>[]);

    final jugadores = q.isEmpty ? const <Miembro>[] : miembros.where((m) => _norm(m.nombre).contains(q)).take(8).toList();
    final ajustes = [
      for (final d in _destinos)
        if ((!d.$5 || (mi?.soyAdmin ?? false)) &&
            (d.$4 != '/fantasy' || (mi?.liga.fantasyActivo ?? false)) &&
            (q.isEmpty || _norm('${tr(d.$2)} ${d.$2} ${d.$3}').contains(q)))
          d,
    ];
    final encontrados = q.isEmpty
        ? const <Partido>[]
        : partidos.where((p) => _norm('${fechaHora(p.fechaHora)} ${p.estado.etiqueta}').contains(q)).take(6).toList();

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: TextField(
          controller: _q,
          autofocus: true,
          textInputAction: TextInputAction.search,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: tr('Busca un jugador, un partido o un ajuste'),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
        ),
        actions: [
          if (_q.text.isNotEmpty)
            IconButton(tooltip: tr('Borrar'), icon: const Icon(Icons.close), onPressed: () => setState(_q.clear)),
        ],
      ),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        if (jugadores.isNotEmpty) ...[
          const Seccion('Jugadores'),
          for (final m in jugadores)
            ListTile(
              leading: AvatarMiembro(m),
              title: Text(m.nombre),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/clasificacion/jugador/${m.id}'),
            ),
        ],
        if (encontrados.isNotEmpty) ...[
          const Seccion('Partidos'),
          for (final p in encontrados)
            Opcion(
              icono: Icons.sports_soccer,
              titulo: fechaHora(p.fechaHora),
              texto: p.estado.etiqueta,
              onTap: () => context.push('/partidos/${p.id}'),
            ),
        ],
        if (ajustes.isNotEmpty) ...[
          Seccion(q.isEmpty ? 'Ir a' : 'Pantallas y ajustes'),
          for (final d in ajustes)
            Opcion(
              icono: d.$1,
              titulo: d.$2,
              // Las pestañas principales se abren con go (están en la barra inferior); el resto, encima
              onTap: () => const {'/partidos', '/clasificacion', '/caja', '/fantasy'}.contains(d.$4) || d.$4.startsWith('/liga?') || d.$4 == '/liga'
                  ? context.go(d.$4)
                  : context.push(d.$4),
            ),
        ],
        if (q.isNotEmpty && jugadores.isEmpty && encontrados.isEmpty && ajustes.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(trf('Nada con «{q}»', {'q': _q.text.trim()}), textAlign: TextAlign.center, style: t.bodyLarge),
          ),
      ]),
    );
  }
}
