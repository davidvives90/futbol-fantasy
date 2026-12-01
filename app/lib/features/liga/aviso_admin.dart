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
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 'convocados', label: Text(tr('Convocados'))),
                  ButtonSegment(value: 'sin_responder', label: Text(tr('Sin contestar'))),
                  ButtonSegment(value: 'liga', label: Text(tr('Toda la liga'))),
                ],
                selected: {destino},
                onSelectionChanged: (v) => set(() => destino = v.first),
              ),
              const SizedBox(height: 12),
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
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c), child: const Tx('Cancelar')),
          OutlinedButton.icon(
            icon: const Icon(Icons.share, size: 18),
            label: const Tx('WhatsApp'),
            onPressed: () => Navigator.pop(c, 'whatsapp'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.notifications_active_outlined, size: 18),
            label: const Tx('Enviar aviso'),
            onPressed: () => Navigator.pop(c, 'push'),
          ),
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
