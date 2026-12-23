import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/deportes.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/repos/buscar_repo.dart';

/// 0106: «Disponible para jugar»: ciudad, deportes (posición y nivel), días y desde qué hora.
class DisponibleScreen extends ConsumerStatefulWidget {
  const DisponibleScreen({super.key});

  @override
  ConsumerState<DisponibleScreen> createState() => _DisponibleScreenState();
}

class _DisponibleScreenState extends ConsumerState<DisponibleScreen> {
  final _ciudad = TextEditingController();
  bool _disponible = false;
  final Set<int> _dias = {};
  TimeOfDay _desde = const TimeOfDay(hour: 19, minute: 0);
  final List<Map<String, dynamic>> _deportes = [];
  bool _cargado = false, _guardando = false;

  void _cargar(Map<String, dynamic> d) {
    _cargado = true;
    _ciudad.text = d['ciudad'] as String? ?? '';
    _disponible = d['disponible'] == true;
    final x = Map<String, dynamic>.from((d['disponibilidad'] as Map?) ?? const {});
    _dias.addAll([for (final n in (x['dias'] as List? ?? const [])) (n as num).toInt()]);
    final desde = (x['desde'] as String?)?.split(':');
    if (desde != null && desde.length == 2) {
      _desde = TimeOfDay(hour: int.tryParse(desde[0]) ?? 19, minute: int.tryParse(desde[1]) ?? 0);
    }
    _deportes.addAll([for (final e in (x['deportes'] as List? ?? const [])) Map<String, dynamic>.from(e as Map)]);
  }

  Future<void> _guardar() async {
    if (_disponible && _ciudad.text.trim().length < 2) {
      mostrarError(context, tr('Escribe tu ciudad para que te encuentren'));
      return;
    }
    setState(() => _guardando = true);
    final ok = await ejecutar(
        context,
        () => BuscarRepo.guardarDisponibilidad({
              'ciudad': _ciudad.text.trim(),
              'disponible': _disponible,
              'disponibilidad': {
                'dias': (_dias.toList()..sort()),
                'desde': '${_desde.hour.toString().padLeft(2, '0')}:${_desde.minute.toString().padLeft(2, '0')}',
                'deportes': _deportes,
              },
            }),
        ok: tr('Guardado'));
    if (!mounted) return;
    setState(() => _guardando = false);
    if (ok) {
      ref.invalidate(miDisponibilidadProvider);
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = ref.watch(miDisponibilidadProvider);
    if (!_cargado && d.hasValue) _cargar(d.value!);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final catalogo = ref.watch(deportesProvider).valueOrNull ?? const <Deporte>[];
    const letras = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

    return Scaffold(
      appBar: AppBar(title: const Tx('Disponible para jugar')),
      body: !d.hasValue
          ? const Cargando()
          : ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 120), children: [
              Card(
                margin: EdgeInsets.zero,
                child: SwitchListTile(
                  title: const Tx('Visible para ligas de mi ciudad'),
                  subtitle: const Tx('Sus admins te podrán invitar a un partido'),
                  value: _disponible,
                  onChanged: (v) => setState(() => _disponible = v),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _ciudad,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: tr('Tu ciudad'), prefixIcon: const Icon(Icons.location_city_outlined)),
              ),
              const Seccion('Deportes y nivel'),
              for (final (i, x) in _deportes.indexed)
                Builder(builder: (context) {
                  final dep = catalogo.where((c) => c.id == x['deporte']).firstOrNull;
                  final posiciones = dep == null ? const <({String id, String nombre})>[] : ReglasDeporte(dep, const {}).posiciones;
                  return Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Icon(iconoDeporte(x['deporte'] as String)),
                          const SizedBox(width: 8),
                          Expanded(child: Text(tr(dep?.nombre ?? ''), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                          IconButton(icon: const Icon(Icons.close), onPressed: () => setState(() => _deportes.removeAt(i))),
                        ]),
                        if (posiciones.isNotEmpty) ...[
                          Text(tr('Posición'), style: t.labelMedium),
                          const SizedBox(height: 4),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final p in posiciones)
                              ChoiceChip(
                                label: Text(tr(p.nombre)),
                                selected: x['posicion'] == p.id,
                                onSelected: (s) => setState(() => x['posicion'] = s ? p.id : null),
                              ),
                          ]),
                          const SizedBox(height: 8),
                        ],
                        Text(tr('Nivel'), style: t.labelMedium),
                        const SizedBox(height: 4),
                        Wrap(spacing: 6, children: [
                          for (final n in nivelesJuego.entries)
                            ChoiceChip(
                              label: Text(tr(n.value)),
                              selected: x['nivel'] == n.key,
                              onSelected: (_) => setState(() => x['nivel'] = n.key),
                            ),
                        ]),
                      ]),
                    ),
                  );
                }),
              Align(
                alignment: Alignment.centerLeft,
                child: PopupMenuButton<String>(
                  onSelected: (id) => setState(() => _deportes.add({'deporte': id, 'nivel': 'medio'})),
                  itemBuilder: (_) => [
                    for (final c in catalogo)
                      if (!_deportes.any((x) => x['deporte'] == c.id))
                        PopupMenuItem(
                            value: c.id, child: Row(children: [Icon(c.icono, size: 20), const SizedBox(width: 10), Text(tr(c.nombre))])),
                  ],
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.add, color: cs.primary),
                      const SizedBox(width: 6),
                      Text(tr('Añadir deporte'), style: t.labelLarge?.copyWith(color: cs.primary)),
                    ]),
                  ),
                ),
              ),
              const Seccion('Cuándo puedo'),
              Wrap(spacing: 6, children: [
                for (var i = 0; i < 7; i++)
                  FilterChip(
                    label: Text(tr(letras[i])),
                    showCheckmark: false,
                    selected: _dias.contains(i + 1),
                    onSelected: (s) => setState(() => s ? _dias.add(i + 1) : _dias.remove(i + 1)),
                  ),
              ]),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.schedule),
                title: const Tx('A partir de las'),
                trailing: Text(_desde.format(context), style: t.titleMedium),
                onTap: () async {
                  final h = await showTimePicker(context: context, initialTime: _desde);
                  if (h != null) setState(() => _desde = h);
                },
              ),
              const SizedBox(height: 8),
              Text(tr('Nadie ve tu teléfono ni tu dirección: solo tu nombre y tu ciudad.'),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: BotonPrincipal(texto: 'Guardar', cargando: _guardando, onPressed: _guardar),
        ),
      ),
    );
  }
}
