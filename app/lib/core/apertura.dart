import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'idioma.dart';
import 'supabase.dart';
import 'utils.dart';

/// 0098: con la apertura aleatoria, la convocatoria se abre en un momento al azar de las 3 horas siguientes
/// al partido anterior. La app no sabe la hora exacta: recibe el final de la ventana y, dentro de ella,
/// pregunta al servidor si ya está abierta (cada 2 minutos mientras se está mirando).
const ventanaApertura = Duration(hours: 3);

final convocatoriaAbiertaProvider = FutureProvider.autoDispose.family<bool, String>((ref, partidoId) async {
  final t = Timer(const Duration(minutes: 2), ref.invalidateSelf);
  ref.onDispose(t.cancel);
  final r = await sb.rpc('convocatoria_abierta', params: {'p_partido': partidoId});
  return (r as bool?) ?? true;
});

/// ¿Estamos ya dentro de la ventana de apertura? ([fin] = final de la ventana)
bool enVentanaApertura(DateTime fin) => !DateTime.now().isBefore(fin.subtract(ventanaApertura));

/// La apertura que cuenta: null si ya me puedo apuntar.
DateTime? aperturaEfectiva(WidgetRef ref, String partidoId, DateTime? abre, bool aleatoria) {
  if (abre == null || !abre.isAfter(DateTime.now())) return null;
  if (!aleatoria || !enVentanaApertura(abre)) return abre;
  final abierta = ref.watch(convocatoriaAbiertaProvider(partidoId)).valueOrNull ?? false;
  return abierta ? null : abre;
}

/// Texto de cuándo se abre: con aleatoria, sin hora exacta.
String textoApertura(DateTime abre, bool aleatoria) {
  if (!aleatoria) return trf('Podrás apuntarte el {f}', {'f': fechaHora(abre)});
  return enVentanaApertura(abre)
      ? tr('La convocatoria se abrirá en las próximas 3 horas. Te avisamos al momento.')
      : tr('Se abrirá en las 3 horas siguientes al partido anterior. Te avisamos al momento.');
}
