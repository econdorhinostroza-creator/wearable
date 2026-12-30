-- Señal en vivo por Realtime broadcast: canal PRIVADO "senales:<código del paciente>" (por ejemplo senales:P-007).
--
-- Quién puede qué (misma regla que el bucket "senales" de Storage):
--   recibir: el paciente, su enfermero, su epileptólogo y el admin (ve_senales_paciente). El segundo contacto no.
--   enviar:  solo el paciente, y solo a su propio canal (la app del paciente publica lo que le llega de la pulsera).
-- Las políticas solo valen para canales privados: el cliente debe crear el canal con private: true, y en el
-- proyecto hay que desactivar «Allow public access» en Realtime → Settings. Ver docs/senales-en-vivo.md.
-- No afectan a los cambios de crisis y alertas (postgres_changes), que siguen la RLS de sus tablas.

do $$
begin
  if to_regclass('realtime.messages') is null then
    -- Sin políticas, Realtime niega todos los canales privados: falla cerrado, nunca abierto.
    raise warning 'realtime.messages no existe todavia: no se crearon las politicas de la senal en vivo. Corre esta migracion de nuevo cuando Realtime este listo.';
    return;
  end if;

  drop policy if exists senales_en_vivo_recibir on realtime.messages;
  drop policy if exists senales_en_vivo_enviar on realtime.messages;

  create policy senales_en_vivo_recibir on realtime.messages for select to authenticated
    using (
      realtime.messages.extension = 'broadcast'
      and (select realtime.topic()) ~ '^senales:[A-Za-z0-9-]+$'
      and exists (select 1 from public.pacientes p
                  where p.codigo = split_part((select realtime.topic()), ':', 2)
                    and public.ve_senales_paciente(p.id))
    );

  create policy senales_en_vivo_enviar on realtime.messages for insert to authenticated
    with check (
      realtime.messages.extension = 'broadcast'
      and (select realtime.topic()) ~ '^senales:[A-Za-z0-9-]+$'
      and exists (select 1 from public.pacientes p
                  where p.codigo = split_part((select realtime.topic()), ':', 2)
                    and public.es_su_paciente(p.id))
    );
end;
$$;
