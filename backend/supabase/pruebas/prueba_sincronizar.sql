-- Prueba de sincronizar_lote. Todo corre en transacciones que terminan en ROLLBACK: no deja cambios.
-- Uso: docker exec -i supabase_db_backend psql -U postgres -d postgres < backend/supabase/pruebas/prueba_sincronizar.sql
-- Los 6 primeros resultados deben decir OK; despues salen 4 errores esperados (autorizacion).
\set ON_ERROR_STOP off
\pset footer off
begin;
delete from crisis;
create temp table r (n int, prueba text, esperado text, obtenido text);
grant all on r to authenticated;
select id as d7 from dispositivos where paciente_id=(select id from pacientes where codigo='P-007') \gset
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='paciente007@example.com'),true) \gset
set local role authenticated;
select sincronizar_lote(jsonb_build_object('dispositivo_id',:'d7','bateria',80,
 'resumenes', jsonb_build_array(
   jsonb_build_object('boot_id',1,'t_ms',0,'momento','2026-11-29T20:00:00Z','fc_lpm',70,'eda_us',3.1,'actividad',10,'calidad_ppg',true,'calidad_eda',true,'calidad_acc',true),
   jsonb_build_object('boot_id',1,'t_ms',60000,'momento','2026-11-29T20:01:00Z','fc_lpm',72,'eda_us',3.2,'actividad',12,'calidad_ppg',true,'calidad_eda',true,'calidad_acc',true),
   jsonb_build_object('boot_id',1,'t_ms',60000,'momento','2026-11-29T20:01:00Z','fc_lpm',72,'eda_us',3.2,'actividad',12,'calidad_ppg',true,'calidad_eda',true,'calidad_acc',true)),
 'crisis', jsonb_build_array(jsonb_build_object('boot_id',1,'t_ms_inicio',120000,'inicio','2026-11-29T20:02:00Z','confianza',90,
   'senales', jsonb_build_array(jsonb_build_object('ruta_storage','senales/P-007/x.bin','t_desde_ms',0,'t_hasta_ms',900000,'frecuencia_hz',50)))))) as primera \gset
insert into r values (1,'primer envio','{"resumenes_nuevos": 2, "crisis_nuevas": 1, "senales_nuevas": 1}', :'primera');
select sincronizar_lote(jsonb_build_object('dispositivo_id',:'d7',
 'resumenes', jsonb_build_array(jsonb_build_object('boot_id',1,'t_ms',0,'momento','2026-11-29T20:00:00Z')),
 'crisis', jsonb_build_array(jsonb_build_object('boot_id',1,'t_ms_inicio',120000,'inicio','2026-11-29T20:02:00Z','fin','2026-11-29T20:03:30Z',
   'senales', jsonb_build_array(jsonb_build_object('ruta_storage','senales/P-007/x.bin','t_desde_ms',0,'t_hasta_ms',900000,'frecuencia_hz',50)))))) as segunda \gset
insert into r values (2,'reenvio con fin','{"resumenes_nuevos": 0, "crisis_nuevas": 0, "senales_nuevas": 0}', :'segunda');
reset role;
insert into r select 3,'fin se completo', 'true', (fin is not null)::text from crisis where t_ms_inicio=120000;
insert into r select 4,'filas guardadas', '2 resumenes, 1 crisis, 1 senal', (select count(*) from resumenes where momento between '2026-11-29T20:00:00Z' and '2026-11-29T20:01:00Z')||' resumenes, '||(select count(*) from crisis)||' crisis, '||(select count(*) from senales)||' senal';
-- epileptologa confirma; luego la app reenvia con otro fin: no debe cambiar
update crisis set revision='confirmada', fin='2026-11-29T20:03:30Z' where t_ms_inicio=120000;
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='paciente007@example.com'),true) \gset
set local role authenticated;
select sincronizar_lote(jsonb_build_object('dispositivo_id',:'d7','crisis', jsonb_build_array(jsonb_build_object('boot_id',1,'t_ms_inicio',120000,'inicio','2026-11-29T20:02:00Z','fin','2026-11-29T23:59:00Z')))) as tercera \gset
insert into r values (5,'crisis ya revisada no cambia','{"resumenes_nuevos": 0, "crisis_nuevas": 0, "senales_nuevas": 0}', :'tercera');
reset role;
insert into r select 6,'fin intacto tras revision','2026-11-29 20:03:30+00', fin::text from crisis where t_ms_inicio=120000;
select n,prueba,esperado,obtenido, case when (case when n in (1,2,5) then esperado::jsonb = obtenido::jsonb when n=6 then esperado::timestamptz = obtenido::timestamptz else esperado = obtenido end) then 'OK' else 'REVISAR' end as resultado from r order by n;
rollback;

-- Autorizacion: cada uno en su propia transaccion
begin;
select id as d7 from dispositivos where paciente_id=(select id from pacientes where codigo='P-007') \gset
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='paciente021@example.com'),true) \gset
set local role authenticated;
\echo '--- paciente P-021 sobre dispositivo de P-007 (debe fallar 42501)'
select sincronizar_lote(jsonb_build_object('dispositivo_id',:'d7'));
rollback;
begin;
select id as d7 from dispositivos where paciente_id=(select id from pacientes where codigo='P-007') \gset
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='enfermera@example.com'),true) \gset
set local role authenticated;
\echo '--- enfermera (debe fallar 42501)'
select sincronizar_lote(jsonb_build_object('dispositivo_id',:'d7'));
rollback;
begin;
select set_config('request.jwt.claim.sub',(select id::text from auth.users where email='paciente007@example.com'),true) \gset
set local role authenticated;
\echo '--- dispositivo inexistente (debe fallar P0002)'
select sincronizar_lote(jsonb_build_object('dispositivo_id','99999999-9999-4999-8999-999999999999'));
rollback;
begin; set local role anon;
\echo '--- anon (debe fallar permiso)'
select sincronizar_lote('{}'::jsonb);
rollback;
