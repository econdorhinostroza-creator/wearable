-- Sprint 4 (parte 1): tokens de push, alertas automaticas por crisis, escalado al segundo contacto
-- y falsa alarma. El envio real del push (FCM) lo hace una Edge Function con la clave de servicio.

-- ========== Tokens de push (un celular o navegador de un usuario) ==========
create table tokens_push (
  id uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references perfiles (id) on delete cascade,
  token text not null unique,
  plataforma text not null default 'android' check (plataforma in ('android', 'web')),
  actualizado_en timestamptz not null default now()
);
create index tokens_push_usuario_idx on tokens_push (usuario_id);

alter table tokens_push enable row level security;
-- Cada usuario ve y borra solo los suyos. Para guardar uno se usa registrar_token_push().
create policy tokens_ver on tokens_push for select using (usuario_id = auth.uid());
create policy tokens_borrar on tokens_push for delete using (usuario_id = auth.uid());

-- Si el token ya existia con otra cuenta (el celular cambio de usuario), pasa a la cuenta actual
create function registrar_token_push(p_token text, p_plataforma text default 'android')
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'hace falta iniciar sesion' using errcode = '42501';
  end if;
  if p_token is null or length(trim(p_token)) = 0 then
    raise exception 'token vacio' using errcode = '22023';
  end if;
  insert into tokens_push (usuario_id, token, plataforma)
  values (auth.uid(), p_token, p_plataforma)
  on conflict (token) do update
    set usuario_id = auth.uid(), plataforma = excluded.plataforma, actualizado_en = now();
end;
$$;

-- ========== Alertas: una por destinatario y crisis ==========
alter table alertas add constraint alertas_unica unique (crisis_id, destinatario_id, canal);

-- Al guardarse una crisis, se avisa por push a los enfermeros del paciente
create function crear_alertas_crisis() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into alertas (crisis_id, destinatario_id, canal)
  select new.id, a.usuario_id, 'push'
  from asignaciones a
  where a.paciente_id = new.paciente_id and a.funcion = 'enfermero'
  on conflict do nothing;
  return new;
end;
$$;

create trigger crisis_crea_alertas after insert on crisis
  for each row execute function crear_alertas_crisis();

-- ========== Escalado: si nadie vio el aviso en p_espera, se avisa al segundo contacto ==========
-- Lo llama una tarea programada cada minuto. Devuelve cuantas alertas nuevas creo.
create function escalar_alertas(p_espera interval default interval '2 minutes')
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_nuevas integer;
begin
  with vencidas as (
    update alertas a set escalada_en = now()
    from crisis c
    where c.id = a.crisis_id
      and a.canal = 'push'
      and a.visto_en is null and a.escalada_en is null and a.falsa_alarma_en is null
      and a.enviada_en <= now() - p_espera
      and c.revision = 'sin_revisar'
      and exists (select 1 from asignaciones s
                  where s.paciente_id = c.paciente_id and s.usuario_id = a.destinatario_id
                    and s.funcion = 'enfermero')
      and not exists (select 1 from alertas x where x.crisis_id = a.crisis_id and x.visto_en is not null)
    returning a.crisis_id
  ),
  nuevas as (
    insert into alertas (crisis_id, destinatario_id, canal)
    select distinct v.crisis_id, s.usuario_id, 'push'
    from vencidas v
    join crisis c on c.id = v.crisis_id
    join asignaciones s on s.paciente_id = c.paciente_id and s.funcion = 'segundo_contacto'
    on conflict do nothing
    returning 1
  )
  select count(*) into v_nuevas from nuevas;
  return v_nuevas;
end;
$$;

-- ========== Falsa alarma: la marca el paciente (o su app) sobre su propia crisis ==========
create function marcar_falsa_alarma(p_crisis uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_pac uuid;
  v_n integer;
begin
  select paciente_id into v_pac from crisis where id = p_crisis;
  -- Mismo error si no existe o si es de otro paciente: asi no se revela si una crisis existe
  if v_pac is null or not es_su_paciente(v_pac) then
    raise exception 'crisis no encontrada o no autorizada' using errcode = '42501';
  end if;
  update alertas set falsa_alarma_en = now()
  where crisis_id = p_crisis and falsa_alarma_en is null;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

-- ========== Permisos de ejecucion ==========
revoke all on function registrar_token_push(text, text) from public, anon;
revoke all on function marcar_falsa_alarma(uuid) from public, anon;
revoke all on function escalar_alertas(interval) from public, anon, authenticated;   -- solo la tarea programada
revoke all on function crear_alertas_crisis() from public, anon, authenticated;
grant execute on function registrar_token_push(text, text) to authenticated;
grant execute on function marcar_falsa_alarma(uuid) to authenticated;
