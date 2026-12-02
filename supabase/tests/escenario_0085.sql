-- 0085: los céntimos sobrantes se reparten de uno en uno
do $$
declare r jsonb;
begin
  r := _caja_repartir(10, '{"a":1,"b":1,"c":1}');
  assert (select sum((v #>> '{}')::numeric) from jsonb_each(r) x(k,v)) = 10, 'suma 10';
  assert (select max((v #>> '{}')::numeric) - min((v #>> '{}')::numeric) from jsonb_each(r) x(k,v)) <= 0.01, 'diferencia 1 céntimo';
  r := _caja_repartir(100, '{"a":1,"b":1,"c":1,"d":1,"e":1,"f":1,"g":1}');
  assert (select sum((v #>> '{}')::numeric) from jsonb_each(r) x(k,v)) = 100, 'suma 100';
  assert (select max((v #>> '{}')::numeric) - min((v #>> '{}')::numeric) from jsonb_each(r) x(k,v)) <= 0.01, 'dif 7';
  r := _caja_repartir(50, '{"a":2,"b":1}');
  assert (r->>'a')::numeric = 33.33 and (r->>'b')::numeric = 16.67, 'pesos: ' || r::text;
  raise notice 'escenario_0085 OK';
end $$;
