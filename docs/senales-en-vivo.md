# Señal en vivo (Realtime broadcast)

Responsable del backend: Elizabeth. Consumen: Ariana (la app publica) y Joseph (la web recibe, J4.2).

La app del paciente publica lo que le llega de la pulsera y la web del enfermero o del epileptólogo lo
dibuja en vivo. Es efímero: Realtime no guarda los mensajes ni los reenvía si alguien se desconecta. La
señal completa de la ventana sigue yendo a Storage al terminar (docs/senales-storage.md).

## Canal y permisos

- Canal: **`senales:<código del paciente>`**, por ejemplo `senales:P-007`. Tiene que ser un canal
  **privado** (`private: true`): solo en canales privados se aplican las políticas de abajo.
- **Recibir:** el paciente, su enfermero, su epileptólogo y el admin. El segundo contacto no (es la misma regla
  que para descargar la señal de Storage).
- **Enviar:** solo el paciente, y solo a su propio canal. Nadie más puede publicar en él.
- Solo cuenta el tipo `broadcast`. Cualquier otro canal (`avisos:...`) no tiene política y queda negado.
- Las políticas están en la migración `20261229190000_realtime_senales_en_vivo.sql` y se prueban con
  `backend/supabase/pruebas/prueba_realtime.sql` (18 casos). No afectan a los cambios de crisis y alertas
  (`postgres_changes`), que siguen usando la RLS de esas tablas.
- **Ajuste del proyecto (una vez, en el panel de Supabase):** Realtime → Settings → desactivar
  **«Allow public access»**. Si está activo, alguien con la clave publicable podría usar un canal público con
  el mismo nombre, sin pasar por las políticas.

## Cómo usarlo

supabase-js (web):
```js
await supabase.realtime.setAuth();   // con la sesión iniciada, antes de suscribirse
const canal = supabase.channel('senales:P-007', { config: { private: true } });
canal
  .on('broadcast', { event: 'trozo' }, ({ payload }) => { /* dibujar */ })
  .subscribe((estado, error) => { /* SUBSCRIBED, o error si no tiene permiso */ });
```

supabase_flutter (app, el paciente publica):
```dart
final canal = supabase.channel('senales:P-007', opts: const RealtimeChannelConfig(private: true));
canal.subscribe();
await canal.sendBroadcastMessage(event: 'trozo', payload: {...});
```
La forma exacta de `sendBroadcastMessage` y de `RealtimeChannelConfig` depende de la versión de
`supabase_flutter`: confirmarla con la versión que usa la app. El paquete C# no soporta canales privados.

## Mensaje (provisional, falta confirmar entre Ariana y Joseph)

Evento `trozo`, con estos campos (los que dejó Joseph en #28):
`boot_id`, `t_ms` (reloj de la pulsera), `acc_x_g`, `acc_y_g`, `acc_z_g`, `ppg_ir` y `eda_us`.
Sin decidir todavía: frecuencia de envío, cuántas muestras lleva cada trozo y qué hace la web si faltan
trozos. El contrato de unidades y de tiempo es el de `docs/senales-storage.md`.
