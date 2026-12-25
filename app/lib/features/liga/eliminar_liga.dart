import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/exportar.dart';
import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../data/models.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';

/// 0086: eliminar la liga. Se ve lo que se pierde y hay que escribir su nombre exacto.
class EliminarLigaScreen extends ConsumerStatefulWidget {
  const EliminarLigaScreen({super.key, required this.liga});
  final Liga liga;

  @override
  ConsumerState<EliminarLigaScreen> createState() => _EliminarLigaScreenState();
}

class _EliminarLigaScreenState extends ConsumerState<EliminarLigaScreen> {
  final _nombre = TextEditingController();
  late final Future<Map<String, dynamic>> _resumen = LigasRepo.resumenEliminar(widget.liga.id);
  bool _enviando = false;

  bool get _coincide => _nombre.text.trim().toLowerCase() == widget.liga.nombre.trim().toLowerCase();

  @override
  void dispose() {
    _nombre.dispose();
    super.dispose();
  }

  Future<void> _eliminar() async {
    setState(() => _enviando = true);
    final ok = await ejecutar(context, () => LigasRepo.eliminar(widget.liga.id, _nombre.text),
        ok: trf('Liga «{l}» eliminada', {'l': widget.liga.nombre}));
    if (!mounted) return;
    if (!ok) {
      setState(() => _enviando = false);
      return;
    }
    await ref.read(ligaActivaIdProvider.notifier).elegir(null);
    refrescarLigas(ref);
    if (mounted) context.go('/partidos');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Eliminar la liga')),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _resumen,
        builder: (context, snap) {
          if (snap.hasError) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('${snap.error}')));
          if (!snap.hasData) return const Center(child: CircularProgressIndicator());
          final r = snap.data!;
          final pendiente = (r['pendiente'] as num? ?? 0).toDouble();
          final perdidas = <String>[
            trf('{n} jugadores dejarán de verla', {'n': '${r['jugadores']}'}),
            trf('{n} partidos, con resultados, votos y estadísticas', {'n': '${r['partidos']}'}),
            trf('La caja: {n} pagos y cobros apuntados', {'n': '${r['movimientos']}'}),
            if (r['fantasy'] == true) tr('El Fantasy: plantillas, dinero, porras y apuestas'),
          ];
          return ListView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 32), children: [
            Icon(Icons.warning_amber_rounded, size: 48, color: AppColores.of(context).aviso),
            const SizedBox(height: 8),
            Text(trf('Vas a eliminar «{l}»', {'l': widget.liga.nombre}),
                textAlign: TextAlign.center, style: tt.titleLarge),
            const SizedBox(height: 4),
            Tx('Se borra para todos y no se puede deshacer.',
                textAlign: TextAlign.center, style: tt.bodyLarge?.copyWith(color: AppColores.of(context).aviso, fontWeight: FontWeight.w600)),
            const SizedBox(height: 20),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(children: [
                  for (final p in perdidas)
                    ListTile(dense: true, leading: Icon(Icons.close, color: AppColores.of(context).aviso), title: Text(p)),
                ]),
              ),
            ),
            if (pendiente > 0) ...[
              const SizedBox(height: 8),
              Card(
                color: AppColores.of(context).avisoClaro,
                child: ListTile(
                  leading: Icon(Icons.euro, color: cs.onSurface),
                  title: Text(trf('Quedan {x} por cobrar o devolver', {'x': euros(pendiente)}),
                      style: TextStyle(color: cs.onSurface, fontWeight: FontWeight.w600)),
                  subtitle: Tx('Al eliminarla se pierde quién debe qué.', style: TextStyle(color: cs.onSurface)),
                ),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_outlined),
              label: const Tx('Antes, descargar los datos en Excel'),
              onPressed: () => exportarLigaExcel(context, widget.liga),
            ),
            const SizedBox(height: 8),
            Tx('¿Solo quieres dejar de llevarla? Nombra a otro administrador y sal de la liga: así sigue para los demás.',
                style: tt.bodySmall),
            const SizedBox(height: 24),
            Text(trf('Para confirmar, escribe el nombre de la liga: {l}', {'l': widget.liga.nombre}), style: tt.titleSmall),
            const SizedBox(height: 8),
            TextField(
              controller: _nombre,
              enabled: !_enviando,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(border: const OutlineInputBorder(), hintText: widget.liga.nombre),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              style: AppButtons.peligroRelleno(context),
              icon: _enviando
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.delete_forever),
              label: const Tx('Eliminar la liga para siempre'),
              onPressed: _coincide && !_enviando ? _eliminar : null,
            ),
          ]);
        },
      ),
    );
  }
}
