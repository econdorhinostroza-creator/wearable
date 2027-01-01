-- Señal en vivo por Realtime broadcast: canal PRIVADO "senales:<código del paciente>" (por ejemplo senales:P-007).
--
-- Quién puede qué (misma regla que el bucket "senales" de Storage):
--   recibir: el paciente, su enfermero, su epileptólogo y el admin (ve_senales_paciente). El segundo contacto no.
--   enviar:  solo el paciente, y solo a su propio canal (la app del paciente publica lo que le llega de la pulsera).
--   presencia (Presence, canal "senales:<código>"): avisa a la app del paciente que alguien está mirando, para que
--     transmita solo entonces. La anuncian (track) el enfermero, el epileptólogo y el admin del paciente; la ven
--     ellos y el paciente. El paciente no la anuncia. El segundo contacto no participa.
-- Las políticas solo valen para canales privados: el cliente debe crear el canal con private: true, y en el
-- proyecto hay que desactivar «Allow public access» en Realtime → Settings. Ver docs/senales-en-vivo.md.
-- No afectan a los cambios de crisis y alertas (postgres_changes), que siguen la RLS de sus tablas.

do $$
begin
  if to_regclass('realtime.messages') is null then
    -- Falla fuerte: con un aviso la migracion quedaria registrada como aplicada y db push no la repetiria.
    raise exception 'realtime.messages no existe: Realtime todavia no esta listo en este proyecto. Corre la migracion de nuevo cuando lo este.';
  end if;

  drop policy if exists senales_en_vivo_recibir on realtime.messages;
  drop policy if exists senales_en_vivo_enviar on realtime.messages;
  drop policy if exists senales_presencia_ver on realtime.messages;
  drop policy if exists senales_presencia_anunciar on realtime.messages;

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

  create policy senales_presencia_ver on realtime.messages for select to authenticated
    using (
      realtime.messages.extension = 'presence'
      and (select realtime.topic()) ~ '^senales:[A-Za-z0-9-]+$'
      and exists (select 1 from public.pacientes p
                  where p.codigo = split_part((select realtime.topic()), ':', 2)
                    and public.ve_senales_paciente(p.id))
    );

  create policy senales_presencia_anunciar on realtime.messages for insert to authenticated
    with check (
      realtime.messages.extension = 'presence'
      and (select realtime.topic()) ~ '^senales:[A-Za-z0-9-]+$'
      and exists (select 1 from public.pacientes p
                  where p.codigo = split_part((select realtime.topic()), ':', 2)
                    and public.ve_senales_paciente(p.id)
                    and not public.es_su_paciente(p.id))
    );
end;
$$;
