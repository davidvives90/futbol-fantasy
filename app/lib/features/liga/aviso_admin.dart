import 'package:flutter/material.dart';

import '../../core/compartir.dart';
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';

/// 0075: el admin escribe un aviso y lo manda a los móviles (notificación) o al grupo de WhatsApp.
/// Con [partidoId], puede elegir a quién: los convocados o los que aún no han contestado; si no, a toda la liga.
Future<void> enviarAvisoAdmin(BuildContext context, {required String ligaId, String? partidoId}) async {
  final texto = TextEditingController();
  var destino = partidoId == null ? 'liga' : 'convocados';
  final r = await showDialog<String>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Tx('Enviar un aviso'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (partidoId != null) ...[
              // Chips en vez de botones segmentados: en un diálogo estrecho los tres textos no caben en una fila
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (final (v, e) in [('convocados', 'Convocados'), ('sin_responder', 'Sin contestar'), ('liga', 'Toda la liga')])
                  ChoiceChip(label: Text(tr(e)), selected: destino == v, onSelected: (_) => set(() => destino = v)),
              ]),
              const SizedBox(height: 16),
            ],
            TextField(
              controller: texto,
              autofocus: true,
              maxLines: 4,
              minLines: 2,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: tr('Mensaje'),
                hintText: tr('Ej.: hoy se juega en la pista 2, traed peto blanco'),
              ),
            ),
            // Las dos formas de enviarlo, a todo el ancho y una debajo de otra (en la fila de botones no caben)
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.notifications_active_outlined, size: 18),
              label: const Tx('Enviar aviso al móvil'),
              onPressed: () => Navigator.pop(c, 'push'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.share, size: 18),
              label: const Tx('Compartir por WhatsApp'),
              onPressed: () => Navigator.pop(c, 'whatsapp'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
        ],
      ),
    ),
  );
  final t = texto.text.trim();
  if (r == null || !context.mounted) return;
  if (t.length < 2) {
    mostrarError(context, 'Escribe el aviso');
    return;
  }
  if (r == 'whatsapp') {
    await compartirTexto(context, '📣 $t');
    return;
  }
  await ejecutar(context, () async {
    final n = ((await sb.rpc('aviso_admin', params: {
      'p_liga': ligaId,
      'p_texto': t,
      'p_destino': destino,
      'p_partido': partidoId,
    })) as num?)?.toInt() ?? 0;
    if (context.mounted) {
      mostrarOk(context, n == 1 ? tr('Aviso enviado a 1 jugador') : trf('Avisos enviados a {n} jugadores', {'n': n}));
    }
  });
}
