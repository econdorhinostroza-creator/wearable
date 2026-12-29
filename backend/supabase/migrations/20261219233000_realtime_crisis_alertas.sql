-- Realtime: publica crisis y alertas para que el panel del enfermero
-- reciba crisis y alertas nuevas sin recargar.
-- Realtime respeta RLS: cada usuario solo recibe las filas que puede ver.
-- Es idempotente: si la tabla ya esta en la publicacion, no hace nada.

do $$
declare
  t text;
begin
  foreach t in array array['crisis', 'alertas'] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime'
        and schemaname = 'public'
        and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;
