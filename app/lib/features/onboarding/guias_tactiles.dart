import 'package:flutter/material.dart';

import '../../core/guia_tactil.dart';
import '../../core/idioma.dart';

/// Los recorridos de la guía táctil (0095). Textos cortos: una idea por paso.

List<PasoGuia> pasosInicio(BuildContext context) => [
      const PasoGuia(null, 'Te enseñamos lo básico en un minuto. Toca «Siguiente» para avanzar.', titulo: '¡Bienvenido!'),
      const PasoGuia('inicio.calendario', 'Tus próximos días. Cada marca es un partido de alguna de tus ligas.'),
      const PasoGuia('inicio.tarjeta', 'Tu próximo partido: día, hora y cuántos vais. Tócalo para ver la convocatoria.'),
      const PasoGuia('inicio.voy', 'Con un toque dices si vas: Voy, Duda o No voy. Responde siempre: así el admin sabe con quién cuenta.'),
      const PasoGuia('nav.Fantasy', 'Fantasy: ficha jugadores de tu liga y compite como mánager.'),
      const PasoGuia('nav.Liga', 'Liga: clasificación, caja, reglamento y tu perfil.'),
      const PasoGuia('app.avisos', 'Aquí te llegan los avisos: convocatorias, equipos y pagos.'),
      PasoGuia(null, 'Vamos a un partido de prueba para que marques «Voy» sin miedo: no cuenta para nada.',
          titulo: 'Pruébalo tú',
          boton: 'Probar',
          alPulsar: () => Navigator.of(context, rootNavigator: true)
              .push(MaterialPageRoute(builder: (_) => const PartidoPruebaScreen()))),
    ];

List<PasoGuia> pasosLiga() => const [
      PasoGuia('liga.datos', 'Tu liga: dónde se juega, cuántos sois y cuánto cuesta. Toca el campo para ver cómo llegar.'),
      PasoGuia('liga.clasificacion', 'La clasificación: puntos, goles y récords de todos.'),
      PasoGuia('liga.caja', 'La caja: si estás al día o lo que debes. El admin lleva las cuentas.'),
      PasoGuia('liga.reglamento', 'Las reglas que habéis acordado en la liga.'),
      PasoGuia('liga.asistencia', 'Si te lesionas o vas a faltar una temporada, avísalo aquí.'),
      PasoGuia('liga.perfil', 'Tu perfil: foto, posición, estadísticas y qué avisos quieres recibir.'),
    ];

List<PasoGuia> pasosFantasy() => const [
      PasoGuia(null, 'Eres mánager: fichas jugadores de tu liga y ganas puntos con lo que hacen en los partidos de verdad.',
          titulo: 'Fantasy'),
      PasoGuia('fantasy.equipo', 'Tu equipo: alinea a tus jugadores antes de cada jornada.'),
      PasoGuia('fantasy.mercado', 'El mercado: ficha jugadores, puja en las subastas y vende los que no quieras.'),
      PasoGuia('fantasy.actividad', 'Lo que se mueve en la liga: fichajes, ventas y ofertas.'),
      PasoGuia('fantasy.clasificacion', 'La clasificación de mánagers, general o por jornada.'),
    ];

/// Partido de mentira para practicar: nada de lo que se toca aquí sale del móvil.
class PartidoPruebaScreen extends StatefulWidget {
  const PartidoPruebaScreen({super.key});

  @override
  State<PartidoPruebaScreen> createState() => _PartidoPruebaScreenState();
}

enum _Estado { voy, duda, noVoy }

class _PartidoPruebaScreenState extends State<PartidoPruebaScreen> {
  _Estado? _estado;
  static const _otros = ['Marc', 'Laura', 'Pau', 'Núria', 'Jordi', 'Sergi'];
  static const _plazas = 10;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future.delayed(const Duration(milliseconds: 450), () {
        if (!mounted) return;
        GuiaTactil.mostrar(context, nombre: 'prueba', [
          const PasoGuia(null, 'Es un partido de mentira: lo que toques aquí no cuenta.', titulo: 'Partido de prueba'),
          const PasoGuia('prueba.voy', 'Marca VOY para apuntarte.', accion: true),
          const PasoGuia('prueba.lista', 'Ya estás en la lista. Aquí ves quién viene y cuántas plazas quedan. Si se llena, entras en la lista de espera.'),
          const PasoGuia('prueba.equipos', 'Cuando el admin haga los equipos, aquí verás en cuál juegas.'),
          const PasoGuia('prueba.votar', 'Después del partido, pon el resultado y vota al mejor. Eso da puntos en la clasificación.'),
          const PasoGuia('prueba.pago', 'Y aquí, lo que te toca pagar por partido.'),
          PasoGuia(null, 'Ya sabes lo básico. Vuelve al inicio y apúntate a tu partido de verdad.',
              titulo: '¡Ya está!', boton: 'Ir al inicio', alPulsar: () {
            if (mounted) Navigator.of(context).maybePop();
          }),
        ]);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final t = Theme.of(context).textTheme;
    final voy = _estado == _Estado.voy;
    final lista = [if (voy) tr('Tú'), ..._otros];
    final blancos = [if (voy) tr('Tú'), 'Marc', 'Pau', 'Jordi'];
    const negros = ['Laura', 'Núria', 'Sergi'];

    Widget boton(_Estado e, String texto, IconData icono, Color color) {
      final sel = _estado == e;
      return Expanded(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: sel
              ? FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: color, padding: EdgeInsets.zero),
                  onPressed: () => setState(() => _estado = e),
                  icon: Icon(icono, size: 18),
                  label: Text(tr(texto)))
              : OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                  onPressed: () => setState(() => _estado = e),
                  icon: Icon(icono, size: 18, color: color),
                  label: Text(tr(texto))),
        ),
      );
    }

    Widget seccion(String texto) => Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
          child: Text(tr(texto), style: t.titleMedium),
        );

    Widget persona(String n, {bool yo = false}) => ListTile(
          dense: true,
          leading: CircleAvatar(
            radius: 16,
            backgroundColor: yo ? cs.primary : cs.secondaryContainer,
            child: Text(n.characters.first, style: TextStyle(color: yo ? cs.onPrimary : cs.onSecondaryContainer)),
          ),
          title: Text(n, style: yo ? const TextStyle(fontWeight: FontWeight.w700) : null),
          trailing: Icon(Icons.check_circle, color: Colors.green.shade600, size: 20),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Partido de prueba'))),
      body: ListView(padding: const EdgeInsets.only(bottom: 40), children: [
        Card(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          color: cs.tertiaryContainer,
          child: ListTile(
            leading: Icon(Icons.science_outlined, color: cs.onTertiaryContainer),
            title: Text(tr('Partido de prueba: nada de lo que toques aquí cuenta.'),
                style: TextStyle(color: cs.onTertiaryContainer)),
          ),
        ),
        Card(
          margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr('Lunes · 21:00'), style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(tr('Campo de prueba'), style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              Text(trf('{n}/{p} plazas', {'n': lista.length, 'p': _plazas}), style: t.titleMedium?.copyWith(color: cs.primary)),
              const SizedBox(height: 12),
              GuiaObjetivo(
                id: 'prueba.voy',
                child: Row(children: [
                  boton(_Estado.voy, 'Voy', Icons.check, Colors.green.shade600),
                  boton(_Estado.duda, 'Duda', Icons.help_outline, Colors.amber.shade700),
                  boton(_Estado.noVoy, 'No voy', Icons.close, cs.outline),
                ]),
              ),
            ]),
          ),
        ),
        seccion('Convocatoria'),
        GuiaObjetivo(
          id: 'prueba.lista',
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [for (final n in lista.take(4)) persona(n, yo: n == tr('Tú'))]),
          ),
        ),
        seccion('Equipos'),
        GuiaObjetivo(
          id: 'prueba.equipos',
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final (nombre, jug) in [(tr('Blancos'), blancos), (tr('Negros'), negros)])
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(nombre, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 4),
                      for (final j in jug)
                        Text(j, style: j == tr('Tú') ? const TextStyle(fontWeight: FontWeight.w700) : null),
                    ]),
                  ),
              ]),
            ),
          ),
        ),
        seccion('Después del partido'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: GuiaObjetivo(
              id: 'prueba.votar',
              child: FilledButton.tonalIcon(
                onPressed: () => ScaffoldMessenger.of(context)
                    .showSnackBar(SnackBar(content: Text(tr('En un partido de verdad, aquí votarías al mejor.')))),
                icon: const Icon(Icons.how_to_vote_outlined),
                label: Text(tr('Votar al mejor')),
              ),
            ),
          ),
        ),
        seccion('Caja'),
        GuiaObjetivo(
          id: 'prueba.pago',
          child: Card(
            margin: const EdgeInsets.symmetric(horizontal: 16),
            child: ListTile(
              leading: const Icon(Icons.euro),
              title: Text(tr('Precio por partido')),
              trailing: Text('5,00 €', style: t.titleMedium),
            ),
          ),
        ),
      ]),
    );
  }
}
