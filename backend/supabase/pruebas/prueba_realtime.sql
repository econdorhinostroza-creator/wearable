-- Prueba de las politicas de la senal en vivo (Realtime broadcast, canal privado senales:<codigo>).
-- Realtime decide el acceso asi: pone el canal en realtime.topic() y prueba un select (recibir) o un insert
-- (enviar) sobre realtime.messages con el rol y el usuario de la conexion. Aqui se repite eso a mano.
-- Todo en una transaccion con ROLLBACK: no deja cambios.
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_realtime.sql
-- Debe mostrar 31 filas en OK. Salen 10 errores de politica esperados (enviar o anunciar donde no corresponde).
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

-- La enfermera de P-007 es ademas SEGUNDO CONTACTO de P-021: ve al paciente, pero no su senal
insert into asignaciones (paciente_id, usuario_id, funcion) values (:'pid21'::uuid, :'u_enf'::uuid, 'segundo_contacto');

-- Mensajes que ya existen en cada canal (los guarda Realtime; aqui los pone el superusuario)
insert into realtime.messages (topic, extension, payload) values
  ('senales:P-007', 'broadcast', '{"m":"base"}'), ('senales:P-021', 'broadcast', '{"m":"base"}'),
  ('senales:P-007', 'presence', '{"m":"base"}'), ('senales:P-021', 'presence', '{"m":"base"}'),
  ('avisos:P-007', 'broadcast', '{"m":"base"}'), ('avisos:P-007', 'presence', '{"m":"base"}');

-- 1: las cuatro politicas existen (si faltan, Realtime niega todo canal privado)
insert into r select 1, 'existen las politicas de recibir, enviar, ver presencia y anunciar presencia', '4',
  count(*)::text from pg_policies where schemaname = 'realtime' and tablename = 'messages'
  and policyname in ('senales_en_vivo_recibir', 'senales_en_vivo_enviar', 'senales_presencia_ver', 'senales_presencia_anunciar');

-- 2 a 3: el paciente recibe su canal y no el de otro
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 2, 'el paciente recibe su canal', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'broadcast';
reset role;
select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
insert into r select 3, 'el paciente no recibe el canal de otro paciente', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-021' and extension = 'broadcast';
reset role;

-- 4 a 5: la enfermera recibe el de P-007, y aunque sea segundo contacto de P-021 no recibe el de P-021
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 4, 'la enfermera recibe el canal de su paciente', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'broadcast';
reset role;
select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
insert into r select 5, 'como segundo contacto de P-021 no recibe su senal', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-021' and extension = 'broadcast';
reset role;

-- 6 a 7: la epileptologa asignada a los dos pacientes recibe ambos canales
select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 6, 'la epileptologa recibe el canal de P-007', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'broadcast';
reset role;
select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
insert into r select 7, 'la epileptologa recibe el canal de P-021', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-021' and extension = 'broadcast';
reset role;

-- 8: el admin recibe
select set_config('request.jwt.claim.sub', :'u_adm', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 8, 'el admin recibe el canal de P-007', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'broadcast';
reset role;

-- 9: sin sesion (anon) no recibe nada
select set_config('request.jwt.claim.sub', '', true) \gset
set local role anon;
insert into r select 9, 'anon no recibe el canal', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'broadcast';
reset role;

-- 10 y 11: el paciente ve la presencia de su canal; un canal con otro nombre no se recibe
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 10, 'el paciente ve la presencia de su canal', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;
select set_config('realtime.topic', 'avisos:P-007', true) \gset
set local role authenticated;
insert into r select 11, 'un canal que no se llama senales:<codigo> no se recibe', '0',
  count(*)::text from realtime.messages where topic = 'avisos:P-007' and extension = 'broadcast';
reset role;

-- 12 a 18: enviar. Solo el paciente, solo a su canal.
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'broadcast', '{"m":"envio-p7"}');
release savepoint s;
reset role;
insert into r select 12, 'el paciente envia a su propio canal', '1',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-p7';

select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-021', 'broadcast', '{"m":"envio-ajeno"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 13, 'el paciente no envia al canal de otro paciente', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-ajeno';

select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'broadcast', '{"m":"envio-enf"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 14, 'la enfermera no envia a la senal del paciente', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-enf';

select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'broadcast', '{"m":"envio-epi"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 15, 'la epileptologa no envia a la senal del paciente', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-epi';

select set_config('request.jwt.claim.sub', :'u_adm', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'broadcast', '{"m":"envio-adm"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 16, 'el admin no envia a la senal del paciente', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-adm';

select set_config('request.jwt.claim.sub', '', true) \gset
set local role anon;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'broadcast', '{"m":"envio-anon"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 17, 'anon no envia', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-anon';

select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
select set_config('realtime.topic', 'senales:P-007:extra', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007:extra', 'broadcast', '{"m":"envio-formato"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 18, 'un nombre de canal con formato invalido no se acepta', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'envio-formato';


-- 19 a 24: ver presencia. Paciente, enfermero, epileptologo y admin; no el segundo contacto, ni otro paciente, ni anon.
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 19, 'la enfermera ve la presencia del canal de su paciente', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;
select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
insert into r select 20, 'la epileptologa ve la presencia del canal de P-007', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;
select set_config('request.jwt.claim.sub', :'u_adm', true) \gset
set local role authenticated;
insert into r select 21, 'el admin ve la presencia del canal de P-007', '1',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
insert into r select 22, 'como segundo contacto de P-021 no ve su presencia', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-021' and extension = 'presence';
reset role;
select set_config('request.jwt.claim.sub', :'u_p21', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
insert into r select 23, 'el paciente P-021 no ve la presencia del canal de P-007', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;
select set_config('request.jwt.claim.sub', '', true) \gset
set local role anon;
insert into r select 24, 'anon no ve la presencia', '0',
  count(*)::text from realtime.messages where topic = 'senales:P-007' and extension = 'presence';
reset role;

-- 25 a 27: anunciar presencia. Enfermero, epileptologo y admin del paciente si.
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-enf"}');
release savepoint s;
reset role;
insert into r select 25, 'la enfermera anuncia su presencia en el canal de su paciente', '1',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-enf';

select set_config('request.jwt.claim.sub', :'u_epi', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-epi"}');
release savepoint s;
reset role;
insert into r select 26, 'la epileptologa anuncia su presencia en el canal de P-007', '1',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-epi';

select set_config('request.jwt.claim.sub', :'u_adm', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-adm"}');
release savepoint s;
reset role;
insert into r select 27, 'el admin anuncia su presencia en el canal de P-007', '1',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-adm';

-- 28 a 31: anunciar donde no corresponde. El paciente no (su app escucha, no anuncia; tambien prueba que la
-- politica de enviar broadcast no deje pasar otra extension), ni otro paciente, ni el segundo contacto, ni anon.
select set_config('request.jwt.claim.sub', :'u_p7', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-pac"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 28, 'el paciente no anuncia presencia en su propio canal', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-pac';

select set_config('request.jwt.claim.sub', :'u_p21', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-ajeno"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 29, 'otro paciente no anuncia presencia en el canal de P-007', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-ajeno';

select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
select set_config('realtime.topic', 'senales:P-021', true) \gset
set local role authenticated;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-021', 'presence', '{"m":"pres-segundo"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 30, 'como segundo contacto de P-021 no anuncia presencia', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-segundo';

select set_config('request.jwt.claim.sub', '', true) \gset
select set_config('realtime.topic', 'senales:P-007', true) \gset
set local role anon;
savepoint s;
insert into realtime.messages (topic, extension, payload) values ('senales:P-007', 'presence', '{"m":"pres-anon"}');
\if :ERROR
rollback to savepoint s;
\endif
reset role;
insert into r select 31, 'anon no anuncia presencia', '0',
  count(*)::text from realtime.messages where payload ->> 'm' = 'pres-anon';

select n, prueba, esperado, obtenido, case when esperado = obtenido then 'OK' else 'FALLO' end as resultado
from r order by n;
rollback;
