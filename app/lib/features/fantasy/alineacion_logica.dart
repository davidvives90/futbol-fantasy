import '../../data/models_fantasy.dart';

/// Mi alineación: titulares con su rol (en orden), capitán, ariete y suplentes. Se guarda entera en cada cambio.
/// No se modifica: cada acción devuelve otra ya ordenada (roles válidos y suplentes que no son titulares).
class MiAlineacion {
  const MiAlineacion({this.titulares = const {}, this.capitan, this.ariete, this.suplentes = const [], this.heredada = false});

  factory MiAlineacion.desde(List<Alineado> filas, {bool heredada = false}) => MiAlineacion(
        titulares: {for (final x in filas.where((x) => x.suplente == null)) x.jugadorId: x.rol},
        capitan: filas.where((x) => x.capitan && x.suplente == null).firstOrNull?.jugadorId,
        ariete: filas.where((x) => x.ariete && x.suplente == null).firstOrNull?.jugadorId,
        suplentes: [
          for (final x in [...filas.where((x) => x.suplente != null)]..sort((a, b) => a.suplente!.compareTo(b.suplente!)))
            x.jugadorId,
        ],
        heredada: heredada,
      );

  final Map<String, RolAlineacion> titulares;
  final String? capitan, ariete;
  final List<String> suplentes;

  /// Viene del partido anterior: aún no se ha tocado para este.
  final bool heredada;

  bool esTitular(String id) => titulares.containsKey(id);
  bool esSuplente(String id) => suplentes.contains(id);

  MiAlineacion _con({Map<String, RolAlineacion>? titulares, String? Function()? capitan, String? Function()? ariete, List<String>? suplentes}) {
    final t = titulares ?? this.titulares;
    final c = capitan == null ? this.capitan : capitan();
    final a = ariete == null ? this.ariete : ariete();
    return MiAlineacion(
      titulares: t,
      capitan: t.containsKey(c) ? c : null,
      ariete: t.containsKey(a) ? a : null,
      suplentes: [for (final s in suplentes ?? this.suplentes) if (!t.containsKey(s)) s],
    );
  }

  /// Entra de titular. Si sale alguien por él, ocupa su sitio (y su rol).
  MiAlineacion alinear(String id, {String? porQuien}) => _con(
        titulares: porQuien == null
            ? {...titulares, id: RolAlineacion.MED}
            : {for (final e in titulares.entries) e.key == porQuien ? id : e.key: e.value},
      );

  MiAlineacion quitar(String id) => _con(titulares: {...titulares}..remove(id));

  /// Primer suplente (si era titular, deja el hueco).
  MiAlineacion deSuplente(String id) =>
      _con(titulares: {...titulares}..remove(id), suplentes: [id, for (final s in suplentes) if (s != id) s]);

  MiAlineacion conCapitan(String? id) => _con(capitan: () => id);
  MiAlineacion conAriete(String? id) => _con(ariete: () => id);

  /// Cambia el rol. Solo hay un portero: si entra otro, el de antes se queda con el rol del nuevo.
  MiAlineacion conRol(String id, RolAlineacion r) => _con(titulares: {
        for (final e in titulares.entries)
          e.key: e.key == id
              ? r
              : (r == RolAlineacion.POR && e.value == RolAlineacion.POR ? titulares[id]! : e.value),
      });

  /// Lo que se manda a guardar: quita a quien ya no se puede alinear, completa los suplentes con [porPuntos]
  /// (ids de mejor a peor) y, en la táctica, deja los roles como los pide la liga.
  MiAlineacion ordenada({required Set<String> alineables, required List<String> porPuntos, required int numSuplentes, required bool tactica}) {
    final t = {for (final e in titulares.entries) if (alineables.contains(e.key)) e.key: tactica ? e.value : RolAlineacion.MED};
    if (tactica) _arreglarRoles(t);
    final s = [for (final x in suplentes) if (alineables.contains(x) && !t.containsKey(x)) x];
    for (final x in porPuntos) {
      if (s.length >= numSuplentes) break;
      if (!t.containsKey(x) && !s.contains(x) && alineables.contains(x)) s.add(x);
    }
    return _con(titulares: t, suplentes: s.take(numSuplentes).toList());
  }

  /// Un portero; con 4 o más, al menos un defensa y un delantero.
  static void _arreglarRoles(Map<String, RolAlineacion> t) {
    if (t.isEmpty) return;
    String? de(RolAlineacion r) => t.entries.where((e) => e.value == r).map((e) => e.key).firstOrNull;
    int cuantos(RolAlineacion r) => t.values.where((x) => x == r).length;
    final porteros = [for (final e in t.entries) if (e.value == RolAlineacion.POR) e.key];
    for (final x in porteros.skip(1)) {
      t[x] = RolAlineacion.MED;
    }
    if (porteros.isEmpty) t[de(RolAlineacion.MED) ?? t.keys.first] = RolAlineacion.POR;
    if (t.length < 4) return;
    for (final (falta, otro) in const [(RolAlineacion.DEF, RolAlineacion.DEL), (RolAlineacion.DEL, RolAlineacion.DEF)]) {
      if (cuantos(falta) > 0) continue;
      final cede = de(RolAlineacion.MED) ?? (cuantos(otro) > 1 ? de(otro) : null);
      if (cede != null) t[cede] = falta;
    }
  }
}
