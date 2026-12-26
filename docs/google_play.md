# Publicar en Google Play (al día: 26-12-2026)

**Decidido:** sale sin anuncios, sin compras, sin porra y sin la app del reloj.

## Hecho (v0.9.137 y v0.9.138)
- Sin publicidad: fuera el SDK de AdMob y el permiso de identificador publicitario. Interruptor en `core/ventajas.dart` (`hayAnuncios`).
- La tienda es solo «Canjear un código».
- Sin permiso de contactos: se usa el selector de Android.
- Política de privacidad y condiciones al día (versión 2026-12-26): www.pachangafantasy.com/privacidad
- Seguridad (migración 0121): vistas de solo lectura, funciones cerradas sin sesión, fila de las ligas abiertas solo para sus miembros, y la edad en vez de la fecha de nacimiento.
- La versión de Google Play (`TIENDA=play`) manda a Google Play para actualizar, no a GitHub (Google no deja actualizar por fuera).
- Apunta a Android 16 (API 36), lo que se exige a las apps nuevas.
- Sin porra (v0.9.138). No se ha borrado nada: el historial sigue guardado. Para que vuelva: `hayPorra = true` en `data/models.dart`, `update config_app set porra_global = true;`, las condiciones de la web y el cuestionario de contenido de Google (apuestas simuladas: sí).
- Cuenta de prueba para los revisores: `davidvives90+revision@gmail.com` («Alex Prueba»), con la liga privada «Liga de ejemplo»: 13 jugadores inventados, 6 partidos jugados, uno con equipos hechos y uno abierto. Se creó con `herramientas/cuenta_revision.sql`.
- Imágenes de la ficha: icono 512, portada 1024×500 y 7 capturas.

## Le toca a David
0. Poner la contraseña de la cuenta de prueba: en la pantalla de entrada (mejor en una ventana privada del navegador), escribir `davidvives90+revision@gmail.com` y pulsar «¿Has olvidado la contraseña?». El enlace llega al Gmail de siempre. La contraseña se escribe solo en Play Console › Acceso a la app.
1. Cuenta de desarrollador (25 $, pago único) y verificar la identidad.
2. Clave de firma, en un ordenador con Java:
   ```
   keytool -genkey -v -keystore subida.jks -keyalg RSA -keysize 2048 -validity 10000 -alias subida
   base64 -w0 subida.jks > subida.b64        (en Mac: base64 -i subida.jks -o subida.b64)
   ```
   Guardar `subida.jks` y sus contraseñas en dos sitios. No mandarlas por chat.
3. GitHub › Settings › Secrets and variables › Actions: `ANDROID_KEYSTORE_BASE64` (el contenido de subida.b64), `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` (subida) y `ANDROID_KEY_PASSWORD`. La siguiente compilación deja el archivo .aab para subir.
4. Crear la app en Play Console, rellenar la ficha y los cuestionarios (abajo) y abrir la prueba cerrada: 12 probadores apuntados 14 días seguidos (mejor 15 o más).
5. Avisar a quien ya tenga la app: hay que desinstalarla una vez, porque cambia la firma. No se pierde nada.

## Falta por decidir o hacer
- **Reportar y bloquear a un jugador** dentro de una liga. Google lo pide a las apps donde la gente sube fotos y textos. Maqueta hecha (26-12), pendiente del visto bueno: https://claude.ai/artifact/B3prExTV11RVJvJ65wAxeo
- Base de datos: aplicar la migración 0123 y `porra_global = false` (esconde los logros de la porra y la apaga también en las versiones viejas).
- Cerrar el acceso antiguo «admin1…admin5» (`config_pruebas.activo = false`) antes de publicar.
- Una cuenta solo puede estar abierta en un móvil y un navegador a la vez: si dos revisores entran con la de prueba, uno echa al otro. Valorar una excepción para esa cuenta.
- Al pasar todos a la versión de Google Play: subir `config_app.version_minima_android` a 137 y aplicar `supabase/pendientes/perfil_privado_cierre.sql` (cierra del todo el teléfono y la fecha de nacimiento en la API; las versiones viejas dejarían de funcionar).
- Tras subir a Play: con la firma de Google, comprobar «Continuar con Google» y los enlaces que abren la app.

## Ficha
**Nombre (30):** Pachanga Fantasy

**Descripción breve (80):** Organiza tus partidos con amigos y jugad vuestra propia liga Fantasy

**Descripción completa:**
¿Otra vez contando quién viene por WhatsApp? Pachanga Fantasy organiza vuestros partidos y los convierte en una liga Fantasy entre amigos.

ORGANIZA EL PARTIDO
• Convocatoria con plazas, reservas y lista de espera. Cada uno dice «Voy» o «No voy».
• Equipos igualados según el nivel de cada jugador, o a turnos entre capitanes.
• Cuentas claras: cuánto paga cada uno, quién debe y el bote del equipo.
• Avisos y recordatorios, y la convocatoria lista para copiar en vuestro grupo.

DESPUÉS DE JUGAR
• Resultado, goles y asistencias en un acta sencilla.
• Votación en un minuto: podio y MVP.
• Estadísticas de cada jugador, rachas y palmarés de cada temporada.

VUESTRA LIGA FANTASY
• Ficha, vende y paga la cláusula de tus propios compañeros.
• Haz tu alineación: puntúan por lo que hacen en el partido de verdad.
• Todo con dinero ficticio. Si no os interesa, se desactiva.

TORNEOS
• Liguilla, eliminatorias y divisiones, con calendario, clasificación, sanciones y modo árbitro.

BUSCA PARTIDO
• Encuentra partidos a los que les falta gente y ligas abiertas en tu ciudad.

Fútbol, baloncesto, voleibol, waterpolo y otros deportes de equipo. En español, catalán, gallego, euskera, inglés, alemán, italiano, neerlandés y francés.

Sin anuncios.

**Categoría:** Deportes · **Correo:** el de contacto · **Web:** www.pachangafantasy.com

## Cuestionarios
- **Anuncios:** no. **Compras:** no. **Identificador publicitario:** no.
- **Acceso a la app:** necesita cuenta → dar la cuenta de prueba.
- **Público objetivo:** 16-17 y 18 o más. No marcar menores de 13.
- **Clasificación de contenido:** sin violencia, sexo ni drogas. **Los usuarios interactúan: sí. Comparten contenido: sí. Apuestas con dinero real: no. Apuestas simuladas: no** (la porra no está en esta versión; si vuelve, hay que cambiar esta respuesta).
- **Borrar la cuenta:** www.pachangafantasy.com/borrar-cuenta

### Seguridad de los datos
Cifrado en tránsito: sí. Se puede pedir el borrado: sí. No se comparte ni se vende ningún dato.

| Dato | Para qué | Opcional |
|---|---|---|
| Nombre | Funciones de la app, cuenta | No |
| Correo electrónico | Cuenta | No |
| Teléfono | Funciones de la app | Sí |
| Otra información personal (fecha de nacimiento, ciudad) | Funciones de la app | Sí |
| Fotos (perfil, escudo, facturas) | Funciones de la app | Sí |
| Información financiera: otra (quién ha pagado y quién debe) | Funciones de la app | No |
| Actividad en la app y otro contenido del usuario (votos, normas, encuestas) | Funciones de la app | No |
| Registros de fallos | Análisis | Sí |
| Identificador de dispositivo (avisos y sesión) | Funciones de la app, seguridad | No |

No se recogen: ubicación, contactos (la persona elegida solo se usa en el móvil; si el administrador la añade, se guarda su nombre) ni calendario (solo se escribe en el móvil).
