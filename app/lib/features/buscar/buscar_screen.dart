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

/// 0106: buscar partidos de tu ciudad que necesitan gente y ligas abiertas.
/// Quien entra desde aquí entra siempre como reserva.
class BuscarScreen extends ConsumerStatefulWidget {
  const BuscarScreen({super.key});

  @override
  ConsumerState<BuscarScreen> createState() => _BuscarScreenState();
}

class _BuscarScreenState extends ConsumerState<BuscarScreen> {
  final _ciudad = TextEditingController();
  String? _deporte;
  bool _ligas = false;
  bool _cargando = false;
  bool _ciudadCargada = false;
  String? _error;
  ({List<Map<String, dynamic>> partidos, List<Map<String, dynamic>> ligas})? _res;

  Future<void> _buscar() async {
    final c = _ciudad.text.trim();
    if (c.length < 2) return;
    setState(() {
      _cargando = true;
      _error = null;
    });
    try {
      final r = await BuscarRepo.buscar(c, deporte: _deporte);
      // Guardamos la ciudad para la próxima vez
      BuscarRepo.guardarDisponibilidad({'ciudad': c}).ignore();
      if (mounted) setState(() => _res = r);
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    } finally {
      if (mounted) setState(() => _cargando = false);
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
        _ciudad.text = c;
        WidgetsBinding.instance.addPostFrameCallback((_) => _buscar());
      }
    }
    final deportes = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
    final lista = _res == null ? null : (_ligas ? _res!.ligas : _res!.partidos);

    return Scaffold(
      appBar: AppBar(title: const Tx('Buscar partido')),
      body: RefreshIndicator(
        onRefresh: _buscar,
        child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 48), children: [
          TextField(
            controller: _ciudad,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.search,
            onSubmitted: (_) => _buscar(),
            decoration: InputDecoration(
              labelText: tr('Tu ciudad'),
              hintText: tr('Ej.: Barcelona'),
              prefixIcon: const Icon(Icons.location_city_outlined),
              suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _buscar),
            ),
          ),
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              ChoiceChip(label: Text(tr('Partidos')), selected: !_ligas, onSelected: (_) => setState(() => _ligas = false)),
              const SizedBox(width: 8),
              ChoiceChip(label: Text(tr('Ligas abiertas')), selected: _ligas, onSelected: (_) => setState(() => _ligas = true)),
              const SizedBox(width: 16),
              DropdownButton<String?>(
                value: _deporte,
                hint: Text(tr('Todos los deportes')),
                underline: const SizedBox.shrink(),
                items: [
                  DropdownMenuItem<String?>(value: null, child: Text(tr('Todos los deportes'))),
                  for (final d in deportes)
                    DropdownMenuItem<String?>(
                        value: d.id, child: Row(children: [Icon(d.icono, size: 18), const SizedBox(width: 8), Text(tr(d.nombre))])),
                ],
                onChanged: (v) {
                  setState(() => _deporte = v);
                  _buscar();
                },
              ),
            ]),
          ),
          const SizedBox(height: 8),
          if (_cargando) const Padding(padding: EdgeInsets.all(32), child: Cargando()),
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!, textAlign: TextAlign.center)),
          if (!_cargando && _res == null && _error == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
              child: Column(children: [
                Icon(Icons.travel_explore, size: 56, color: cs.primary),
                const SizedBox(height: 12),
                Text(tr('Escribe tu ciudad para ver partidos que necesitan gente y ligas abiertas.'),
                    textAlign: TextAlign.center, style: t.bodyLarge),
              ]),
            ),
          if (!_cargando && lista != null && lista.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 32, 16, 0),
              child: Text(
                  tr(_ligas
                      ? 'No hay ligas abiertas en esta ciudad. Prueba con otra o crea la tuya.'
                      : 'Ahora mismo ningún partido de esta ciudad busca jugadores. Activa «Disponible para jugar» y los admins de ligas cerca te podrán invitar.'),
                  textAlign: TextAlign.center,
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ),
          if (!_cargando && lista != null)
            for (final x in lista) _ligas ? _TarjetaLiga(liga: x, onCambio: _buscar) : _TarjetaPartido(partido: x, onCambio: _buscar),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.event_available_outlined),
              title: const Tx('Disponible para jugar'),
              subtitle: const Tx('Tus deportes, días y hora'),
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
      child: Text(texto, style: Theme.of(context).textTheme.labelMedium),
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
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        leading: CircleAvatar(
            backgroundColor: cs.primaryContainer,
            child: Icon(iconoDeporte(l['deporte'] as String? ?? 'futbol'), color: cs.onPrimaryContainer)),
        title: Text(l['nombre'] as String, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
        subtitle: Text([
          trf('{n} jugadores', {'n': l['jugadores']}),
          if (l['nivel'] != null) trf('Nivel {n}', {'n': tr(nivelesJuego[l['nivel']] ?? '')}),
          if ((l['campo'] as String? ?? '').isNotEmpty) l['campo'] as String,
        ].join(' · ')),
        trailing: const Icon(Icons.chevron_right),
        onTap: () async {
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
        },
      ),
    );
  }
}

/// Ficha de una liga abierta y «Pedir unirme» (siempre como reserva).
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
            texto: 'Pedir unirme',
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
