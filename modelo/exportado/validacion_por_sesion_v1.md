# Validación por sesión (modelo v1)

Cada pliegue deja fuera una sesión completa. Las falsas alarmas se miden sobre todas las ventanas normales de esa sesión. Las falsas por hora suponen que el detector evalúa una ventana cada 10 s (proporción de ventanas normales marcadas × 360; el doble si evalúa cada 5 s). Las ventanas normales de la base están muestreadas una por minuto, así que las horas no son horas continuas de registro.

| Variante | Pliegue | Evento | Ictales detectadas | Falsas alarmas | Horas equivalentes | Falsas por hora aprox. |
|---|---|---|---|---|---|---|
| completo | E01 | E01 | 21/21 (100 %) | 94/2089 (4.5 %) | 5.8 | 16 |
| sin_EDA | E01 | E01 | 21/21 (100 %) | 373/2089 (17.9 %) | 5.8 | 64 |
| completo | E09+E10 | E09 | 7/14 (50 %) | 37/2508 (1.5 %) | 7.0 | 5 |
| completo | E09+E10 | E10 | 13/17 (76 %) | 37/2508 (1.5 %) | 7.0 | 5 |
| sin_EDA | E09+E10 | E09 | 11/14 (79 %) | 173/2508 (6.9 %) | 7.0 | 25 |
| sin_EDA | E09+E10 | E10 | 8/17 (47 %) | 173/2508 (6.9 %) | 7.0 | 25 |
| sin_EDA | E12 | E12 | 17/17 (100 %) | 397/2289 (17.3 %) | 6.4 | 62 |
