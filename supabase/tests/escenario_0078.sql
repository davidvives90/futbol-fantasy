-- 0078 · Avisos traducidos y clausulazos bloqueados el día de partido
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select t_check(traducir_aviso('💥 ¡ZAS, CLAUSULAZO!', 'en') = '💥 BOOM, CLAUSE RAID!', 'Clausulazo en inglés');
select t_check(traducir_aviso('Pepe te ha quitado a Juan pagando su cláusula: 12,5 M para ti', 'ca')
               = 'Pepe t’ha pres Juan pagant la seva clàusula: 12,5 M per a tu', 'Cuerpo del clausulazo en catalán');
select t_check(traducir_aviso('Partido del lun 07/12 18:00: responde con un toque', 'en') = 'Match on Mon 07/12 18:00: reply with one tap', 'Recordatorio en inglés (con el día)');
select t_check(traducir_aviso('Han pujado 5 M por Pepe', 'fr') = 'Quelqu’un a offert 5 M pour Pepe', 'Subasta en francés');
select t_check((select count(distinct idioma) from avisos_traducciones where orden < 0) = 8, 'Ocho idiomas');
-- Bloqueo: un partido hoy, dentro de una hora
select l.id as lg from ligas l limit 1 \gset
insert into partidos (liga_id, fecha_hora, plazas, num_equipos) values (:'lg', now() + interval '1 hour', 10, 2);
select t_check(clausulas_bloqueadas_hasta(:'lg') is not null
               or (now() at time zone 'Europe/Madrid')::date <> ((now() + interval '1 hour') at time zone 'Europe/Madrid')::date,
               'Día de partido: cláusulas bloqueadas');
delete from partidos where liga_id = :'lg' and fecha_hora > now() + interval '59 minutes' and fecha_hora < now() + interval '61 minutes';
