# MiniTask

Grabador y reproductor de macros para Windows al estilo [TinyTask](https://www.tinytask.net/): graba lo que haces con el teclado y el ratón y lo repite cuando quieras.

## Descargar y usar

1. Descarga [`MiniTask.vbs`](MiniTask.vbs) (botón *Download raw file*).
2. Doble clic. Ya está: no requiere instalación ni dependencias.

Funciona en cualquier Windows 10/11 (solo necesita PowerShell, incluido de serie).

## Funciones

- Graba teclado, clics, movimiento del ratón y rueda, con tiempos fieles a la grabación.
- Reproduce una vez o en bucle, con velocidad ajustable (0,25x - 4x).
- Guarda y carga macros en `.mrec` (texto plano).
- Atajos globales configurables con cualquier tecla.

## Atajos por defecto

| Tecla | Acción |
|---|---|
| `F9`  | Empezar / parar de grabar |
| `F10` | Reproducir (o detener) |
| `F11` | Reproducir en bucle (o detener) |
| `F12` | Detener todo |

Los atajos funcionan aunque MiniTask no tenga el foco, y se pueden cambiar desde la ventana.

## Archivos del repositorio

- `MiniTask.vbs` - la aplicación completa en un único archivo (~35 KB).
- `MiniTask.ps1` - código fuente (PowerShell + WinForms).
- `MiniTask.ico` - icono de la aplicación.

## Limitaciones

- No puede enviar entrada a ventanas elevadas si MiniTask no corre como administrador.
- Durante la grabación se registra todo, incluidos clics en la propia ventana de MiniTask.
