-- Prueba de las politicas de Storage del bucket "senales". Todo en una transaccion con ROLLBACK.
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_storage.sql
-- Debe mostrar 12 filas en OK.
\set ON_ERROR_STOP off
\pset footer off
begin;
create temp table r (n int, prueba text, esperado text, obtenido text);
grant all on r to authenticated, anon;

select id::text as u_p7 from auth.users where email = 'paciente007@example.com' \gset
select id::text as u_p21 from auth.users where email = 'paciente021@example.com' \gset
select id::text as u_enf from auth.users where email = 'enfermera@example.com' \gset
select id::text as u_epi from auth.users where email = 'epileptologa@example.com' \gset

-- Objetos que ya existen (los sube la clave de servicio): uno de P-021 y uno de P-007
insert into storage.objects (bucket_id, name) values ('senales', 'P-021/E99.bin'), ('senales', 'P-007/E98.bin');

-- 1: el bucket es privado y tiene limite de tamano
insert into r select 1, 'bucket privado con limite de tamano', 'false/20971520',
  public::text || '/' || file_size_limit::text from storage.buckets where id = 'senales';

-- 2 a 4: el paciente solo sube a su carpeta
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
rollback to savepoint s;
reset role;
insert into r select 3, 'el paciente no sube a la carpeta de otro paciente', '0',
  count(*)::text from storage.objects where name = 'P-021/E01.bin';

set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('senales', 'E01.bin');
rollback to savepoint s;
reset role;
insert into r select 4, 'no se sube sin carpeta de paciente', '0',
  count(*)::text from storage.objects where name = 'E01.bin';

-- 5: no se sube a otro bucket por esta politica
set local role authenticated;
savepoint s;
insert into storage.objects (bucket_id, name) values ('otro', 'P-007/E02.bin');
rollback to savepoint s;
reset role;
insert into r select 5, 'la politica no abre otros buckets', '0',
  count(*)::text from storage.objects where bucket_id = 'otro';

-- 6 y 7: lectura del enfermero (solo P-007)
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
set local role authenticated;
insert into r select 6, 'la enfermera de P-007 ve sus 3 objetos', '3',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-007/%';
insert into r select 7, 'la enfermera no ve objetos de P-021', '0',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-021/%';
reset role;

-- 8: el epileptologo asignado a los dos pacientes ve todo
select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
insert into r select 8, 'la epileptologa ve los objetos de ambos pacientes', '4',
  count(*)::text from storage.objects where bucket_id = 'senales';
reset role;

-- 9: otro paciente no ve los de P-007
select set_config('request.jwt.claim.sub', :'u_p21', true) \gset
set local role authenticated;
insert into r select 9, 'el paciente P-021 no ve objetos de P-007', '0',
  count(*)::text from storage.objects where bucket_id = 'senales' and name like 'P-007/%';
reset role;

-- 10: nadie con sesion modifica ni borra (ni el dueno)
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
set local role authenticated;
with u as (update storage.objects set name = name || 'x' where bucket_id = 'senales' returning 1)
  insert into r select 10, 'el paciente no puede renombrar sus senales', '0', count(*)::text from u;
reset role;
-- Supabase bloquea todo DELETE directo sobre storage.objects (storage.protect_delete). Se permite solo
-- en esta transaccion para comprobar que NINGUNA politica deja borrar al paciente (no hay politica de delete).
select set_config('storage.allow_delete_query', 'true', true) \gset
set local role authenticated;
with d as (delete from storage.objects where bucket_id = 'senales' returning 1)
  insert into r select 11, 'el paciente no puede borrar sus senales', '0', count(*)::text from d;
reset role;
select set_config('storage.allow_delete_query', 'false', true) \gset

-- 12: sin sesion (anon) no se ve nada
set local role anon;
insert into r select 12, 'anon no ve ninguna senal', '0', count(*)::text from storage.objects where bucket_id = 'senales';
reset role;

select n, prueba, esperado, obtenido, case when esperado = obtenido then 'OK' else 'FALLO' end as resultado
from r order by n;
rollback;
