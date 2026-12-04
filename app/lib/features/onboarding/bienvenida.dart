import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/guia_tactil.dart';
import '../../core/guias.dart';
import '../../core/ventajas.dart';

const claveBienvenida = 'bienvenida_vista';

/// 0095: primer uso en este móvil → se activa la guía táctil (antes: 3 tarjetas de bienvenida).
/// Los móviles que ya usaban la app no la ven sola; la tienen en «Ver la guía de primeros pasos».
void mostrarBienvenidaSiToca(BuildContext context, SharedPreferences prefs, {bool fantasy = true}) {
  if (prefs.getBool(claveBienvenida) ?? false) return;
  prefs.setBool(claveBienvenida, true);
  GuiaTactil.marcarMovilNuevo(prefs);
}

/// Primer uso: 3 tarjetas; cada una con «Saber más» (su guía completa) y compartible como imagen (0060).
class Bienvenida extends StatelessWidget {
  const Bienvenida({super.key, this.fantasy = true});
  final bool fantasy;

  @override
  Widget build(BuildContext context) => VisorGuia(guia: guiaBienvenida(fantasy: fantasy));
}
