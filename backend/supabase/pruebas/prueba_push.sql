-- Prueba del disparador de push (migracion 20261217160000_disparador_push.sql).
-- Todo en una transaccion con ROLLBACK: no deja secretos ni peticiones. No llama a FCM ni a la Edge Function:
-- solo comprueba que la base guarda la crisis y deja (o no) la peticion en la cola de pg_net.
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_push.sql
-- Debe mostrar 11 filas en OK (y avisos WARNING de "faltan los secretos": son lo esperado en las pruebas 1 a 3).
\set ON_ERROR_STOP off
\pset footer off
begin;
create temp table r (n int, prueba text, esperado text, obtenido text);
grant all on r to authenticated;

-- Preparacion: sin secretos (si el equipo ya los creo en su base local, esta transaccion los quita y el ROLLBACK los devuelve)
delete from vault.secrets where name in ('url_funciones', 'push_secreto');
select id as d7 from dispositivos where paciente_id = (select id from pacientes where codigo = 'P-007') \gset
select id::text as u_pac from auth.users where email = 'paciente007@example.com' \gset
select id::text as u_enf from auth.users where email = 'enfermera@example.com' \gset

-- 1 a 3: sin secretos, la crisis se guarda igual, con su alerta, y no sale ninguna peticion
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
  select p.id, :'d7', 6001, 1000, now(), 90, 'simulada' from pacientes p where p.codigo = 'P-007';
reset role;
insert into r select 1, 'sin secretos: la crisis se guarda', '1', count(*)::text from crisis where boot_id = 6001;
select a.id::text as a1 from alertas a join crisis c on c.id = a.crisis_id where c.boot_id = 6001 and a.destinatario_id = :'u_enf'::uuid \gset
insert into r select 2, 'sin secretos: se crea la alerta del enfermero', '1', count(*)::text
  from alertas a join crisis c on c.id = a.crisis_id where c.boot_id = 6001 and a.destinatario_id = :'u_enf'::uuid and a.canal = 'push';
insert into r select 3, 'sin secretos: no hay peticion en la cola', '0', count(*)::text
  from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a1';

-- 4: falta solo push_secreto: igual no falla ni envia
select vault.create_secret('http://host.docker.internal:54321/functions/v1/', 'url_funciones') as ignorado \gset
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
  select p.id, :'d7', 6002, 1000, now(), 90, 'simulada' from pacientes p where p.codigo = 'P-007';
reset role;
insert into r select 4, 'falta push_secreto: la crisis se guarda y no hay peticion', '1/0',
  (select count(*)::text from crisis where boot_id = 6002) || '/' ||
  (select count(*)::text from net.http_request_queue q where convert_from(q.body, 'utf8')::jsonb ->> 'alerta_id'
     in (select a.id::text from alertas a join crisis c on c.id = a.crisis_id where c.boot_id = 6002));

-- 5 a 8: con los dos secretos, el insert deja una peticion en la cola de pg_net
select vault.create_secret('secreto-de-prueba', 'push_secreto') as ignorado \gset
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
  select p.id, :'d7', 6003, 1000, now(), 90, 'simulada' from pacientes p where p.codigo = 'P-007';
reset role;
select a.id::text as a3 from alertas a join crisis c on c.id = a.crisis_id where c.boot_id = 6003 and a.destinatario_id = :'u_enf'::uuid \gset
insert into r select 5, 'con secretos: 1 peticion en la cola para la alerta', '1', count(*)::text
  from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3';
insert into r select 6, 'la peticion va a <url_funciones>/enviar-push (sin barra doble)', 'http://host.docker.internal:54321/functions/v1/enviar-push',
  (select url from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3');
insert into r select 7, 'cabecera x-push-secreto y evento nueva', 'secreto-de-prueba/nueva',
  (select headers ->> 'x-push-secreto' || '/' || (convert_from(body, 'utf8')::jsonb ->> 'evento')
   from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3');
insert into r select 8, 'metodo POST', 'POST', (select method from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3');

-- 9 y 10: falsa alarma marcada por el paciente: una peticion mas, solo la primera vez
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
select marcar_falsa_alarma(c.id) as ignorado from crisis c where c.boot_id = 6003 \gset
reset role;
insert into r select 9, 'falsa alarma: peticion con evento falsa_alarma', '1', count(*)::text
  from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3' and convert_from(body, 'utf8')::jsonb ->> 'evento' = 'falsa_alarma';
update alertas set falsa_alarma_en = now() where id = :'a3'::uuid;   -- ya estaba llena: no avisa de nuevo
insert into r select 10, 'repetir la falsa alarma no envia otra', '1', count(*)::text
  from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3' and convert_from(body, 'utf8')::jsonb ->> 'evento' = 'falsa_alarma';

-- 11: un cambio que no toca falsa_alarma_en (ver la alerta) no genera peticion
update alertas set visto_en = now() where id = :'a3'::uuid;
insert into r select 11, 'marcar Visto no genera peticion', '2', count(*)::text
  from net.http_request_queue where convert_from(body, 'utf8')::jsonb ->> 'alerta_id' = :'a3';

select n, prueba, esperado, obtenido, case when esperado = obtenido then 'OK' else 'REVISAR' end as resultado from r order by n;
rollback;

-- Errores esperados: nadie puede ejecutar la funcion del disparador
begin;
set local role authenticated;
\echo '--- authenticated no puede ejecutar notificar_push (debe fallar: permission denied)'
select notificar_push();
rollback;
begin;
set local role anon;
\echo '--- anon no puede ejecutar notificar_push (debe fallar: permission denied)'
select notificar_push();
rollback;
