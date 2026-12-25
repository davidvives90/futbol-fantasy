import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/partidos_repo.dart';
import '../arbitro/arbitro_screen.dart';
import 'parte_widgets.dart';
import 'post_partido_tab.dart';

/// Votación abierta, vista por el admin: quién falta, su voto y un solo botón para cerrar.
/// Antes había tres («Cerrar ya», «Cerrar plazo y cruzar partes» y «Cerrar partido y calcular puntos»).
class VotacionAdmin extends ConsumerStatefulWidget {
  const VotacionAdmin({super.key, required this.partido, required this.mi});
  final Partido partido;
  final MiLiga mi;

  @override
  ConsumerState<VotacionAdmin> createState() => _VotacionAdminState();
}

class _VotacionAdminState extends ConsumerState<VotacionAdmin> {
  bool _votando = false;

  Partido get p => widget.partido;

  Future<void> _cerrar() async {
    final ok = await cerrarPartidoConResumen(context, p.id, () => PartidosRepo.cerrarPostPartido(p.id));
    if (!ok) return;
    ref.invalidate(partidosProvider(p.ligaId));
    ref.invalidate(rendimientoProvider(p.ligaId));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    if (_votando) {
      return Column(children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: TextButton.icon(
              onPressed: () => setState(() => _votando = false),
              icon: const Icon(Icons.arrow_back, size: 18),
              label: const Tx('Volver a la votación'),
            ),
          ),
        ),
        Expanded(child: PostPartidoTab(partido: p, mi: widget.mi)),
      ]);
    }
    final voto = estadoMiVoto(ref, p, widget.mi);
    final falta = voto?.puede == true && !voto!.enviado;
    final arbitro = ref.watch(arbitroPuedoProvider(p.id)).valueOrNull == true;
    const cerrar = 'Cerrar la votación y dar los puntos';
    return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
      Tx('Votación abierta', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
      if (p.votacionCierra != null)
        Text(trf('Hasta el {f}', {'f': fechaHora(p.votacionCierra!)}), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
      const SizedBox(height: 12),
      ParticipacionParte(partidoId: p.id),
      if (voto?.puede == true || arbitro)
        Card(
          margin: const EdgeInsets.only(bottom: 16),
          child: Column(children: [
            if (voto?.puede == true)
              ListTile(
                leading: Icon(falta ? Icons.how_to_vote_outlined : Icons.check_circle,
                    color: falta ? cs.primary : AppColores.of(context).exito),
                title: const Tx('Mi voto'),
                subtitle: Tx(falta ? 'Aún no has votado' : 'Enviado. Puedes cambiarlo hasta que se cierre.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => setState(() => _votando = true),
              ),
            if (arbitro)
              ListTile(
                leading: const Icon(Icons.sports),
                title: const Tx('Modo árbitro'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ArbitroScreen(partidoId: p.id))),
              ),
          ]),
        ),
      // Si aún no he votado, lo principal es votar
      if (falta) ...[
        BotonPrincipal(texto: 'Votar', icono: Icons.how_to_vote_outlined, onPressed: () => setState(() => _votando = true)),
        const SizedBox(height: 10),
        BotonSecundario(texto: cerrar, onPressed: _cerrar),
      ] else
        BotonPrincipal(texto: cerrar, onPressed: _cerrar),
      const SizedBox(height: 8),
      Text(tr('Si algo no cuadra, te lo pregunta antes de dar los puntos.'),
          textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
    ]);
  }
}
