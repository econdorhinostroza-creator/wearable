-- Datos de prueba que carga `npx supabase db reset` (después de las migraciones).
-- Crea los 5 usuarios de prueba en Authentication y sus perfiles, pacientes,
-- asignaciones y simuladores. Solo para Supabase local: nunca correr en producción.
-- Contraseña de los 5 usuarios: prueba1234 (cuentas ficticias de example.com).
-- Se puede ejecutar varias veces sin duplicar.

-- ---------- Usuarios de Authentication ----------
insert into auth.users (
  instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
  raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
  confirmation_token, recovery_token, email_change_token_new, email_change
)
select
  '00000000-0000-0000-0000-000000000000', v.id::uuid, 'authenticated', 'authenticated', v.email,
  extensions.crypt('prueba1234', extensions.gen_salt('bf')), now(),
  '{"provider":"email","providers":["email"]}', '{}', now(), now(),
  '', '', '', ''
from (values
  ('a0000000-0000-4000-8000-000000000007', 'paciente007@example.com'),
  ('a0000000-0000-4000-8000-000000000021', 'paciente021@example.com'),
  ('a0000000-0000-4000-8000-0000000000e1', 'enfermera@example.com'),
  ('a0000000-0000-4000-8000-0000000000d1', 'epileptologa@example.com'),
  ('a0000000-0000-4000-8000-0000000000ad', 'admin@example.com')
) as v(id, email)
on conflict (id) do nothing;

insert into auth.identities (id, user_id, provider_id, identity_data, provider,
                             last_sign_in_at, created_at, updated_at)
select gen_random_uuid(), u.id, u.id::text,
       jsonb_build_object('sub', u.id::text, 'email', u.email, 'email_verified', true),
       'email', now(), now(), now()
from auth.users u
where u.email like '%@example.com'
  and not exists (select 1 from auth.identities i where i.user_id = u.id and i.provider = 'email');

-- ---------- Datos de la aplicación (igual que datos_prueba.sql) ----------
insert into perfiles (id, rol, nombre)
select u.id, v.rol::rol_usuario, v.nombre
from auth.users u
join (values
  ('paciente007@example.com',  'paciente',     'Paciente P-007'),
  ('paciente021@example.com',  'paciente',     'Paciente P-021'),
  ('enfermera@example.com',    'enfermero',    'Rosa M.'),
  ('epileptologa@example.com', 'epileptologo', 'Dra. M. Huamán'),
  ('admin@example.com',        'admin',        'Administrador')
) as v(email, rol, nombre) on v.email = u.email
on conflict (id) do nothing;

insert into pacientes (codigo, usuario_id)
select v.codigo, u.id
from auth.users u
join (values
  ('paciente007@example.com', 'P-007'),
  ('paciente021@example.com', 'P-021')
) as v(email, codigo) on v.email = u.email
on conflict (codigo) do nothing;

insert into asignaciones (paciente_id, usuario_id, funcion)
select p.id, u.id, v.funcion::funcion_asignada
from (values
  ('P-007', 'enfermera@example.com',    'enfermero'),
  ('P-007', 'epileptologa@example.com', 'epileptologo'),
  ('P-021', 'epileptologa@example.com', 'epileptologo')
) as v(codigo, email, funcion)
join pacientes p on p.codigo = v.codigo
join auth.users u on u.email = v.email
on conflict do nothing;

insert into dispositivos (paciente_id, tipo)
select p.id, 'simulador'
from pacientes p
where not exists (select 1 from dispositivos d where d.paciente_id = p.id);
