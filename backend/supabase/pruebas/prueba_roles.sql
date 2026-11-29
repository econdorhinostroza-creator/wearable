-- Comprueba qué ve y qué puede hacer cada rol. No deja cambios (termina con ROLLBACK).
-- Ejecutar en Studio > SQL Editor, todo junto.
begin;

-- Crisis de prueba creada como paciente P-007
select set_config('request.jwt.claims', json_build_object('sub',(select id from auth.users where email='paciente007@example.com'),'role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select id::text from auth.users where email='paciente007@example.com'), true);
set local role authenticated;
select '1. paciente P-007 ve pacientes' as prueba, count(*) as filas from pacientes;
insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, confianza, origen)
select p.id, d.id, 1, 1000, now(), 87, 'simulada'
from pacientes p join dispositivos d on d.paciente_id = p.id where p.codigo = 'P-007';
select '2. paciente P-007 ve crisis' as prueba, count(*) as filas from crisis;
with u as (update crisis set revision='confirmada' returning 1) select '3. paciente intenta confirmar (debe ser 0)' as prueba, count(*) as filas from u;
reset role;

-- Enfermera
select set_config('request.jwt.claims', json_build_object('sub',(select id from auth.users where email='enfermera@example.com'),'role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select id::text from auth.users where email='enfermera@example.com'), true);
set local role authenticated;
select '4. enfermera ve pacientes (debe ser 1)' as prueba, count(*) as filas from pacientes;
select '5. enfermera ve crisis (debe ser 1)' as prueba, count(*) as filas from crisis;
with u as (update crisis set revision='confirmada' returning 1) select '6. enfermera intenta confirmar (debe ser 0)' as prueba, count(*) as filas from u;
reset role;

-- Epileptologa
select set_config('request.jwt.claims', json_build_object('sub',(select id from auth.users where email='epileptologa@example.com'),'role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select id::text from auth.users where email='epileptologa@example.com'), true);
set local role authenticated;
select '7. epileptologa ve pacientes (debe ser 2)' as prueba, count(*) as filas from pacientes;
with u as (update crisis set revision='confirmada' returning 1) select '8. epileptologa confirma (debe ser 1)' as prueba, count(*) as filas from u;
reset role;

-- Paciente P-021 no debe ver nada de P-007
select set_config('request.jwt.claims', json_build_object('sub',(select id from auth.users where email='paciente021@example.com'),'role','authenticated')::text, true);
select set_config('request.jwt.claim.sub', (select id::text from auth.users where email='paciente021@example.com'), true);
set local role authenticated;
select '9. paciente P-021 ve crisis de P-007 (debe ser 0)' as prueba, count(*) as filas from crisis;
reset role;

rollback;
