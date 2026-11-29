-- Pruebas del rol admin y del reenvío (claves naturales) sobre el esquema v0.1.
-- Uso (CMD, Supabase local encendido):
--   docker exec -i supabase_db_backend psql -U postgres -d postgres < prueba_admin_reenvio.sql
-- Todo va dentro de una transacción que termina en ROLLBACK: no deja cambios.
-- Necesita los usuarios admin@example.com, enfermera@example.com y paciente007@example.com,
-- y que paciente007 tenga su fila en pacientes (datos_prueba.sql).

\set ON_ERROR_STOP on
\pset footer off
begin;

-- ---------- Preparación (como postgres, sin RLS) ----------
select id as admin_id from auth.users where email = 'admin@example.com' \gset
select id as enf_id   from auth.users where email = 'enfermera@example.com' \gset
select id as pac_id   from auth.users where email = 'paciente007@example.com' \gset
select id as paciente_row from pacientes where usuario_id = :'pac_id' \gset

-- Asegura que admin tenga perfil de admin (se deshace con el ROLLBACK)
insert into perfiles (id, rol, nombre) values (:'admin_id', 'admin', 'Admin de prueba')
  on conflict (id) do update set rol = 'admin';

-- Un simulador nuevo para paciente007 y una crisis sin revisar
insert into dispositivos (paciente_id, tipo) values (:'paciente_row', 'simulador')
  returning id as disp_id \gset
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio)
  values (:'paciente_row', :'disp_id', 1, 1000, now())
  returning id as crisis_id \gset

select count(*) as total_pacientes from pacientes \gset
select count(*) as total_perfiles  from perfiles \gset

-- Para usarlos dentro de los bloques DO
select set_config('prueba.disp', :'disp_id', true) as _a,
       set_config('prueba.paciente', :'paciente_row', true) as _b \gset

set local role authenticated;

-- ---------- A. Admin ----------
select set_config('request.jwt.claims',
       json_build_object('sub', :'admin_id', 'role', 'authenticated')::text, true) as _c \gset

select 'A1 admin ve todos los pacientes' as prueba, :total_pacientes as esperado, count(*) as obtenido
  from pacientes;
select 'A2 admin ve todos los perfiles' as prueba, :total_perfiles as esperado, count(*) as obtenido
  from perfiles;
with u as (
  update crisis set revision = 'confirmada', revisada_por = :'admin_id', revisada_en = now()
  where id = :'crisis_id' returning 1)
select 'A3 admin revisa una crisis' as prueba, 1 as esperado, count(*) as obtenido from u;
with i as (insert into pacientes (codigo) values ('P-999') returning 1)
select 'A4 admin crea un paciente' as prueba, 1 as esperado, count(*) as obtenido from i;

-- ---------- B. Una enfermera no hace cosas de admin ----------
select set_config('request.jwt.claims',
       json_build_object('sub', :'enf_id', 'role', 'authenticated')::text, true) as _d \gset

do $$
begin
  insert into pacientes (codigo) values ('P-998');
  raise notice 'B1 FALLA: la enfermera pudo crear un paciente';
exception when others then
  raise notice 'B1 % (esperado 42501): la enfermera no puede crear pacientes. %',
    case when sqlstate = '42501' then 'OK' else 'REVISAR' end, sqlstate;
end $$;

-- ---------- R. Reenvío desde la app del paciente ----------
select set_config('request.jwt.claims',
       json_build_object('sub', :'pac_id', 'role', 'authenticated')::text, true) as _e \gset

insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm)
  values (:'disp_id', 1, 60000, now(), 80) on conflict do nothing;
insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm)
  values (:'disp_id', 1, 60000, now(), 80) on conflict do nothing;
select 'R1 reenviar un resumen no duplica' as prueba, 1 as esperado, count(*) as obtenido
  from resumenes where dispositivo_id = :'disp_id';

insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio)
  values (:'paciente_row', :'disp_id', 1, 500000, now()) on conflict do nothing;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio)
  values (:'paciente_row', :'disp_id', 1, 500000, now()) on conflict do nothing;
select 'R2 reenviar una crisis no duplica' as prueba, 1 as esperado, count(*) as obtenido
  from crisis where dispositivo_id = :'disp_id' and t_ms_inicio = 500000;

do $$
begin
  insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio)
    values (current_setting('prueba.paciente')::uuid, current_setting('prueba.disp')::uuid, 1, 500000, now());
  raise notice 'R3 FALLA: un insert simple duplicó la crisis';
exception when others then
  raise notice 'R3 % (esperado 23505): un insert simple repetido da error y no duplica. %',
    case when sqlstate = '23505' then 'OK' else 'REVISAR' end, sqlstate;
end $$;

do $$
begin
  insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm)
    values (current_setting('prueba.disp')::uuid, 1, 60000, now(), 95)
    on conflict (dispositivo_id, boot_id, t_ms) do update set fc_lpm = excluded.fc_lpm;
  raise notice 'R4 el paciente SÍ puede sobrescribir un resumen con on conflict do update';
exception when others then
  raise notice 'R4 % (esperado 42501): el paciente no puede sobrescribir; la app debe usar on conflict do nothing. %',
    case when sqlstate = '42501' then 'OK' else 'REVISAR' end, sqlstate;
end $$;

reset role;
rollback;
