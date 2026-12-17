# Configurar Firebase para el push

Firebase solo se usa para Cloud Messaging (FCM). El inicio de sesión y los datos siguen en Supabase.
El plan gratis (Spark) alcanza.

## A. Crear el proyecto (Ariana, consola web, 5 min)

1. Entra a https://console.firebase.google.com con tu cuenta de Google y pulsa **Crear proyecto**.
2. Nombre: `wearable-fbtcs`. Desactiva Google Analytics (no lo usamos) y pulsa **Crear proyecto**.
3. No actives Authentication, Firestore ni otros productos. Con Authentication activado, una clave
   de cuenta de servicio filtrada sería mucho más peligrosa.
4. Anota el **ID del proyecto** (Configuración del proyecto → General). Lo piden los pasos B y C.
5. En **Configuración del proyecto → Usuarios y permisos**, agrega a Elizabeth como propietaria
   (necesita generar la clave del paso C) y a Joseph (la web y Firebase Hosting son suyos).

## B. Conectar la app (Ariana, en tu PC, 10 min)

Necesitas Node.js para la CLI de Firebase. En una terminal:

```
npm install -g firebase-tools
firebase login
dart pub global activate flutterfire_cli
```

Si `flutterfire` no se reconoce, agrega `%LOCALAPPDATA%\Pub\Cache\bin` al PATH y abre otra terminal.

Antes de seguir, revisa en `android/app/build.gradle.kts` (o `build.gradle`) que `applicationId`
sea `pe.edu.unmsm.makitalab.movil`. Después, desde la carpeta de la app:

```
flutter pub add firebase_core firebase_messaging
flutterfire configure --project=<ID del proyecto> --platforms=android
```

Esto registra la app Android en Firebase y crea `lib/firebase_options.dart` y
`android/app/google-services.json`. **Esos dos archivos no se suben al repositorio**: agrégalos al
`.gitignore` de `apps/movil`. Cada persona del equipo los genera con el mismo comando.

## C. La clave para enviar (Elizabeth, en su PC)

1. Configuración del proyecto → **Cuentas de servicio** → **Generar nueva clave privada** →
   **Generar clave**. Se descarga un JSON.
2. Guárdalo fuera del repositorio. Va en el secreto `FIREBASE_SERVICE_ACCOUNT` de la Edge Function
   (en local, `backend/supabase/functions/.env`; en la nube, `supabase secrets set`). Los pasos
   exactos están en `backend/supabase/README.md`.
3. Nunca lo mandes por WhatsApp ni por correo. Quien necesite una clave, genera la suya.
4. Si una clave se filtra: Cuentas de servicio → **Administrar permisos de la cuenta de servicio**
   (abre Google Cloud) → elimina esa clave y genera otra.

## D. Primera prueba, sin backend

1. Corre la app en tu celular, inicia sesión como enfermero y copia el token que imprime en el log.
2. Consola de Firebase → **Messaging** → nueva campaña de notificación → **Enviar mensaje de
   prueba** → pega el token.
3. Con la app en segundo plano, la notificación debe aparecer. La app no abre la pantalla de la
   alerta con este mensaje porque no trae los datos del contrato; eso es lo esperado.

## E. Prueba completa (cuando la Edge Function esté desplegada)

Inserta una crisis de prueba para un paciente asignado al enfermero. El push debe llegar en menos
de 10 s y la pantalla de la alerta muestra el retraso medido. La meta del tablero es lograrlo en
20 pruebas seguidas.
