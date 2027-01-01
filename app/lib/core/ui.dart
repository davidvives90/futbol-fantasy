import 'package:flutter/material.dart';
import 'analitica.dart';

import 'idioma.dart';

/// Piezas comunes para que todas las pantallas se vean y se comporten igual:
/// - Títulos de sección: [Seccion].
/// - Filas de menú: [Opcion] (icono en cuadradito de color, título, explicación y flecha).
/// - Botones: [BotonPrincipal] (relleno, ancho completo) y [BotonSecundario] (con borde).
/// - Pantallas de ajustes con cambios: [BarraGuardar] abajo, siempre en el mismo sitio.
///   Regla: si un cambio se aplica al momento (interruptor), NO hay botón Guardar;
///   si la pantalla es un formulario, el botón «Guardar» va siempre abajo con [BarraGuardar].

/// Título de sección en mayúsculas pequeñas.
class Seccion extends StatelessWidget {
  const Seccion(this.texto, {super.key, this.ayuda});
  final String texto;
  final Widget? ayuda;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 6),
      child: Row(children: [
        Expanded(
          child: Text(tr(texto).toUpperCase(),
              style: t.labelMedium?.copyWith(letterSpacing: 1, color: cs.onSurfaceVariant, fontWeight: FontWeight.w700)),
        ),
        if (ayuda != null) ayuda!,
      ]),
    );
  }
}

/// Cuadradito con el icono (mismo tamaño y forma en toda la app).
class IconoCuadro extends StatelessWidget {
  const IconoCuadro(this.icono, {super.key, this.color, this.tamano = 40});
  final IconData icono;
  final Color? color;
  final double tamano;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = color ?? cs.primary;
    return Container(
      width: tamano,
      height: tamano,
      decoration: BoxDecoration(color: c.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(tamano * 0.28)),
      child: Icon(icono, color: c, size: tamano * 0.55),
    );
  }
}

/// Fila de menú estándar.
class Opcion extends StatelessWidget {
  const Opcion({
    super.key,
    required this.icono,
    required this.titulo,
    this.texto,
    this.onTap,
    this.color,
    this.trailing,
  });
  final IconData icono;
  final String titulo;
  final String? texto;
  final VoidCallback? onTap;
  final Color? color;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: IconoCuadro(icono, color: color),
        title: Text(tr(titulo)),
        subtitle: texto == null ? null : Text(tr(texto!)),
        trailing: trailing ?? (onTap == null ? null : const Icon(Icons.chevron_right)),
        onTap: onTap,
      );
}

/// Botón principal: relleno y a todo el ancho.
class BotonPrincipal extends StatelessWidget {
  const BotonPrincipal({super.key, required this.texto, required this.onPressed, this.icono, this.cargando = false});
  final String texto;
  final IconData? icono;
  final VoidCallback? onPressed;
  final bool cargando;

  @override
  Widget build(BuildContext context) {
    final hijo = cargando
        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
        : Text(tr(texto));
    final estilo = FilledButton.styleFrom(minimumSize: const Size.fromHeight(48));
    final boton = icono == null || cargando
        ? FilledButton(onPressed: cargando ? null : onPressed, style: estilo, child: hijo)
        : FilledButton.icon(onPressed: onPressed, style: estilo, icon: Icon(icono), label: hijo);
    // 0130: en pantallas anchas no ocupa todo el ancho
    if (MediaQuery.sizeOf(context).width < 600) return boton;
    return Center(heightFactor: 1, child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 420), child: boton));
  }
}

/// 0130: un botón de lado a lado en el móvil que, en pantallas anchas, se queda en un tamaño normal y centrado.
class BotonAncho extends StatelessWidget {
  const BotonAncho({super.key, required this.child, this.alto});
  final Widget child;
  final double? alto;

  @override
  Widget build(BuildContext context) => Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width < 600 ? double.infinity : 420),
          child: SizedBox(width: double.infinity, height: alto, child: child),
        ),
      );
}

/// Botón secundario con borde.
class BotonSecundario extends StatelessWidget {
  const BotonSecundario({super.key, required this.texto, required this.onPressed, this.icono});
  final String texto;
  final IconData? icono;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => icono == null
      ? OutlinedButton(onPressed: onPressed, child: Text(tr(texto)))
      : OutlinedButton.icon(onPressed: onPressed, icon: Icon(icono, size: 18), label: Text(tr(texto)));
}

/// Barra fija abajo con el botón «Guardar» (Scaffold.bottomNavigationBar). Igual en todas las pantallas de ajustes.
class BarraGuardar extends StatelessWidget {
  const BarraGuardar({super.key, required this.onGuardar, this.guardando = false, this.texto = 'Guardar'});
  final VoidCallback? onGuardar;
  final bool guardando;
  final String texto;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: BotonPrincipal(
            texto: guardando ? 'Guardando…' : texto,
            icono: Icons.check,
            cargando: guardando,
            onPressed: onGuardar,
          ),
        ),
      );
}

/// Barra fija abajo con dos o tres acciones. En pantallas anchas, centrada y sin estirar los botones.
class BarraInferior extends StatelessWidget {
  const BarraInferior({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 460), child: Row(children: children)),
            ),
          ),
        ),
      );
}

/// 3: punto único de gestión para el administrador en cada pantalla (el jugador no lo ve).
class BotonGestionar extends StatelessWidget {
  const BotonGestionar({super.key, required this.onPressed, this.pendientes = 0});
  final VoidCallback onPressed;

  /// Cosas que esperan al admin (solicitudes, avisos de pago…): punto con número.
  final int pendientes;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Badge(
          isLabelVisible: pendientes > 0,
          label: Text('$pendientes'),
          child: FilledButton.tonalIcon(
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              visualDensity: VisualDensity.compact,
            ),
            onPressed: () {
              Analitica.evento('gestionar_abrir');
              onPressed();
            },
            icon: const Icon(Icons.tune, size: 18),
            label: Text(tr('Gestionar')),
          ),
        ),
      );
}

/// 10 y 12: la cifra protagonista de una tarjeta («8/10», «-5 €», «3.º»). Cuando cambia, el número
/// nuevo entra con un pequeño salto, así se nota que algo ha pasado.
class CifraAnimada extends StatelessWidget {
  const CifraAnimada(this.texto, {super.key, this.style});
  final String texto;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => AnimatedSwitcher(
        duration: const Duration(milliseconds: 280),
        switchInCurve: Curves.easeOutBack,
        transitionBuilder: (child, anim) => FadeTransition(
          opacity: anim,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.35), end: Offset.zero).animate(anim),
            child: child,
          ),
        ),
        child: Text(texto, key: ValueKey(texto), style: style),
      );
}

/// Explicaciones largas, a un toque: en vez de un párrafo en la pantalla, un «?» que abre la explicación.
Future<void> mostrarAyuda(BuildContext context, String texto, {String? titulo}) => showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (c) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.help_outline, color: Theme.of(c).colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(tr(titulo ?? 'Cómo funciona'), style: Theme.of(c).textTheme.titleMedium)),
            ]),
            const SizedBox(height: 12),
            Text(tr(texto), style: Theme.of(c).textTheme.bodyLarge),
          ]),
        ),
      ),
    );

/// Icono «?» que abre una explicación.
class IconoAyuda extends StatelessWidget {
  const IconoAyuda(this.texto, {super.key, this.titulo, this.tamano = 20});
  final String texto;
  final String? titulo;
  final double tamano;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('Ayuda'),
        visualDensity: VisualDensity.compact,
        icon: Icon(Icons.help_outline, size: tamano, color: Theme.of(context).colorScheme.onSurfaceVariant),
        onPressed: () => mostrarAyuda(context, texto, titulo: titulo),
      );
}

/// Línea discreta «? Cómo funciona» en lugar de un párrafo de explicación.
class AyudaTexto extends StatelessWidget {
  const AyudaTexto(this.texto, {super.key, this.titulo, this.etiqueta = 'Cómo funciona'});
  final String texto;
  final String? titulo;
  final String etiqueta;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 4), visualDensity: VisualDensity.compact),
          icon: const Icon(Icons.help_outline, size: 18),
          label: Text(tr(etiqueta)),
          onPressed: () => mostrarAyuda(context, texto, titulo: titulo ?? etiqueta),
        ),
      );
}

/// Título de sección con un único «?» que explica toda la sección (una ayuda por sección, no una por línea).
/// [opciones]: (nombre, explicación) de cada opción de la sección, que se muestran juntas en la ayuda.
class TituloSeccion extends StatelessWidget {
  const TituloSeccion(this.titulo, {super.key, this.ayuda, this.opciones = const [], this.style});
  final String titulo;
  final String? ayuda;
  final List<(String, String)> opciones;
  final TextStyle? style;

  void _abrir(BuildContext context) => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (c) {
          final t = Theme.of(c).textTheme;
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(c).size.height * 0.8),
              child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
                Row(children: [
                  Icon(Icons.help_outline, color: Theme.of(c).colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr(titulo), style: t.titleMedium)),
                ]),
                if (ayuda != null) ...[
                  const SizedBox(height: 12),
                  Text(tr(ayuda!), style: t.bodyLarge),
                ],
                for (final (nombre, texto) in opciones) ...[
                  const SizedBox(height: 14),
                  Text(tr(nombre), style: t.titleSmall),
                  const SizedBox(height: 2),
                  Text(tr(texto), style: t.bodyMedium),
                ],
              ]),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(child: Text(tr(titulo), style: style ?? Theme.of(context).textTheme.titleMedium)),
        if (ayuda != null || opciones.isNotEmpty)
          IconButton(
            tooltip: tr('Ayuda'),
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.help_outline, size: 20, color: Theme.of(context).colorScheme.onSurfaceVariant),
            onPressed: () => _abrir(context),
          ),
      ]);
}

/// Rediseño: ajustes agrupados. Cada [Seccion] y las filas que la siguen (hasta la próxima sección)
/// van juntas en una tarjeta. Lo que ya es una tarjeta o un bloque con su propio margen se queda igual.
List<Widget> agruparEnTarjetas(List<Widget> hijos) {
  final r = <Widget>[];
  List<Widget>? grupo;
  void cerrar() {
    final g = grupo;
    if (g != null && g.isNotEmpty) {
      r.add(Card(
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 4),
        clipBehavior: Clip.antiAlias,
        child: Column(children: g),
      ));
    }
    grupo = null;
  }

  for (final h in hijos) {
    if (h is Seccion) {
      cerrar();
      r.add(h);
      grupo = [];
    } else if (grupo != null && h is! Card && h is! Padding && h is! Center) {
      grupo!.add(h);
    } else {
      cerrar();
      r.add(h);
    }
  }
  cerrar();
  return r;
}
