import 'package:flutter/material.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/supabase.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/ventajas.dart';
import '../../core/version_minima.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/repos/ligas_repo.dart';
import '../../data/repos/master_repo.dart';
import '../../data/repos/reportes_repo.dart' show motivosReporte;

final esMasterProvider = FutureProvider.autoDispose<bool>((ref) async {
  try {
    return await MasterRepo.soyMaster();
  } catch (_) {
    return false;
  }
});

final _resumenProvider = FutureProvider.autoDispose((ref) => MasterRepo.resumen());
final _reportesProvider = FutureProvider.autoDispose((ref) => MasterRepo.reportes());
final _ligasProvider = FutureProvider.autoDispose((ref) => MasterRepo.ligas());
final _codigosProvider = FutureProvider.autoDispose((ref) => MasterRepo.codigos());
final _auditoriaProvider = FutureProvider.autoDispose((ref) => MasterRepo.auditoria());
final _erroresProvider = FutureProvider.autoDispose((ref) => MasterRepo.errores());
final _usuariosProvider =
    FutureProvider.autoDispose.family<List<Map<String, dynamic>>, String>((ref, q) => MasterRepo.usuarios(q));

String _fecha(dynamic v) => v == null ? '—' : fechaHora(DateTime.parse(v as String));

/// «hace 5 min», «hace 3 h», «ayer 21:30»…
String _haceTiempo(dynamic v) {
  if (v == null) return '—';
  final f = DateTime.parse(v as String).toLocal();
  final d = DateTime.now().difference(f);
  if (d.inMinutes < 1) return 'ahora';
  if (d.inMinutes < 60) return 'hace ${d.inMinutes} min';
  if (d.inHours < 24) return 'hace ${d.inHours} h';
  return _fecha(v);
}

/// Panel máster: control interno de toda la plataforma. Solo visible para cuentas de la tabla `masters`
/// (el servidor lo vuelve a comprobar en cada acción y las audita).
class MasterScreen extends ConsumerWidget {
  const MasterScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final es = ref.watch(esMasterProvider);
    if ((es.isLoading && !es.hasValue)) return const Scaffold(body: Cargando());
    if (es.value != true) {
      return Scaffold(appBar: AppBar(), body: const Vacio('Solo para la cuenta máster.', icono: Icons.lock_outline));
    }
    return DefaultTabController(
      length: hayAnuncios ? 9 : 8,
      child: Scaffold(
        appBar: AppBar(
          title: const Tx('Panel máster'),
          bottom: const TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(text: 'Resumen'),
            Tab(text: 'Reportes'),
            Tab(text: 'Ligas'),
            Tab(text: 'Códigos'),
            Tab(text: 'Usuarios'),
            Tab(text: 'Registro'),
            Tab(text: 'Errores'),
            Tab(text: 'Uso'),
            if (hayAnuncios) Tab(text: 'Publicidad'),
          ]),
        ),
        body: const TabBarView(children: [_Resumen(), _Reportes(), _Ligas(), _Codigos(), _Usuarios(), _Registro(), _Errores(), _Uso(), if (hayAnuncios) _Publicidad()]),
      ),
    );
  }
}

Widget _async<T>(WidgetRef ref, AsyncValue<T> v, ProviderOrFamily p, Widget Function(T) ok) => v.when(
      data: ok,
      loading: () => const Cargando(),
      error: (e, _) => ErrorVista(e, onRetry: () => ref.invalidate(p)),
    );

class _Resumen extends ConsumerWidget {
  const _Resumen();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _async(ref, ref.watch(_resumenProvider), _resumenProvider, (r) {
      final partidos = (r['partidos'] as Map?) ?? const {};
      Widget cifra(String t, Object? v, {IconData? icono}) => Card(
            child: ListTile(
              leading: Icon(icono ?? Icons.insights_outlined),
              title: Text(t),
              trailing: Text('${v ?? 0}', style: AppTheme.numero(context, size: 22)),
            ),
          );
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(_resumenProvider),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          const _Activos(),
          cifra('Usuarios', r['usuarios'], icono: Icons.person_outline),
          cifra('Ligas', r['ligas'], icono: Icons.groups_outlined),
          cifra('Miembros activos', r['miembros'], icono: Icons.badge_outlined),
          cifra('Disputas abiertas', r['disputas_abiertas'], icono: Icons.report_outlined),
          cifra('Códigos activos', r['codigos_activos'], icono: Icons.redeem_outlined),
          cifra('Canjes', r['canjes'], icono: Icons.card_giftcard_outlined),
          Card(
            child: ListTile(
              leading: const Icon(Icons.payments_outlined),
              title: const Text('Dinero regalado con códigos'),
              trailing: Text(millones(r['dinero_promo'] as num?), style: AppTheme.numero(context, size: 22)),
            ),
          ),
          const SizedBox(height: 8),
          Text('Partidos por estado', style: Theme.of(context).textTheme.titleSmall),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final e in partidos.entries) Chip(label: Text('${e.key}: ${e.value}')),
          ]),
          const SizedBox(height: 16),
          Text(
            'Como máster eres administrador de todas las ligas: dentro de una liga puedes usar todas las '
            'herramientas de admin. Para cambios de datos que no estén aquí, usa el panel de Supabase.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ]),
      );
    });
  }
}

/// 0124: todos los reportes sin revisar por el equipo (de jugadores y de ligas).
class _Reportes extends ConsumerWidget {
  const _Reportes();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    Future<void> resolver(Map<String, dynamic> r, String accion, String que) async {
      if (accion != 'nada' && !await confirmar(context, que, '¿Seguro? Se avisa a quien lo reportó.', accion: que, tipo: TipoConfirmacion.peligro)) {
        return;
      }
      if (!context.mounted) return;
      if (await ejecutar(context, () => MasterRepo.resolverReporte(r['id'] as String, accion), ok: 'Hecho')) ref.invalidate(_reportesProvider);
    }

    return _async(ref, ref.watch(_reportesProvider), _reportesProvider, (lista) {
      if (lista.isEmpty) return const Vacio('No hay reportes por revisar.', icono: Icons.verified_user_outlined);
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(_reportesProvider),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final r in lista)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    if (r['tipo'] == 'jugador' ? r['foto'] != null : r['escudo'] != null) ...[
                      Image.network((r['tipo'] == 'jugador' ? r['foto'] : r['escudo']) as String,
                          width: 72, height: 72, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const Icon(Icons.broken_image_outlined)),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Text(
                          r['tipo'] == 'jugador'
                              ? '${r['nombre'] ?? '—'}${r['apodo'] == null ? '' : ' («${r['apodo']}»)'}${r['es_admin'] == true ? ' · administrador' : ''}'
                              : 'Liga «${r['liga']}»',
                          style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  Text('${motivosReporte[r['motivo']] ?? r['motivo']}${r['texto'] == null ? '' : ': «${r['texto']}»'}', style: t.bodyLarge),
                  if (r['tipo'] == 'liga')
                    Text('Descripción: ${r['descripcion'] ?? '—'}\nNormas: ${r['normas'] ?? '—'}', maxLines: 8, overflow: TextOverflow.ellipsis),
                  Text(
                      '${_fecha(r['fecha'])} · ${r['liga'] ?? '—'} · lo envía ${r['reportador'] ?? '—'} · '
                      'personas que lo han reportado: ${r['total']}'
                      '${r['estado_liga'] == 'pendiente' ? '' : ' · la liga: ${r['estado_liga']}'}',
                      style: t.bodySmall),
                  const SizedBox(height: 8),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    if (r['tipo'] == 'jugador') ...[
                      if (r['foto'] != null) OutlinedButton(onPressed: () => resolver(r, 'foto', 'Quitar la foto'), child: const Text('Quitar la foto')),
                      OutlinedButton(
                          style: AppButtons.peligro(context),
                          onPressed: () => resolver(r, 'cuenta', 'Cerrar la cuenta'),
                          child: const Text('Cerrar la cuenta')),
                    ] else ...[
                      if (r['escudo'] != null) OutlinedButton(onPressed: () => resolver(r, 'escudo', 'Quitar el escudo'), child: const Text('Quitar el escudo')),
                      OutlinedButton(
                          style: AppButtons.peligro(context),
                          onPressed: () => resolver(r, 'oculta', 'Sacar de «Buscar»'),
                          child: const Text('Sacar de «Buscar»')),
                    ],
                    TextButton(onPressed: () => resolver(r, 'nada', ''), child: const Text('No pasa nada')),
                  ]),
                ]),
              ),
            ),
        ]),
      );
    });
  }
}

class _Ligas extends ConsumerWidget {
  const _Ligas();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _async(ref, ref.watch(_ligasProvider), _ligasProvider, (ligas) {
      if (ligas.isEmpty) return const Vacio('No hay ligas.');
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(_ligasProvider),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final l in ligas)
            Card(
              child: ListTile(
                title: Text(l['nombre'] as String),
                subtitle: Text('${l['miembros']} miembros · ${l['partidos']} partidos'
                    '${(l['disputas'] as num) > 0 ? ' · ⚠ ${l['disputas']} disputas' : ''}\n'
                    'Admins: ${l['admins'] ?? '—'}\nPróximo: ${_fecha(l['proximo'])}'),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/master/liga/${l['id']}?nombre=${Uri.encodeComponent(l['nombre'] as String)}'),
              ),
            ),
        ]),
      );
    });
  }
}

class _Codigos extends ConsumerWidget {
  const _Codigos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _crear(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo código'),
      ),
      body: _async(ref, ref.watch(_codigosProvider), _codigosProvider, (codigos) {
        if (codigos.isEmpty) {
          return const Vacio('Crea códigos de dinero Fantasy o para quitar los anuncios: promociones, regalos o compensar incidencias.',
              icono: Icons.redeem_outlined);
        }
        return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
          for (final c in codigos)
            Card(
              child: SwitchListTile(
                value: c['activo'] == true,
                onChanged: (v) async {
                  if (await ejecutar(context, () => MasterRepo.activarCodigo(c['id'] as String, v))) {
                    ref.invalidate(_codigosProvider);
                  }
                },
                secondary: Icon(c['tipo'] == 'sin_anuncios' ? Icons.block : Icons.payments_outlined),
                title: Text(
                    '${c['codigo']}  ·  ${c['tipo'] == 'sin_anuncios' ? (c['dias'] == null ? 'Sin anuncios para siempre' : 'Sin anuncios ${c['dias']} días') : millones(c['importe'] as num)}',
                    style: const TextStyle(fontWeight: FontWeight.w700, letterSpacing: 0.5)),
                subtitle: Text([
                  if (c['tipo'] != 'sin_anuncios') c['liga'] ?? 'Todas las ligas',
                  'usos ${c['usos']}${c['usos_max'] == null ? '' : ' / ${c['usos_max']}'}',
                  if (c['caduca'] != null) 'caduca ${_fecha(c['caduca'])}',
                  if ((c['nota'] ?? '').toString().isNotEmpty) c['nota'],
                ].join(' · ')),
              ),
            ),
        ]);
      }),
    );
  }

  Future<void> _crear(BuildContext context, WidgetRef ref) async {
    final ligas = ref.read(_ligasProvider).valueOrNull ?? await MasterRepo.ligas();
    if (!context.mounted) return;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _FormCodigo(ligas: ligas),
    );
    if (ok == true) ref.invalidate(_codigosProvider);
  }
}

class _FormCodigo extends StatefulWidget {
  const _FormCodigo({required this.ligas});
  final List<Map<String, dynamic>> ligas;

  @override
  State<_FormCodigo> createState() => _FormCodigoState();
}

class _FormCodigoState extends State<_FormCodigo> {
  final _codigo = TextEditingController();
  final _importe = TextEditingController(text: '5');
  final _usos = TextEditingController();
  final _nota = TextEditingController();
  String? _liga;
  int? _dias;
  String _tipo = 'dinero';
  int? _diasSinAnuncios = 365; // null = para siempre

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Nuevo código promocional', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 12),
          TextField(
            controller: _codigo,
            textCapitalization: TextCapitalization.characters,
            decoration:  InputDecoration(labelText: 'Código (3–24: letras, números, - _)', hintText: tr('BIENVENIDA')),
          ),
          const SizedBox(height: 10),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'dinero', icon: Icon(Icons.payments_outlined), label: Text('Dinero Fantasy')),
              ButtonSegment(value: 'sin_anuncios', icon: Icon(Icons.block), label: Text('Sin anuncios')),
            ],
            selected: {_tipo},
            onSelectionChanged: (x) => setState(() => _tipo = x.first),
          ),
          const SizedBox(height: 10),
          if (_tipo == 'sin_anuncios')
            DropdownButtonFormField<int?>(
              value: _diasSinAnuncios,
              decoration: const InputDecoration(labelText: 'Sin anuncios durante'),
              items: const [
                DropdownMenuItem(value: 30, child: Text('1 mes')),
                DropdownMenuItem(value: 90, child: Text('3 meses')),
                DropdownMenuItem(value: 365, child: Text('1 año')),
                DropdownMenuItem(value: null, child: Text('Para siempre')),
              ],
              onChanged: (v) => setState(() => _diasSinAnuncios = v),
            ),
          if (_tipo == 'dinero') ...[
          TextField(
            controller: _importe,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Dinero Fantasy (M)', suffixText: 'M'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String?>(
            value: _liga,
            decoration:  InputDecoration(labelText: tr('Liga')),
            items: [
              const DropdownMenuItem(value: null, child: Tx('Todas las ligas')),
              for (final l in widget.ligas)
                DropdownMenuItem(value: l['id'] as String, child: Text(l['nombre'] as String)),
            ],
            onChanged: (v) => setState(() => _liga = v),
          ),
          ],
          const SizedBox(height: 10),
          TextField(
            controller: _usos,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Usos máximos (vacío = sin límite)'),
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<int?>(
            value: _dias,
            decoration: const InputDecoration(labelText: 'Caduca'),
            items: const [
              DropdownMenuItem(value: null, child: Tx('Nunca')),
              DropdownMenuItem(value: 1, child: Tx('En 24 horas')),
              DropdownMenuItem(value: 7, child: Tx('En 7 días')),
              DropdownMenuItem(value: 30, child: Tx('En 30 días')),
            ],
            onChanged: (v) => setState(() => _dias = v),
          ),
          const SizedBox(height: 10),
          TextField(controller: _nota, decoration: const InputDecoration(labelText: 'Nota interna (opcional)')),
          const SizedBox(height: 16),
          FilledButton(
            style: AppButtons.premium(context),
            onPressed: () async {
              final importe = double.tryParse(_importe.text.replaceAll(',', '.'));
              if (_tipo == 'dinero' && (importe == null || importe <= 0)) {
                mostrarError(context, 'Indica un importe válido');
                return;
              }
              final ok = await ejecutar(
                context,
                () => MasterRepo.crearCodigo(
                  codigo: _codigo.text,
                  importe: _tipo == 'dinero' ? importe : null,
                  tipo: _tipo,
                  diasSinAnuncios: _tipo == 'sin_anuncios' ? _diasSinAnuncios : null,
                  ligaId: _tipo == 'dinero' ? _liga : null,
                  usosMax: int.tryParse(_usos.text),
                  caduca: _dias == null ? null : DateTime.now().add(Duration(days: _dias!)),
                  nota: _nota.text.trim().isEmpty ? null : _nota.text.trim(),
                ),
                ok: 'Código creado',
              );
              if (ok && context.mounted) Navigator.pop(context, true);
            },
            child: const Text('Crear código'),
          ),
        ]),
      ),
    );
  }
}

class _Usuarios extends ConsumerStatefulWidget {
  const _Usuarios();

  @override
  ConsumerState<_Usuarios> createState() => _UsuariosState();
}

class _UsuariosState extends ConsumerState<_Usuarios> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(_usuariosProvider(_q));
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Buscar por email o nombre'),
          onSubmitted: (t) => setState(() => _q = t.trim()),
        ),
      ),
      Expanded(
        child: _async(ref, v, _usuariosProvider(_q), (lista) {
          if (lista.isEmpty) return const Vacio('Sin resultados.');
          return ListView(padding: const EdgeInsets.symmetric(horizontal: 12), children: [
            for (final u in lista)
              Card(
                child: ListTile(
                  leading: Icon(u['master'] == true ? Icons.shield : Icons.person_outline),
                  title: Text(u['nombre'] as String? ?? '(sin perfil)'),
                  subtitle: Text('${u['email'] ?? ''}\n'
                      'Último uso ${_haceTiempo(u['ultimo_acceso'])} · ${u['dias_activo_30'] ?? 0} días activo (30 d) · alta ${_fecha(u['creado_en'])}\n'
                      '${((u['ligas'] as List?) ?? const []).map((l) => '${l['liga']} (${l['rol']}, ${l['estado']})').join(' · ')}'
                      '${_usoPlataformas(u)}'),
                  isThreeLine: true,
                  onTap: ((u['dispositivos'] as List?) ?? const []).isEmpty ? null : () => _verDispositivos(context, u),
                ),
              ),
          ]);
        }),
      ),
    ]);
  }
}

class _Registro extends ConsumerWidget {
  const _Registro();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _async(ref, ref.watch(_auditoriaProvider), _auditoriaProvider, (lista) {
      if (lista.isEmpty) return const Vacio('Aún no hay acciones de máster registradas.', icono: Icons.history);
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(_auditoriaProvider),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final a in lista)
            ListTile(
              dense: true,
              leading: const Icon(Icons.history),
              title: Text('${a['accion']}${a['liga'] == null ? '' : ' · ${a['liga']}'}'),
              subtitle: Text('${_fecha(a['creado_en'])} · ${a['quien'] ?? ''}\n${a['detalle']}'),
              isThreeLine: true,
            ),
        ]),
      );
    });
  }
}

class _Errores extends ConsumerWidget {
  const _Errores();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _async(ref, ref.watch(_erroresProvider), _erroresProvider, (lista) {
      if (lista.isEmpty) return const Vacio('Sin errores registrados. ¡Bien!', icono: Icons.verified_outlined);
      return RefreshIndicator(
        onRefresh: () async => ref.invalidate(_erroresProvider),
        child: ListView(padding: const EdgeInsets.all(12), children: [
          for (final e in lista)
            Card(
              child: ExpansionTile(
                leading: Icon(Icons.bug_report_outlined, color: Theme.of(context).colorScheme.error),
                title: Text(e['mensaje'] as String, maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text('${e['veces']}× · ${_fecha(e['ultimo_en'])} · v${e['version'] ?? '?'} · '
                    '${e['pantalla'] ?? ''} · ${e['quien'] ?? ''}'),
                childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                children: [
                  SelectableText('${e['mensaje']}\n\n${e['traza'] ?? ''}',
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
                ],
              ),
            ),
        ]),
      );
    });
  }
}

// ─────────────────────────────── Liga (vista máster) ───────────────────────────────

class MasterLigaScreen extends ConsumerStatefulWidget {
  const MasterLigaScreen({super.key, required this.ligaId, required this.nombre});
  final String ligaId, nombre;

  @override
  ConsumerState<MasterLigaScreen> createState() => _MasterLigaScreenState();
}

class _MasterLigaScreenState extends ConsumerState<MasterLigaScreen> {
  late Future<List<Miembro>> _miembros;
  late Future<List<Map<String, dynamic>>> _managers;
  late Future<List<Map<String, dynamic>>> _partidos;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  void _cargar() {
    _miembros = LigasRepo.miembros(widget.ligaId);
    _managers = MasterRepo.managers(widget.ligaId);
    _partidos = MasterRepo.partidos(widget.ligaId);
  }

  void _recargar() => setState(_cargar);

  Future<String?> _pedirMotivo(String titulo, {bool importe = false}) async {
    final motivo = TextEditingController();
    final cantidad = TextEditingController();
    final r = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(titulo),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          if (importe)
            TextField(
              controller: cantidad,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: const InputDecoration(labelText: 'Importe (M, negativo para quitar)', suffixText: 'M'),
            ),
          const SizedBox(height: 8),
          TextField(controller: motivo, decoration: const InputDecoration(labelText: 'Motivo (queda registrado)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
          FilledButton(
            onPressed: () => Navigator.pop(c, importe ? '${cantidad.text}|${motivo.text}' : motivo.text),
            child: const Tx('Aplicar'),
          ),
        ],
      ),
    );
    return r;
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.nombre),
          bottom: const TabBar(tabs: [Tab(text: 'Miembros'), Tab(text: 'Fantasy'), Tab(text: 'Partidos')]),
        ),
        body: TabBarView(children: [
          // ───── Miembros
          FutureBuilder<List<Miembro>>(
            future: _miembros,
            builder: (_, s) {
              if (s.hasError) return ErrorVista(s.error!, onRetry: _recargar);
              if (!s.hasData) return const Cargando();
              return ListView(padding: const EdgeInsets.all(12), children: [
                for (final m in s.data!)
                  Card(
                    child: ListTile(
                      title: Text(m.nombre),
                      subtitle: Text('${m.rol.name} · ${m.rango.etiqueta} · ${m.estado.name}'),
                      trailing: PopupMenuButton<String>(
                        onSelected: (a) async {
                          final ok = await ejecutar(context, () async {
                            switch (a) {
                              case 'admin':
                                await LigasRepo.cambiarRol(m.id, m.esAdmin ? RolLiga.jugador : RolLiga.admin);
                              case 'fijo':
                                await LigasRepo.cambiarRango(m.id, RangoMiembro.fijo);
                              case 'reserva':
                                await LigasRepo.cambiarRango(m.id, RangoMiembro.reserva);
                              case 'invitado':
                                await LigasRepo.cambiarRango(m.id, RangoMiembro.invitado);
                              case 'expulsar':
                                await LigasRepo.expulsar(m.id);
                            }
                          }, ok: 'Hecho');
                          if (ok) _recargar();
                        },
                        itemBuilder: (_) => [
                          PopupMenuItem(value: 'admin', child: Text(m.esAdmin ? 'Quitar admin' : 'Hacer admin')),
                          const PopupMenuItem(value: 'fijo', child: Tx('Rango: fijo')),
                          const PopupMenuItem(value: 'reserva', child: Tx('Rango: reserva')),
                          const PopupMenuItem(value: 'invitado', child: Tx('Rango: invitado')),
                          const PopupMenuItem(value: 'expulsar', child: Tx('Expulsar')),
                        ],
                      ),
                    ),
                  ),
              ]);
            },
          ),
          // ───── Fantasy: saldos
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _managers,
            builder: (_, s) {
              if (s.hasError) return ErrorVista(s.error!, onRetry: _recargar);
              if (!s.hasData) return const Cargando();
              if (s.data!.isEmpty) return const Vacio('El Fantasy de esta liga aún no ha empezado.');
              return ListView(padding: const EdgeInsets.all(12), children: [
                for (final m in s.data!)
                  Card(
                    child: ListTile(
                      title: Text(m['nombre'] as String? ?? '—'),
                      subtitle: Text('Puntos ${m['puntos']}'),
                      trailing: TextButton(
                        onPressed: () async {
                          final r = await _pedirMotivo('Ajustar saldo de ${m['nombre']}', importe: true);
                          if (r == null || !mounted) return;
                          final partes = r.split('|');
                          final importe = double.tryParse(partes[0].replaceAll(',', '.'));
                          if (importe == null) {
                            mostrarError(context, 'Importe no válido');
                            return;
                          }
                          final ok = await ejecutar(
                            context,
                            () => MasterRepo.ajustarSaldo(widget.ligaId, m['miembro_id'] as String, importe, partes[1]),
                            ok: 'Saldo ajustado',
                          );
                          if (ok) _recargar();
                        },
                        child: Text(millones(m['saldo'] as num?)),
                      ),
                    ),
                  ),
              ]);
            },
          ),
          // ───── Partidos: forzar estado
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _partidos,
            builder: (_, s) {
              if (s.hasError) return ErrorVista(s.error!, onRetry: _recargar);
              if (!s.hasData) return const Cargando();
              if (s.data!.isEmpty) return const Vacio('Sin partidos.');
              return ListView(padding: const EdgeInsets.all(12), children: [
                for (final p in s.data!)
                  Card(
                    child: ListTile(
                      title: Text(_fecha(p['fecha_hora'])),
                      subtitle: Text('${p['estado']} · ${p['confirmados']} confirmados'
                          '${(p['disputas'] as num) > 0 ? ' · ⚠ ${p['disputas']} disputas' : ''}'),
                      trailing: p['estado'] == 'cerrado'
                          ? const Icon(Icons.lock_outline)
                          : PopupMenuButton<String>(
                              tooltip: 'Forzar estado',
                              icon: const Icon(Icons.build_outlined),
                              onSelected: (estado) async {
                                final motivo = await _pedirMotivo('Pasar a «$estado»');
                                if (motivo == null || !mounted) return;
                                final ok = await ejecutar(
                                  context,
                                  () => MasterRepo.forzarEstado(p['id'] as String, estado, motivo),
                                  ok: 'Estado cambiado',
                                );
                                if (ok) _recargar();
                              },
                              itemBuilder: (_) => [
                                for (final e in EstadoPartido.values.where((e) => e != EstadoPartido.cerrado))
                                  PopupMenuItem(value: e.name, child: Text(e.etiqueta)),
                              ],
                            ),
                    ),
                  ),
              ]);
            },
          ),
        ]),
      ),
    );
  }
}

/// 0070: embudos de uso de los últimos 30 días (anónimo: solo cuántas veces se dio cada paso).
final _usoProvider = FutureProvider.autoDispose<Map<String, int>>((ref) async {
  final r = await sb.rpc('embudo_uso', params: {'p_dias': 30});
  return {for (final e in (r as Map).entries) e.key as String: (e.value as num).toInt()};
});

class _Uso extends ConsumerWidget {
  const _Uso();

  static const _embudos = <(String, List<(String, String)>)>[
    ('Unirse a una liga', [('unirse_inicio', 'Empiezan a unirse'), ('unirse_ok', 'Se unen'), ('bienvenida_entrar', 'Pasan la bienvenida')]),
    ('Apuntarse', [('apuntarse_confirmado', 'Voy'), ('apuntarse_duda', 'Duda'), ('apuntarse_baja', 'No voy'), ('apuntarse_espera', 'Suplente')]),
    ('Votar tras el partido', [('votar_abrir', 'Abren la votación'), ('votar_ok', 'Votan')]),
    ('Pagar', [('pagar_abrir', 'Abren «Pagar»'), ('pagar_ok', 'Avisan del pago')]),
    // Uso de la interfaz nueva (no es un embudo: cuánto se usa cada atajo frente a votar)
    ('Interfaz', [
      ('votar_abrir', 'Abren la votación'),
      ('voto_lista', 'Prefieren votar en lista'),
      ('acciones_rapidas', 'Acciones rápidas (pulsación larga)'),
      ('fase_pasada', 'Consultan una fase pasada del partido'),
      ('gestionar_abrir', 'Admin: abren «Gestionar»'),
    ]),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return _async(ref, ref.watch(_usoProvider), _usoProvider, (d) {
      return ListView(padding: const EdgeInsets.all(16), children: [
        Text('Últimos 30 días. Anónimo: no se guarda quién, solo cuántas veces.', style: t.bodySmall),
        for (final (titulo, pasos) in _embudos) ...[
          const SizedBox(height: 16),
          Text(titulo, style: t.titleMedium),
          ...() {
            final primero = d[pasos.first.$1] ?? 0;
            return [
              for (final (k, etiqueta) in pasos)
                ListTile(
                  dense: true,
                  title: Text(etiqueta),
                  subtitle: primero == 0
                      ? null
                      : LinearProgressIndicator(value: ((d[k] ?? 0) / primero).clamp(0, 1).toDouble(), minHeight: 6),
                  trailing: Text(
                    primero == 0 || k == pasos.first.$1 ? '${d[k] ?? 0}' : '${d[k] ?? 0} · ${(100 * (d[k] ?? 0) / primero).round()} %',
                    style: AppTheme.tabular(t.titleSmall),
                  ),
                ),
            ];
          }(),
        ],
      ]);
    });
  }
}

/// 0071: configuración de la publicidad, sin publicar versión (config_app.publicidad).
final _publicidadProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await sb.rpc('config_app_publica');
  return Map<String, dynamic>.from(((r as Map)['publicidad'] as Map?) ?? const {});
});

class _Publicidad extends ConsumerStatefulWidget {
  const _Publicidad();

  @override
  ConsumerState<_Publicidad> createState() => _PublicidadState();
}

class _PublicidadState extends ConsumerState<_Publicidad> {
  Map<String, dynamic>? _c;
  // Cambios de «sin publicidad» por liga, al momento (sin esperar a recargar la lista)
  final _sinPub = <String, bool>{};
  final _inter = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    _inter.dispose();
    super.dispose();
  }

  Map<String, dynamic> _sub(String k) => (_c![k] as Map<String, dynamic>);

  void _iniciar(Map<String, dynamic> m) {
    Map<String, dynamic> d(Object? x) => Map<String, dynamic>.from((x as Map?) ?? const {});
    _c = {
      'activa': m['activa'] ?? true,
      'movil': <String, dynamic>{
        'activa': true, 'primero_min': 5, 'cada_min': 10, 'max_dia': 3, 'dias_gracia': 2, 'intersticial': '',
        ...d(m['movil']),
      },
      'web': <String, dynamic>{'activa': true, 'inferior': true, 'laterales': true, ...d(m['web'])},
    };
    _inter.text = '${_sub('movil')['intersticial'] ?? ''}';
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    _sub('movil')['intersticial'] = _inter.text.trim();
    try {
      await sb.rpc('master_guardar_publicidad', params: {'p': _c});
      ref.invalidate(configAppProvider);
      ref.invalidate(_publicidadProvider);
      if (mounted) mostrarOk(context, 'Publicidad guardada. Se aplica al abrir la app.');
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = ref.watch(_publicidadProvider);
    if (_c == null && v.hasValue) _iniciar(v.value!);
    if (_c == null) return _async(ref, v, _publicidadProvider, (_) => const SizedBox.shrink());
    final t = Theme.of(context).textTheme;
    final movil = _sub('movil'), web = _sub('web');
    final todo = _c!['activa'] == true;
    Widget numero(String clave, String titulo, String unidad, int min, int max) => ListTile(
          enabled: todo && movil['activa'] == true,
          title: Text(titulo),
          subtitle: Text('${movil[clave]} $unidad'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            IconButton(
              icon: const Icon(Icons.remove_circle_outline),
              onPressed: !(todo && movil['activa'] == true) || (movil[clave] as num) <= min
                  ? null
                  : () => setState(() => movil[clave] = (movil[clave] as num).toInt() - 1),
            ),
            IconButton(
              icon: const Icon(Icons.add_circle_outline),
              onPressed: !(todo && movil['activa'] == true) || (movil[clave] as num) >= max
                  ? null
                  : () => setState(() => movil[clave] = (movil[clave] as num).toInt() + 1),
            ),
          ]),
        );
    final ligas = ref.watch(_ligasProvider).valueOrNull ?? const [];
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 96), children: [
      Card(
        child: SwitchListTile(
          secondary: const Icon(Icons.campaign_outlined),
          title: const Text('Publicidad activa'),
          subtitle: const Text('Interruptor general: apagado, nadie ve anuncios (móvil ni web)'),
          value: todo,
          onChanged: (x) => setState(() => _c!['activa'] = x),
        ),
      ),
      const SizedBox(height: 8),
      Text('Móvil (pantalla completa)', style: t.titleMedium),
      Card(
        child: Column(children: [
          SwitchListTile(
            title: const Text('Anuncios en la app Android'),
            value: movil['activa'] == true,
            onChanged: todo ? (x) => setState(() => movil['activa'] = x) : null,
          ),
          numero('primero_min', 'El primero, tras', 'min de uso al día', 1, 60),
          numero('cada_min', 'Después, cada', 'min de uso', 3, 120),
          numero('max_dia', 'Como mucho', 'al día', 0, 20),
          numero('dias_gracia', 'Sin anuncios los primeros', 'días tras instalar', 0, 30),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: TextField(
              controller: _inter,
              enabled: todo && movil['activa'] == true,
              decoration: const InputDecoration(
                labelText: 'ID de bloque intersticial de AdMob',
                hintText: 'ca-app-pub-…/…',
                helperText: 'Vacío = el de la compilación (de prueba si no hay cuenta)',
              ),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Text('Web (banners)', style: t.titleMedium),
      Card(
        child: Column(children: [
          SwitchListTile(
            title: const Text('Banners en la web'),
            value: web['activa'] == true,
            onChanged: todo ? (x) => setState(() => web['activa'] = x) : null,
          ),
          SwitchListTile(
            title: const Text('Banner inferior'),
            value: web['inferior'] == true,
            onChanged: todo && web['activa'] == true ? (x) => setState(() => web['inferior'] = x) : null,
          ),
          SwitchListTile(
            title: const Text('Banners laterales (pantallas anchas)'),
            value: web['laterales'] == true,
            onChanged: todo && web['activa'] == true ? (x) => setState(() => web['laterales'] = x) : null,
          ),
        ]),
      ),
      const SizedBox(height: 12),
      FilledButton.icon(
        onPressed: _guardando ? null : _guardar,
        icon: const Icon(Icons.save_outlined),
        label: const Text('Guardar'),
      ),
      const SizedBox(height: 20),
      Text('Ligas sin publicidad', style: t.titleMedium),
      Text('Nadie de estas ligas ve anuncios mientras las tenga abiertas (patrocinios, pruebas, amigos…).',
          style: t.bodySmall),
      for (final l in ligas)
        SwitchListTile(
          dense: true,
          title: Text('${l['nombre']}'),
          subtitle: Text('${l['miembros']} miembros'),
          value: _sinPub[l['id']] ?? (l['sin_publicidad'] == true),
          onChanged: (x) async {
            final id = l['id'] as String;
            setState(() => _sinPub[id] = x);
            try {
              await sb.rpc('master_liga_sin_publicidad', params: {'p_liga': id, 'p_sin': x});
              if (context.mounted) mostrarOk(context, x ? 'Liga sin publicidad' : 'Liga con publicidad');
            } catch (e) {
              if (mounted) setState(() => _sinPub.remove(id));
              if (context.mounted) mostrarError(context, e);
            }
          },
        ),
    ]);
  }
}

/// 0073: usuarios activos de verdad (los que abren la app), hoy, en 7 y en 30 días, con la serie diaria.
final _actividadProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await sb.rpc('master_actividad');
  return Map<String, dynamic>.from(r as Map);
});

class _Activos extends ConsumerWidget {
  const _Activos();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = ref.watch(_actividadProvider).valueOrNull;
    if (a == null) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final serie = [for (final x in (a['por_dia'] as List? ?? const [])) ((x as Map)['usuarios'] as num).toInt()];
    final maximo = serie.isEmpty ? 1 : serie.reduce((x, y) => x > y ? x : y).clamp(1, 1 << 30);
    Widget dato(String v, String e) => Expanded(
          child: Column(children: [
            Text(v, style: AppTheme.numero(context, size: 26)),
            Text(e, style: t.bodySmall, textAlign: TextAlign.center),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Usuarios activos (abren la app)', style: t.titleSmall),
          const SizedBox(height: 10),
          Row(children: [
            dato('${a['hoy']}', 'hoy'),
            dato('${a['semana']}', 'últimos 7 días'),
            dato('${a['mes']}', 'últimos 30 días'),
          ]),
          const SizedBox(height: 12),
          SizedBox(
            height: 48,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (final n in serie)
                Expanded(
                  child: Tooltip(
                    message: '$n',
                    child: Container(
                      margin: const EdgeInsets.symmetric(horizontal: 1),
                      height: 2 + 46 * n / maximo,
                      decoration: BoxDecoration(color: cs.primary, borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                ),
            ]),
          ),
          Text('Cada barra es un día (últimos 30). Se cuenta desde la versión 0.9.87.', style: t.bodySmall),
          // 0093: app y web por separado
          if (a['plataformas'] is Map) ...[
            const SizedBox(height: 12),
            Text('App y web (últimos 7 días)', style: t.titleSmall),
            const SizedBox(height: 6),
            Builder(builder: (_) {
              final sem = Map<String, dynamic>.from(((a['plataformas'] as Map)['semana'] as Map?) ?? const {});
              final hoyP = Map<String, dynamic>.from(((a['plataformas'] as Map)['hoy'] as Map?) ?? const {});
              return Row(children: [
                dato('${sem['android'] ?? 0}', 'App Android\n(hoy ${hoyP['android'] ?? 0})'),
                dato('${sem['ios'] ?? 0}', 'App iPhone\n(hoy ${hoyP['ios'] ?? 0})'),
                dato('${sem['web'] ?? 0}', 'Web\n(hoy ${hoyP['web'] ?? 0})'),
              ]);
            }),
            if ((a['varios_dispositivos'] as num? ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('${a['varios_dispositivos']} cuentas usadas en más de 2 dispositivos en 30 días', style: t.bodySmall),
              ),
            Text('Se distingue app y web desde la versión 0.9.101.', style: t.bodySmall),
          ],
        ]),
      ),
    );
  }
}


/// 0093: «App 12 d · Web 3 d · 2 dispositivos» (días con uso en los últimos 30).
String _usoPlataformas(Map<String, dynamic> u) {
  final p = Map<String, dynamic>.from((u['plataformas_30'] as Map?) ?? const {});
  final disp = ((u['dispositivos'] as List?) ?? const []).length;
  final partes = [
    if (p['android'] != null) 'Android ${p['android']} d',
    if (p['ios'] != null) 'iPhone ${p['ios']} d',
    if (p['web'] != null) 'Web ${p['web']} d',
    if (disp > 0) '$disp dispositivo${disp == 1 ? '' : 's'}',
  ];
  return partes.isEmpty ? '' : '\n${partes.join(' · ')}';
}

void _verDispositivos(BuildContext context, Map<String, dynamic> u) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (c) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          ListTile(title: Text('Dispositivos de ${u['nombre'] ?? u['email'] ?? ''}')),
          for (final d in (u['dispositivos'] as List).cast<Map>())
            ListTile(
              leading: Icon(d['tipo'] == 'web' ? Icons.computer : Icons.smartphone,
                  color: d['activo'] == true ? Theme.of(c).colorScheme.primary : Theme.of(c).colorScheme.outline),
              title: Text('${d['nombre'] ?? d['plataforma']}'),
              subtitle: Text('${d['activo'] == true ? 'Abierta' : 'Cerrada (se abrió en otro)'} · último uso ${_haceTiempo(d['ultima_vez'])}'),
            ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Text('Cada cuenta puede estar abierta en 1 móvil y 1 navegador a la vez.'),
          ),
        ]),
      ),
    );
