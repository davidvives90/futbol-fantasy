import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/avatar.dart';
import '../../core/equipaciones.dart';
import '../../core/idioma.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';

/// 0128: tras el partido y hasta cerrarlo, el administrador corrige quién jugó y en qué equipo.
Future<void> abrirCorregirJugadores(BuildContext context, Partido partido, MiLiga mi) => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EquipacionesScope(
          equipaciones: mi.liga.equipaciones,
          child: CorregirJugadoresScreen(partido: partido, mi: mi),
        ),
      ),
    );

class CorregirJugadoresScreen extends ConsumerStatefulWidget {
  const CorregirJugadoresScreen({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  ConsumerState<CorregirJugadoresScreen> createState() => _CorregirJugadoresScreenState();
}

class _CorregirJugadoresScreenState extends ConsumerState<CorregirJugadoresScreen> {
  /// Miembro → equipo. Quien no está en el mapa no jugó.
  Map<String, int>? _equipos;
  Map<String, int> _antes = const {};
  bool _guardando = false;

  bool get _cambiado {
    final e = _equipos;
    return e != null && (e.length != _antes.length || e.entries.any((x) => _antes[x.key] != x.value));
  }

  Future<void> _guardar() async {
    setState(() => _guardando = true);
    final bien = await ejecutar(context, () => PartidosRepo.corregirConvocatoria(widget.partido.id, _equipos!),
        ok: 'Corregido');
    if (!mounted) return;
    setState(() => _guardando = false);
    if (bien) {
      ref.invalidate(convocatoriaProvider(widget.partido.id));
      Navigator.of(context).pop();
    }
  }

  Widget _fila(Miembro m, int? equipo) => ListTile(
        leading: AvatarMiembro(m, radio: 18),
        title: Text(m.nombre),
        trailing: PopupMenuButton<int>(
          tooltip: tr('Cambiar'),
          onSelected: (v) => setState(() => v == 0 ? _equipos!.remove(m.id) : _equipos![m.id] = v),
          itemBuilder: (_) => [
            for (var n = 1; n <= widget.partido.numEquipos; n++)
              PopupMenuItem(
                value: n,
                child: Row(children: [PuntoEquipo(n), const SizedBox(width: 10), Text(nombreEquipo(context, n))]),
              ),
            if (equipo != null) const PopupMenuItem(value: 0, child: Tx('No jugó')),
          ],
          child: Container(
            constraints: const BoxConstraints(minHeight: 40),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (equipo != null) ...[PuntoEquipo(equipo), const SizedBox(width: 8)],
              Text(equipo == null ? tr('No jugó') : nombreEquipo(context, equipo)),
              const Icon(Icons.arrow_drop_down),
            ]),
          ),
        ),
      );

  Widget _titulo(String texto) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(texto, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
      );

  @override
  Widget build(BuildContext context) {
    final conv = ref.watch(convocatoriaProvider(widget.partido.id)).valueOrNull;
    final miembros = ref.watch(miembrosProvider(widget.mi.liga.id)).valueOrNull;
    if (_equipos == null && conv != null) {
      _antes = {for (final i in conv) if (i.estado == EstadoInscripcion.confirmado) i.miembroId: i.equipo ?? 1};
      _equipos = {..._antes};
    }
    final eq = _equipos;
    final gente = [
      for (final m in miembros ?? const <Miembro>[])
        if ((eq?.containsKey(m.id) ?? false) ||
            (!m.espectador && (m.estado == EstadoMiembro.activo || m.estado == EstadoMiembro.pendiente_registro)))
          m
    ]..sort((a, b) => compararNombres(a.nombre, b.nombre));

    return Scaffold(
      appBar: AppBar(title: const Tx('Corregir quién jugó')),
      bottomNavigationBar: BarraGuardar(onGuardar: _cambiado ? _guardar : null, guardando: _guardando),
      body: eq == null || miembros == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Tx('Toca el equipo de un jugador para cambiarlo. Al guardar se rehacen los cobros del partido y se quitan los votos de quien no jugó.'),
              ),
              for (var n = 1; n <= widget.partido.numEquipos; n++) ...[
                _titulo('${nombreEquipo(context, n)} · ${eq.values.where((v) => v == n).length}'),
                for (final m in gente)
                  if (eq[m.id] == n) _fila(m, n),
              ],
              _titulo(tr('No jugaron')),
              for (final m in gente)
                if (!eq.containsKey(m.id)) _fila(m, null),
            ]),
    );
  }
}
