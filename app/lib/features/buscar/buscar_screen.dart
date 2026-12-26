import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/buscar_repo.dart';
import '../../data/repos/ligas_repo.dart';
import '../perfil/reportar.dart';

/// Buscar, en una sola pantalla: partidos de tu ciudad que necesitan gente y ligas abiertas (por nombre o ciudad).
/// Quien entra desde aquí entra siempre como reserva.
class BuscarScreen extends ConsumerStatefulWidget {
  const BuscarScreen({super.key, this.ligas = false});

  /// Abrir directamente en «Ligas».
  final bool ligas;

  @override
  ConsumerState<BuscarScreen> createState() => _BuscarScreenState();
}

class _BuscarScreenState extends ConsumerState<BuscarScreen> {
  // Un texto para cada pestaña: en «Partidos» es la ciudad; en «Ligas», el nombre o la ciudad
  final _ciudad = TextEditingController(), _liga = TextEditingController();
  late bool _ligas = widget.ligas;
  String? _deporte;
  bool _cargando = false;
  bool _ciudadCargada = false;
  String? _error;
  List<Map<String, dynamic>>? _resPartidos, _resLigas;
  Timer? _espera;
  int _pedido = 0;

  @override
  void dispose() {
    _espera?.cancel();
    _ciudad.dispose();
    _liga.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _ordenadas(List<Map<String, dynamic>> l) => [
        ...l.where((x) => x['mi_estado'] != 'activo'),
        ...l.where((x) => x['mi_estado'] == 'activo'),
      ];

  void _alEscribir(String _) {
    _espera?.cancel();
    _espera = Timer(const Duration(milliseconds: 450), _buscar);
  }

  Future<void> _buscar() async {
    _espera?.cancel();
    final ligas = _ligas;
    final texto = (ligas ? _liga : _ciudad).text.trim();
    final pedido = ++_pedido;
    if (texto.length < 2) {
      setState(() {
        _cargando = false;
        _error = null;
        ligas ? _resLigas = null : _resPartidos = null;
      });
      return;
    }
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = ligas
          // Primero las ligas en las que se puede entrar; las mías, al final
          ? _ordenadas(await BuscarRepo.ligas(texto, deporte: _deporte))
          : (await BuscarRepo.buscar(texto, deporte: _deporte)).partidos;
      // Si mientras tanto se ha escrito otra cosa, esta respuesta ya no vale
      if (!mounted || pedido != _pedido) return;
      setState(() => ligas ? _resLigas = r : _resPartidos = r);
    } catch (e) {
      if (mounted && pedido == _pedido) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted && pedido == _pedido) setState(() => _cargando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final disp = ref.watch(miDisponibilidadProvider).valueOrNull;
    if (!_ciudadCargada && disp != null) {
      _ciudadCargada = true;
      final c = disp['ciudad'] as String?;
      if (c != null && c.isNotEmpty) {
        if (_ciudad.text.isEmpty) _ciudad.text = c;
        if (_liga.text.isEmpty) _liga.text = c;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _buscar();
        });
      }
    }
    final deportes = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
    final lista = _ligas ? _resLigas : _resPartidos;

    Widget mensaje(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 32, 16, 16),
          child: Text(tr(texto), textAlign: TextAlign.center, style: t.bodyLarge?.copyWith(color: cs.onSurfaceVariant)),
        );

    return Scaffold(
      appBar: AppBar(title: const Tx('Buscar')),
      body: RefreshIndicator(
        onRefresh: _buscar,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
          SegmentedButton<bool>(
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: false, label: Text(tr('Partidos'))),
              ButtonSegment(value: true, label: Text(tr('Ligas'))),
            ],
            selected: {_ligas},
            onSelectionChanged: (s) {
              setState(() => _ligas = s.first);
              _buscar();
            },
          ),
          const SizedBox(height: 14),
          TextField(
            key: ValueKey(_ligas),
            controller: _ligas ? _liga : _ciudad,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.search,
            onChanged: _alEscribir,
            onSubmitted: (v) {
              // La ciudad se guarda para la próxima vez
              if (!_ligas && v.trim().length >= 2) BuscarRepo.guardarDisponibilidad({'ciudad': v.trim()}).ignore();
              _buscar();
            },
            decoration: InputDecoration(
              labelText: tr(_ligas ? 'Nombre de la liga o ciudad' : 'Tu ciudad'),
              hintText: tr('Ej.: Barcelona'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _cargando
                  ? const Padding(
                      padding: EdgeInsets.all(14),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)))
                  : null,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: DropdownButton<String?>(
              value: _deporte,
              hint: Text(tr('Todos los deportes')),
              underline: const SizedBox.shrink(),
              items: [
                DropdownMenuItem<String?>(value: null, child: Text(tr('Todos los deportes'))),
                for (final d in deportes)
                  DropdownMenuItem<String?>(
                      value: d.id,
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(d.icono, size: 18),
                        const SizedBox(width: 8),
                        Text(tr(d.nombre)),
                      ])),
              ],
              onChanged: (v) {
                setState(() => _deporte = v);
                _buscar();
              },
            ),
          ),
          if (_error != null)
            Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center))
          else if (lista == null && !_cargando)
            mensaje(_ligas
                ? 'Escribe el nombre de la liga o tu ciudad.'
                : 'Escribe tu ciudad para ver los partidos que necesitan gente.')
          else if (lista != null && lista.isEmpty && !_cargando)
            mensaje(_ligas
                ? 'No hay ligas abiertas con ese nombre o en esa ciudad. Prueba con otra o crea la tuya.'
                : 'Ahora mismo ningún partido de esta ciudad busca jugadores. Activa «Disponible para jugar» y los admins de ligas cerca te podrán invitar.')
          else if (lista != null)
            for (final x in lista)
              _ligas ? _TarjetaLiga(liga: x, onCambio: _buscar) : _TarjetaPartido(partido: x, onCambio: _buscar),
          const SizedBox(height: 16),
          if (_ligas)
            Card(
              child: ListTile(
                leading: const Icon(Icons.vpn_key_outlined),
                title: const Tx('Tengo un código o enlace'),
                subtitle: const Tx('Entra directamente en la liga de tus amigos'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/unirse'),
              ),
            )
          else
            Card(
              child: ListTile(
                leading: const Icon(Icons.event_available_outlined),
                title: const Tx('Disponible para jugar'),
                subtitle: const Tx('Di tus deportes, días y hora: los admins de tu ciudad te podrán invitar'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.push('/disponible'),
              ),
            ),
          const SizedBox(height: 8),
          Text(tr('Nadie ve tu teléfono ni tu dirección: solo tu nombre y tu ciudad.'),
              textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

Widget _etiqueta(BuildContext context, String texto) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(color: Theme.of(context).colorScheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
      child: Text(tr(texto), style: Theme.of(context).textTheme.labelMedium),
    );

class _TarjetaPartido extends StatelessWidget {
  const _TarjetaPartido({required this.partido, required this.onCambio});
  final Map<String, dynamic> partido;
  final VoidCallback onCambio;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final colores = AppColores.of(context);
    final p = partido;
    final faltan = (p['faltan'] as num?)?.toInt() ?? 0;
    final mia = p['mi_solicitud'] as String?;
    final cuando = DateTime.parse(p['fecha_hora'] as String).toLocal();
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(iconoDeporte(p['deporte'] as String? ?? 'futbol')),
            const SizedBox(width: 8),
            Expanded(
              child: Text(p['liga'] as String, maxLines: 2, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            ),
            if (faltan > 0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: colores.exitoClaro, borderRadius: BorderRadius.circular(12)),
                child: Text(trf('Faltan {n}', {'n': faltan}),
                    style: t.labelMedium?.copyWith(color: colores.exito, fontWeight: FontWeight.w800)),
              ),
          ]),
          const SizedBox(height: 6),
          Text([fechaHora(cuando), if ((p['campo'] as String? ?? '').isNotEmpty) p['campo'] as String].join(' · '),
              style: t.bodyMedium),
          const SizedBox(height: 10),
          Row(children: [
            if (p['nivel'] != null) ...[_etiqueta(context, trf('Nivel {n}', {'n': tr(nivelesJuego[p['nivel']] ?? '')})), const SizedBox(width: 6)],
            if (p['precio'] != null) _etiqueta(context, euros((p['precio'] as num).toDouble())),
            const Spacer(),
            if (mia == null)
              FilledButton(
                onPressed: () async {
                  String estado = '';
                  final ok = await ejecutar(context, () async => estado = await BuscarRepo.pedirPlaza(p['id'] as String));
                  if (!ok || !context.mounted) return;
                  mostrarOk(context,
                      tr(estado == 'aceptada' ? '¡Dentro! Ya estás en el partido como reserva' : 'Plaza pedida: te avisamos cuando responda el admin'));
                  onCambio();
                },
                child: const Tx('Pedir plaza'),
              )
            else
              Chip(
                label: Text(tr(switch (mia) {
                  'aceptada' => 'Aceptado',
                  'rechazada' => 'No esta vez',
                  _ => 'Pedida',
                })),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _TarjetaLiga extends ConsumerWidget {
  const _TarjetaLiga({required this.liga, required this.onCambio});
  final Map<String, dynamic> liga;
  final VoidCallback onCambio;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final l = liga;
    Future<void> abrir() async {
      final cambio = await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _FichaLiga(liga: l),
      );
      if (cambio == true) {
        onCambio();
        refrescarLigas(ref);
      }
    }

    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        leading: CircleAvatar(
            backgroundColor: cs.primaryContainer,
            child: Icon(iconoDeporte(l['deporte'] as String? ?? 'futbol'), color: cs.onPrimaryContainer)),
        title: Text(l['nombre'] as String, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        subtitle: Text([
          if (l['ciudad'] != null) l['ciudad'] as String,
          plural((l['jugadores'] as num?) ?? 0, '{n} jugador', '{n} jugadores'),
          if (l['nivel'] != null) trf('Nivel {n}', {'n': tr(nivelesJuego[l['nivel']] ?? '')}),
        ].join(' · ')),
        trailing: switch (l['mi_estado']) {
          'activo' => const Chip(label: Tx('Ya estás')),
          'solicitud' => const Chip(label: Tx('Pedida')),
          _ => FilledButton(onPressed: abrir, child: const Tx('Pedir entrar')),
        },
        onTap: l['mi_estado'] == 'activo' ? null : abrir,
      ),
    );
  }
}

/// Ficha de una liga abierta y «Pedir entrar» (siempre como reserva).
class _FichaLiga extends StatelessWidget {
  const _FichaLiga({required this.liga});
  final Map<String, dynamic> liga;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final l = liga;
    final proximo = l['proximo'] == null ? null : DateTime.parse(l['proximo'] as String).toLocal();
    final estado = l['mi_estado'] as String?;
    Widget dato(String v, String e) => Expanded(
          child: Card(
            margin: const EdgeInsets.all(4),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
              child: Column(children: [
                FittedBox(child: Text(v, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
                Text(e, style: t.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
              ]),
            ),
          ),
        );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(iconoDeporte(l['deporte'] as String? ?? 'futbol'), size: 32, color: cs.primary),
          const SizedBox(width: 12),
          Expanded(child: Text(l['nombre'] as String, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800))),
          IconButton(
            tooltip: tr('Reportar esta liga'),
            icon: const Icon(Icons.flag_outlined),
            onPressed: () => reportarLiga(context, ligaId: l['id'] as String, nombre: l['nombre'] as String),
          ),
        ]),
        const SizedBox(height: 6),
        Text([if ((l['campo'] as String? ?? '').isNotEmpty) l['campo'] as String, if (l['ciudad'] != null) l['ciudad'] as String].join(' · '),
            style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 10),
        Row(children: [
          dato('${l['jugadores']}', tr('jugadores')),
          dato(tr(nivelesJuego[l['nivel']] ?? '—'), tr('nivel')),
          dato(l['precio'] == null ? '—' : euros((l['precio'] as num).toDouble()), tr('por partido')),
        ]),
        if (proximo != null) ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.event), title: Text(fechaHora(proximo)), subtitle: const Tx('Próximo partido')),
        if (l['fantasy'] == true)
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.shield_outlined), title: const Tx('Tienen Fantasy')),
        if ((l['descripcion'] as String? ?? '').isNotEmpty) Text(l['descripcion'] as String, style: t.bodyMedium),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: cs.primaryContainer.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(14)),
          child: Text(
              tr('El admin verá tu nombre, tu nivel y cuántas veces has venido cuando dijiste que ibas. Si acepta, entras como reserva.'),
              style: t.bodySmall),
        ),
        const SizedBox(height: 12),
        if (estado == 'solicitud')
          const Chip(label: Tx('Ya lo has pedido: falta que acepte el admin'))
        else
          BotonPrincipal(
            texto: 'Pedir entrar',
            onPressed: () async {
              if (await ejecutar(context, () => LigasRepo.solicitarUnirse(l['id'] as String),
                      ok: tr(l['aprobacion'] == false ? '¡Dentro! Ya estás en la liga como reserva' : 'Solicitud enviada: el administrador tiene que aceptarte')) &&
                  context.mounted) {
                Navigator.pop(context, true);
              }
            },
          ),
      ]),
    );
  }
}
