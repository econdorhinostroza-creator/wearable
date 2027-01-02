# J5.1 — Vista del paciente y reporte PDF

La ruta /paciente muestra el historial de la cuenta autenticada. La consulta
usa pacientes.usuario_id = auth.uid() y las políticas RLS existentes; no recibe
un identificador de paciente desde el navegador. Es una vista de solo lectura.
El periodo inicial es de 30 días de calendario de Lima. Las simulaciones se
excluyen por defecto y pueden incluirse explícitamente. Los eventos reales
confirmados, sin revisar y falsos positivos se cuentan por separado.

El reporte se genera localmente con los filtros visibles; no carga documentos
en Storage. No incluye notas clínicas ni identificadores internos. El archivo
descargado contiene datos privados: debe guardarse y compartirse con cuidado.

## Validación local antes de solicitar revisión

- Instalar dependencias: en apps/web ejecutar `flutter pub add pdf printing`.
- Ejecutar `dart format`, `flutter analyze --no-pub` y `flutter test --no-pub`.
- Ingresar como paciente de prueba P-007: verificar historial, estado y duración.
- Activar/desactivar simulaciones; verificar que el historial y PDF coincidan.
- Cambiar fechas, incluyendo el límite de medianoche de Lima.
- Descargar y abrir PDF con registros y sin registros.
- Salir, ingresar con otra cuenta y confirmar que no aparecen datos de P-007.
- Probar una cuenta de paciente sin vinculación y una desconexión de red.
- Confirmar que enfermería y epileptología conservan sus rutas.
- Con dos pacientes de prueba, comprobar RLS también por consultas directas
  autenticadas, no solo por lo que la interfaz muestra.

Dependencia: J4.1. No requiere señal en vivo (J4.2) para desarrollar o probar.
No publicar ni fusionar antes de revisar las dependencias del proyecto.
