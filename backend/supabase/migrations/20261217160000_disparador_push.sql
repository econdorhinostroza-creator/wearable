-- Sprint 4 (parte 2): disparador que avisa a la Edge Function "enviar-push" cuando hay una alerta nueva
-- o cuando una alerta se marca como falsa alarma. La llamada va por pg_net (asincrona: sale despues
-- del COMMIT) con la cabecera x-push-secreto. Contrato: docs/contrato-push.md.
--
-- Secretos en Vault (se crean a mano, ver backend/supabase/README.md; nunca van en el repositorio):
--   url_funciones  base de las Edge Functions, sin barra final
--                  local: http://host.docker.internal:54321/functions/v1
--                  nube:  https://<ref-del-proyecto>.supabase.co/functions/v1
--   push_secreto   el mismo valor que PUSH_SECRETO de la Edge Function
--
-- REGLA: este disparador NUNCA puede hacer fallar el guardado de una alerta ni de una crisis.
-- Si faltan los secretos o algo falla, avisa con un WARNING y sigue.

create extension if not exists pg_net with schema extensions;

create function notificar_push() returns trigger
language plpgsql security definer set search_path = '' as $$
declare
  v_url text;
  v_secreto text;
  v_evento text := case when tg_op = 'INSERT' then 'nueva' else 'falsa_alarma' end;
begin
  begin
    select decrypted_secret into v_url from vault.decrypted_secrets where name = 'url_funciones';
    select decrypted_secret into v_secreto from vault.decrypted_secrets where name = 'push_secreto';
    if coalesce(v_url, '') = '' or coalesce(v_secreto, '') = '' then
      raise warning 'notificar_push: faltan los secretos url_funciones o push_secreto en Vault; no se envio el push de la alerta %', new.id;
      return null;
    end if;
    perform net.http_post(
      url := rtrim(v_url, '/') || '/enviar-push',
      body := jsonb_build_object('alerta_id', new.id, 'evento', v_evento),
      headers := jsonb_build_object('Content-Type', 'application/json', 'x-push-secreto', v_secreto),
      timeout_milliseconds := 10000
    );
  exception when others then
    raise warning 'notificar_push: no se pudo encolar el push de la alerta %: %', new.id, sqlerrm;
  end;
  return null;
end;
$$;

-- Alerta nueva por push (la crea crisis_crea_alertas, o escalar_alertas para el segundo contacto)
create trigger alertas_push_nueva after insert on alertas
  for each row when (new.canal = 'push')
  execute function notificar_push();

-- Falsa alarma: falsa_alarma_en pasa de vacio a lleno
create trigger alertas_push_falsa_alarma after update of falsa_alarma_en on alertas
  for each row when (old.falsa_alarma_en is null and new.falsa_alarma_en is not null and new.canal = 'push')
  execute function notificar_push();

revoke all on function notificar_push() from public, anon, authenticated;
