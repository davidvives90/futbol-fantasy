import glob,os,json,re
import numpy as np
from PIL import Image
T={'01':'Entrar y empezar','02':'Inicio','03':'Partido','04':'Estadísticas y logros','05':'Fantasy','06':'Caja y pagos','07':'Liga y ajustes','08':'Torneos','09':'Buscar, crear y unirse','10':'Perfil, avisos y ayuda','11':'Otro deporte: baloncesto','12':'Modo oscuro'}
N={'01_01':'Entrar','01_02':'Crear cuenta','01_03':'Sin liga todavía','01_04':'Guía de bienvenida','02_01':'Inicio (administrador)','02_02':'Inicio (jugador)','02_03':'Más: buscar, crear o unirte','02_04':'Avisos','03_01':'Votación, ya enviado (admin)','03_02':'Equipos hechos','03_03':'Convocatoria (admin)','03_04':'Partido cerrado','03_05':'Nuevo partido','03_06':'Programar temporada','03_07':'Rellenar acta y votar (jugador)','03_08':'Convocatoria (jugador)','03_09':'Gestionar partido','03_10':'Menú del partido','03_11':'Revisión del acta (admin)','03_12':'Modo árbitro','03_13':'Lista completa','03_14':'Porra',
'04_01':'Mis estadísticas','04_01b':'Toda la liga','04_02':'Estadísticas de un jugador','04_03':'Ficha del jugador','04_04':'Logros','04_05':'Palmarés','04_06':'Gala de la temporada','04_06b':'Gala: campeón','04_06c':'Gala: más MVP','05_01':'Mi equipo','05_02':'Mercado','05_03':'Actividad','05_04':'Clasificación','05_05':'Ofertas','05_06':'Jugador del mercado','06_01':'Mi caja','06_02':'Pagar','06_03':'Bote del equipo','06_04':'Gestionar la caja: meses','06_05':'Gestionar la caja: quién debe','06_06':'Cuentas por mes',
'07_01':'Liga','07_02':'Ajustes de la liga','07_03':'Editar liga','07_04':'Jugadores','07_05':'Reglas','07_06':'Espectadores','07_07':'Gente de fuera','07_08':'Equipaciones','07_09':'Color y logotipo','07_10':'Importar historial','07_11':'Asistente de la liga','07_12':'Reglamento','07_13':'Reglas del deporte','07_14':'Votaciones','07_15':'Asistencia y bajas','07_16':'Puntuación','07_17':'Convocatoria y equipos','07_18':'Pagos','07_19':'Ajustes Fantasy','07_20':'Asistente Fantasy',
'08_01':'Torneos','08_02':'Nuevo torneo','08_03':'Clasificación','08_04':'Calendario','08_05':'Jugadores','08_06':'Equipos','08_07':'Fantasy del torneo','08_08':'Menú del organizador','08_09':'Personas del torneo','08_10':'Ficha del partido','08_11':'Resultado, fecha y campo','08_12':'Acta','08_13':'Modo árbitro del torneo','08_14':'Enlace público: clasificación','08_15':'Enlace público: partidos',
'09_01':'Buscar partido','09_02':'Disponible para jugar','09_03':'Buscador','09_04':'Buscar ligas','09_05':'Unirse con código','09_06':'Crear liga: deporte','09_07':'Crear liga: modo','09_08':'Crear liga: nombre','10_01':'Mi perfil','10_01b':'Mi perfil (final)','10_02':'Editar perfil','10_03':'Avisos','10_04':'Guía y normas','10_05':'Preguntas frecuentes','10_06':'Privacidad y datos','10_07':'Tienda','10_08':'Contraseña','10_09':'Bienvenida a la liga','10_10':'Qué avisos quiero',
'11_01':'Inicio','11_02':'Liga de baloncesto','11_03':'Reglas del deporte','12_01':'Inicio','12_02':'Fantasy','12_03':'Estadísticas','12_04':'Liga','12_05':'Convocatoria','12_06':'Torneo'}
for f in glob.glob('/tmp/gal/img/*'): os.remove(f)
g={}
for f in sorted(glob.glob('/tmp/capturas/*.png')):
    n=os.path.basename(f)[:-4]; m=re.match(r'(\d\d_\d\d[bc]?)_(.*?)(?:_(\d))?$',n); g.setdefault(m[1],[]).append((int(m[3] or 1),f))
L=[];tot=0;c={}
for k in sorted(g):
    if k in('01_05','01_06','10_03'): continue
    ims=[];ant=None
    for _,f in sorted(g[k]):
        im=Image.open(f).convert('RGB'); a=np.asarray(im.convert('L').resize((195,422)),dtype=float)
        if ant is not None and (abs(a-ant)>12).mean()<.05: continue
        ant=a; out=f'{k}-{len(ims)+1}.webp'; im.resize((585,1266),Image.LANCZOS).save('/tmp/gal/img/'+out,quality=80,method=5); ims.append(out); tot+=1
    s=k[:2]; c[s]=c.get(s,0)+1; L.append(dict(s=s,n=f'{int(s)}.{c[s]}',t=N[k],i=ims))
json.dump([dict(id=s,t=T[s],p=[{k:x[k] for k in 'nti'} for x in L if x['s']==s]) for s in T],open('/tmp/gal/d.json','w'),ensure_ascii=False)
for x in L: print(x['n'],x['t'],len(x['i']))
print(tot)
