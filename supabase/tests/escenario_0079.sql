-- 0079 · Logros revisados
\set ON_ERROR_STOP 1
\pset pager off
reset role;
select t_check((select count(distinct familia) from logros_catalogo) = 36, '36 familias de logros');
select t_check((select count(*) from logros_catalogo) = 180, '180 logros');
select t_check(not exists (select familia, idioma from logros_familias_txt group by 1, 2 having count(*) > 1), 'Sin familias repetidas');
select t_check((select count(*) from (select nombre from logros_familias_txt where idioma = 'es' group by nombre having count(*) > 1) x) = 0,
               'Sin nombres repetidos');
select t_check((select count(*) from logros_familias_txt) = 36 * 9, 'Todas las familias en 9 idiomas');
select m.id as mm from miembros m limit 1 \gset
select t_check(metricas_logros(:'mm') ?& array['asistnoche', 'capitan', 'veterano', 'subastas', 'plenos', 'saqueado', 'nota'],
               'Métricas nuevas');
select t_check(nombre_logro('partidos_10') = 'Habitual · Bronce', 'Habitual renombrado');
