import 'package:flutter/material.dart';
import '../../core/ui.dart';
import '../../core/idioma.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import '../../data/repos/fantasy_repo.dart';
import '../../data/repos/ligas_repo.dart';
import 'fantasy_providers.dart';
import '../../core/info.dart';

/// Liga > Ajustes Fantasy (solo admins): encuestas de valoración y parámetros del mercado.
class AjustesFantasyScreen extends ConsumerStatefulWidget {
  const AjustesFantasyScreen({super.key});

  @override
  ConsumerState<AjustesFantasyScreen> createState() => _AjustesFantasyScreenState();
}

class _AjustesFantasyScreenState extends ConsumerState<AjustesFantasyScreen> {
  final _form = GlobalKey<FormState>();
  final _c = <String, TextEditingController>{};
  String? _ligaCargada;
  bool _guardando = false;

  static const _campos = <(String, String, String?)>[
    ('precio_min', 'Precio mínimo (M)', null),
    ('precio_max', 'Precio máximo (M)', null),
    ('max_plantilla', 'Jugadores por plantilla', null),
    ('horas_cierre_alineacion', 'Cierre de alineación (horas antes)', null),
    ('ingreso_por_punto', 'Ingreso por punto (M)', null),
    ('comision_venta', 'Comisión de venta (%)', 'Ej.: 5'),
    ('coste_subida_clausula', 'Coste de subir la cláusula (% de la subida)', 'Ej.: 10'),
    ('proteccion_dias', 'Protección tras fichar (días)', 'Días sin poder ser clausulado (7 por defecto)'),
    ('cesion_pct_min', 'Cesión: % mínimo del valor', 'Ej.: 5'),
    ('cesion_pct_max', 'Cesión: % máximo del valor', 'Ej.: 30'),
    ('horas_caducidad_oferta', 'Caducidad de las ofertas (horas)', null),
    ('partidos_min_rendimiento', 'Partidos antes de que el rendimiento cuente en el precio', null),
  ];

  bool? _bonusRoles;
  bool _cesiones = false;
  bool _verCalidad = false;
  bool _multActivo = true;
  final _mult = TextEditingController(text: '1,5');

  void _rellenar(ParamsFantasy p) {
    final v = <String, num>{
      'precio_min': p.precioMin,
      'precio_max': p.precioMax,
      'max_plantilla': p.maxPlantilla,
      'bonus_no_habitual': p.bonusNoHabitual,
      'horas_cierre_alineacion': p.horasCierreAlineacion,
      'ingreso_por_punto': p.ingresoPorPunto,
      'comision_venta': p.comisionVenta * 100,
      'coste_subida_clausula': p.costeSubidaClausula * 100,
      'proteccion_dias': p.proteccionDias,
      'cesion_pct_min': p.cesionPctMin * 100,
      'cesion_pct_max': p.cesionPctMax * 100,
      'horas_caducidad_oferta': p.horasCaducidadOferta,
      'partidos_min_rendimiento': p.partidosMinRendimiento,
    };
    _bonusRoles = p.bonusRoles;
    _cesiones = p.cesionesActivas;
    _verCalidad = p.verCalidad;
    _multActivo = p.bonusNoHabitual > 1;
    _mult.text = (p.bonusNoHabitual > 1 ? p.bonusNoHabitual : 1.5).toString().replaceAll('.', ',');
    for (final (clave, _, _) in _campos) {
      final n = v[clave]!;
      (_c[clave] ??= TextEditingController()).text =
          (n % 1 == 0 ? n.toInt().toString() : n.toString()).replaceAll('.', ',');
    }
  }

  @override
  void dispose() {
    _mult.dispose();
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(String clave) => double.tryParse(_c[clave]!.text.trim().replaceAll(',', '.'));

  Future<void> _guardar(MiLiga mi) async {
    if (!(_form.currentState?.validate() ?? true)) return;
    final datos = {
      'precio_min': _num('precio_min'),
      'precio_max': _num('precio_max'),
      'max_plantilla': _num('max_plantilla')!.round(),
      'bonus_no_habitual': _multActivo ? (double.tryParse(_mult.text.trim().replaceAll(',', '.')) ?? 1.5).clamp(1.05, 3.0) : 1,
      'horas_cierre_alineacion': _num('horas_cierre_alineacion')!.round(), // columna smallint
      'ingreso_por_punto': _num('ingreso_por_punto'),
      'comision_venta': _num('comision_venta')! / 100,
      'coste_subida_clausula': _num('coste_subida_clausula')! / 100,
      'proteccion_dias': _num('proteccion_dias')!.round(),
      'cesion_pct_min': _num('cesion_pct_min')! / 100,
      'cesion_pct_max': _num('cesion_pct_max')! / 100,
      'horas_caducidad_oferta': _num('horas_caducidad_oferta')!.round(),
      'partidos_min_rendimiento': _num('partidos_min_rendimiento')!.round(),
      'bonus_roles': _bonusRoles ?? true,
      'cesiones_activas': _cesiones,
      'fantasy_ver_calidad': _verCalidad,
    };
    setState(() => _guardando = true);
    final ok = await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, datos), ok: 'Parámetros guardados');
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) refrescarLigas(ref);
  }

  String? _validar(String clave, String? v) {
    final n = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
    if (n == null) return tr('Número no válido');
    return switch (clave) {
      'precio_min' => n <= 0 ? 'Debe ser mayor que 0' : null,
      'precio_max' => n <= (_num('precio_min') ?? 0) ? 'Debe ser mayor que el mínimo' : null,
      'max_plantilla' => n < 1 || n > 15 || n % 1 != 0 ? 'Entero entre 1 y 15' : null,
      'horas_cierre_alineacion' => n < 0 || n > 72 || n % 1 != 0 ? 'Horas enteras entre 0 y 72' : null,
      'ingreso_por_punto' => n < 0 ? 'No puede ser negativo' : null,
      'comision_venta' => n < 0 || n > 50 ? 'Entre 0 y 50' : null,
      'coste_subida_clausula' => n < 0 || n > 100 ? 'Entre 0 y 100' : null,
      'proteccion_dias' => n < 0 || n > 30 || n % 1 != 0 ? 'Días enteros entre 0 y 30' : null,
      'cesion_pct_min' => n <= 0 || n > 100 ? 'Entre 0 y 100' : null,
      'cesion_pct_max' => n < (_num('cesion_pct_min') ?? 0) || n > 100 ? 'Entre el mínimo y 100' : null,
      'horas_caducidad_oferta' => n < 1 || n > 720 || n % 1 != 0 ? 'Horas enteras entre 1 y 720' : null,
      'partidos_min_rendimiento' => n < 0 || n > 50 || n % 1 != 0 ? 'Entero entre 0 y 50' : null,
      _ => null,
    };
  }

  Future<void> _miniEncuesta(MiLiga mi) async {
    final miembros = (await ref.read(miembrosProvider(mi.liga.id).future))
        .where((m) => m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)
        .toList();
    if (!mounted) return;
    final elegido = await showDialog<Miembro>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Tx('¿A quién hay que colocar?'),
        children: [
          for (final m in miembros) SimpleDialogOption(onPressed: () => Navigator.pop(c, m), child: Text(m.nombre)),
        ],
      ),
    );
    if (elegido == null || !mounted) return;
    final ok = await ejecutar(context, () => FantasyRepo.abrirEncuesta(mi.liga.id, sujetoId: elegido.id),
        ok: trf('Mini-encuesta abierta para {a}', {'a': elegido.nombre}));
    if (ok) ref.invalidate(encuestasAbiertasProvider(mi.liga.id));
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    if (mi == null) return const Scaffold(body: Cargando());
    if (_ligaCargada != mi.liga.id) {
      _ligaCargada = mi.liga.id;
      _rellenar(mi.liga.fantasy);
    }
    final encuestas = ref.watch(encuestasAbiertasProvider(mi.liga.id));
    final miembros = ref.watch(miembrosPorIdProvider(mi.liga.id));
    final activos = miembros.values.where((m) => m.estado == EstadoMiembro.activo).length;
    final t = Theme.of(context).textTheme;

    return Scaffold(
      bottomNavigationBar: BarraGuardar(onGuardar: _guardando ? null : () => _guardar(mi), guardando: _guardando),
      appBar: AppBar(title: const Tx('Ajustes Fantasy')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(children: [
              Icon(Icons.bolt_outlined, color: Theme.of(context).colorScheme.primary),
              const SizedBox(width: 12),
              const Expanded(
                child: Tx('El Fantasy funciona solo: cada jugador empieza con un valor parecido y los precios '
                    'cambian después de cada partido. No hace falta configurar nada.'),
              ),
            ]),
          ),
        ),
        const SizedBox(height: 8),
        // 0059: Fantasy sencillo
        Card(
          child: SwitchListTile(
            secondary: const Icon(Icons.spa_outlined),
            title: const Tx('Modo sencillo'),
            subtitle: Tx(mi.liga.fantasy.sencillo
                ? 'Alineación en lista (titulares y banquillo), sin roles, sin ariete y sin cesiones. Ideal para empezar.'
                : 'Actívalo para quitar roles, ariete y cesiones: solo fichar, vender, subastar y alinear.'),
            value: mi.liga.fantasy.sencillo,
            onChanged: (v) async {
              if (await ejecutar(context, () => LigasRepo.fantasySencillo(mi.liga.id, v),
                  ok: v ? 'Modo sencillo activado' : 'Modo sencillo desactivado')) {
                refrescarLigas(ref);
                if (mounted) setState(() => _bonusRoles = v ? false : _bonusRoles);
              }
            },
          ),
        ),
        const SizedBox(height: 8),
        Card(
          color: Theme.of(context).colorScheme.primaryContainer,
          child: ListTile(
            leading: const Icon(Icons.auto_fix_high),
            title: const Tx('Asistente de configuración'),
            subtitle: Text([
              tr(modosInicioFantasy.firstWhere((m) => m.$1 == mi.liga.fantasy.modoInicio, orElse: () => modosInicioFantasy.first).$2),
              millones(mi.liga.fantasy.presupuestoFijo ?? mi.liga.jugadoresPorEquipo * mi.liga.fantasy.valorBase + mi.liga.fantasy.valorBase / 5),
              mi.liga.fantasy.modoCopias == 'rareza' ? tr('ediciones') : tr('copias iguales'),
              mi.liga.fantasy.tactica ? tr('táctica') : tr('libre'),
            ].join(' · ')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/liga/fantasy/asistente'),
          ),
        ),
        const SizedBox(height: 8),
        _ManagersCard(mi: mi, miembros: miembros.values.toList()),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          secondary: const Icon(Icons.storefront_outlined),
          title: const Tx('Dinero extra con códigos y compras'),
          subtitle: Tx(mi.liga.comprasDinero
              ? 'Los mánagers pueden sumar dinero desde la Tienda'
              : 'Desactivado: todos juegan solo con lo que ganan en los partidos'),
          value: mi.liga.comprasDinero,
          onChanged: (v) async {
            if (await ejecutar(context, () => LigasRepo.actualizarLiga(mi.liga.id, {'compras_dinero': v}))) {
              refrescarLigas(ref);
            }
          },
        ),
        const Divider(height: 32),
        // Un solo «?» para toda la sección
        TituloSeccion('Bonus y multiplicadores',
            ayuda: 'Opcionales: desactívalos si preferís que todos puntúen igual.',
            opciones: [Ayuda.multiplicadorInvitado, if (!mi.liga.fantasy.sencillo) Ayuda.rolesBonus]),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Tx('Multiplicador de invitados'),
          subtitle: Tx(_multActivo ? 'Los puntos del invitado alineado se multiplican' : 'Desactivado: el invitado puntúa como todos'),
          value: _multActivo,
          onChanged: (v) => setState(() => _multActivo = v),
        ),
        if (_multActivo)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: TextField(
              controller: _mult,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
              decoration:  InputDecoration(labelText: tr('Multiplicador'), prefixText: '×', helperText: tr('Entre 1,05 y 3 (p. ej. 1,5)')),
            ),
          ),
        if (!mi.liga.fantasy.sencillo)
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Tx('Posiciones y bonus por rol'),
          subtitle: Text((_bonusRoles ?? true)
              ? tr('Cada titular lleva posición (portero, defensa, medio o delantero) y suma extra según el partido')
              : tr('Desactivado: solo eliges titulares y banquillo, sin posiciones')),
          value: _bonusRoles ?? true,
          onChanged: (v) => setState(() => _bonusRoles = v),
        ),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.tune),
          title: const Tx('Opciones avanzadas'),
          subtitle: const Tx('Precios, plantillas, cláusulas, cesiones… Los valores por defecto funcionan bien.'),
          childrenPadding: const EdgeInsets.only(top: 8),
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Row(children: [Flexible(child: Tx('Cesiones entre mánagers')), InfoBoton(Ayuda.cesion)]),
              subtitle: const Tx('Prestar un jugador una jornada a cambio de dinero'),
              value: _cesiones,
              onChanged: (v) => setState(() => _cesiones = v),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Tx('Mostrar la calidad de cada jugador'),
              subtitle: const Tx('Una nota del 1 al 100 en su ficha del Fantasy'),
              value: _verCalidad,
              onChanged: (v) => setState(() => _verCalidad = v),
            ),
            const SizedBox(height: 8),
        Form(
          key: _form,
          child: Column(children: [
            for (final (clave, etiqueta, ayuda) in _campos)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: _c[clave],
                  decoration: InputDecoration(labelText: tr(etiqueta), helperText: ayuda == null ? null : tr(ayuda)),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  validator: (v) => switch (_validar(clave, v)) { final String e => tr(e), null => null },
                ),
              ),
          ]),
        ),
        const Tx('Los cambios de precio mínimo y máximo se aplican a partir de la siguiente jornada. '
            'Los bonus de cada rol se editan en Reglas de puntuación.',
            style: TextStyle(fontSize: 12)),
        const SizedBox(height: 12),
          ],
        ),
        const Divider(height: 32),
        ExpansionTile(
          tilePadding: EdgeInsets.zero,
          leading: const Icon(Icons.how_to_vote_outlined),
          title: const Tx('Encuesta de valoración (opcional)'),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
        const AyudaTexto('Cada mánager ordena a los jugadores en 6 rankings. Sirve para afinar las valoraciones (equipos '
            'equilibrados y evolución del precio). Si se cierra antes de empezar el Fantasy, también fija los precios iniciales.'),
        encuestas.when(
          loading: () => const Padding(padding: EdgeInsets.all(16), child: Cargando()),
          error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(encuestasAbiertasProvider(mi.liga.id))),
          data: (lista) => Column(children: [
            for (final e in lista) _FilaEncuesta(encuesta: e, mi: mi, activos: activos, miembros: miembros),
            if (lista.where((e) => !e.esMini).isEmpty)
              ListTile(
                leading: const Icon(Icons.how_to_vote_outlined),
                title: const Tx('Abrir encuesta general'),
                subtitle: const Tx('Para afinar las valoraciones de todos'),
                onTap: () async {
                  if (!await confirmar(context, 'Abrir encuesta', 'Todos los miembros verán la encuesta en la app.')) return;
                  if (!context.mounted) return;
                  final ok = await ejecutar(context, () => FantasyRepo.abrirEncuesta(mi.liga.id), ok: 'Encuesta abierta');
                  if (ok) ref.invalidate(encuestasAbiertasProvider(mi.liga.id));
                },
              ),
            ListTile(
              leading: const Icon(Icons.person_add_alt),
              title: const Tx('Mini-encuesta para un jugador nuevo'),
              subtitle: const Tx('Hasta entonces empieza con un valor parecido al resto'),
              onTap: () => _miniEncuesta(mi),
            ),
          ]),
        ),
          ],
        ),
        const Divider(height: 32),
        Tx('Empezar de cero', style: t.titleMedium),
        const SizedBox(height: 4),
        const AyudaTexto('Vacía todas las plantillas, saldos, ofertas y cesiones. Cada mánager vuelve a empezar según el modo de '
            'inicio de la liga (reparto, mercado, subasta o draft) con el presupuesto inicial.', etiqueta: 'Qué hace'),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: AppButtons.peligro(context),
          icon: const Icon(Icons.restart_alt),
          label: const Tx('Reiniciar Fantasy'),
          onPressed: () async {
            final igualar = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Tx('Reiniciar Fantasy'),
                content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Tx('Todos pierden sus jugadores y su dinero y reciben un equipo nuevo. No se puede deshacer.'),
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => Navigator.pop(c, true), child: const Tx('Precios parecidos para todos')),
                  const SizedBox(height: 8),
                  OutlinedButton(onPressed: () => Navigator.pop(c, false), child: const Tx('Mantener precios')),
                ]),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
                ],
              ),
            );
            if (igualar == null || !context.mounted) return;
            if (await ejecutar(context, () => FantasyRepo.reiniciar(mi.liga.id, igualar: igualar),
                ok: 'Fantasy reiniciado: equipos repartidos')) {
              refrescarLigas(ref);
            }
          },
        ),
      ]),
    );
  }
}

class _FilaEncuesta extends ConsumerStatefulWidget {
  const _FilaEncuesta({required this.encuesta, required this.mi, required this.activos, required this.miembros});
  final Encuesta encuesta;
  final MiLiga mi;
  final int activos;
  final Map<String, Miembro> miembros;

  @override
  ConsumerState<_FilaEncuesta> createState() => _FilaEncuestaState();
}

class _FilaEncuestaState extends ConsumerState<_FilaEncuesta> {
  int? _completos;
  int? _managers;
  bool _sinDato = false;

  @override
  void initState() {
    super.initState();
    FantasyRepo.progresoEncuesta(widget.encuesta.id).then((p) {
      if (!mounted) return;
      setState(() {
        if (p == null) {
          _sinDato = true;
        } else {
          _completos = p.completadas;
          _managers = p.managers;
        }
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final e = widget.encuesta;
    final total = _managers ?? widget.activos;
    final pct = (_completos == null || total == 0) ? null : _completos! / total;
    return Card(
      child: ListTile(
        title: Text(e.esMini ? trf('Mini-encuesta: {a}', {'a': widget.miembros[e.sujetoId]?.nombre ?? '…'}) : tr('Encuesta general')),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (e.creadaEn != null) Text(trf('Abierta el {a}', {'a': fechaCorta(e.creadaEn!)})),
          if (pct != null) ...[
            Text(trf('{a} de {b} mánagers ({c} %)', {'a': _completos ?? 0, 'b': total, 'c': (pct * 100).round()})),
            const SizedBox(height: 4),
            LinearProgressIndicator(value: pct.clamp(0.0, 1.0)),
          ] else if (_sinDato)
            const Tx('Progreso no disponible'),
        ]),
        trailing: FilledButton.tonal(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
          onPressed: () async {
            final aviso = pct != null && pct < 0.6 ? ' ${trf('Solo ha respondido el {a} %.', {'a': (pct * 100).round()})}' : '';
            if (!await confirmar(context, 'Cerrar encuesta',
                tr(e.esMini ? 'Se calcularán las valoraciones.' : 'Se calcularán las valoraciones, los precios iniciales y los presupuestos.') + aviso,
                accion: 'Cerrar')) {
              return;
            }
            if (!context.mounted) return;
            final ok = await ejecutar(context, () => FantasyRepo.cerrarEncuesta(e.id), ok: 'Encuesta cerrada');
            if (ok) {
              ref.invalidate(encuestasAbiertasProvider(widget.mi.liga.id));
              refrescarFantasy(ref, (ligaId: widget.mi.liga.id, miembroId: widget.mi.yo.id));
            }
          },
          child: const Tx('Cerrar'),
        ),
      ),
    );
  }
}


/// 0053: crear de golpe los equipos Fantasy de todos (o de los elegidos) y añadir mánagers tardíos.
/// Antes cada mánager se creaba al entrar por primera vez en el Fantasy.
class _ManagersCard extends ConsumerWidget {
  const _ManagersCard({required this.mi, required this.miembros});
  final MiLiga mi;
  final List<Miembro> miembros;

  Future<void> _crear(BuildContext context, WidgetRef ref, List<Miembro> sinEquipo, {required bool tardio}) async {
    final elegidos = {for (final m in sinEquipo) m.id};
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setState) => AlertDialog(
          title: Tx(tardio ? 'Añadir mánager tardío' : '¿Cuántos mánagers participarán?'),
          content: SizedBox(
            width: 400,
            child: ListView(shrinkWrap: true, children: [
              Tx(tardio
                  ? 'Empieza con el presupuesto inicial y su equipo de reparto, como los demás.'
                  : 'Se crean todos a la vez, en orden aleatorio para que el reparto inicial sea justo.'),
              const SizedBox(height: 8),
              Text(trf('{n} mánagers', {'n': elegidos.length}), style: Theme.of(d).textTheme.titleMedium),
              for (final m in sinEquipo)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: elegidos.contains(m.id),
                  title: Text(m.nombre),
                  onChanged: (v) => setState(() => v == true ? elegidos.add(m.id) : elegidos.remove(m.id)),
                ),
            ]),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Tx('Cancelar')),
            FilledButton(
              onPressed: elegidos.isEmpty ? null : () => Navigator.pop(d, true),
              child: Text(trf('Crear {n} equipos', {'n': elegidos.length})),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    final hecho = await ejecutar(
      context,
      () => FantasyRepo.crearManagers(mi.liga.id, elegidos.toList()),
      ok: trf('{n} equipos creados', {'n': elegidos.length}),
    );
    if (hecho) {
      ref.invalidate(clasificacionManagersProvider(mi.liga.id));
      ref.invalidate(mercadoProvider(mi.liga.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final managers = ref.watch(clasificacionManagersProvider(mi.liga.id));
    final ids = {for (final c in managers.valueOrNull ?? const <ClasManager>[]) c.managerId};
    final registrados = miembros.where((m) => m.registrado && m.estado == EstadoMiembro.activo).toList()
      ..sort((a, b) => compararNombres(a.nombre, b.nombre));
    final sinEquipo = registrados.where((m) => !ids.contains(m.id)).toList();
    final fantasmas = miembros.where((m) => !m.registrado && m.estado != EstadoMiembro.expulsado).length;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(Icons.groups_outlined, color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(child: Tx('Mánagers', style: Theme.of(context).textTheme.titleMedium)),
            if (managers.hasValue) Text('${ids.length} / ${registrados.length}'),
          ]),
          const SizedBox(height: 6),
          Tx(sinEquipo.isEmpty
              ? 'Todos los jugadores registrados tienen su equipo Fantasy.'
              : 'Hay jugadores registrados sin equipo Fantasy todavía.'),
          if (fantasmas > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  trf('{n} jugadores sin cuenta: tendrán equipo cuando se registren con su enlace.', {'n': fantasmas}),
                  style: Theme.of(context).textTheme.bodySmall),
            ),
          if (managers.hasValue && sinEquipo.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: [
              if (ids.isEmpty)
                FilledButton.icon(
                  icon: const Icon(Icons.group_add_outlined),
                  label: const Tx('Crear todos los equipos'),
                  onPressed: () => _crear(context, ref, sinEquipo, tardio: false),
                )
              else
                OutlinedButton.icon(
                  icon: const Icon(Icons.person_add_alt_outlined),
                  label: const Tx('Añadir nuevo equipo / mánager tardío'),
                  onPressed: () => _crear(context, ref, sinEquipo, tardio: true),
                ),
            ]),
          ],
        ]),
      ),
    );
  }
}
