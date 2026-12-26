import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/idioma.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/ventajas.dart';
import '../../data/models.dart';
import '../../data/models_fantasy.dart';
import '../../data/providers.dart';
import '../../data/repos/master_repo.dart';
import '../fantasy/fantasy_providers.dart';

/// Canjear un código (dinero Fantasy o sin anuncios). La app se publica sin compras ni anuncios:
/// la tienda con productos está en el historial de git (v0.9.136).
class TiendaScreen extends ConsumerStatefulWidget {
  const TiendaScreen({super.key});

  @override
  ConsumerState<TiendaScreen> createState() => _TiendaScreenState();
}

class _TiendaScreenState extends ConsumerState<TiendaScreen> {
  final _codigo = TextEditingController();
  bool _canjeando = false;

  @override
  void dispose() {
    _codigo.dispose();
    super.dispose();
  }

  Future<void> _canjear(MiLiga? mi) async {
    final codigo = _codigo.text.trim();
    if (codigo.isEmpty) return;
    FocusScope.of(context).unfocus();
    setState(() => _canjeando = true);
    Map<String, dynamic>? r;
    final ok = await ejecutar(context, () async => r = await MasterRepo.canjear(codigo, ligaId: mi?.liga.id));
    if (!mounted) return;
    setState(() => _canjeando = false);
    if (!ok || r == null) return;
    _codigo.clear();
    ref.invalidate(ventajasProvider);
    if (mi != null) refrescarFantasy(ref, (ligaId: mi.liga.id, miembroId: mi.yo.id));
    final res = r!;
    await showDialog<void>(
      context: context,
      builder: (c) => AlertDialog(
        icon: Icon(res['tipo'] == 'sin_anuncios' ? Icons.verified_rounded : Icons.payments_rounded, size: 48),
        title: Text(tr('¡Código canjeado!')),
        content: Text(res['tipo'] == 'sin_anuncios'
            ? (res['para_siempre'] == true
                ? tr('Ya no verás anuncios nunca más. ¡Gracias!')
                : trf('Sin anuncios hasta el {f}.', {'f': DateFormat.yMMMd(idiomaActual).format(DateTime.parse(res['hasta'] as String).toLocal())}))
            : trf('Has sumado {m} en {liga}. Saldo: {s}.',
                {'m': millones(res['importe'] as num), 'liga': mi?.liga.nombre ?? '', 's': millones(res['saldo'] as num)})),
        actions: [FilledButton(onPressed: () => Navigator.pop(c), child: const Tx('Genial'))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mi = ref.watch(ligaActualProvider);
    final t = Theme.of(context).textTheme;
    final fantasy = mi != null && mi.liga.fantasyActivo && mi.liga.comprasDinero;
    return SinPublicidad(
      child: Scaffold(
        appBar: AppBar(title: const Tx('Canjear un código')),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
          Tx('Si te han dado un código, escríbelo aquí.', style: t.bodyLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _codigo,
            textCapitalization: TextCapitalization.characters,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _canjear(mi),
            decoration: InputDecoration(hintText: tr('Escribe el código'), prefixIcon: const Icon(Icons.redeem_outlined)),
          ),
          if (fantasy) ...[
            const SizedBox(height: 8),
            Text(trf('El dinero Fantasy se suma en {liga}.', {'liga': mi.liga.nombre}), style: t.bodySmall),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _canjeando ? null : () => _canjear(mi),
            child: _canjeando
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : const Tx('Canjear'),
          ),
        ]),
      ),
    );
  }
}
