-- Ajustes de Storage de señales tras la revisión del PR #24.
--
-- 1. Quién lee la señal cruda: paciente, su enfermero, su epileptólogo y el admin. El segundo
--    contacto sigue viendo la crisis y sus filas de "senales" (ruta, tiempos), pero no puede
--    descargar el archivo: son datos de salud y su función es recibir el aviso, no revisar la señal.
-- 2. Nombres de archivo: solo <codigo del paciente>/<nombre>.bin o .sub.json, con letras, números,
--    guion y guion bajo en el nombre (el de una crisis real es <uuid del EVENTO>_<t_desde_ms>_<t_hasta_ms>).
-- 3. senales.ruta_storage se valida en la base: debe apuntar a la carpeta del paciente de la crisis
--    y su extensión debe coincidir con "submuestreada" (.sub.json = true, .bin = false).

create or replace function ve_senales_paciente(pid uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(rol_actual() = 'admin', false)
      or exists (select 1 from pacientes p where p.id = pid and p.usuario_id = auth.uid())
      or exists (select 1 from asignaciones a
                 where a.paciente_id = pid and a.usuario_id = auth.uid()
                   and a.funcion in ('enfermero', 'epileptologo'))
$$;

drop policy if exists senales_storage_leer on storage.objects;
drop policy if exists senales_storage_subir on storage.objects;

create policy senales_storage_leer on storage.objects for select to authenticated
  using (
    bucket_id = 'senales'
    and exists (select 1 from public.pacientes p
                where p.codigo = (storage.foldername(name))[1]
                  and public.ve_senales_paciente(p.id))
  );

create policy senales_storage_subir on storage.objects for insert to authenticated
  with check (
    bucket_id = 'senales'
    and name ~ '^[A-Za-z0-9-]+/[A-Za-z0-9_-]+\.(bin|sub\.json)$'
    and exists (select 1 from public.pacientes p
                where p.codigo = (storage.foldername(name))[1]
                  and public.es_su_paciente(p.id))
  );

create or replace function senales_valida_ruta() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_prefijo text;
  v_resto text;
begin
  select 'senales/' || p.codigo || '/' into v_prefijo
  from crisis c join pacientes p on p.id = c.paciente_id
  where c.id = new.crisis_id;
  if v_prefijo is not null and left(new.ruta_storage, length(v_prefijo)) = v_prefijo then
    v_resto := substr(new.ruta_storage, length(v_prefijo) + 1);
  end if;
  if v_resto is null
     or v_resto !~ '^[A-Za-z0-9_-]+\.(bin|sub\.json)$'
     or (v_resto ~ '\.sub\.json$') <> new.submuestreada then
    raise exception 'ruta_storage invalida: debe ser senales/<codigo del paciente de la crisis>/<nombre>.bin (o .sub.json si submuestreada)'
      using errcode = '22023';   -- sincronizar responde 400: reenviar el mismo lote no lo arregla
  end if;
  return new;
end;
$$;

drop trigger if exists senales_valida_ruta on senales;
create trigger senales_valida_ruta before insert or update of crisis_id, ruta_storage, submuestreada
  on senales for each row execute function senales_valida_ruta();
