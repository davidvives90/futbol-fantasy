import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/idioma.dart';
import '../../core/liga_activa.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../../data/providers.dart';

/// 0084: entrar con un enlace, sin contraseña.
///   /entrar?c=<código>  → enlace personal de un jugador (pachangafantasy.com/i/<código>)
///   /votar?c=<código>   → enlace para votar un partido (pachangafantasy.com/v/<código>): eliges tu nombre y votas

Future<Map<String, dynamic>> _acceso(Map<String, dynamic> body) async {
  try {
    final r = await sb.functions.invoke('acceso', body: body);
    return Map<String, dynamic>.from(r.data as Map);
  } on FunctionException catch (e) {
    final d = e.details;
    final err = d is Map ? d['error'] : null;
    if (e.status == 404) throw tr('Este enlace no es válido. Pide uno nuevo a quien te lo envió.');
    if (e.status == 429 || err == 'demasiados_intentos') throw tr('Demasiados intentos. Prueba dentro de un rato.');
    if (e.status == 403) throw tr('Solo pueden votar los que jugaron el partido.');
    rethrow;
  }
}

/// Inicia sesión con lo que devuelve la función «acceso». Devuelve false si es una cuenta de verdad.
Future<bool> _iniciarSesion(WidgetRef ref, Map<String, dynamic> d) async {
  if (d['cuenta_real'] == true) return false;
  await sb.auth.verifyOTP(email: d['email'] as String, token: d['token'] as String, type: OtpType.email);
  if (d['liga_id'] != null) await ref.read(ligaActivaIdProvider.notifier).elegir(d['liga_id'] as String);
  ref.invalidate(misLigasProvider);
  ref.invalidate(miPerfilProvider);
  return true;
}

class EntrarEnlaceScreen extends ConsumerStatefulWidget {
  const EntrarEnlaceScreen({super.key, required this.codigo});
  final String codigo;

  @override
  ConsumerState<EntrarEnlaceScreen> createState() => _EntrarEnlaceScreenState();
}

class _EntrarEnlaceScreenState extends ConsumerState<EntrarEnlaceScreen> {
  String? _error;
  String? _cuentaReal; // nombre, si el jugador ya tiene cuenta de verdad

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _entrar());
  }

  Future<void> _entrar() async {
    setState(() => _error = null);
    try {
      if (sb.auth.currentSession != null) {
        // Ya hay sesión: si es una ficha pendiente se une a ella; si no, a la app sin más
        try {
          final liga = await sb.rpc('unirse', params: {'p_codigo': widget.codigo}) as String?;
          if (liga != null) await ref.read(ligaActivaIdProvider.notifier).elegir(liga);
          ref.invalidate(misLigasProvider);
        } catch (_) {
          // Puede ser mi propio enlace (ya dentro) o uno que ya no vale: el segundo se avisa
          await _acceso({'codigo': widget.codigo});
        }
        if (mounted) context.go('/partidos');
        return;
      }
      final d = await _acceso({'codigo': widget.codigo});
      if (!await _iniciarSesion(ref, d)) {
        if (mounted) setState(() => _cuentaReal = d['nombre'] as String? ?? '');
        return;
      }
      if (mounted) context.go('/partidos');
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    }
  }

  @override
  Widget build(BuildContext context) => _PantallaEnlace(
        cargando: _error == null && _cuentaReal == null,
        texto: _cuentaReal != null
            ? trf('{n}, ya tienes cuenta. Entra con tu correo o con Google.', {'n': _cuentaReal!})
            : _error ?? tr('Entrando…'),
        error: _error != null,
        onReintentar: _error != null ? _entrar : null,
        irLogin: _cuentaReal != null,
      );
}

class VotarEnlaceScreen extends ConsumerStatefulWidget {
  const VotarEnlaceScreen({super.key, required this.codigo});
  final String codigo;

  @override
  ConsumerState<VotarEnlaceScreen> createState() => _VotarEnlaceScreenState();
}

class _VotarEnlaceScreenState extends ConsumerState<VotarEnlaceScreen> {
  Map<String, dynamic>? _info;
  String? _error;
  bool _entrando = false;
  String? _cuentaReal;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _cargar());
  }

  Future<void> _cargar() async {
    setState(() => _error = null);
    try {
      final d = await _acceso({'voto': widget.codigo});
      // Con sesión de alguien de la liga: directo al partido
      if (sb.auth.currentSession != null) {
        final ligas = await ref.read(misLigasProvider.future);
        final partido = d['partido_id'] as String;
        final ligaId = ligas.where((l) => l.liga.id == d['liga_id']).firstOrNull?.liga.id;
        if (ligaId != null) {
          await ref.read(ligaActivaIdProvider.notifier).elegir(ligaId);
          if (mounted) context.go('/partidos/$partido');
          return;
        }
      }
      if (mounted) setState(() => _info = d);
    } catch (e) {
      if (mounted) setState(() => _error = mensajeError(e));
    }
  }

  Future<void> _soy(Map<String, dynamic> j) async {
    final ok = await confirmar(context, trf('¿Eres {n}?', {'n': j['nombre'] as String}),
        tr('Votarás con este nombre. Los demás verán que has votado.'), accion: 'Sí, soy yo');
    if (!ok || !mounted) return;
    setState(() => _entrando = true);
    try {
      if (sb.auth.currentSession != null) await sb.auth.signOut();
      final d = await _acceso({'voto': widget.codigo, 'miembro_id': j['miembro_id']});
      if (!await _iniciarSesion(ref, d)) {
        if (mounted) setState(() => _cuentaReal = j['nombre'] as String);
        return;
      }
      if (mounted) context.go('/partidos/${d['partido_id']}');
    } catch (e) {
      if (mounted) mostrarError(context, e);
    } finally {
      if (mounted) setState(() => _entrando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cuentaReal != null || _error != null || _info == null) {
      return _PantallaEnlace(
        cargando: _info == null && _error == null && _cuentaReal == null,
        texto: _cuentaReal != null
            ? trf('{n}, ya tienes cuenta. Entra con tu correo o con Google para votar.', {'n': _cuentaReal!})
            : _error ?? tr('Cargando…'),
        error: _error != null,
        onReintentar: _error != null ? _cargar : null,
        irLogin: _cuentaReal != null,
      );
    }
    final t = Theme.of(context).textTheme;
    final jugadores = [for (final j in _info!['jugadores'] as List) Map<String, dynamic>.from(j as Map)];
    final fecha = DateTime.tryParse('${_info!['fecha']}')?.toLocal();
    return Scaffold(
      appBar: AppBar(title: const Tx('Votar el partido')),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Text(_info!['liga'] as String, style: t.titleLarge),
        if (fecha != null) Text(fechaHora(fecha), style: t.bodyMedium),
        const SizedBox(height: 16),
        Tx('¿Quién eres?', style: t.titleMedium),
        const SizedBox(height: 8),
        for (final j in jugadores)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: ListTile(
              leading: const Icon(Icons.person_outline),
              title: Text(j['nombre'] as String),
              trailing: const Icon(Icons.chevron_right),
              enabled: !_entrando,
              onTap: () => _soy(j),
            ),
          ),
        if (jugadores.isEmpty) Tx('No hay nadie apuntado a este partido.', style: t.bodyMedium),
      ]),
    );
  }
}

class _PantallaEnlace extends StatelessWidget {
  const _PantallaEnlace({required this.cargando, required this.texto, this.error = false, this.onReintentar, this.irLogin = false});
  final bool cargando, error, irLogin;
  final String texto;
  final VoidCallback? onReintentar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (cargando) const CircularProgressIndicator() else Icon(error ? Icons.link_off : Icons.person, size: 48),
              const SizedBox(height: 16),
              Text(tr(texto), textAlign: TextAlign.center, style: t.titleMedium),
              const SizedBox(height: 20),
              if (onReintentar != null) FilledButton(onPressed: onReintentar, child: const Tx('Reintentar')),
              if (irLogin || error) ...[
                const SizedBox(height: 8),
                TextButton(onPressed: () => context.go('/login'), child: const Tx('Ir a iniciar sesión')),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
