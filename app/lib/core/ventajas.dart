import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/providers.dart';
import 'supabase.dart';

/// La app sale sin anuncios (decisión de dic 2026). Para volver a ponerlos: true aquí, `google_mobile_ads` en
/// pubspec, `anuncios_movil.dart` del historial (v0.9.136), su ID en el manifiesto y la política de privacidad.
const hayAnuncios = false;

/// Estado «sin anuncios» del usuario (0046). Lo usan los anuncios del móvil y los banners de la web.
class Publicidad {
  Publicidad._();

  /// true = este usuario no ve anuncios (código canjeado, compra o cuenta máster).
  static final sinAnuncios = ValueNotifier<bool>(false);

  /// Pantallas abiertas donde no debe haber anuncios (bienvenida, alta de liga, login, post-partido, tienda…).
  static final pantallasLimpias = ValueNotifier<int>(0);

  /// 0071: configuración remota (config_app.publicidad), editable desde el panel máster sin publicar versión.
  static final config = ValueNotifier<Map<String, dynamic>>(const {});

  /// 0071: la liga que estás viendo está marcada «sin publicidad» por el máster.
  static final ligaSinPublicidad = ValueNotifier<bool>(false);

  static Listenable get cambios => Listenable.merge([sinAnuncios, pantallasLimpias, config, ligaSinPublicidad]);

  static bool get activa => hayAnuncios && (config.value['activa'] ?? true) as bool;

  static Map<String, dynamic> get _movil => Map<String, dynamic>.from((config.value['movil'] as Map?) ?? const {});
  static Map<String, dynamic> get _web => Map<String, dynamic>.from((config.value['web'] as Map?) ?? const {});

  static bool get movilActiva => activa && (_movil['activa'] ?? true) as bool;
  static int movilNum(String k, int porDefecto) => (_movil[k] as num?)?.toInt() ?? porDefecto;
  static String? get intersticial {
    final v = (_movil['intersticial'] as String?)?.trim();
    return (v == null || v.isEmpty) ? null : v;
  }

  static bool get webActiva => activa && (_web['activa'] ?? true) as bool;
  static bool get webInferior => (_web['inferior'] ?? true) as bool;
  static bool get webLaterales => (_web['laterales'] ?? true) as bool;

  static bool get mostrar => activa && !ligaSinPublicidad.value && !sinAnuncios.value && pantallasLimpias.value == 0;
}

class Ventajas {
  const Ventajas({this.sinAnuncios = false, this.paraSiempre = false, this.hasta});
  final bool sinAnuncios, paraSiempre;
  final DateTime? hasta;

  factory Ventajas.fromMap(Map<String, dynamic> m) => Ventajas(
        sinAnuncios: (m['sin_anuncios'] ?? false) as bool,
        paraSiempre: (m['para_siempre'] ?? false) as bool,
        hasta: m['hasta'] == null ? null : DateTime.parse(m['hasta'] as String).toLocal(),
      );
}

final ventajasProvider = FutureProvider<Ventajas>((ref) async {
  if (ref.watch(uidProvider) == null) {
    Publicidad.sinAnuncios.value = false;
    return const Ventajas();
  }
  try {
    final r = await sb.rpc('mis_ventajas');
    final v = Ventajas.fromMap(Map<String, dynamic>.from(r as Map));
    Publicidad.sinAnuncios.value = v.sinAnuncios;
    return v;
  } catch (_) {
    return const Ventajas();
  }
});

/// Envuelve una pantalla en la que no se enseña publicidad mientras esté abierta.
class SinPublicidad extends StatefulWidget {
  const SinPublicidad({super.key, required this.child});
  final Widget child;

  @override
  State<SinPublicidad> createState() => _SinPublicidadState();
}

class _SinPublicidadState extends State<SinPublicidad> {
  @override
  void initState() {
    super.initState();
    // Fuera del build para no reconstruir el marco mientras se construye
    WidgetsBinding.instance.addPostFrameCallback((_) => Publicidad.pantallasLimpias.value++);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => Publicidad.pantallasLimpias.value--);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
