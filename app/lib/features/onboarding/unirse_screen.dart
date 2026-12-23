import 'package:flutter/material.dart';
import '../../core/analitica.dart';
import '../../core/idioma.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';
import '../../data/repos/ligas_repo.dart';

/// Unirse con el código general de la liga o con el enlace personal.
class UnirseScreen extends ConsumerStatefulWidget {
  const UnirseScreen({super.key, this.codigoInicial});
  final String? codigoInicial;

  @override
  ConsumerState<UnirseScreen> createState() => _UnirseScreenState();
}

class _UnirseScreenState extends ConsumerState<UnirseScreen> {
  late final _codigo = TextEditingController(text: widget.codigoInicial ?? '');
  bool _enviando = false;

  @override
  void initState() {
    super.initState();
    // Si viene de un enlace, se une sin pedir nada más.
    if ((widget.codigoInicial ?? '').isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _unirse());
    }
  }

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  /// Acepta el código suelto o un enlace completo pegado.
  /// Acepta el código suelto, el enlace (…/i/<código>, ?c=, ?codigo=) o el mensaje entero de WhatsApp pegado.
  String _extraer(String texto) {
    final t = texto.trim();
    final enlace = RegExp(r'(https?://\S+|io\.futbolfantasy://\S+)').firstMatch(t)?.group(0);
    final uri = Uri.tryParse(enlace ?? t);
    if (uri != null && (uri.scheme == 'https' || uri.scheme == 'http' || uri.host == 'invite')) {
      final q = uri.queryParameters['c'] ?? uri.queryParameters['codigo'];
      if (q != null && q.isNotEmpty) return q;
      final i = uri.pathSegments.indexOf('i');
      if (i >= 0 && i + 1 < uri.pathSegments.length) return uri.pathSegments[i + 1];
      if (uri.host == 'invite' && uri.pathSegments.isNotEmpty) return uri.pathSegments.first;
    }
    // «Código: ABC123» dentro de un texto
    final c = RegExp(r'(?:código|codigo|code)\s*:?\s*([A-Za-z0-9_-]{4,})', caseSensitive: false).firstMatch(t)?.group(1);
    return c ?? t;
  }

  Future<void> _unirse() async {
    Analitica.evento('unirse_inicio');
    final codigo = _extraer(_codigo.text);
    if (codigo.length < 4) {
      mostrarError(context, 'Código demasiado corto');
      return;
    }
    setState(() => _enviando = true);
    try {
      // 0096: con el código de la liga, si el admin ya te creó a mano, te quedas con esa ficha (no sales duplicado)
      Map<String, dynamic>? info;
      try {
        info = ((await sb.rpc('invitacion_info', params: {'p_codigo': codigo})) as Map).cast<String, dynamic>();
      } catch (_) {}
      final fichas = [for (final f in (info?['fichas'] as List? ?? const [])) (f as Map).cast<String, dynamic>()];
      // 0102: si la liga admite espectadores, ¿vienes a jugar o solo al Fantasy?
      if (info != null && info['tipo'] == 'liga' && info['espectadores'] == true && info['ya_dentro'] != true && mounted) {
        final modo = await _elegirModo(info['liga'] as String? ?? '');
        if (modo == null) return;
        if (modo == 'espectador') {
          final r = await LigasRepo.unirseEspectador(codigo);
          refrescarLigas(ref);
          if (!mounted) return;
          if (r.pendiente) {
            mostrarOk(context, tr('Solicitud enviada: el administrador tiene que aceptarte'));
            context.go('/');
          } else {
            await ref.read(ligaActivaIdProvider.notifier).elegir(r.ligaId);
            if (mounted) context.go('/');
          }
          return;
        }
      }
      final String ligaId;
      if (info != null && info['tipo'] == 'liga' && fichas.isNotEmpty && mounted) {
        final yaDentro = info['ya_dentro'] == true;
        final elegido = await _elegirFicha(info['liga'] as String? ?? '', fichas, yaDentro);
        if (elegido == null) return; // cerró sin elegir
        if (elegido == '_nuevo') {
          ligaId = yaDentro ? info['liga_id'] as String : await LigasRepo.unirse(codigo);
        } else {
          ligaId = (await sb.rpc('unirse_ficha', params: {'p_codigo': codigo, 'p_ficha': elegido})) as String;
        }
      } else {
        ligaId = await LigasRepo.unirse(codigo);
      }
      await ref.read(ligaActivaIdProvider.notifier).elegir(ligaId);
      refrescarLigas(ref);
      if (mounted) {
        Analitica.evento('unirse_ok');
        // 0070: bienvenida con una sola pregunta («¿Vienes al próximo?») en lugar de toda la app de golpe
        context.go('/bienvenida');
      }
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  /// 0102: jugar o solo Fantasy (espectador).
  Future<String?> _elegirModo(String liga) => showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(trf('¿Cómo entras en {l}?', {'l': liga}), style: Theme.of(c).textTheme.titleLarge),
            ),
            ListTile(
              leading: const Icon(Icons.sports_soccer),
              title: Tx('Vengo a jugar'),
              subtitle: Tx('Te apuntas a los partidos y juegas al Fantasy'),
              onTap: () => Navigator.pop(c, 'jugador'),
            ),
            ListTile(
              leading: const Icon(Icons.shield_outlined),
              title: Tx('Solo Fantasy (espectador)'),
              subtitle: Tx('Fichas, alineas y sumas puntos desde la grada. No sales en las convocatorias.'),
              onTap: () => Navigator.pop(c, 'espectador'),
            ),
            const SizedBox(height: 8),
          ]),
        ),
      );

  /// «¿Ya estás en la lista?»: las fichas que el admin creó a mano. Devuelve su id, '_nuevo' o null (cerrado).
  Future<String?> _elegirFicha(String liga, List<Map<String, dynamic>> fichas, bool yaDentro) =>
      showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (c) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(c).height * 0.85),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Text(trf('¿Ya estás en la lista de {l}?', {'l': liga}), style: Theme.of(c).textTheme.titleLarge),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(tr(yaDentro
                    ? 'Ya estás en la liga. Si el admin también te había creado a mano, elige tu nombre y se juntan las dos fichas.'
                    : 'El admin ya ha creado a estos jugadores. Si eres uno, elige tu nombre: te quedas con tus partidos, pagos y estadísticas.')),
              ),
              Flexible(
                child: ListView(shrinkWrap: true, children: [
                  for (final f in fichas)
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text('${f['nombre']}'),
                      onTap: () => Navigator.pop(c, f['miembro_id'] as String),
                    ),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(c, '_nuevo'),
                  child: Text(tr(yaDentro ? 'No estoy en la lista' : 'No estoy en la lista: entrar como nuevo')),
                ),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Tx('Unirse a una liga')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Pega el código de la liga (6 letras) o el enlace de invitación que te enviaron por WhatsApp.'),
        const SizedBox(height: 16),
        TextField(
          controller: _codigo,
          textCapitalization: TextCapitalization.characters,
          decoration:  InputDecoration(labelText: tr('Código o enlace'), prefixIcon: Icon(Icons.vpn_key_outlined)),
          onSubmitted: (_) => _unirse(),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: _enviando ? null : _unirse, child: Text(_enviando ? 'Uniéndote…' : 'Unirme')),
        const SizedBox(height: 24),
        TextButton.icon(
          onPressed: () => context.push('/buscar-ligas'),
          icon: const Icon(Icons.search),
          label: const Tx('No tengo código: buscar ligas públicas'),
        ),
      ]),
    );
  }
}
