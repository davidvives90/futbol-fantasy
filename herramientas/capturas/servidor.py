# Emulador mínimo de Supabase (auth + PostgREST) sobre la base local de demostración, y web estática.
import json, re, os, threading, base64, time, urllib.parse, sys, mimetypes
from http.server import ThreadingHTTPServer, BaseHTTPRequestHandler
import psycopg2, psycopg2.pool, psycopg2.extensions as X
D=json.load(open('/tmp/demo/ids.json')); WEB=sys.argv[1]
pool=psycopg2.pool.ThreadedConnectionPool(1,20,host='/var/run/postgresql',user='postgres',dbname='ff_demo')
sem=threading.Semaphore(16)
FN={}
def fn(c,n):
    if n not in FN:
        c.execute("""select p.oid, proretset, t.typname, t.typtype, proargnames, (select array_agg(format_type(x,null) order by o) from unnest(proargtypes::oid[]) with ordinality u(x,o))
          from pg_proc p join pg_type t on t.oid=prorettype join pg_namespace s on s.oid=pronamespace where s.nspname='public' and proname=%s order by pronargs desc""",(n,)); FN[n]=c.fetchall()
    return FN[n]
def val(v,t):
    if v is None: return None
    if t in('json','jsonb'): return json.dumps(v)
    if t.endswith('[]') and isinstance(v,list): return v
    if isinstance(v,(dict,list)): return json.dumps(v)
    return v
Q=lambda s:'"'+s.replace('"','')+'"'
EMB={'perfil':('perfiles','perfil_id'),'liga':('ligas','liga_id'),'partido':('partidos','partido_id'),'temporada':('temporadas_cerradas','temporada_id')}
def select(sel,tab):
    sel=re.sub(r'\s','',sel or '*'); out=[]; i=0
    parts=[];d=0;b=''
    for ch in sel:
        if ch==',' and d==0: parts.append(b); b=''; continue
        d+=(ch=='(')-(ch==')'); b+=ch
    parts.append(b)
    for p in parts:
        m=re.match(r'(?:(\w+):)?(\w+)(?:!\w+)?\((.*)\)$',p)
        if m:
            al=m[1] or m[2]; t,fk=EMB[al]
            cols='*' if m[3]=='*' else ','.join(Q(x) for x in m[3].split(','))
            out.append(f'(select to_jsonb(z) from (select {cols} from {Q(t)} e where e.id=t.{Q(fk)}) z) as {Q(al)}')
        else: out.append('t.*' if p=='*' else 't.'+Q(p))
    return ','.join(out)
OPS=dict(eq='=',neq='<>',gt='>',gte='>=',lt='<',lte='<=',like='like',ilike='ilike')
def cond(col,e,a):
    neg=''
    if e.startswith('not.'): neg='not '; e=e[4:]
    op,_,v=e.partition('.')
    c='t.'+Q(col)
    if op=='is': return f'{neg}({c} is {dict(null="null",true="true",false="false")[v]})'
    if op=='in':
        L=[x.strip('"') for x in v.strip('()').split(',') if x]; a.append(L); return f'{neg}({c}::text = any(%s))'
    a.append(v.replace('*','%') if op in('like','ilike') else v)
    return f'{neg}({c} {OPS[op]} %s)' if op not in('like','ilike') else f'{neg}({c}::text {OPS[op]} %s)'
class H(BaseHTTPRequestHandler):
    protocol_version='HTTP/1.1'
    def log_message(s,*a): pass
    def out(s,code,b,ct='application/json; charset=utf-8',extra={}):
        if not isinstance(b,bytes): b=json.dumps(b,default=str).encode()
        s.send_response(code); s.send_header('content-type',ct); s.send_header('content-length',str(len(b)))
        s.send_header('access-control-allow-origin','*'); s.send_header('access-control-allow-headers','*'); s.send_header('access-control-allow-methods','*'); s.send_header('access-control-expose-headers','*')
        for k,v in extra.items(): s.send_header(k,v)
        s.end_headers(); s.wfile.write(b)
    def do_OPTIONS(s): s.out(200,b'')
    def go(s):
        n=int(s.headers.get('content-length') or 0); body=s.rfile.read(n) if n else b''
        u=urllib.parse.urlsplit(s.path); p=u.path; qs=urllib.parse.parse_qsl(u.query,keep_blank_values=True)
        if p.startswith('/auth/v1/'):
            uid=s.uid()
            return s.out(200,dict(id=uid,aud='authenticated',role='authenticated',email='demo@example.com',app_metadata={},user_metadata={},identities=[],created_at='2026-08-01T00:00:00Z'))
        if p.startswith('/rest/v1/'): return s.rest(p[9:],qs,body)
        if p.startswith('/storage') or p.startswith('/functions') or p.startswith('/realtime'): return s.out(200,[])
        f=os.path.normpath(WEB+p); f=f if os.path.isfile(f) else os.path.join(f,'index.html')
        if not f.startswith(WEB) or not os.path.isfile(f): return s.out(404,b'no','text/plain')
        ct=mimetypes.guess_type(f)[0] or 'application/octet-stream'
        if f.endswith('.wasm'): ct='application/wasm'
        s.out(200,open(f,'rb').read(),ct)
    do_GET=do_POST=do_PATCH=do_DELETE=do_PUT=go
    def uid(s):
        try:
            t=s.headers.get('authorization','').split('.')[1]; return json.loads(base64.urlsafe_b64decode(t+'==='))['sub']
        except Exception: return ''
    def rest(s,path,qs,body):
        uid=s.uid(); one='vnd.pgrst.object' in (s.headers.get('accept') or '')
        with sem:
            k=pool.getconn()
            try:
                c=k.cursor(); c.execute("select set_config('request.jwt.claim.sub',%s,true), set_config('ff.sin_humor','1',true)",(uid,)); 
                if path.startswith('rpc/'):
                    n=path[4:]; ar=(json.loads(body) or {}) if body else dict(qs); F=fn(c,n)
                    F=[f for f in F if set(ar)<=set(f[4] or [])] or F
                    if not F: raise Exception('no existe '+n)
                    _,srf,tn,tt,names,types=F[0]; types=types or []
                    c.execute('set local role '+('authenticated' if uid else 'anon'))
                    a=[val(v,types[(names or []).index(x)]) for x,v in ar.items()]
                    call=f'{Q(n)}('+','.join(f'{Q(x)} => %s::{types[(names or []).index(x)]}' for x in ar)+')'
                    if tn=='void': c.execute('select '+call,a); r=None
                    elif srf and tt!='c' and tn!='record': c.execute(f'select coalesce(jsonb_agg(x),\'[]\') from {call} x',a); r=c.fetchone()[0]
                    elif srf: c.execute(f'select coalesce(jsonb_agg(to_jsonb(x)),\'[]\') from {call} x',a); r=c.fetchone()[0]
                    else: c.execute(f'select to_jsonb({call})',a); r=c.fetchone()[0]
                    k.commit(); return s.out(200,r) if tn!='void' else s.out(204,b'')
                c.execute('set local role '+('authenticated' if uid else 'anon'))
                sel='*';o='';lim='';w=[];a=[]
                for x,v in qs:
                    if x=='select': sel=v
                    elif x=='order': o=' order by '+','.join('t.'+Q(z.split('.')[0])+(' desc' if '.desc' in z else ' asc')+(' nulls last' if 'nullslast' in z else ' nulls first' if 'nullsfirst' in z else '') for z in v.split(','))
                    elif x=='limit': lim=f' limit {int(v)}'
                    elif x in('offset','columns','on_conflict'): pass
                    elif x=='or': w.append('('+' or '.join(cond(z.split('.')[0],z.split('.',1)[1],a) for z in v.strip('()').split(','))+')')
                    else: w.append(cond(x,v,a))
                W=(' where '+' and '.join(w)) if w else ''
                if s.command=='GET':
                    c.execute(f'select coalesce(jsonb_agg(to_jsonb(r)),\'[]\') from (select {select(sel,path)} from {Q(path)} t{W}{o}{lim}) r',a); r=c.fetchone()[0]; k.commit()
                    if one:
                        if len(r)!=1: return s.out(406,dict(code='PGRST116',message='0 rows',details=f'Results contain {len(r)} rows',hint=None))
                        return s.out(200,r[0])
                    return s.out(200,r)
                k.rollback(); return s.out(204,b'')   # la demo no escribe en tablas
            except Exception as e:
                k.rollback(); msg=getattr(getattr(e,'diag',None),'message_primary',None) or str(e)
                print(path,'→',msg[:200],flush=True); return s.out(400,dict(code=getattr(e,'pgcode','') or 'P0001',message=msg,details=None,hint=None))
            finally: pool.putconn(k)
ThreadingHTTPServer(('127.0.0.1',8899),H).serve_forever()
