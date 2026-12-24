-- Storage de las señales de las crisis (bucket privado "senales") y sus políticas.
--
-- Convención de rutas (ver docs/senales-storage.md):
--   nombre del objeto en el bucket: <codigo del paciente>/<id del evento>.bin      (CRUDA completa)
--                                   <codigo del paciente>/<id del evento>.sub.json (submuestreada)
--   senales.ruta_storage = 'senales/' + nombre del objeto, p. ej. senales/P-007/E01.bin
--
-- Quien puede subir: el paciente, solo a su propia carpeta (la app).
-- Quien puede leer: quien ve al paciente (él, su enfermero, su epileptólogo, el admin).
-- Nadie con sesión de usuario puede modificar ni borrar: la señal es un registro clínico.
-- La clave de servicio (service_role) se salta estas políticas.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('senales', 'senales', false, 20971520,
        array['application/octet-stream', 'application/json'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

create policy senales_storage_leer on storage.objects for select to authenticated
  using (
    bucket_id = 'senales'
    and exists (select 1 from public.pacientes p
                where p.codigo = (storage.foldername(name))[1]
                  and public.ve_paciente(p.id))
  );

create policy senales_storage_subir on storage.objects for insert to authenticated
  with check (
    bucket_id = 'senales'
    and exists (select 1 from public.pacientes p
                where p.codigo = (storage.foldername(name))[1]
                  and public.es_su_paciente(p.id))
  );
