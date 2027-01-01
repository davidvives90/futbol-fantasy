import 'package:flutter/material.dart';
import 'aviso_admin.dart';
import 'eliminar_liga.dart';
import '../../core/theme.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/exportar.dart';
import '../onboarding/crear_liga_screen.dart' show QueIncluyeNivel;
import '../../core/contactos.dart';
import 'liga_screen.dart' show precrearJugadores, regenerarCodigoLiga, invitarDesdeAgenda;
import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';
import '../../data/repos/reportes_repo.dart';

/// Ajustes de la liga (solo admin): todo lo que se configura, agrupado, fuera de la vista de jugadores.
class AjustesLigaScreen extends ConsumerStatefulWidget {
  const AjustesLigaScreen({super.key, this.enPestana = false});

  /// true: contenido de la pestaña «Ajustes» de Liga (sin Scaffold ni AppBar propios).
  final bool enPestana;

  @override
  ConsumerState<AjustesLigaScreen> createState() => _AjustesLigaScreenState();
}

class _AjustesLigaScreenState extends ConsumerState<AjustesLigaScreen> {
  bool _verTodo = false;

  Future<void> _cambiarNivel(Liga l, String nivel) async {
    if (nivel == l.nivel) return;
    final nombre = tr(nivelesLiga.firstWhere((n) => n.$1 == nivel).$3);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(trf('¿Pasar a modo {n}?', {'n': nombre})),
        content: SingleChildScrollView(child: QueIncluyeNivel(nivel: nivel)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Cancelar')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Cambiar')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (await ejecutar(context, () => LigasRepo.actualizarLiga(l.id, ajustesNivelEnMarcha(nivel)),
        ok: trf('Modo {n} activado', {'n': nombre}))) {
      refrescarLigas(ref);
    }
  }

  /// 0092: cuántos partidos de sanción supone una roja.
  Future<void> _sancionRoja(MiLiga mi) async {
    final n = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Tx('Partidos de sanción por roja'),
        children: [
          for (final x in const [0, 1, 2, 3])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(c, x),
              child: Row(children: [
                Icon(x == mi.liga.sancionRoja ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20),
                const SizedBox(width: 12),
                Text(x == 0 ? tr('Sin sanción') : trf(x == 1 ? '{n} partido' : '{n} partidos', {'n': x})),
              ]),
            ),
        ],
      ),
    );
    if (n == null || n == mi.liga.sancionRoja || !mounted) return;
    if (await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {'sancion_roja': n}), ok: 'Guardado')) {
      refrescarLigas(ref);
    }
  }

  Future<int?> _elegirNumero(String titulo, List<int> valores, int actual, String Function(int) texto) => showDialog<int>(
        context: context,
        builder: (c) => SimpleDialog(
          title: Tx(titulo),
          children: [
            for (final x in valores)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(c, x),
                child: Row(children: [
                  Icon(x == actual ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 20),
                  const SizedBox(width: 12),
                  Text(texto(x)),
                ]),
              ),
          ],
        ),
      );

  Future<void> _tiempoVotacion(MiLiga mi) async {
    final actual = mi.liga.minutosVotacion;
    final valores = {30, 60, 120, 180, 720, 1440, 2880, actual}.toList()..sort();
    final n = await _elegirNumero('Tiempo para votar', valores, actual, textoDuracion);
    if (n == null || n == actual || !mounted) return;
    if (await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {'minutos_votacion': n}), ok: 'Guardado')) refrescarLigas(ref);
  }

  /// 0131: de los titulares + 1 hasta 20. Las copias de cada jugador se ajustan solas.
  Future<void> _maxPlantilla(MiLiga mi) async {
    final actual = mi.liga.fantasy.maxPlantilla;
    final n = await _elegirNumero('Jugadores por plantilla', [for (var i = (mi.liga.jugadoresPorEquipo + 1).clamp(1, 20); i <= 20; i++) i],
        actual, (x) => '$x');
    if (n == null || n == actual || !mounted) return;
    if (await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {'max_plantilla': n}), ok: 'Guardado')) refrescarLigas(ref);
  }

  /// 0088: los expulsados no salen en la lista de jugadores; aquí se pueden readmitir.
  Future<void> _expulsados(MiLiga mi) async {
    final lista = ref.read(miembrosPorIdProvider(mi.liga.id)).values.where((m) => m.estado == EstadoMiembro.expulsado).toList()
      ..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final m = await showModalBottomSheet<Miembro>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          const ListTile(
            title: Tx('Jugadores expulsados'),
            subtitle: Tx('Al readmitirlo vuelve con su ficha, su historial y sus cuentas.'),
          ),
          for (final x in lista)
            ListTile(
              title: Text(x.nombre),
              trailing: TextButton(onPressed: () => Navigator.pop(c, x), child: const Tx('Readmitir')),
            ),
        ]),
      ),
    );
    if (m == null || !mounted) return;
    if (await ejecutar(context, () => LigasRepo.readmitir(m.id), ok: trf('{n} vuelve a la liga', {'n': m.nombre}))) {
      ref.invalidate(miembrosProvider(mi.liga.id));
    }
  }

  /// 0053: une la ficha creada a mano (sin cuenta, con su historial) con la cuenta real del jugador.
  Future<void> _unirFichas(MiLiga mi) async {
    final todos = ref.read(miembrosPorIdProvider(mi.liga.id)).values.toList()..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final fantasmas = todos.where((m) => !m.registrado && m.estado != EstadoMiembro.expulsado).toList();
    final reales = todos.where((m) => m.registrado && m.estado == EstadoMiembro.activo).toList();
    if (fantasmas.isEmpty) {
      mostrarOk(context, tr('No hay jugadores sin cuenta en la liga'));
      return;
    }
    Miembro? f;
    Miembro? r;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setState) => AlertDialog(
          title: const Tx('Unir fichas duplicadas'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Tx('Para quien se registró con el código de la liga en vez de con su enlace personal. '
                'Todo su historial (partidos, goles, logros, pagos, Fantasy) pasa a su cuenta.'),
            const SizedBox(height: 12),
            DropdownButtonFormField<Miembro>(
              value: f,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Ficha sin cuenta (la antigua)')),
              items: [for (final m in fantasmas) DropdownMenuItem(value: m, child: Text(m.nombre))],
              onChanged: (v) => setState(() => f = v),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<Miembro>(
              value: r,
              isExpanded: true,
              decoration: InputDecoration(labelText: tr('Cuenta del jugador')),
              items: [for (final m in reales) DropdownMenuItem(value: m, child: Text(m.nombre))],
              onChanged: (v) => setState(() => r = v),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: f != null && r != null ? () => Navigator.pop(d, true) : null, child: const Tx('Unir')),
          ],
        ),
      ),
    );
    if (ok != true || f == null || r == null || !mounted) return;
    final hecho = await ejecutar(context, () => sb.rpc('fusionar_fichas', params: {'p_fantasma': f!.id, 'p_jugador': r!.id}),
        ok: trf('{a} ya es {b}', {'a': f!.nombre, 'b': r!.nombre}));
    if (hecho) ref.invalidate(miembrosProvider(mi.liga.id));
  }

  /// 0055: porra del partido (activar, solo puntos o dinero Fantasy, tope por partido).
  Future<void> _porra(MiLiga mi) async {
    final l = mi.liga;
    var activa = l.porraActiva;
    var modo = l.porraModo;
    final tope = TextEditingController(text: l.porraMax == null ? '' : l.porraMax!.toStringAsFixed(0));
    // 0063: cada módulo de la porra se activa o se quita por separado
    const modulos = <(String, String, String)>[
      ('1x2', 'Quiniela 1-X-2', 'Quién gana o empate: lo que se ve primero'),
      ('bote', 'Resultado exacto', 'Todos ponen la misma entrada y quien lo clava se lleva el premio (solo con dinero Fantasy)'),
      ('goleador', 'Goleadores', 'Quién marca y quién no'),
      ('mvp', 'MVP', 'Quién será el mejor del partido'),
      ('combinadas', 'Combinadas', 'Varios pronósticos en un boleto: se multiplican las cuotas'),
      ('multiples', 'Múltiples', 'Todas las parejas posibles de 3 o 4 pronósticos'),
      ('seguro', 'Seguro de apuesta', 'Si fallas recuperas la mitad; si aciertas ganas algo menos'),
    ];
    final elegidos = {for (final (k, _, _) in modulos) k: l.porraModulo(k)};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setD) => AlertDialog(
          title: const Tx('Porra del partido'),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Tx('Activar la porra'),
                subtitle: const Tx('Con los equipos hechos, cada uno pronostica 1-X-2, goleador o MVP hasta el pitido inicial.'),
                value: activa,
                onChanged: (v) => setD(() => activa = v),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'puntos',
                groupValue: modo,
                title: const Tx('Solo puntos'),
                subtitle: const Tx('Ranking de Mejor pronosticador. Cada uno tiene 50 puntos por partido.'),
                onChanged: (v) => setD(() => modo = v!),
              ),
              RadioListTile<String>(
                contentPadding: EdgeInsets.zero,
                value: 'dinero',
                groupValue: modo,
                title: const Tx('Con dinero Fantasy'),
                subtitle: const Tx('Se apuesta del saldo del Fantasy y se cobra en el saldo.'),
                onChanged: l.fantasyActivo ? (v) => setD(() => modo = v!) : null,
              ),
              const SizedBox(height: 12),
              TextField(
                controller: tope,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: tr('Tope por partido (opcional)'),
                  helperText: modo == 'dinero'
                      ? trf('Vacío = {x} M (una décima parte del valor base)', {'x': (l.fantasy.valorBase / 10).toStringAsFixed(0)})
                      : tr('Vacío = 50 puntos'),
                ),
              ),
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: Tx('Qué se puede jugar', style: Theme.of(d).textTheme.titleSmall)),
              for (final (k, nombre, desc) in modulos)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  value: elegidos[k],
                  title: Text(tr(nombre)),
                  subtitle: Text(tr(desc)),
                  onChanged: (v) => setD(() => elegidos[k] = v ?? false),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Tx('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(d, true), child: const Tx('Guardar')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final max = double.tryParse(tope.text.trim().replaceAll(',', '.'));
    final hecho = await ejecutar(context, () async {
      await LigasRepo.actualizarLiga(l.id, {'porra_activa': activa, 'porra_modo': modo, 'porra_max': max != null && max > 0 ? max : null});
      await sb.rpc('porra_modulos_liga', params: {'p_liga': l.id, 'p_modulos': elegidos});
    }, ok: tr('Guardado'));
    if (hecho) refrescarLigas(ref);
  }

  /// «El árbitro (Juan)», «Los capitanes»…
  String _textoActa(MiLiga mi) {
    final l = mi.liga;
    final porId = ref.watch(miembrosPorIdProvider(l.id)); // también carga la lista para elegir árbitro
    final nombre = tr(modosActa.firstWhere((m) => m.$1 == l.quienRellena, orElse: () => modosActa.first).$2);
    if (l.quienRellena != 'arbitro') return nombre;
    final arbitro = l.arbitroId == null ? null : porId[l.arbitroId];
    return '$nombre · ${arbitro?.nombre ?? tr('el administrador')}';
  }

  /// 0050: jugadores, árbitro o capitanes. Con árbitro, se elige quién (o el administrador).
  Future<void> _elegirActa(MiLiga mi) async {
    final l = mi.liga;
    final modo = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Tx('Quién rellena el acta', style: Theme.of(c).textTheme.titleLarge),
              const SizedBox(height: 4),
              Tx('El acta es el resultado, los goles y las asistencias. La votación es siempre de todos los que jugaron.',
                  style: Theme.of(c).textTheme.bodySmall),
            ]),
          ),
          for (final (v, titulo, sub) in modosActa)
            ListTile(
              leading: Icon(l.quienRellena == v ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: l.quienRellena == v ? Theme.of(c).colorScheme.primary : null),
              title: Text(tr(titulo)),
              subtitle: Text(tr(sub)),
              onTap: () => Navigator.pop(c, v),
            ),
        ]),
      ),
    );
    if (modo == null || !mounted) return;
    String? arbitro = l.arbitroId;
    if (modo == 'arbitro') {
      final miembros = ref.read(miembrosPorIdProvider(l.id)).values
          .where((m) => m.estado == EstadoMiembro.activo)
          .toList()
        ..sort((a, b) => compararNombres(a.nombre, b.nombre));
      const admin = '__admin__';
      final r = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.75),
            child: ListView(shrinkWrap: true, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Tx('¿Quién rellena el acta?', style: Theme.of(c).textTheme.titleLarge),
              ),
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Tx('El administrador'),
                subtitle: const Tx('Siempre el administrador. En cada partido puedes elegir a otra persona (p. ej. quien lleve el reloj).'),
                selected: arbitro == null,
                onTap: () => Navigator.pop(c, admin),
              ),
              for (final m in miembros)
                ListTile(
                  leading: Icon(arbitro == m.id ? Icons.sports : Icons.person_outline),
                  title: Text(m.nombre),
                  selected: arbitro == m.id,
                  onTap: () => Navigator.pop(c, m.id),
                ),
            ]),
          ),
        ),
      );
      if (r == null || !mounted) return;
      arbitro = r == admin ? null : r;
    }
    if (await ejecutar(context,
        () => LigasRepo.actualizarLiga(l.id, {'quien_rellena': modo, 'arbitro_id': modo == 'arbitro' ? arbitro : null}),
        ok: 'Ajustes guardados')) {
      refrescarLigas(ref);
    }
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    if (!mi.soyAdmin) {
      const v = Vacio('Solo los administradores pueden cambiar los ajustes.');
      return widget.enPestana ? v : Scaffold(appBar: AppBar(), body: v);
    }
    Widget grupo(String t) => Seccion(t);
    Widget opcion(IconData i, String titulo, String sub, String ruta) =>
        Opcion(icono: i, titulo: titulo, texto: sub, onTap: () => context.push(ruta));
    // 5: cada bloque enseña lo básico; lo demás, en «Más opciones». Lo que tu liga no usa sale como sugerencia.
    Widget mas(List<Widget> hijos) => Theme(
          data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            title: Text(tr('Más opciones'), style: Theme.of(context).textTheme.labelLarge?.copyWith(color: Theme.of(context).colorScheme.primary)),
            children: hijos,
          ),
        );
    Future<void> activar(String campo, String nombre) async {
      if (await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {campo: true}),
          ok: trf('{x} activado', {'x': tr(nombre)}))) {
        refrescarLigas(ref);
      }
    }

    // 13: cada sugerencia, cuando tiene sentido (la porra, tras unos partidos cerrados)
    final cerrados = (ref.watch(partidosProvider(mi.liga.id)).valueOrNull ?? const <Partido>[])
        .where((p) => p.estado == EstadoPartido.cerrado)
        .length;
    // 0084: el Fantasy y la porra tienen gracia cuando hay gente dentro: se proponen a partir de 6 con cuenta
    final conCuenta = (ref.watch(miembrosProvider(mi.liga.id)).valueOrNull ?? const <Miembro>[])
        .where((m) => m.estado == EstadoMiembro.activo && m.registrado)
        .length;
    final sugerencias = <(IconData, String, String, VoidCallback)>[
      if (conCuenta < 6)
        (Icons.send_to_mobile_outlined, 'Que entren todos', 'Envía a cada uno su enlace: entran sin contraseña', () => context.go('/liga')),
      if (mi.liga.campoLat == null)
        (Icons.place_outlined, 'Añade la ubicación del campo', 'Para ver el tiempo de cada partido', () => context.push('/liga/editar')),
      if (!mi.liga.fantasyActivo && conCuenta >= 6)
        (Icons.shield_outlined, 'Prueba el Fantasy', 'Mercado, plantillas y alineaciones con vuestros partidos', () => activar('fantasy_activo', 'Fantasy')),
      if (hayPorra && mi.liga.fantasyActivo && !mi.liga.porraActiva && cerrados >= 3 && conCuenta >= 6)
        (Icons.casino_outlined, 'Activa la porra', 'Apostad el resultado de cada partido', () => _porra(mi)),
      if (!mi.liga.prediccionActiva)
        (Icons.insights_outlined, 'Pronóstico del partido', 'La app estima goles y probabilidades', () => activar('prediccion_activa', 'Pronóstico del partido')),
    ].take(2).toList();

    final lista = ListView(padding: const EdgeInsets.only(bottom: 32), children: agruparEnTarjetas([
        if (sugerencias.isNotEmpty) ...[
          grupo('Sugerencias para tu liga'),
          for (final (icono, titulo, texto, accion) in sugerencias)
            Card(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              color: Theme.of(context).colorScheme.secondaryContainer,
              child: ListTile(
                leading: Icon(icono, color: Theme.of(context).colorScheme.onSecondaryContainer),
                title: Text(tr(titulo), style: const TextStyle(fontWeight: FontWeight.w700)),
                subtitle: Text(tr(texto)),
                trailing: const Icon(Icons.arrow_forward),
                onTap: accion,
              ),
            ),
        ],
        grupo('Modo de la liga'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: [
              for (final (id, _, _, _) in nivelesLiga)
                ButtonSegment(value: id, label: Text(tr(nombreCortoNivel(id)))),
            ],
            selected: {mi.liga.nivel},
            onSelectionChanged: (x) => _cambiarNivel(mi.liga, x.first),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(tr(nivelesLiga.firstWhere((n) => n.$1 == mi.liga.nivel, orElse: () => nivelesLiga.last).$4),
              style: Theme.of(context).textTheme.bodySmall),
        ),
        grupo('Liga'),
        opcion(Icons.edit_outlined, 'Datos de la liga', 'Nombre, campo, plazas, equipos y precio', '/liga/editar'),
        mas([
          opcion(Icons.palette_outlined, 'Color y logotipo', 'La imagen de tu liga dentro de la app', '/liga/marca'),
          opcion(Icons.checkroom, 'Equipaciones', 'Qué lleva cada equipo (p. ej. blanco y color)', '/liga/equipaciones'),
        ]),
        grupo('Jugadores'),
        Opcion(
          icono: Icons.campaign_outlined,
          titulo: 'Enviar un aviso a la liga',
          texto: 'Un mensaje tuyo a todos: notificación en el móvil o al grupo de WhatsApp',
          onTap: () => enviarAvisoAdmin(context, ligaId: mi.liga.id),
        ),
        if (Contactos.disponible)
          Opcion(
            icono: Icons.contacts_outlined,
            titulo: 'Invitar desde mis contactos',
            texto: 'Elige en la agenda: se crea su ficha y le llega su enlace por WhatsApp',
            onTap: () => invitarDesdeAgenda(context, ref, mi),
          ),
        // 0130: la liga, a la vista de cualquiera con el enlace
        opcion(Icons.public, 'Enlace público', mi.liga.publico ? 'Activado · se ve sin cuenta' : 'Que cualquiera vea la clasificación y el calendario', '/liga/publica'),
        // 0106: gente de fuera (liga abierta en «Buscar»)
        opcion(Icons.travel_explore, 'Gente de fuera',
            mi.liga.publica ? ((mi.liga.ciudad ?? '').trim().isEmpty ? 'Abierta, pero falta la ciudad' : 'Liga abierta: sale en «Buscar»') : 'Cerrada · puedes abrir un solo partido', '/liga/abierta'),
        // 0102: espectadores (solo Fantasy)
        opcion(Icons.visibility_outlined, 'Espectadores',
            mi.liga.espectadoresPermitidos ? 'Permitidos · solo juegan al Fantasy' : 'Gente que solo juega al Fantasy',
            '/liga/espectadores'),
        Opcion(
          icono: Icons.person_add_alt,
          titulo: 'Jugadores sin la app',
          texto: 'Créalos ya y mándales su enlace: al entrar heredan sus estadísticas',
          onTap: () => precrearJugadores(context, ref, mi),
        ),
        mas([
          Opcion(
            icono: Icons.merge_type,
            titulo: 'Unir fichas duplicadas',
            texto: 'Un jugador sin cuenta y su cuenta real',
            onTap: () => _unirFichas(mi),
          ),
          opcion(Icons.history_edu_outlined, 'Importar historial', 'Estadísticas de temporadas anteriores (CSV, Excel o a mano)',
              '/liga/historial'),
          Opcion(
            icono: Icons.vpn_key_off_outlined,
            titulo: 'Regenerar código',
            texto: 'El código actual dejará de funcionar.',
            color: AppColores.of(context).aviso,
            onTap: () => regenerarCodigoLiga(context, ref, mi),
          ),
        ]),
        // 0076: los pagos, en su propio bloque (lo que se configura una vez). Lo de cada mes está en Caja › Gestionar.
        grupo('Pagos'),
        opcion(
            Icons.payments_outlined,
            'Precio de la pista y reparto',
            mi.liga.pistaImporte == null
                ? tr('Sin precio de la pista')
                : trf(mi.liga.pistaPeriodo == 'mes' ? 'Pista: {e} al mes' : 'Pista: {e} por partido', {'e': euros(mi.liga.pistaImporte!)}),
            '/liga/pagos'),
        grupo('Partidos'),
        opcion(Icons.event_repeat, 'Programar temporada', 'Partidos recurrentes entre dos fechas', '/temporada'),
        opcion(Icons.how_to_reg_outlined, 'Convocatoria y equipos',
            tr(modosConvocatoria.firstWhere((m) => m.$1 == mi.liga.modoConvocatoria, orElse: () => modosConvocatoria.first).$2),
            '/liga/convocatoria'),
        mas([
          // 0071: revelado de equipos
          _Interruptor(
            icono: Icons.theater_comedy_outlined,
            titulo: 'Revelar equipos con suspense',
            activo: mi.liga.revelarEquipos,
            on: 'Al confirmarse, los jugadores aparecen uno a uno (3 segundos)',
            off: 'Los equipos se ven directamente',
            campo: 'revelar_equipos',
            ligaId: mi.liga.id,
          ),
          // 0092: tarjetas y sanciones (modo avanzado)
          if (mi.liga.esAvanzada || _verTodo) ...[
            _Interruptor(
              icono: Icons.style_outlined,
              titulo: 'Tarjetas y sanciones',
              activo: mi.liga.tarjetasActivas,
              on: 'Se apuntan amarillas y rojas en cada partido; dos amarillas son roja',
              off: 'Sin tarjetas',
              campo: 'tarjetas_activas',
              ligaId: mi.liga.id,
            ),
            if (mi.liga.tarjetasActivas)
              Opcion(
                icono: Icons.gavel_outlined,
                titulo: 'Sanción por roja',
                texto: mi.liga.sancionRoja == 0
                    ? 'Sin sanción'
                    : trf(mi.liga.sancionRoja == 1 ? '{n} partido' : '{n} partidos', {'n': mi.liga.sancionRoja}),
                onTap: () => _sancionRoja(mi),
              ),
          ],
          if (hayPorra && mi.liga.fantasyActivo)
            Opcion(
              icono: Icons.casino_outlined,
              titulo: 'Porra del partido',
              texto: mi.liga.porraActiva
                  ? (mi.liga.porraModo == 'dinero' ? 'Activada · con dinero Fantasy' : 'Activada · solo puntos')
                  : 'Desactivada',
              onTap: () => _porra(mi),
            ),
        ]),
        // 0131: el partido se abre y se cierra solo
        grupo('Después del partido'),
        _Interruptor(
          icono: Icons.autorenew,
          titulo: 'Abrir y cerrar solo',
          activo: mi.liga.abrirSolo,
          on: trf('Al acabar ({n} min) se apuntan los pagos y se abre la votación', {'n': mi.liga.duracionPartidoMin}),
          off: 'El administrador abre la votación a mano',
          campo: 'abrir_solo',
          ligaId: mi.liga.id,
        ),
        Opcion(
          icono: Icons.timer_outlined,
          titulo: 'Tiempo para votar',
          texto: trf('{t} desde que acaba el partido', {'t': textoDuracion(mi.liga.minutosVotacion)}),
          onTap: () => _tiempoVotacion(mi),
        ),
        Opcion(
          icono: Icons.assignment_outlined,
          titulo: 'Quién rellena el acta',
          texto: _textoActa(mi),
          onTap: () => _elegirActa(mi),
        ),
        opcion(
            Icons.emoji_events_outlined,
            'Qué se vota',
            mi.liga.votaSoloMejor
                ? 'Al mejor del partido'
                : mi.liga.votaPodio
                    ? 'A los tres mejores, por orden'
                    : 'Notas a cada compañero',
            '/liga/reglas'),
        if (mi.liga.fantasyActivo) ...[
          grupo('Fantasy'),
          Opcion(
            icono: Icons.groups_outlined,
            titulo: 'Jugadores por plantilla',
            texto: trf('Hasta {n} por mánager', {'n': mi.liga.fantasy.maxPlantilla}),
            onTap: () => _maxPlantilla(mi),
          ),
        ],
        if (mi.liga.esAvanzada || _verTodo) ...[
          grupo('Módulos'),
          _Interruptor(
            icono: Icons.shield_outlined,
            titulo: 'Fantasy',
            activo: mi.liga.fantasyActivo,
            on: 'Mercado, plantillas y alineaciones',
            off: 'Desactivado: la liga usa solo convocatorias, caja y estadísticas',
            campo: 'fantasy_activo',
            ligaId: mi.liga.id,
          ),
          if (mi.liga.fantasyActivo)
            opcion(Icons.storefront_outlined, 'Ajustes del Fantasy', 'Bonus, opciones avanzadas y reiniciar', '/liga/fantasy'),
          mas([
            _Interruptor(
              icono: Icons.insights_outlined,
              titulo: 'Pronóstico del partido',
              activo: mi.liga.prediccionActiva,
              on: 'Con los equipos hechos, la app estima goles y probabilidades',
              off: 'Desactivado',
              campo: 'prediccion_activa',
              ligaId: mi.liga.id,
            ),
            _Interruptor(
              icono: Icons.star_half_outlined,
              titulo: 'Votación detallada',
              activo: mi.liga.valoracionAvanzada,
              on: 'Además: «Destacó en», autogoles/paradas/penaltis, «No le vi» y valoración por aspectos',
              off: 'Simple: goles y asistencias, nota del 1 al 5 a todos y estrella MVP',
              campo: 'valoracion_avanzada',
              ligaId: mi.liga.id,
            ),
            opcion(Icons.rule, 'Puntuación y valoraciones', 'Puntos por acción, valoración rápida o detallada', '/liga/reglas'),
          ]),
        ],
        grupo('Otros'),
        Opcion(
          icono: Icons.flag_outlined,
          titulo: 'Reportes',
          texto: switch (ref.watch(reportesLigaProvider(mi.liga.id)).valueOrNull?.length ?? 0) {
            0 => 'Avisos de tus jugadores sobre fotos, textos o insultos',
            1 => '1 reporte por revisar',
            final n => trf('{n} reportes por revisar', {'n': n}),
          },
          onTap: () => context.push('/liga/reportes'),
        ),
        if (ref.watch(miembrosPorIdProvider(mi.liga.id)).values.any((m) => m.estado == EstadoMiembro.expulsado))
          Opcion(
            icono: Icons.person_off_outlined,
            titulo: 'Jugadores expulsados',
            texto: 'Readmitir a alguien con su ficha e historial',
            onTap: () => _expulsados(mi),
          ),
        Opcion(
          icono: Icons.table_view_outlined,
          titulo: 'Exportar a Excel',
          texto: 'Caja, saldos, quién viene y clasificación',
          trailing: const Icon(Icons.download_outlined),
          onTap: () => exportarLigaExcel(context, mi.liga),
        ),
        mas([
          _Interruptor(
            icono: Icons.sentiment_very_satisfied_outlined,
            titulo: 'Avisos con humor',
            activo: mi.liga.avisosHumor,
            on: 'Títulos con gracia en las notificaciones de la liga',
            off: 'Avisos serios para todos',
            campo: 'avisos_humor',
            ligaId: mi.liga.id,
          ),
        ]),
        if (!mi.liga.esAvanzada && !_verTodo)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: BotonSecundario(
              onPressed: () => setState(() => _verTodo = true),
              icono: Icons.tune,
              texto: 'Ver todas las opciones',
            ),
          ),
        // 0086: eliminar la liga, aparte y en rojo
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
          child: OutlinedButton.icon(
            style: AppButtons.peligro(context),
            icon: const Icon(Icons.delete_forever_outlined),
            label: const Tx('Eliminar la liga'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => EliminarLigaScreen(liga: mi.liga)),
            ),
          ),
        ),
      ]));
    if (widget.enPestana) return lista;
    return Scaffold(appBar: AppBar(title: const Tx('Ajustes de la liga')), body: lista);
  }
}


class _Interruptor extends ConsumerWidget {
  const _Interruptor({required this.icono, required this.titulo, required this.activo, required this.on, required this.off, required this.campo, required this.ligaId});
  final IconData icono;
  final String titulo, on, off, campo, ligaId;
  final bool activo;

  @override
  Widget build(BuildContext context, WidgetRef ref) => SwitchListTile(
        secondary: IconoCuadro(icono),
        title: Text(tr(titulo)),
        subtitle: Text(tr(activo ? on : off)),
        value: activo,
        onChanged: (v) async {
          if (await ejecutar(context, () => LigasRepo.actualizarLiga(ligaId, {campo: v}),
              ok: trf(v ? '{x} activado' : '{x} desactivado', {'x': tr(titulo)}))) {
            refrescarLigas(ref);
          }
        },
      );
}
