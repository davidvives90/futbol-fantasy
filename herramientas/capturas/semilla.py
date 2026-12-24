import psycopg2, json, random, uuid, sys
from datetime import datetime, timedelta, timezone
random.seed(7)
A=lambda: None
adm=psycopg2.connect(host='/var/run/postgresql',user='postgres',dbname='postgres'); adm.autocommit=True
c=adm.cursor(); c.execute('drop database if exists ff_demo with (force)'); c.execute('create database ff_demo template ff_test'); adm.close()
cn=psycopg2.connect(host='/var/run/postgresql',user='postgres',dbname='ff_demo'); cn.autocommit=True; c=cn.cursor()
def q(s,*a):
    c.execute(s,a or None); return c.fetchall() if c.description else None
def v(s,*a): r=q(s,*a); return r[0][0] if r else None
q("select set_config('ff.sin_humor','1',false)")
q("delete from torneos"); q("delete from ligas"); q("delete from auth.users")
for t in ['errores_app','facturas']: 
    try: q('delete from '+t)
    except Exception as e: print(t,e)
def como(u): q("select set_config('request.jwt.claim.sub',%s,false)",str(u) if u else '')
J=J_=lambda x: json.dumps(x)
G=[('David Vives','portero',1),('Marc Soler','defensa',4),('Pau Ferrer','medio',8),('Jordi Puig','delantero',9),('Àlex Romero','medio',10),('Sergio Molina','defensa',5),
('Toni Vidal','delantero',11),('Hugo Ramos','medio',6),('Nil Costa','defensa',3),('Carles Bosch','portero',13),('Iván Ortega','delantero',7),('Raúl Peña','medio',14),('Dani Serra','defensa',2),('Biel Roca','delantero',17),('Óscar Gil','medio',20),('Marta León','medio',21),('Laura Pons','defensa',22)]
U=[]
for i,(n,p,d) in enumerate(G):
    u=str(uuid.uuid5(uuid.NAMESPACE_DNS,f'demo{i}')); U.append(u)
    q("insert into auth.users(id,email,created_at,last_sign_in_at) values(%s,%s,now()-interval '120 days',now())",u,f'demo{i}@example.com')
    como(u); q("insert into perfiles(id,nombre,posicion,dorsal,ciudad,fecha_nacimiento,telefono) values(%s,%s,%s,%s,'Barcelona','1990-05-12',%s) on conflict(id) do update set nombre=excluded.nombre,posicion=excluded.posicion,dorsal=excluded.dorsal,ciudad=excluded.ciudad,fecha_nacimiento=excluded.fecha_nacimiento",u,n,p,d,f'600 000 0{i:02d}')
    try: q("select registrar_consentimiento((politica_vigente()).version,false,false,'web')")
    except Exception as e: print('cons',e)
def liga(admin,nombre,jug,ext):
    como(admin); l=v("select crear_liga(%s)",J({'nombre':nombre,'ciudad':'Barcelona','campo_nombre':'Poliesportiu Can Ricart','precio_estimado':5,'jugadores_por_equipo':jug,'num_equipos':2,'visibilidad':'publica','requiere_aprobacion':True}))
    q("update ligas set "+','.join(f"{k}=%s" for k in ext)+" where id=%s",*[J(x) if isinstance(x,(dict,)) else x for x in ext.values()],l); return l
def alta(l,us):
    cod=v("select codigo_invitacion from ligas where id=%s",l)
    for u in us:
        como(u)
        try: q("select unirse(%s)",cod)
        except Exception as e: print('unirse',e)
    q("update miembros set estado='activo' where liga_id=%s",l)
    q("update miembros set rango='fijo', posicion=(select posicion from perfiles p where p.id=perfil_id) where liga_id=%s",l)
    return {u:m for m,u in q("select id,perfil_id from miembros where liga_id=%s",l)}
L=liga(U[0],'Pachanga de los Jueves',7,dict(nivel='medio',modo_convocatoria='apertura',modo_valoracion='podio',solo_mejor=True,modalidad='f7',fantasy_activo=True,modo_inicio='reparto',reparto_inicial=5,valor_base=50,quien_rellena='jugadores',prediccion_activa=True,apertura_aleatoria=False,espectadores_permitidos=True,tarjetas_activas=True,bizum_telefono='600 000 000',fantasy_ver_calidad=True,pista_importe=70,pista_periodo='partido'))
M=alta(L,U[1:15]); como(U[0]); q("select fantasy_modo_sencillo(%s,true)",L)
m=[M[u] for u in U[:15]]
q("update miembros set rango='reserva' where id=%s",m[14])
now=datetime.now(timezone.utc)
def nuevo(f,coste=70):
    como(U[0]); return v("select crear_partido(%s,%s,%s,14::smallint,2::smallint,null,true)",L,f,coste)
def conf(p,ids): 
    for x in ids:
        q("insert into convocatorias(partido_id,miembro_id,estado) values(%s,%s,'confirmado') on conflict(partido_id,miembro_id) do update set estado='confirmado'",p,x)
    q("delete from convocatorias where partido_id=%s and not (miembro_id=any(%s::uuid[]))",p,ids)
FUER={3:3,6:3,10:3,4:2,2:2,13:2,7:1,11:1}
def equipos(p,k,ids):
    como(U[0]); gk=[x for x in ids if x in (m[0],m[9])]; r=[x for x in ids if x not in gk]; random.shuffle(r)
    a=gk[:1]+r[:7-len(gk[:1])]; b=[x for x in ids if x not in a]
    q("select guardar_equipos(%s,%s)",p,J({**{x:1 for x in a},**{x:2 for x in b}})); return a,b
def acta(p,a,b):
    gl,gv=random.randint(1,6),random.randint(1,6); jug={x:[0,0] for x in a+b}
    for eq,g in ((a,gl),(b,gv)):
        w=[1+4*FUER.get(m.index(x),0) if x not in (m[0],m[9]) else 0 for x in eq]
        for _ in range(g):
            x=random.choices(eq,w)[0]; jug[x][0]+=1
            y=random.choice([z for z in eq if z!=x])
            if random.random()<.75: jug[y][1]+=1
    como(U[0]); q("select enviar_post_partido(%s,%s,%s,null,null,null)",p,J([{'n':1,'goles_local':gl,'goles_visitante':gv}]),J([dict(sujeto_id=x,goles=g,asistencias=s,autogoles=0,paradas_clave=0,penaltis_parados=0,penaltis_fallados=0) for x,(g,s) in jug.items()]))
    return jug
def votos(p,jug,n):
    orden=sorted(jug,key=lambda x:-(jug[x][0]*2+jug[x][1]+random.random()))
    for x in list(jug)[:n]:
        u=[k for k,z in M.items() if z==x][0]; como(u)
        d=[y for y in orden[:3] if y!=x]; 
        q("select enviar_post_partido(%s,null,null,null,null,%s::uuid[])",p,[random.choices(d,[5,2,1][:len(d)])[0]])
base=now.replace(hour=19,minute=30,second=0,microsecond=0)
ult=base-timedelta(days=(base.weekday()-3)%7 or 7)
for k in range(9,0,-1):
    f=ult-timedelta(days=7*(k-1)); p=nuevo(f)
    ids=m[:14] if k%3 else m[:11]+m[12:15]
    conf(p,ids); a,b=equipos(p,k,ids); q("select marcar_jugado(%s)",p); j=acta(p,a,b); votos(p,j,11); como(U[0])
    r=v("select cerrar_post_partido(%s)",p); print(k,f.date(),r)
    q("update partidos set creado_en=%s where id=%s",f-timedelta(days=6),p) if v("select 1 from information_schema.columns where table_name='partidos' and column_name='creado_en'") else 0
    if k==5:
        for u in U[1:15]:
            como(u); q("select entrar_fantasy(%s)",L)
        como(U[0]); q("select entrar_fantasy(%s)",L)
# por votar (ayer), equipos hechos (pasado mañana) y convocatoria abierta
pv=nuevo(base-timedelta(days=1)); conf(pv,m[:14]); a,b=equipos(pv,0,m[:14]); q("select marcar_jugado(%s)",pv); j=acta(pv,a,b); votos(pv,dict(list(j.items())[3:]),4)
pe=nuevo(base+timedelta(days=2)); conf(pe,m[:14]); equipos(pe,0,m[:14])
pa=nuevo(base+timedelta(days=9))
q("update convocatorias set estado='confirmado' where partido_id=%s and miembro_id=any(%s::uuid[])",pa,m[1:9])
q("update convocatorias set estado='baja' where partido_id=%s and miembro_id=any(%s::uuid[])",pa,m[9:11])
for i,imp in ((1,20),(2,15),(3,30),(4,10),(5,20),(6,5),(8,40)):
    como(U[0]); q("select registrar_pago(%s,%s,null,'Bizum','pago')",m[i],imp)
q("select registrar_pago(%s,45,null,'Bizum','pago')",m[0])
q("update movimientos mv set fecha=p.fecha_hora+interval '2 hours' from partidos p where p.id=mv.partido_id")
como(U[7]); q("select avisar_pago(%s,15,'bizum','Los tres últimos')",L)
como(U[0])
def t(s,*a):
    try: return v(s,*a)
    except Exception as e: print('!!',s[:70],str(e)[:200])
t("select bote_crear_objetivo(%s,'Petos nuevos',60)",L); t("select bote_aportar(%s,25,'Lo que sobró de noviembre')",L)
t("select crear_votacion(%s,'¿Jugamos el 2 de enero?','Hay pista libre a las 20:30',%s,%s)",L,J(['Sí','No','Más tarde']),now+timedelta(days=5))
t("select registrar_ausencia(%s,current_date,current_date+20,'lesion','Tobillo')",m[12])
t("update ligas set normas='1. Puntualidad: a las 20:25 en el campo.\n2. Si te das de baja el mismo día, busca sustituto.\n3. Se paga por Bizum antes del domingo.' where id=%s",L)
# otra liga: baloncesto
L2=liga(U[1],'Basket Gràcia',5,dict(deporte='baloncesto',nivel='basico',modo_convocatoria='apertura',modo_valoracion='podio',solo_mejor=True)); alta(L2,[U[0]]+U[2:8])
# pública para buscar, con plazas
L3=liga(U[15],'Futbol 7 Poblenou',7,dict(modalidad='f7',modo_convocatoria='apertura')); alta(L3,U[8:12]); como(U[15])
p3=v("select crear_partido(%s,%s,70,14::smallint,2::smallint,null,true)",L3,base+timedelta(days=4)); t("select publicar_plazas(%s,3::smallint,null,'medio',5)",p3)
# torneo entre ligas, con grupos y eliminatorias
como(U[0])
T=v("select crear_torneo(%s)",J({'nombre':'Copa de Invierno','deporte':'futbol','cuota_equipo':80,'divisiones':[{'nombre':'Primera','bajan':1},{'nombre':'Segunda','suben':1}]}))
cod,cst=q("select codigo,codigo_staff from torneos where id=%s",T)[0]
E=[('Pachanga de los Jueves',L),('Futbol 7 Poblenou',None),('Atlètic Sants',None),('Gòtic United',None),('Real Vallcarca',None),('Barceloneta FC',None),('Unió Clot',None),('Les Corts 7',None)]
E=[(n,l or liga(U[0],n,7,dict(modalidad='f7'))) for n,l in E]; como(U[0])
eq=[v("select inscribir_equipo(%s,%s,%s)",cod,n,l) for n,l in E]
dv=[r[0] for r in q("select id from torneo_divisiones where torneo_id=%s order by orden",T)]
q("update torneo_equipos set estado='inscrito', division_id=case when id=any(%s::uuid[]) then %s::uuid else %s::uuid end, pagado=(random()<.6) where torneo_id=%s",eq[:4],dv[0],dv[1],T)
como(U[0]); print('cal',t("select torneo_generar_calendario(%s,current_date,array['Can Ricart 1','Can Ricart 2'],array['10:00','11:30'],7::smallint)",T))
q("update torneo_partidos set fecha_hora=fecha_hora-interval '11 days' where torneo_id=%s",T)
como(U[8]); q("select unirse_torneo(%s)",cst); como(U[0]); 
SU={e:[random.choice(['Jan','Leo','Eric','Quim','Martí','Arnau','Pol','Guille','Roger','Aitor'])+' '+random.choice(['Mas','Rius','Camps','Sala','Font','Prat']) for _ in range(6)] for e in eq}
ps=q("select id,local,visitante from torneo_partidos where torneo_id=%s and fecha_hora<now() order by fecha_hora",T); print('jugados',len(ps))
rojo=False
for i,(p,l,vi) in enumerate(ps):
    gl,gv=random.randint(0,5),random.randint(0,5); t("select torneo_resultado(%s,%s::smallint,%s::smallint)",p,gl,gv)
    for e,g in ((l,gl),(vi,gv)):
        F={}
        for _ in range(g):
            k=random.choice([1,2,3,4]); F.setdefault(k,dict(goles=0,asistencias=0)); F[k]['goles']+=1
            k2=random.choice([x for x in (1,2,3,4,5) if x!=k]); F.setdefault(k2,dict(goles=0,asistencias=0)); F[k2]['asistencias']+=1
        F.setdefault(0,dict(goles=0,asistencias=0))['portero']=True
        F.setdefault(random.choice([2,5]),dict(goles=0,asistencias=0))['amarillas']=1
        if e==l and i%2==0: F.setdefault(3,dict(goles=0,asistencias=0))['mvp']=True
        if i in (1,3) and e==l: F.setdefault(5,dict(goles=0,asistencias=0))['roja']=True
        t("select torneo_guardar_goles(%s,%s,%s)",p,e,J([{**f,**({'miembro_id':m[k]} if e==eq[0] else {'nombre':SU[e][k]})} for k,f in F.items()]))
q("update torneo_partidos set fecha_hora=date_trunc('hour',now())+interval '2 hours' where id=(select id from torneo_partidos where %s in(local,visitante) and goles_local is null order by fecha_hora limit 1)",eq[0])
for u in U[0:11]:
    como(u); t("select torneo_responder((select id from torneo_partidos where %s in(local,visitante) and goles_local is null order by fecha_hora limit 1),%s)",eq[0],u!=U[4])
como(U[0])
t("select torneo_fantasy_activar(%s,true)",T); t("select torneo_compartir(%s,true,true)",T)
como(U[0]); t("select marcar_actividad()")
B=v("select crear_torneo(%s)",J({'nombre':'Torneig 3x3 Bàsquet','deporte':'baloncesto','divisiones':[{'nombre':'Única'}]}))
q("delete from notificaciones where perfil_id=%s and creado_en<now()-interval '1 day'",U[0])
q('update ligas set sin_publicidad=true')
q("update ligas set porra_activa=true, porra_modo='puntos' where id=%s",L)
q("update notificaciones set leida=true where id not in (select id from notificaciones where perfil_id=%s order by id desc limit 3)",U[0])
json.dump(dict(U=U,L=L,L2=L2,L3=L3,m=m,pv=pv,pe=pe,pa=pa,p3=p3,T=T,B=B,cerrado=str(v("select id from partidos where liga_id=%s and estado::text='cerrado' order by fecha_hora desc limit 1",L)),tok=v("select token_publico from torneos where id=%s",T)),open('/tmp/demo/ids.json','w'))
print(q("select estado,count(*) from partidos where liga_id=%s group by 1",L), v("select count(*) from fantasy_managers where liga_id=%s",L), v("select count(*) from plantillas where liga_id=%s",L), v("select count(*) from movimientos"))
