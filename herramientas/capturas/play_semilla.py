import sys,re
L=sys.argv[1]; s=open('/tmp/demo/semilla.py').read()
N=['Leo Bravera','Nico Solvar','Teo Marlén','Bruno Cortal','Gael Monver','Santi Olmar','Adri Torvel','Hugo Pradel','Dani Ventor','Marco Ribelo','Izan Castrel','Unai Lumbre','Joel Fontar','Rubén Alvisa','Samu Calder','Vera Lindal','Noa Mirelles']
O=re.findall(r"\('([^']+)','(?:portero|defensa|medio|delantero)',\d+\)",s); assert len(O)==17
for a,b in zip(O,N): s=s.replace(a,b)
R={'Pachanga de los Jueves':('Los del Jueves','Thursday Crew'),'Futbol 7 Poblenou':('Rayo Molino','Mill Rovers'),'Atlètic Sants':('Atlético Farola','Lantern Athletic'),'Gòtic United':('Deportivo Cometa','Comet FC'),'Real Vallcarca':('Unión Tejado','Rooftop Union'),'Barceloneta FC':('Club Brújula','Compass Club'),'Unió Clot':('Los Mirlos','The Blackbirds'),'Les Corts 7':('Peña Limón','Lemon Town'),'Basket Gràcia':('Canasta Norte','North Hoops'),
'Copa de Invierno':('Copa de Invierno','Winter Cup'),'Torneig 3x3 Bàsquet':('3x3 de Primavera','Spring 3x3'),'Poliesportiu Can Ricart':('Campo del Molino','Mill Park'),'Can Ricart 1':('Campo 1','Pitch 1'),'Can Ricart 2':('Campo 2','Pitch 2'),"'Barcelona'":("'Villasol'","'Sunville'"),'Primera':('Primera','Division 1'),'Segunda':('Segunda','Division 2'),'Petos nuevos':('Petos nuevos','New bibs'),'Lo que sobró de noviembre':('Lo que sobró','Left over'),
"'Jan','Leo','Eric','Quim','Martí','Arnau','Pol','Guille','Roger','Aitor'":("'Oto','Lino','Ciro','Beto','Milo','Saúl','Ramo','Tito','Ulis','Eloy'",)*2,"'Mas','Rius','Camps','Sala','Font','Prat'":("'Varel','Domer','Lastro','Pinar','Zalba','Corvel'",)*2}
for k,v in R.items():
    assert k in s,k; s=s.replace(k,v[L=='en'])
a="conf(pe,m[:14]); equipos(pe,0,m[:14])"; assert a in s; s=s.replace(a,"conf(pe,m[:14]); como(U[0]); q('select equipos_automaticos(%s)',pe)")
s=s.replace("(2,15)","(2,45)")
open('/tmp/demo/mk_sem.py','w').write(s)
