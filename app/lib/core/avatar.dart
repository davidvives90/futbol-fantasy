import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'bloqueos.dart';
import 'idioma.dart';
import 'theme.dart';

/// Avatar único de la app: foto del jugador o, si no tiene, su inicial sobre un color estable
/// (siempre el mismo para la misma persona, para reconocerla de un vistazo).
/// 0092: lo que se ve en la esquina de abajo a la derecha del avatar.
enum EstadoAvatar { va, duda, noVa, lesionado }

/// [anillo] dibuja un borde (color de equipo, selección, MVP…). Esquinas (0092): arriba a la derecha el dorsal,
/// abajo a la derecha si va / duda / no va / lesionado, y abajo a la izquierda las tarjetas o la sanción.
class AvatarMiembro extends StatelessWidget {
  const AvatarMiembro(this.miembro,
      {super.key,
      this.radio = 20,
      this.anillo,
      this.dorsal = false,
      this.estado,
      this.amarillas = 0,
      this.roja = false,
      this.sancion = 0});
  final Miembro? miembro;
  final double radio;
  final Color? anillo;

  /// Muestra el dorsal (0053) arriba a la derecha, si el jugador lo tiene.
  final bool dorsal;

  /// 0092: abajo a la derecha, si va, duda, no va o está lesionado.
  final EstadoAvatar? estado;

  /// 0092: abajo a la izquierda, sus tarjetas en el partido o los partidos de sanción que le quedan.
  final int amarillas;
  final bool roja;
  final int sancion;

  static const _tonos = [
    (Color(0xFFDCEBE4), Color(0xFF0A3A2D)),
    (Color(0xFFE3E8F4), Color(0xFF1F3A66)),
    (Color(0xFFF4EAD3), Color(0xFF5A4012)),
    (Color(0xFFF3E1E1), Color(0xFF6B2323)),
    (Color(0xFFE9E3F3), Color(0xFF433068)),
    (Color(0xFFE0EEF0), Color(0xFF1C4C55)),
  ];

  static const _amarilla = Color(0xFFF9C80E);
  static const _roja = Color(0xFFD32F2F);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
      valueListenable: Bloqueos.ids, builder: (context, ids, _) => _avatar(context, ids.contains(miembro?.perfil?.id)));

  /// 0124: de quien he bloqueado no se ve la foto, solo una silueta.
  Widget _avatar(BuildContext context, bool bloqueado) {
    final url = miembro?.perfil?.avatarUrl;
    final hayFoto = !bloqueado && url != null && url.isNotEmpty;
    final nombre = miembro?.nombre ?? '?';
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final (fondo, texto) = _tonos[nombre.codeUnits.fold<int>(0, (a, b) => a + b) % _tonos.length];
    final avatar = CircleAvatar(
      radius: radio,
      backgroundColor: bloqueado ? Theme.of(context).colorScheme.surfaceContainerHighest : (oscuro ? texto : fondo),
      foregroundImage: hayFoto ? NetworkImage(url) : null,
      onForegroundImageError: hayFoto ? (_, __) {} : null,
      child: bloqueado
          ? Icon(Icons.person, size: radio * 1.2, color: Theme.of(context).colorScheme.onSurfaceVariant)
          : Text(
              miembro?.inicial ?? '?',
              style: TextStyle(
                fontSize: radio * 0.85,
                fontWeight: FontWeight.w700,
                color: oscuro ? fondo : texto,
              ),
            ),
    );
    final Widget base = anillo == null
        ? avatar
        : Container(
            padding: const EdgeInsets.all(2),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: anillo!, width: 2)),
            child: avatar,
          );
    final n = dorsal ? miembro?.perfil?.dorsal : null;
    final hayTarjetas = amarillas > 0 || roja || sancion > 0;
    if (n == null && estado == null && !hayTarjetas) return base;
    final cs = Theme.of(context).colorScheme;
    final col = AppColores.of(context);
    final mini = (radio * 0.5).clamp(9, 16).toDouble();

    Widget tarjeta(Color c, {String? texto}) => Container(
          width: mini * 0.75,
          height: mini,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: c,
            borderRadius: BorderRadius.circular(2),
            border: Border.all(color: cs.surface, width: 1),
          ),
          child: texto == null
              ? null
              : Text(texto, style: TextStyle(fontSize: mini * 0.6, fontWeight: FontWeight.w900, color: Colors.white, height: 1)),
        );

    final (IconData, Color)? simbolo = switch (estado) {
      EstadoAvatar.va => (Icons.check_circle, col.exito),
      EstadoAvatar.duda => (Icons.help, col.aviso),
      EstadoAvatar.noVa => (Icons.cancel, col.aviso),
      EstadoAvatar.lesionado => (Icons.local_hospital, col.aviso),
      null => null,
    };

    return Semantics(
      label: [
        nombre,
        if (n != null) trf('dorsal {n}', {'n': n}),
        if (estado != null)
          tr(switch (estado!) {
            EstadoAvatar.va => 'va',
            EstadoAvatar.duda => 'duda',
            EstadoAvatar.noVa => 'no va',
            EstadoAvatar.lesionado => 'lesionado',
          }),
        if (sancion > 0) trf('sancionado {n} partidos', {'n': sancion}),
      ].join(', '),
      child: Stack(clipBehavior: Clip.none, children: [
        base,
        if (n != null)
          Positioned(
            right: -4,
            top: -2,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
              decoration: BoxDecoration(
                color: cs.inverseSurface,
                borderRadius: BorderRadius.circular(6),
                border: Border.all(color: cs.surface, width: 1.5),
              ),
              child: Text('$n',
                  style: TextStyle(
                      fontSize: mini,
                      fontWeight: FontWeight.w800,
                      color: cs.onInverseSurface,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
        if (simbolo != null)
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle),
              child: Icon(simbolo.$1, size: mini + 3, color: simbolo.$2),
            ),
          ),
        if (hayTarjetas)
          Positioned(
            left: -3,
            bottom: -3,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (sancion > 0)
                tarjeta(_roja, texto: '$sancion')
              else ...[
                if (amarillas >= 1) tarjeta(_amarilla),
                if (amarillas >= 2) ...[const SizedBox(width: 1), tarjeta(_amarilla)],
                if (roja) ...[const SizedBox(width: 1), tarjeta(_roja)],
              ],
            ]),
          ),
      ]),
    );
  }
}

/// «28 años» o null.
String? textoEdad(Miembro? m) {
  final e = m?.perfil?.edad;
  return e == null ? null : trf('{a} años', {'a': e});
}

/// Fila de avatares solapados («quién va»): hasta [max] y luego «+N».
class PilaAvatares extends StatelessWidget {
  const PilaAvatares(this.miembros, {super.key, this.max = 7, this.radio = 14});
  final List<Miembro?> miembros;
  final int max;
  final double radio;

  @override
  Widget build(BuildContext context) {
    if (miembros.isEmpty) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final visibles = miembros.take(max).toList();
    final resto = miembros.length - visibles.length;
    final paso = radio * 1.45;
    final n = visibles.length + (resto > 0 ? 1 : 0);
    return SizedBox(
      height: radio * 2 + 4,
      width: paso * (n - 1) + radio * 2 + 4,
      child: Stack(children: [
        for (var i = 0; i < visibles.length; i++)
          Positioned(
            left: i * paso,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle),
              child: AvatarMiembro(visibles[i], radio: radio),
            ),
          ),
        if (resto > 0)
          Positioned(
            left: visibles.length * paso,
            child: Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(color: cs.surface, shape: BoxShape.circle),
              child: CircleAvatar(
                radius: radio,
                backgroundColor: cs.surfaceContainerHighest,
                child: Text('+$resto', style: TextStyle(fontSize: radio * 0.75, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
      ]),
    );
  }
}
