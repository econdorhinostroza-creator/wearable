Web Flutter para enfermero, epileptólogo y paciente. Responsable: Joseph. Revisa: Ariana.
## Cómo correrla
1. Abre Docker y arranca Supabase local: `cd backend` y `npx supabase start`.
2. Copia la clave Publishable (`sb_publishable_...`) que muestra `npx supabase status`.
3. `cd apps/web` y `flutter run -d chrome --dart-define=SUPABASE_ANON_KEY=<clave publishable local>`.
Sin la clave, la web arranca con la clave vacía y el inicio de sesión falla.
Usuarios de prueba: `enfermera@example.com`, `epileptologa@example.com`, `paciente007@example.com` y `admin@example.com` (contraseña `prueba1234`).