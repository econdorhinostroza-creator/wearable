# J5.2 — Preparación y publicación de la web

La aplicación Flutter web se compila como archivos estáticos. El backend,
autenticación, autorización, Storage y Realtime siguen en Supabase. El
alojamiento web no recibe las señales ni almacena el historial o los PDF.

## Validación automatizada

El workflow **Web Flutter** verifica cambios de `apps/web` y `packages/core`
con Flutter 3.50.1 (la versión usada para validar J5.1), lockfile, análisis,
pruebas y compilación release. En esta fase compila con una configuración local
ficticia; ese build no se publica ni se entrega como un producto funcional.
No modifica la base de datos ni requiere claves reales.

Validación manual desde PowerShell en la raíz del repositorio:

```powershell
python -m unittest discover -s .github/scripts -p "test_validar_config_web.py"
cd apps/web
flutter analyze --no-pub
flutter test --no-pub
```

## Antes de preparar el paquete definitivo

- Integrar y validar J4.1, J4.2, J5.1, las correcciones de sesión y el contrato
  de señal privada/Presence. No compilar únicamente una rama de desarrollo.
- Elizabeth debe entregar E5.1: URL HTTPS del proyecto de Supabase y clave
  publicable (o anon legacy) y confirmar migraciones, RLS, Storage, Auth,
  Realtime y configuración push del entorno de prueba.
- Usar cuentas y datos exclusivamente ficticios para la demostración pública.
  Comprobar accesos cruzados reales con dos cuentas de prueba, tanto en la UI
  como mediante consultas autenticadas: tablas, archivos y canales privados.
- Revisar los datos que se descargan al navegador, cerrar sesión y cambiar de
  cuenta, comprobar que no se muestran datos previamente cargados.
- Verificar el repositorio público: no versionar credenciales privilegiadas,
  datos de pacientes, exportaciones clínicas, tokens ni contraseñas reales.
- El equipo debe autorizar el destino y el alcance del piloto. No usar datos
  clínicos reales hasta completar sus requisitos de privacidad y seguridad.

## Preparar versión para alojamiento estático

La persona con permiso de administración debe configurar el entorno GitHub
Actions `web-publicacion`, restringir sus despliegues a `main` y, si está
disponible, exigir revisión/confirmación del equipo. Crear variables de
entorno (Variables, no secretos):

- `SUPABASE_URL`: origen HTTPS de E5.1.
- `SUPABASE_ANON_KEY`: clave publicable de ese proyecto o JWT anon.

Estas dos variables serán visibles en el JavaScript generado. Nunca usar
una clave `service_role`, `sb_secret_`, token de usuario o credencial de
administración. El validador comprueba estructura; no comprueba autenticidad,
alcance de las políticas RLS ni que el backend integrado esté listo.

Tras fusionar las dependencias y autorizar el piloto, abrir Actions →
**Web Flutter** → Run workflow, elegir `main` y activar
`generar_publicacion`. Se ejecutan los análisis y pruebas antes de producir
el artefacto `wearable-web-<commit>`. Descargarlo y verificarlo; no contiene
datos de prueba descargados de Supabase y **no se despliega automáticamente**.

## Alojamiento propuesto (por confirmar con el equipo)

Cloudflare Pages con Direct Upload permite alojar la carpeta estática ya
compilada, sin integrar las credenciales de alojamiento en el repositorio.
Crear el proyecto de Pages en una cuenta autorizada del equipo, configurar
el destino HTTPS y subir el contenido del archivo de Actions descomprimido
(`index.html` en la raíz). La compilación usa base href `/` para el dominio
raíz asignado al proyecto. Si se decide usar un subdirectorio, cambiar la
base href y probar todas las rutas de nuevo.

GitHub Pages desaconseja sitios que reciben credenciales de acceso, por lo
que no se propone para esta aplicación autenticada. El artefacto es portable
a otro proveedor estático autorizado.

Guías oficiales:
- https://developers.cloudflare.com/pages/get-started/direct-upload/
- https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits
- https://supabase.com/docs/guides/getting-started/api-keys

## Aceptación de J5.2 (entorno remoto de demostración)

- [ ] PR de web y backend integrados; compilación verde en main.
- [ ] E5.1 confirmado, RLS y canales privados verificados con cuentas ficticias.
- [ ] Alojamiento autorizado por el equipo y URL HTTPS operativa.
- [ ] Login, logout, recarga y roles correctos en Chrome.
- [ ] Panel, registro, vista peri-ictal, señal en vivo y PDF probados en remoto.
- [ ] Sin acceso cruzado, claves privilegiadas ni datos clínicos en el artefacto.
- [ ] Demo 2 integrada: crisis simulada, alarma, push y web; registrar las
  pruebas y limitaciones pendientes antes de marcar el hito.
