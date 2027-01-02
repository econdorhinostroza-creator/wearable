# Registro de decisiones

| Fecha | Decisión | Estado |
|---|---|---|
| 24-nov-2026 | Ventana estándar de −2 a +15 min; búfer de 3 min en la pulsera | Acordada |
| 24-nov-2026 | Cuenta de cancelación de 15 s y escalado al segundo contacto a los 2 min | Por validar con el epileptólogo |
| 24-nov-2026 | Escalado sin internet: ¿se avisa siempre al segundo contacto a los 2 min? | Abierta |
| 24-nov-2026 | La cuenta de 15 s empieza al detectar la pulsera o al recibir la app el evento | Abierta |
| 24-nov-2026 | microSD en la pulsera (ventana extendida −10/+30 min) | Abierta (hardware) |
| 26-nov-2026 | Recortes de crisis de −3/+15 min desde los zips originales del E4 (señales crudas), no desde las ventanas | Acordada |
| 26-nov-2026 | Ventanas de Mayo: ACC en g filtrado 0,5–15 Hz, sin componente continua (sin gravedad); por eso llega a ±3,1 g | Acordada |
| 26-nov-2026 | Etiqueta ictal en Mayo: el centro de la ventana cae en el intervalo (solape de 5 s o más). En SeizeIT2 basta cualquier solape | Acordada |
| 26-nov-2026 | Partición entrenamiento/prueba por evento o por sesión, nunca por ventana | Acordada |
| 26-nov-2026 | Solo 3 de los 4 eventos de Mayo tienen EDA útil (E12 solo ACC); en el reproductor la EDA de E12 va como "no disponible" | Acordada |
| 28-nov-2026 | Mayo es probablemente de un solo paciente (1110): el modelo no demostraría generalizar a otros pacientes | Por confirmar |
| 28-nov-2026 | Unidades por confirmar: ACC de SeizeIT2 (el EDF no la declara) y EDA máxima de 225 µS en Mayo (posible artefacto) | Abierta |
| 28-nov-2026 | La app reenvía con "ignorar duplicados" (on conflict do nothing); no puede sobrescribir filas | Acordada (probada) |
| 28-nov-2026 | Usuarios de prueba locales creados por seed.sql (contraseña prueba1234, solo Supabase local) | Acordada |
| 27-dic-2026 | Señales en Storage: archivo inmutable (sin update ni delete con sesión de usuario); un tramo nuevo es un archivo nuevo | Propuesta (PR #24) |
| 27-dic-2026 | Nombre de una crisis real: `<código>/<uuid del EVENTO>_<t_desde_ms>_<t_hasta_ms>.bin` y `.sub.json`; solo letras, números, `-` y `_`, sin subcarpetas | Propuesta (PR #24) |
| 27-dic-2026 | La app genera y sube el `.bin` y el `.sub.json` (1000 cubetas con mínimo y máximo por canal); el servidor no genera nada. La web v1 no decodifica el `.bin` y avisa si falta la reducida | Propuesta (PR #24) |
| 27-dic-2026 | El segundo contacto no descarga la señal cruda (ve la crisis y las filas de `senales`); lo leen paciente, enfermero, epileptólogo y admin | Propuesta (PR #24) |
| 27-dic-2026 | `senales.ruta_storage` se valida en la base (carpeta del paciente de la crisis, extensión según `submuestreada`); `sincronizar` responde 400 y la app no reintenta ese lote | Propuesta (PR #24) |
| 27-dic-2026 | El `.bin` no lleva versión propia (vale la del paquete CRUDA del contrato BLE); un formato nuevo usa otra extensión y una migración | Propuesta (PR #24) |
| 29-dic-2026 | La señal en vivo va por Realtime broadcast en el canal privado `senales:<código>`: la reciben paciente, enfermero, epileptólogo y admin (no el segundo contacto); solo el paciente publica en su canal. Requiere «Allow public access» desactivado en el proyecto | Propuesta (PR #30) |
| 1-ene-2027 | Presence en el mismo canal: enfermero, epileptólogo y admin anuncian que miran; la app del paciente transmite solo mientras haya alguien y apaga el modo en vivo al vaciarse; el paciente escucha y no anuncia | Propuesta (PR #30) |
