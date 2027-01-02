-- Prueba de las politicas de Storage del bucket "senales" y de la validacion de senales.ruta_storage.
-- Todo en una transaccion con ROLLBACK: no deja cambios (tampoco borra tus archivos de verdad).
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_storage.sql
-- Debe mostrar 26 filas en OK. Salen 9 errores de politica esperados (RLS) mientras corre.
\set ON_ERROR_STOP off
\pset footer off
begin;
create temp table r (n int, prueba text, esperado text, obtenido text);
grant all on r to authenticated, anon;

select id::text as u_p7 from auth.users where email = 'paciente007@example.com' \gset
select id::text as u_p21 from auth.users where email = 'paciente021@example.com' \gset
select id::text as u_enf from auth.users where email = 'enfermera@example.com' \gset
select id::text as u_epi from auth.users where email = 'epileptologa@example.com' \gset
select id::text as u_adm from auth.users where email = 'admin@example.com' \gset
select id::text as pid21 from pacientes where codigo = 'P-021' \gset
select id::text as d7 from dispositivos where paciente_id = (select id from pacientes where codigo = 'P-007') limit 1 \gset
select set_config('prueba.d7', :'d7', true) \gset

-- La enfermera de P-007 es ademas SEGUNDO CONTACTO de P-021: ve la crisis, pero no la senal cruda
insert into asignaciones (paciente_id, usuario_id, funcion)
values (:'pid21'::uuid, :'u_enf'::uuid, 'segundo_contacto');

-- Bucket "otro" (existe, pero la politica de "senales" no debe abrirlo)
insert into storage.buckets (id, name) values ('otro', 'otro');

-- Parte de un bucket vacio, aunque tu Storage local ya tenga archivos subidos de verdad.
-- Solo borra dentro de esta transaccion: al final el ROLLBACK los devuelve todos.
select set_config('storage.allow_delete_query', 'true', true) \gset
delete from storage.objects where bucket_id = 'senales';

-- Objetos que ya existen (los sube la clave de servicio): uno de P-021 y uno de P-007
insert into storage.objects (bucket_id, name) values ('senales', 'P-021/E99.bin'), ('senales', 'P-007/E98.bin');

-- Ayuda: intenta guardar una fila de senales por sincronizar_lote y dice si la acepto o la rechazo
create function public.t_intentar(p_ruta text, p_sub boolean, p_t bigint) returns text
language plpgsql as $$
begin
  perform sincronizar_lote(jsonb_build_object('dispositivo_id', current_setting('prueba.d7'),
    'crisis', jsonb_build_array(jsonb_build_object('boot_id', 7, 't_ms_inicio', p_t,
      'inicio', '2026-12-27T20:00:00Z',
      'senales', jsonb_build_array(jsonb_build_object('ruta_storage', p_ruta, 't_desde_ms', 0,
        't_hasta_ms', 1000, 'frecuencia_hz', 50, 'submuestreada', p_sub))))));
  return 'aceptada';
exception when others then
  return 'rechazada ' || sqlstate;
end;
$$;
grant execute on function public.t_intentar(text, boolean, bigint) to authenticated;

-- 1: el bucket es privado y tiene limite de tamano
insert into r select 1, 'bucket privado con limite de tamano', 'false/20971520',
  public::text || '/' || file_size_limit::text from storage.buckets where id = 'senales';

-- 2 a 5: el paciente solo sube a su carpeta y solo en el bucket "senales"
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/E01.bin');
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/E01.sub.json');
release savepoint s;
reset role;
insert into r select 2, 'el paciente sube su .bin y su .sub.json', '2',
  count(*)::text from storage.objects where name in ('P-007/E01.bin', 'P-007/E01.sub.json');

set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-021/E01.bin');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 3, 'el paciente no sube a la carpeta de otro paciente', '0',
  count(*)::text from storage.objects where name = 'P-021/E01.bin';

set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'E01.bin');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 4, 'no se sube sin carpeta de paciente', '0',
  count(*)::text from storage.objects where name = 'E01.bin';

set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('otro', 'P-007/E02.bin');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 5, 'la politica no abre otros buckets', '0',
  count(*)::text from storage.objects where bucket_id = 'otro';

-- 6 y 7: lectura de la enfermera (solo P-007), aunque sea segundo contacto de P-021
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
set local role authenticated;
insert into r select 6, 'la enfermera de P-007 ve sus 3 objetos', '3',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-007/%';
insert into r select 7, 'como segundo contacto de P-021 no ve sus objetos', '0',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-021/%';
insert into r select 8, 'el segundo contacto ve al paciente (ve_paciente) pero no su senal (ve_senales_paciente)',
  'true/false', ve_paciente(:'pid21'::uuid)::text || '/' || ve_senales_paciente(:'pid21'::uuid)::text;
reset role;

-- 9: la epileptologa asignada a los dos pacientes ve todo
select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
insert into r select 9, 'la epileptologa ve los objetos de ambos pacientes', '4',
  count(*)::text from storage.objects where bucket_id = 'senales';
reset role;

-- 10: otro paciente no ve los de P-007
select set_config('request.jwt.claim.sub', :'u_p21', true) \gset
set local role authenticated;
insert into r select 10, 'el paciente P-021 no ve objetos de P-007', '0',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-007/%';
reset role;

-- 11 y 12: el admin lee todo pero no sube; la epileptologa tampoco sube
select set_config('request.jwt.claim.sub', :'u_adm', true) \gset
set local role authenticated;
insert into r select 11, 'el admin ve los 4 objetos', '4',
  count(*)::text from storage.objects where bucket_id = 'senales';
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/E03.bin');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 12, 'el admin no sube senales', '0',
  count(*)::text from storage.objects where name = 'P-007/E03.bin';

select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/E04.bin');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 13, 'la epileptologa no sube senales', '0',
  count(*)::text from storage.objects where name = 'P-007/E04.bin';

-- 14 a 16: solo se aceptan nombres <paciente>/<nombre>.bin o .sub.json
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/cualquier/cosa.exe');
\if :ERROR
rollback to savepoint s;
\endif
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/sub/carpeta.bin');
\if :ERROR
rollback to savepoint s;
\endif
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'P-007/notas.txt');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 14, 'no se sube un nombre que no es .bin ni .sub.json (cosa.exe, notas.txt)', '0',
  count(*)::text from storage.objects where name in ('P-007/cualquier/cosa.exe', 'P-007/notas.txt');
insert into r select 15, 'no se sube con subcarpetas dentro de la del paciente', '0',
  count(*)::text from storage.objects where name = 'P-007/sub/carpeta.bin';

-- 16: el nombre de una crisis real (uuid del EVENTO + rango de tiempo) si se sube
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name)
values ('senales', 'P-007/a1b2c3d4-0000-4000-8000-000000000001_120000_1019980.bin');
release savepoint s;
reset role;
insert into r select 16, 'se sube el nombre <uuid>_<desde>_<hasta>.bin de una crisis real', '1',
  count(*)::text from storage.objects where name = 'P-007/a1b2c3d4-0000-4000-8000-000000000001_120000_1019980.bin';

-- 17: un archivo ya subido no se reemplaza (upsert rechazado)
update storage.objects set metadata = '{"v":1}'::jsonb where name = 'P-007/E01.bin';
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name, metadata) values ('senales', 'P-007/E01.bin', '{"v":2}'::jsonb)
  on conflict (bucket_id, name) do update set metadata = excluded.metadata;
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 17, 'el upsert no reemplaza un archivo ya subido', '1',
  (metadata ->> 'v') from storage.objects where name = 'P-007/E01.bin';

-- 18 y 19: nadie con sesion modifica ni borra (ni el dueno)
set local role authenticated;
with u as (update storage.objects set name = name || 'x' where bucket_id = 'senales' returning 1)
  insert into r select 18, 'el paciente no puede renombrar sus senales', '0', count(*)::text from u;
reset role;
-- Supabase bloquea todo DELETE directo sobre storage.objects (storage.protect_delete). Se permite solo
-- en esta transaccion para comprobar que NINGUNA politica deja borrar al paciente (no hay politica de delete).
select set_config('storage.allow_delete_query', 'true', true) \gset
set local role authenticated;
with d as (delete from storage.objects where bucket_id = 'senales' returning 1)
  insert into r select 19, 'el paciente no puede borrar sus senales', '0', count(*)::text from d;
reset role;
select set_config('storage.allow_delete_query', 'false', true) \gset

-- 20: sin sesion (anon) no se ve nada
set local role anon;
insert into r select 20, 'anon no ve ninguna senal', '0', count(*)::text from storage.objects where bucket_id = 'senales';
reset role;

-- 21 a 24: senales.ruta_storage se valida al sincronizar (la app no puede apuntar a la carpeta de otro)
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
set local role authenticated;
insert into r select 21, 'sincronizar rechaza una ruta de la carpeta de otro paciente', 'rechazada 22023',
  public.t_intentar('senales/P-021/x.bin', false, 1001);
insert into r select 22, 'sincronizar rechaza una extension que no es .bin ni .sub.json', 'rechazada 22023',
  public.t_intentar('senales/P-007/x.exe', false, 1002);
insert into r select 23, 'sincronizar rechaza una subcarpeta dentro de la del paciente', 'rechazada 22023',
  public.t_intentar('senales/P-007/a/b.bin', false, 1003);
insert into r select 24, 'sincronizar rechaza un .bin marcado como submuestreada', 'rechazada 22023',
  public.t_intentar('senales/P-007/x.bin', true, 1004);
insert into r select 25, 'sincronizar acepta la ruta de una crisis real', 'aceptada',
  public.t_intentar('senales/P-007/a1b2c3d4-0000-4000-8000-000000000001_120000_1019980.bin', false, 1005);
insert into r select 26, 'sincronizar acepta una .sub.json marcada submuestreada', 'aceptada',
  public.t_intentar('senales/P-007/a1b2c3d4-0000-4000-8000-000000000001_120000_1019980.sub.json', true, 1006);
reset role;

select n, prueba, esperado, obtenido, case when esperado = obtenido then 'OK' else 'FALLO' end as resultado
from r order by n;
rollback;
