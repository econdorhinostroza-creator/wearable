-- Prueba de tokens de push, alertas, escalado y falsa alarma. Todo en una transaccion con ROLLBACK.
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_alertas.sql
-- Debe mostrar 12 filas en OK.
\set ON_ERROR_STOP off
\pset footer off
begin;
create temp table r (n int, prueba text, esperado text, obtenido text);
grant all on r to authenticated;

-- Preparacion: el admin hace de segundo contacto de P-007
insert into asignaciones (paciente_id, usuario_id, funcion)
select p.id, u.id, 'segundo_contacto' from pacientes p, auth.users u
where p.codigo = 'P-007' and u.email = 'admin@example.com' on conflict do nothing;
select id as d7 from dispositivos where paciente_id = (select id from pacientes where codigo = 'P-007') \gset
select id::text as u_pac from auth.users where email = 'paciente007@example.com' \gset
select id::text as u_pac2 from auth.users where email = 'paciente021@example.com' \gset
select id::text as u_enf from auth.users where email = 'enfermera@example.com' \gset

-- 1 y 2: tokens
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
select registrar_token_push('token-abc', 'android') \gset
insert into r select 1, 'paciente guarda su token', '1', count(*)::text from tokens_push;
reset role;
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
set local role authenticated;
insert into r select 2, 'enfermera no ve el token del paciente', '0', count(*)::text from tokens_push;
select registrar_token_push('token-abc', 'android') \gset
insert into r select 3, 'mismo token pasa a la enfermera', '1', count(*)::text from tokens_push;
reset role;
insert into r select 4, 'el token ya no es del paciente', '0', count(*)::text from tokens_push where usuario_id = :'u_pac'::uuid;

-- 5: la crisis crea la alerta del enfermero
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
  select p.id, :'d7', 5001, 1000, now(), 90, 'simulada' from pacientes p where p.codigo = 'P-007';
reset role;
insert into r select 5, 'la crisis crea 1 alerta push al enfermero', '1',
  count(*)::text from alertas a join crisis c on c.id = a.crisis_id where c.boot_id = 5001 and a.destinatario_id = :'u_enf'::uuid and a.canal = 'push';

-- 6 a 8: escalado (se cuenta solo lo que pasa con la crisis de esta prueba)
select id::text as u_adm from auth.users where email = 'admin@example.com' \gset
select id::text as c1 from crisis where boot_id = 5001 \gset
select escalar_alertas() as ignorado \gset
insert into r select 6, 'antes de 2 min no avisa al segundo contacto', '0', count(*)::text
  from alertas where crisis_id = :'c1'::uuid and destinatario_id = :'u_adm'::uuid;
select escalar_alertas(interval '0') as ignorado \gset
insert into r select 7, 'vencida: avisa al segundo contacto', '1', count(*)::text
  from alertas where crisis_id = :'c1'::uuid and destinatario_id = :'u_adm'::uuid;
select escalar_alertas(interval '0') as ignorado \gset
insert into r select 8, 'repetir no duplica', '1', count(*)::text
  from alertas where crisis_id = :'c1'::uuid and destinatario_id = :'u_adm'::uuid;

-- 9: si la enfermera ya vio la alerta, no se escala
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
  select p.id, :'d7', 5002, 1000, now(), 90, 'simulada' from pacientes p where p.codigo = 'P-007';
reset role;
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
set local role authenticated;
select marcar_visto((select id from alertas where crisis_id = (select id from crisis where boot_id = 5002) and destinatario_id = :'u_enf'::uuid)) as visto_ok \gset
reset role;
select escalar_alertas(interval '0') as ignorado \gset
insert into r select 9, 'alerta vista: no escala', '0', count(*)::text
  from alertas where crisis_id = (select id from crisis where boot_id = 5002) and destinatario_id = :'u_adm'::uuid;

-- 10: falsa alarma. El id de la crisis se toma como administrador, porque P-021 no la ve.
select id::text as c1 from crisis where boot_id = 5001 \gset
select set_config('request.jwt.claim.sub', :'u_pac', true) \gset
set local role authenticated;
select marcar_falsa_alarma(:'c1'::uuid) as n_f1 \gset
reset role;
insert into r values (10, 'el paciente marca falsa alarma en sus alertas', '2', :'n_f1');

-- 11 y 12: marcar_visto es la unica via
select id::text as al1 from alertas where crisis_id = (select id from crisis where boot_id = 5001) and destinatario_id = :'u_enf'::uuid \gset
select set_config('request.jwt.claim.sub', :'u_enf', true) \gset
set local role authenticated;
with u as (update alertas set enviada_en = now() - interval '1 day' returning 1)
  insert into r select 11, 'la enfermera ya no puede editar su alerta directamente', '0', count(*)::text from u;
reset role;
select set_config('request.jwt.claim.sub', :'u_pac2', true) \gset
set local role authenticated;
select marcar_visto(:'al1'::uuid)::text as ajena \gset
reset role;
insert into r values (12, 'otro usuario no puede marcar vista una alerta ajena', 'false', :'ajena');

select n, prueba, esperado, obtenido, case when esperado = obtenido then 'OK' else 'REVISAR' end as resultado from r order by n;
rollback;

-- Errores esperados
begin;
select id::text as c1 from crisis limit 1 \gset
select set_config('request.jwt.claim.sub', (select id::text from auth.users where email = 'paciente021@example.com'), true) \gset
set local role authenticated;
\echo '--- P-021 marca la crisis de otro paciente (debe fallar: 42501)'
select marcar_falsa_alarma(:'c1'::uuid);
rollback;
begin;
select id::text as u_pac2 from auth.users where email = 'paciente021@example.com' \gset
select set_config('request.jwt.claim.sub', :'u_pac2', true) \gset
set local role authenticated;
\echo '--- escalar_alertas no es para usuarios (debe fallar: permission denied)'
select escalar_alertas();
rollback;
begin;
set local role anon;
\echo '--- anon no puede registrar token (debe fallar: permission denied)'
select registrar_token_push('x');
rollback;
