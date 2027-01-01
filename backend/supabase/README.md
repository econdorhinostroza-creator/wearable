Backend Supabase: migraciones SQL, Edge Functions y datos semilla. Responsable: Elizabeth. Revisa: Ariana. Todo cambio de la base va como migración; nunca se edita a mano.

## Push de crisis (Edge Function `enviar-push`)

La base avisa al celular del enfermero en menos de 10 s: al guardarse una alerta (`alertas`, canal `push`) o al marcarse falsa alarma, el disparador `notificar_push()` llama por `pg_net` a la Edge Function `enviar-push`, que envía el mensaje por FCM (API HTTP v1). Contrato del mensaje: `docs/contrato-push.md`. Si el envío falla, la crisis y la alerta igual quedan guardadas.

Archivos: `functions/enviar-push/` (`index.ts`, `fcm.ts`, `mensaje.ts`, `mensaje_test.ts`), migración `20261217160000_disparador_push.sql`, prueba `pruebas/prueba_push.sql`. En `config.jsonc` la función tiene `verify_jwt: false`: no usa JWT de usuario, se autentica con el secreto `PUSH_SECRETO` (cabecera `x-push-secreto`).

### 1. Claves (nunca se suben al repositorio)

- Cuenta de servicio de Firebase: consola de Firebase, Configuración del proyecto, Cuentas de servicio, "Generar nueva clave privada". Cada persona genera la suya.
- `PUSH_SECRETO`: una cadena larga al azar, por ejemplo `openssl rand -hex 32`. Es la misma en la función y en Vault.

### 2. Preparar local

1. Crea `backend/supabase/functions/.env` (Git ya lo ignora por la regla `.env` del `.gitignore` de la raíz; compruébalo con `git check-ignore -v backend/supabase/functions/.env`):

   ```
   FIREBASE_SERVICE_ACCOUNT=<el JSON de la cuenta de servicio en UNA línea, o ese mismo JSON en base64>
   PUSH_SECRETO=<tu secreto>
   ```

   En Windows (PowerShell) el base64 evita problemas con comillas y saltos de línea:
   `[Convert]::ToBase64String([IO.File]::ReadAllBytes("cuenta.json"))`. `SUPABASE_URL` y `SUPABASE_SERVICE_ROLE_KEY` los inyecta Supabase.
2. Aplica la migración: `npx supabase db reset` (o `npx supabase migration up`).
3. Crea los dos secretos en Vault de la base local (Studio, SQL Editor, http://127.0.0.1:54323):

   ```sql
   select vault.create_secret('http://host.docker.internal:54321/functions/v1', 'url_funciones');
   select vault.create_secret('<el mismo PUSH_SECRETO>', 'push_secreto');
   ```

   La base corre dentro de Docker, así que para llegar a las funciones locales usa `host.docker.internal:54321` ([guía de webhooks de Supabase](https://supabase.com/docs/guides/database/webhooks), sección "Local development"; si no resuelve en tu sistema, usa la IP local de tu PC). Si el secreto ya existe, cámbialo con `select vault.update_secret('<id>', '<nuevo valor>');` (el id sale de `select id, name from vault.secrets;`). `db reset` borra Vault: hay que repetir este paso.
4. Sirve la función: `npx supabase functions serve enviar-push` (lee `functions/.env` solo). Si lo pones en otra ruta: `--env-file <ruta>`.

### 3. Preparar la nube

```
npx supabase secrets set FIREBASE_SERVICE_ACCOUNT="$(cat cuenta.json)" PUSH_SECRETO=<tu secreto> --project-ref <ref>
npx supabase functions deploy enviar-push --project-ref <ref>
npx supabase db push --project-ref <ref>
```

(también sirve `npx supabase secrets set --env-file functions/.env`; no hace falta volver a desplegar al cambiar secretos). En el SQL Editor del proyecto en la nube:

```sql
select vault.create_secret('https://<ref>.supabase.co/functions/v1', 'url_funciones');
select vault.create_secret('<el mismo PUSH_SECRETO>', 'push_secreto');
```

`<ref>` es el identificador del proyecto (Configuración, General). El despliegue toma `verify_jwt = false` de `config.jsonc`. Aviso: mientras una petición espera en `net.http_request_queue`, un rol de la base con acceso a esa tabla podría leer la cabecera con el secreto ([Supabase](https://supabase.com/docs/guides/functions/schedule-functions)); no des acceso a esa tabla a roles de la app.

### 4. Probar

- Mensaje (sin red): `cd backend/supabase/functions/enviar-push && deno test --allow-read mensaje_test.ts` (compara con `docs/push/ejemplos.json`).
- Base (sin red): `docker exec -i supabase_db_backend psql -U postgres -d postgres < backend\supabase\pruebas\prueba_push.sql` debe mostrar 11 filas en OK. Borra tus secretos de Vault dentro de la transacción y los devuelve con el ROLLBACK.
- Función sola, con una alerta real de tu base local (saca el id con `select id from alertas order by enviada_en desc limit 1;`):

  ```
  curl -i -X POST http://127.0.0.1:54321/functions/v1/enviar-push -H "x-push-secreto: <tu secreto>" -H "Content-Type: application/json" -d "{\"alerta_id\":\"<uuid>\",\"evento\":\"nueva\"}"
  ```

  Sin cabecera o con otro secreto responde 401; con tokens responde `{"enviados":n,"fallidos":n,"tokens_borrados":n}`.
- De punta a punta: inicia sesión en la app del enfermero (registra su token con `registrar_token_push`), deja la función sirviendo y guarda una crisis del paciente (simulador o `sincronizar`). El push debe llegar en menos de 10 s; la app mide el retraso con `creada_en` y `enviado_en`. Si no llega: `select id, status_code, error_msg, content from net._http_response order by id desc limit 5;` muestra lo que respondió la función, y la terminal donde corre `functions serve` (o Logs de la función en el panel de la nube) lo que hizo.
