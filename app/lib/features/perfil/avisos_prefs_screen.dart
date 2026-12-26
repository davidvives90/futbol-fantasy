import 'package:flutter/material.dart';

import '../../data/models.dart' show hayPorra;
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/ui.dart';
import '../../core/utils.dart';

/// 0070: qué avisos te llegan al momento, cuáles en un resumen diario (sobre las 20:00) y cuáles no.
/// Los que no llegan al momento siguen apareciendo en la campana de la app.
class AvisosPrefsScreen extends StatefulWidget {
  const AvisosPrefsScreen({super.key});

  @override
  State<AvisosPrefsScreen> createState() => _AvisosPrefsScreenState();
}

/// 0089: los logros no avisan si no los activas tú.
String avisoPorDefecto(String categoria) => categoria == 'logros' ? 'no' : 'push';

const categoriasAvisos = _categorias;

const _categorias = <(String, IconData, String, String)>[
  ('convocatoria', Icons.how_to_reg_outlined, 'Convocatorias y equipos', 'Nuevo partido, recordatorios, entras, cancelado'),
  ('partido', Icons.how_to_vote_outlined, 'Después del partido', 'Votar, puntos y resultados'),
  ('pagos', Icons.payments_outlined, 'Pagos', 'Avisos de pago y deudas'),
  ('fantasy', Icons.shield_outlined, 'Fantasy', 'Ofertas, subastas, cláusulas y alineación'),
  if (hayPorra) ('porra', Icons.casino_outlined, 'Porra', 'Apuestas y premios'),
  ('torneos', Icons.emoji_events_outlined, 'Torneos', 'Equipo aceptado, calendario, el día antes, resultados y rondas'),
  ('logros', Icons.workspace_premium_outlined, 'Logros', 'Medallas que consigues'),
  ('otros', Icons.notifications_none, 'Otros', 'Votaciones de la liga y novedades'),
];

class _AvisosPrefsScreenState extends State<AvisosPrefsScreen> {
  Map<String, String>? _prefs;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null) return;
    try {
      final r = await sb.rpc('mi_perfil') as Map;
      setState(() => _prefs = Map<String, String>.from((r['avisos_prefs'] as Map?) ?? const {}));
    } catch (e) {
      if (mounted) mostrarError(context, e);
      setState(() => _prefs = {});
    }
  }

  Future<void> _guardar() async {
    final uid = sb.auth.currentUser?.id;
    if (uid == null || _prefs == null) return;
    setState(() => _guardando = true);
    final ok = await ejecutar(context, () => sb.from('perfiles').update({'avisos_prefs': _prefs}).eq('id', uid), ok: 'Guardado');
    if (mounted) setState(() => _guardando = false);
    if (ok && mounted) Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Tx('Avisos')),
      bottomNavigationBar: BarraGuardar(onGuardar: _guardando || _prefs == null ? null : _guardar, guardando: _guardando),
      body: _prefs == null
          ? const Cargando()
          : ListView(padding: const EdgeInsets.only(bottom: 24), children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Tx('«Resumen» junta esos avisos en uno solo cada tarde. Todos siguen apareciendo en la campana.',
                    style: t.bodySmall),
              ),
              for (final (id, icono, titulo, sub) in _categorias) ...[
                Opcion(icono: icono, titulo: titulo, texto: sub),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: SegmentedButton<String>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(value: 'push', label: Text(tr('Al momento'))),
                      ButtonSegment(value: 'resumen', label: Text(tr('Resumen'))),
                      ButtonSegment(value: 'no', label: Text(tr('No'))),
                    ],
                    selected: {_prefs![id] ?? avisoPorDefecto(id)},
                    onSelectionChanged: (v) => setState(() => _prefs![id] = v.first),
                  ),
                ),
                if (id == 'convocatoria' && (_prefs![id] ?? avisoPorDefecto(id)) != 'push')
                  Padding(
                    padding: const EdgeInsets.fromLTRB(72, 0, 16, 12),
                    child: Tx('Ojo: podrías enterarte tarde de un partido.', style: t.bodySmall),
                  ),
              ],
            ]),
    );
  }
}
