-- marcar_visto: el destinatario marca su alerta como vista, con la hora de la base (now()).
-- Reemplaza la politica alertas_visto, que dejaba a la enfermera cambiar cualquier columna de su alerta.

create function marcar_visto(p_alerta uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  v_n integer;
begin
  if auth.uid() is null then
    raise exception 'hace falta iniciar sesion' using errcode = '42501';
  end if;
  update alertas set visto_en = now()
  where id = p_alerta and destinatario_id = auth.uid() and visto_en is null;
  get diagnostics v_n = row_count;
  return v_n > 0;   -- false si no es su alerta, no existe o ya estaba vista
end;
$$;

drop policy alertas_visto on alertas;   -- sin politica de UPDATE, nadie cambia alertas por la API

revoke all on function marcar_visto(uuid) from public, anon;
grant execute on function marcar_visto(uuid) to authenticated;
