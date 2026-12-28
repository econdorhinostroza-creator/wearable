-- sincronizar_lote: la app manda un lote (resumenes, crisis y datos de sus senales) y esta
-- funcion lo guarda de forma idempotente: reenviar el mismo lote no duplica nada.
--
-- Entrada (jsonb):
-- {
--   "dispositivo_id": "uuid",
--   "bateria": 80,                                   (opcional)
--   "resumenes": [ {boot_id, t_ms, momento, fc_lpm, eda_us, actividad,
--                   calidad_ppg, calidad_eda, calidad_acc}, ... ],
--   "crisis": [ {boot_id, t_ms_inicio, inicio, fin, confianza, origen,
--                "senales": [ {ruta_storage, t_desde_ms, t_hasta_ms, frecuencia_hz, submuestreada}, ... ]}, ... ]
-- }
-- Salida: {"resumenes_nuevos": n, "crisis_nuevas": n, "senales_nuevas": n}
--
-- Es security definer para poder completar el "fin" de una crisis que la app envio sin fin,
-- pero comprueba al inicio que quien llama es el paciente dueno del dispositivo.
-- Una crisis ya revisada (confirmada o falso positivo) no se modifica.

create or replace function sincronizar_lote(p jsonb)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_disp uuid := (p ->> 'dispositivo_id')::uuid;
  v_pac uuid;
  v_n_res int := 0;
  v_n_cri int := 0;
  v_n_sen int := 0;
  v_cri jsonb;
  v_crisis_id uuid;
  v_nueva boolean;
  v_filas int;
begin
  select d.paciente_id into v_pac from dispositivos d where d.id = v_disp;
  if v_pac is null then
    raise exception 'dispositivo no encontrado' using errcode = 'P0002';
  end if;
  if not es_su_paciente(v_pac) then
    raise exception 'no autorizado para este dispositivo' using errcode = '42501';
  end if;
  if jsonb_array_length(coalesce(p -> 'resumenes', '[]'::jsonb)) > 5000 then
    raise exception 'lote demasiado grande (maximo 5000 resumenes)' using errcode = '22023';
  end if;

  -- Resumenes: la clave natural (dispositivo_id, boot_id, t_ms) evita duplicados
  insert into resumenes (dispositivo_id, boot_id, t_ms, momento, fc_lpm, eda_us, actividad,
                         calidad_ppg, calidad_eda, calidad_acc)
  select v_disp, (r ->> 'boot_id')::int, (r ->> 't_ms')::bigint, (r ->> 'momento')::timestamptz,
         (r ->> 'fc_lpm')::smallint, (r ->> 'eda_us')::real, (r ->> 'actividad')::real,
         (r ->> 'calidad_ppg')::boolean, (r ->> 'calidad_eda')::boolean, (r ->> 'calidad_acc')::boolean
  from jsonb_array_elements(coalesce(p -> 'resumenes', '[]'::jsonb)) r
  on conflict do nothing;
  get diagnostics v_n_res = row_count;

  -- Crisis y sus senales
  for v_cri in select * from jsonb_array_elements(coalesce(p -> 'crisis', '[]'::jsonb)) loop
    insert into crisis (paciente_id, dispositivo_id, boot_id, t_ms_inicio, inicio, fin, confianza, origen)
    values (v_pac, v_disp, (v_cri ->> 'boot_id')::int, (v_cri ->> 't_ms_inicio')::bigint,
            (v_cri ->> 'inicio')::timestamptz, (v_cri ->> 'fin')::timestamptz,
            (v_cri ->> 'confianza')::smallint, coalesce(v_cri ->> 'origen', 'real'))
    on conflict (dispositivo_id, boot_id, t_ms_inicio) do update
      set fin = coalesce(excluded.fin, crisis.fin),
          confianza = coalesce(excluded.confianza, crisis.confianza)
      where crisis.revision = 'sin_revisar'
    returning id, (xmax = 0) into v_crisis_id, v_nueva;

    if v_crisis_id is null then   -- ya estaba revisada: no se toca
      select c.id into v_crisis_id from crisis c
      where c.dispositivo_id = v_disp and c.boot_id = (v_cri ->> 'boot_id')::int
        and c.t_ms_inicio = (v_cri ->> 't_ms_inicio')::bigint;
      v_nueva := false;
    end if;
    if v_nueva then v_n_cri := v_n_cri + 1; end if;

    insert into senales (crisis_id, ruta_storage, t_desde_ms, t_hasta_ms, frecuencia_hz, submuestreada)
    select v_crisis_id, s ->> 'ruta_storage', (s ->> 't_desde_ms')::bigint, (s ->> 't_hasta_ms')::bigint,
           (s ->> 'frecuencia_hz')::real, coalesce((s ->> 'submuestreada')::boolean, false)
    from jsonb_array_elements(coalesce(v_cri -> 'senales', '[]'::jsonb)) s
    on conflict do nothing;
    get diagnostics v_filas = row_count;
    v_n_sen := v_n_sen + v_filas;
  end loop;

  update dispositivos
  set ultimo_dato = now(),
      bateria = coalesce((p ->> 'bateria')::smallint, bateria)
  where id = v_disp;

  return jsonb_build_object('resumenes_nuevos', v_n_res, 'crisis_nuevas', v_n_cri, 'senales_nuevas', v_n_sen);
end;
$$;

revoke all on function sincronizar_lote(jsonb) from public, anon;
grant execute on function sincronizar_lote(jsonb) to authenticated;
