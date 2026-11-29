# Wearable FBTCS

Pulsera para detectar crisis tónico-clónicas (FBTCS), con app Android, web y backend.
Equipo: Ariana (app y contrato BLE), Joseph (web, modelo de IA y paquete core) y
Elizabeth (repositorio, datos y backend).

## Estructura

| Carpeta | Qué contiene | Responsable |
|---|---|---|
| apps/movil/ | App Flutter para Android | Ariana |
| apps/web/ | Web Flutter | Joseph |
| packages/core/ | Modelos y conversiones compartidos | Joseph |
| backend/supabase/ | Migraciones, seed.sql y pruebas de Supabase | Elizabeth |
| datos/ | Scripts de extracción, muestras pequeñas y MANIFIESTO.csv | Elizabeth |
| modelo/ | Entrenamiento y modelo exportado | Joseph |
| docs/ | Contrato BLE, esquema, formato de ventanas y decisiones | Todo el equipo |

## Cómo trabajamos

- Nadie sube cambios directo a `main`: una rama por tarea (`tipo/persona-tema`, por ejemplo
  `data/elizabeth-muestras`) y un pull request que revisa otra persona.
- Los PR que tocan un contrato (contrato BLE, esquema o migraciones, packages/core, formato
  de ventanas) llevan "[Contrato]" en el título y necesitan el visto bueno de las otras dos personas.
- Para actualizar una rama se usa merge; no se usa rebase ni push --force.
- Commits en español, con verbo en presente y menos de 72 caracteres.
- No se suben datos completos, claves ni archivos de más de 50 MB. Los datos viven fuera
  del repositorio y se registran en datos/MANIFIESTO.csv.
- Se agregan archivos por su ruta, no con `git add .`.

## Cómo empezar

```
git clone https://github.com/econdorhinostroza-creator/wearable.git
cd wearable
git switch -c tipo/tu-nombre-tema
```

Antes de empezar una tarea nueva: `git switch main` y `git pull`.

## Supabase local

Necesita Docker Desktop y Node. Desde `backend/`:

```
npx supabase start
npx supabase db reset
```

`db reset` aplica las migraciones y seed.sql, que crea 5 usuarios de prueba (contraseña
`prueba1234`, solo local). Studio queda en http://127.0.0.1:54323. Para apagarlo:
`npx supabase stop` (nunca con `--no-backup`).
