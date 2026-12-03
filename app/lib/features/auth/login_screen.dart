import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../../core/actividad.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/errores.dart';
import '../../core/idioma.dart';
import '../../core/supabase.dart';
import '../../core/utils.dart';
import '../privacidad/consentimiento.dart' show urlPoliticaPrivacidad, urlCondiciones;

/// Inicio de sesión: Google, o email y contraseña. Dos modos: «Entrar» y «Crear cuenta».
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, this.enlace});

  /// Se llega aquí desde un enlace de correo que no ha funcionado: «caducado» (ya usado o pasado de tiempo) o «error».
  final String? enlace;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _email = TextEditingController();
  final _clave = TextEditingController();
  final _clave2 = TextEditingController();
  bool _enviando = false;
  bool _registro = false; // false = Entrar · true = Crear cuenta nueva
  bool _verClave = false;
  late final TapGestureRecognizer _tapCondiciones = TapGestureRecognizer()
    ..onTap = () => abrirUrl(context, urlCondiciones);
  late final TapGestureRecognizer _tapPrivacidad = TapGestureRecognizer()
    ..onTap = () => abrirUrl(context, urlPoliticaPrivacidad);

  @override
  void dispose() {
    _email.dispose();
    _clave.dispose();
    _clave2.dispose();
    _tapCondiciones.dispose();
    _tapPrivacidad.dispose();
    super.dispose();
  }

  /// Cuentas de prueba (0052): «admin1» … «admin5» en el email entra sin código, si el servidor lo permite.
  static final _cuentaPrueba = RegExp(r'^admin[\s_-]?[1-5]$', caseSensitive: false);

  String get _mail => _email.text.trim();

  /// Reenvía el correo de confirmación de la cuenta (el enlace anterior ya no vale).
  Future<void> _reenviarConfirmacion() async {
    if (!_emailValido()) return;
    await _ocupado(() async {
      final ok = await ejecutar(
        context,
        () => sb.auth.resend(type: OtpType.signup, email: _mail, emailRedirectTo: Env.loginRedirect),
      );
      if (ok && mounted) mostrarOk(context, tr('Te hemos enviado otro enlace. Ábrelo una sola vez, en cuanto te llegue.'));
    });
  }

  bool _emailValido() {
    if (_mail.contains('@') && _mail.contains('.')) return true;
    mostrarError(context, 'Escribe un email válido');
    return false;
  }

  Future<void> _ocupado(Future<void> Function() f) async {
    setState(() => _enviando = true);
    try {
      await f();
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  Future<void> _entrarPrueba(String codigo) => _ocupado(() async {
        await ejecutar(context, () async {
          final r = await sb.functions.invoke('entrar-pruebas', body: {'codigo': codigo});
          final d = r.data as Map;
          if (d['token'] == null) throw tr('Las cuentas de prueba están desactivadas');
          await sb.auth.verifyOTP(email: d['email'] as String, token: d['token'] as String, type: OtpType.email);
        });
      });

  // ───── Con contraseña
  Future<void> _entrarConClave() async {
    if (_cuentaPrueba.hasMatch(_mail)) return _entrarPrueba(_mail);
    if (!_emailValido()) return;
    if (_clave.text.isEmpty) {
      mostrarError(context, 'Escribe tu contraseña');
      return;
    }
    await _ocupado(() async {
      try {
        await sb.auth.signInWithPassword(email: _mail, password: _clave.text);
      } on AuthException catch (e) {
        if (!mounted) return;
        final m = e.message.toLowerCase();
        if (m.contains('invalid login') || m.contains('invalid credentials')) {
          await _credencialesIncorrectas();
        } else if (m.contains('not confirmed')) {
          mostrarError(context, 'Confirma tu email con el enlace que te enviamos al crear la cuenta.');
        } else {
          mostrarError(context, e.message);
        }
      } catch (e) {
        if (mounted) mostrarError(context, mensajeError(e));
      }
    });
  }

  /// Email o contraseña incorrectos: puede que aún no tenga cuenta.
  Future<void> _credencialesIncorrectas() async {
    final crear = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Tx('Email o contraseña incorrectos'),
        content: const Tx(
            '¿Es la primera vez que entras? Crea tu cuenta con este email. Si ya tenías cuenta con Google, entra con Google; si has olvidado la contraseña, pide una nueva.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: const Tx('Reintentar')),
          FilledButton(onPressed: () => Navigator.pop(d, true), child: const Tx('Crear cuenta nueva')),
        ],
      ),
    );
    if (crear == true && mounted) {
      setState(() {
        _registro = true;
        _clave2.clear();
      });
    }
  }

  Future<void> _crearCuenta() async {
    if (!_emailValido()) return;
    if (_clave.text.length < 8) {
      mostrarError(context, 'La contraseña debe tener al menos 8 caracteres');
      return;
    }
    if (_clave.text != _clave2.text) {
      mostrarError(context, 'Las dos contraseñas no coinciden');
      return;
    }
    await _ocupado(() async {
      try {
        final r = await sb.auth.signUp(email: _mail, password: _clave.text, emailRedirectTo: Env.loginRedirect);
        if (!mounted) return;
        if (r.session != null) return; // cuenta creada y dentro (el router lleva a completar el perfil)
        // Supabase no avisa si el correo ya tenía cuenta: devuelve un usuario sin identidades
        if ((r.user?.identities ?? const []).isEmpty) {
          mostrarError(context,
              'Ese email ya tiene cuenta. Entra con tu contraseña o con Google; si no la recuerdas, pulsa «¿Has olvidado la contraseña?».');
          setState(() => _registro = false);
          return;
        }
        await showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            title: const Tx('Revisa tu correo'),
            content: Text(trf(
                'Te hemos enviado un enlace a {e} para confirmar la cuenta. Ábrelo y después entra con tu email y contraseña.',
                {'e': _mail})),
            actions: [FilledButton(onPressed: () => Navigator.pop(d), child: const Tx('Entendido'))],
          ),
        );
        if (mounted) setState(() => _registro = false);
      } on AuthException catch (e, s) {
        if (!mounted) return;
        final m = e.message.toLowerCase();
        if (m.contains('already registered') || m.contains('already exists')) {
          mostrarError(context, 'Ese email ya tiene cuenta. Entra con tu contraseña o con Google.');
          setState(() => _registro = false);
        } else if (m.contains('password')) {
          mostrarError(context, 'Contraseña demasiado débil. Usa al menos 8 caracteres con letras y números.');
        } else if (m.contains('rate limit') || e.statusCode == '429') {
          mostrarError(context, 'Demasiados intentos seguidos. Espera unos minutos o entra con Google.');
        } else if ((e.statusCode ?? '').startsWith('5') || m.contains('sending') || m.contains('smtp') || m.contains('unexpected')) {
          // El servidor no pudo enviar el correo de confirmación: la cuenta no se crea
          Errores.registrar(e, s);
          mostrarError(context,
              'No hemos podido enviar el correo de confirmación y la cuenta no se ha creado. Entra con Google o inténtalo más tarde.');
        } else {
          mostrarError(context, e.message);
        }
      } catch (e) {
        if (mounted) mostrarError(context, mensajeError(e));
      }
    });
  }

  Future<void> _olvide() async {
    if (!_emailValido()) return;
    await _ocupado(() async {
      final ok = await ejecutar(context, () => sb.auth.resetPasswordForEmail(_mail, redirectTo: Env.loginRedirect));
      if (ok && mounted) {
        mostrarOk(context, trf('Te hemos enviado un enlace a {e} para crear una contraseña nueva.', {'e': _mail}));
      }
    });
  }

  Future<void> _google() => _ocupado(() async {
        await ejecutar(context, () => sb.auth.signInWithOAuth(OAuthProvider.google, redirectTo: Env.loginRedirect));
      });

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            // En ordenador, el formulario no se estira a todo el ancho
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: AutofillGroup(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Align(alignment: Alignment.centerRight, child: SelectorIdioma()),
                  const SizedBox(height: 16),
                  // Logo (ya lleva el nombre de la app)
                  Center(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: Image.asset('assets/icono/icono.png', width: 120, height: 120, semanticLabel: 'Pachanga Fantasy'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Tx('Convocatorias, caja y liga Fantasy con tus amigos', textAlign: TextAlign.center, style: t.bodyMedium),
                  const SizedBox(height: 24),
                  // 0093: la cuenta se abrió en otro móvil u otro navegador y esta sesión se cerró
                  if (Actividad.cerradaEnOtroSitio) ...[
                    Card(
                      color: Theme.of(context).colorScheme.secondaryContainer,
                      child: const ListTile(
                        leading: Icon(Icons.devices_other),
                        title: Tx('Tu cuenta se ha abierto en otro dispositivo'),
                        subtitle: Tx('Por seguridad, cada cuenta puede estar abierta en un móvil y un navegador. Vuelve a entrar para usarla aquí.'),
                      ),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (widget.enlace != null) ...[
                    _AvisoEnlace(caducado: widget.enlace == 'caducado', onReenviar: _enviando ? null : _reenviarConfirmacion),
                    const SizedBox(height: 20),
                  ],
                  // Google primero: es lo más rápido. Siempre visible (APK y web), salvo que se compile con GOOGLE_LOGIN=false
                  if (const bool.fromEnvironment('GOOGLE_LOGIN', defaultValue: true)) ...[
                    OutlinedButton.icon(
                      onPressed: _enviando ? null : _google,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF1F1F1F),
                        side: const BorderSide(color: Color(0xFF747775)),
                      ),
                      icon: const _LogoGoogle(),
                      label: const Tx('Continuar con Google'),
                    ),
                    const SizedBox(height: 16),
                    Row(children: [
                      const Expanded(child: Divider()),
                      Padding(padding: const EdgeInsets.all(8), child: Tx('o con tu email', style: t.bodySmall)),
                      const Expanded(child: Divider()),
                    ]),
                    const SizedBox(height: 12),
                  ],
                  SegmentedButton<bool>(
                    segments: [
                      ButtonSegment(value: false, icon: const Icon(Icons.login), label: Tx('Entrar')),
                      ButtonSegment(value: true, icon: const Icon(Icons.person_add_alt_1_outlined), label: Tx('Crear cuenta')),
                    ],
                    selected: {_registro},
                    showSelectedIcon: false,
                    onSelectionChanged: _enviando ? null : (v) => setState(() => _registro = v.first),
                  ),
                  const SizedBox(height: 16),
                  if (_registro) ...[
                    Tx('Regístrate con tu email y elige una contraseña. Después podrás entrar desde el móvil o la web.',
                        style: t.bodySmall),
                    const SizedBox(height: 12),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email, AutofillHints.username],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(labelText: tr('Email'), prefixIcon: const Icon(Icons.mail_outline)),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _clave,
                    obscureText: !_verClave,
                    autofillHints: [_registro ? AutofillHints.newPassword : AutofillHints.password],
                    textInputAction: _registro ? TextInputAction.next : TextInputAction.done,
                    onSubmitted: (_) => _registro ? null : _entrarConClave(),
                    decoration: InputDecoration(
                      labelText: tr(_registro ? 'Contraseña nueva (mínimo 8 caracteres)' : 'Contraseña'),
                      prefixIcon: const Icon(Icons.key_outlined),
                      suffixIcon: IconButton(
                        tooltip: tr(_verClave ? 'Ocultar' : 'Mostrar'),
                        icon: Icon(_verClave ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                        onPressed: () => setState(() => _verClave = !_verClave),
                      ),
                    ),
                  ),
                  if (_registro) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _clave2,
                      obscureText: !_verClave,
                      autofillHints: const [AutofillHints.newPassword],
                      onSubmitted: (_) => _crearCuenta(),
                      decoration: InputDecoration(
                          labelText: tr('Repite la contraseña'), prefixIcon: const Icon(Icons.key_outlined)),
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: _enviando ? null : _crearCuenta,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(tr(_enviando ? 'Creando cuenta…' : 'Crear cuenta')),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _enviando ? null : () => setState(() => _registro = false),
                      child: const Tx('¿Ya tienes cuenta? Entrar'),
                    ),
                  ] else ...[
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(onPressed: _enviando ? null : _olvide, child: const Tx('¿Has olvidado la contraseña?')),
                    ),
                    FilledButton(
                      onPressed: _enviando ? null : _entrarConClave,
                      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(tr(_enviando ? 'Entrando…' : 'Entrar')),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _enviando ? null : () => setState(() => _registro = true),
                      child: const Tx('¿Primera vez? Crear cuenta nueva'),
                    ),
                  ],
                  const SizedBox(height: 28),
                  // Condiciones y privacidad, visibles antes de entrar
                  Text.rich(
                    TextSpan(style: t.bodySmall, children: [
                      TextSpan(text: '${tr('Al continuar aceptas las')} '),
                      TextSpan(
                        text: tr('Condiciones del servicio'),
                        style: TextStyle(color: cs.primary, decoration: TextDecoration.underline),
                        recognizer: _tapCondiciones,
                      ),
                      TextSpan(text: ' ${tr('y la')} '),
                      TextSpan(
                        text: tr('Política de privacidad'),
                        style: TextStyle(color: cs.primary, decoration: TextDecoration.underline),
                        recognizer: _tapPrivacidad,
                      ),
                      const TextSpan(text: '.'),
                    ]),
                    textAlign: TextAlign.center,
                  ),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// «G» de Google en sus cuatro colores (sin depender de imágenes externas).
class _LogoGoogle extends StatelessWidget {
  const _LogoGoogle();

  @override
  Widget build(BuildContext context) => const SizedBox(width: 20, height: 20, child: CustomPaint(painter: _PintorG()));
}

class _PintorG extends CustomPainter {
  const _PintorG();

  @override
  void paint(Canvas c, Size s) {
    final r = Offset.zero & s;
    final w = s.width * 0.2;
    final arco = r.deflate(w / 2);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w;
    const pi = 3.141592653589793;
    // Rojo arriba, amarillo a la izquierda abajo, verde abajo, azul a la derecha
    p.color = const Color(0xFFEA4335);
    c.drawArc(arco, -pi * 0.78, pi * 0.55, false, p);
    p.color = const Color(0xFFFBBC05);
    c.drawArc(arco, pi * 0.72, pi * 0.52, false, p);
    p.color = const Color(0xFF34A853);
    c.drawArc(arco, pi * 0.22, pi * 0.52, false, p);
    p.color = const Color(0xFF4285F4);
    c.drawArc(arco, -pi * 0.22, pi * 0.44, false, p);
    final barra = Paint()..color = const Color(0xFF4285F4);
    c.drawRect(Rect.fromLTWH(s.width * 0.5, s.height * 0.5 - w / 2, s.width * 0.5 - w / 4, w), barra);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Aviso cuando se vuelve de un enlace de correo que no ha funcionado.
class _AvisoEnlace extends StatelessWidget {
  const _AvisoEnlace({required this.caducado, required this.onReenviar});
  final bool caducado;
  final VoidCallback? onReenviar;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.zero,
      color: cs.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(Icons.link_off, color: cs.onErrorContainer),
            const SizedBox(width: 10),
            Expanded(
              child: Tx(caducado ? 'El enlace del correo ha caducado o ya se usó' : 'El enlace del correo no ha funcionado',
                  style: t.titleSmall?.copyWith(color: cs.onErrorContainer)),
            ),
          ]),
          const SizedBox(height: 8),
          Tx('Si ya confirmaste tu cuenta, entra con tu correo y tu contraseña. Si no, escribe tu correo abajo y pide otro enlace. '
              'Para cambiar la contraseña, usa «¿Has olvidado la contraseña?».',
              style: t.bodyMedium?.copyWith(color: cs.onErrorContainer)),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: onReenviar,
            icon: const Icon(Icons.mark_email_unread_outlined, size: 18),
            label: const Tx('Enviar otro enlace'),
          ),
        ]),
      ),
    );
  }
}
