export '../../core/avatar.dart';

import 'package:flutter/material.dart';

import '../../core/avatar.dart';
import '../../core/graficas.dart';
import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';

/// Insignia "Invitado ×1,5" (rango Invitado en la liga, v0.3).
class InsigniaNoHabitual extends StatelessWidget {
  const InsigniaNoHabitual({super.key, required this.bonus, this.corta = false});
  final double bonus;
  final bool corta;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Con el multiplicador desactivado (×1) solo se indica que es invitado
    final x = bonus > 1 ? '×${bonus.toStringAsFixed(1).replaceAll('.', ',')}' : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      // Premium: dorado (tertiaryContainer + texto onTertiary)
      decoration: BoxDecoration(
        color: cs.tertiaryContainer,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: cs.tertiary.withValues(alpha: 0.5)),
      ),
      child: Text(corta ? (x.isEmpty ? tr('Inv.') : x) : '${tr('Invitado')} $x'.trim(),
          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: cs.onTertiary)),
    );
  }
}

/// Variación de precio coloreada.
/// Color de una variación de precio: verde si sube, ámbar si baja (el rojo es solo para errores), gris si no cambia.
Color colorVariacion(BuildContext context, double? v, {bool sobreBlanco = false}) {
  final oscuro = !sobreBlanco && Theme.of(context).brightness == Brightness.dark;
  if ((v ?? 0) > 0) return oscuro ? const Color(0xFF6FD98F) : const Color(0xFF1B873F);
  if ((v ?? 0) < 0) return oscuro ? const Color(0xFFF0B429) : const Color(0xFF9A6700);
  return Theme.of(context).colorScheme.outline;
}

class VariacionTexto extends StatelessWidget {
  const VariacionTexto(this.variacion, {super.key});
  final double? variacion;

  @override
  Widget build(BuildContext context) {
    final v = variacion ?? 0;
    final color = colorVariacion(context, v);
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Icon(v > 0 ? Icons.arrow_drop_up : (v < 0 ? Icons.arrow_drop_down : Icons.remove), size: 18, color: color),
      Text(variacionM(v), style: AppTheme.tabular(TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.w600))),
    ]);
  }
}

/// Estado del jugador en la convocatoria del próximo partido.
class IconoConvocatoria extends StatelessWidget {
  const IconoConvocatoria(this.estado, {super.key});
  final EstadoInscripcion? estado;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final (icono, color, tip) = switch (estado) {
      EstadoInscripcion.confirmado => (Icons.check_circle, AppColores.of(context).exito, 'Confirmado'),
      EstadoInscripcion.pendiente => (Icons.schedule, AppColores.of(context).aviso, 'Sin confirmar'),
      EstadoInscripcion.duda => (Icons.help, AppColores.of(context).aviso, 'En duda'),
      EstadoInscripcion.baja => (Icons.cancel, cs.outline, 'Baja'),
      EstadoInscripcion.espera => (Icons.hourglass_bottom, cs.outline, 'En espera'),
      null => (Icons.radio_button_unchecked, cs.outline, 'Sin apuntar'),
    };
    return Tooltip(message: tr(tip), child: Icon(icono, size: 18, color: color));
  }
}

/// Barra 0–100 de un atributo de la valoración.
class BarraAtributo extends StatelessWidget {
  const BarraAtributo({super.key, required this.etiqueta, required this.valor});
  final String etiqueta;
  final double? valor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          SizedBox(width: 96, child: Text(tr(etiqueta))),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: ((valor ?? 0) / 100).clamp(0.0, 1.0), minHeight: 10),
            ),
          ),
          SizedBox(width: 40, child: Text(valor == null ? '—' : valor!.round().toString(), textAlign: TextAlign.end)),
        ]),
      );
}

/// Evolución del precio, en azul: el valor a la izquierda y, debajo de cada cambio, el precio y la fecha.
class GraficoPrecios extends StatelessWidget {
  const GraficoPrecios({super.key, required this.puntos, this.alto = 160});
  final List<PuntoPrecio> puntos;
  final double alto;

  @override
  Widget build(BuildContext context) {
    if (puntos.length < 2) {
      return SizedBox(
        height: 60,
        child: Center(child: Text(puntos.isEmpty ? tr('Sin historial todavía') : trf('Precio inicial {a}', {'a': millones(puntos.first.precio)}))),
      );
    }
    return Grafica.linea(
      [
        for (final p in puntos)
          DatoGrafica(p.precio, texto: decimal(p.precio, 1), pie: '${p.fecha.toLocal().day}/${p.fecha.toLocal().month}'),
      ],
      alto: alto,
      eje: (v) => '${v.round()} M',
      descripcion: tr('Evolución del valor'),
    );
  }
}

/// Insignia del rol en la alineación (POR/DEF/MED/DEL).
class InsigniaRol extends StatelessWidget {
  const InsigniaRol(this.rol, {super.key});
  final RolAlineacion rol;

  @override
  Widget build(BuildContext context) {
    // Roles con la paleta de equipos (sobria) y el portero en dorado
    final colores = AppColores.of(context);
    final color = switch (rol) {
      RolAlineacion.POR => Theme.of(context).colorScheme.tertiary,
      RolAlineacion.DEF => colores.equipo1,
      RolAlineacion.MED => Theme.of(context).colorScheme.primary,
      RolAlineacion.DEL => colores.equipo2,
    };
    return Container(
      width: 34,
      padding: const EdgeInsets.symmetric(vertical: 2),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
      child: Text(rol.name,
          textAlign: TextAlign.center,
          style: TextStyle(
              color: rol == RolAlineacion.POR ? Theme.of(context).colorScheme.onTertiary : Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w700)),
    );
  }
}

/// Desglose de los puntos de un mánager en una jornada: por jugador, rol, puntos, bonus de rol,
/// multiplicador de no habitual y si era una ficha cedida.
class DesgloseManager extends StatelessWidget {
  const DesgloseManager({super.key, required this.lineas, required this.nombres});
  final List<LineaDesglose> lineas;
  final Map<String, String> nombres;

  static String fmt(double v) => v.toStringAsFixed(v % 1 == 0 ? 0 : 1).replaceAll('.', ',');

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final orden = [...lineas]
      ..sort((a, b) {
        final s = (a.suplente ?? 0).compareTo(b.suplente ?? 0);
        return s != 0 ? s : (a.rol?.index ?? 9).compareTo(b.rol?.index ?? 9);
      });
    return Column(children: [
      for (final l in orden)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            if (l.rol != null) InsigniaRol(l.rol!) else const SizedBox(width: 34),
            const SizedBox(width: 8),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(nombres[l.jugadorId] ?? '…', overflow: TextOverflow.ellipsis),
                Text(
                  [
                    if (l.suplente != null && l.entraPor == null) tr('Suplente (no hizo falta)'),
                    if (l.entraPor != null) trf('Entra por {n}', {'n': nombres[l.entraPor] ?? '…'}),
                    if (!l.jugo) tr('No jugó'),
                    if (l.jugo) '${fmt(l.puntos)} pts',
                    if (l.jugo && l.bonusRol != 0) trf('{a}{b} rol', {'a': l.bonusRol > 0 ? '+' : '', 'b': fmt(l.bonusRol)}),
                    if (l.multiplicador != 1) trf('×{a} invitado', {'a': fmt(l.multiplicador)}),
                    if (l.rareza != 1) trf('×{a} copia', {'a': fmt(l.rareza)}),
                    if (l.capitan) tr('×2 capitán'),
                    if (l.ariete) tr('+3 ariete'),
                    if (l.doble) tr('×2 jornada especial'),
                    if (l.cedido) 'cedido',
                  ].join(' · '),
                  style: t.bodySmall,
                ),
              ]),
            ),
            Text(l.cuenta ? fmt(l.total) : '—', style: t.titleSmall),
          ]),
        ),
    ]);
  }
}
