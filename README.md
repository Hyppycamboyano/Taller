# Taller

Panel de trabajo para preparar y publicar el repositorio `web-profesor` sin
salir del escritorio: lista de archivos, visor/editor, estado y diff de git,
botones para traer, confirmar y subir cambios, y un botón para abrir
`opencode` en el repositorio.

![Taller con el repositorio de ejemplo abierto](docs/screenshot.png)

La aplicación sigue en vivo el tema y el idioma de Omarchy, y no guarda ni
muestra datos reales del alumnado: edita los archivos del repositorio local
(por defecto `~/Projects/web-profesor`, o el que se indique con la variable
`TALLER_REPO`). Los datos reales siguen viviendo solo en la Raspberry Pi.

## Uso

- **Archivos**: haz clic en un archivo de la lista para abrirlo en el editor.
  Los archivos con cambios aparecen resaltados en el color de acento.
- **Editar y guardar**: escribe en el editor y pulsa `Ctrl+S` (o el botón
  **Guardar**). El guardado es atómico y, si cambias de archivo con cambios
  sin guardar, la app pregunta antes de descartarlos.
- **Git**: el panel inferior muestra el estado de los cambios y el `git diff`.
  Escribe un mensaje de commit y pulsa **Confirmar** para hacer `git add -A`
  y `git commit`; **Traer** hace `git pull --ff-only` y **Subir** hace
  `git push`.
- **opencode**: el botón **Abrir opencode** (o `Ctrl+O`) abre una terminal en
  el repositorio ejecutando `opencode` para trabajar con el agente.

### Atajos

| Tecla | Acción |
| --- | --- |
| `Ctrl+S` | Guardar el archivo actual |
| `Ctrl+O` | Abrir opencode en el repositorio |
| `Ctrl+R` | Recargar el estado de git y la lista de archivos |
| `Ctrl+Q` | Salir (pregunta si hay cambios sin guardar) |
| `F1` o `Ctrl+?` | Mostrar u ocultar los atajos |

## Requisitos

- Qt 6: `qt6-base`, `qt6-declarative`
- `git` y `opencode` en el `PATH`
- Una terminal para lanzar opencode: `xdg-terminal-exec` (el lanzador de
  terminal de Omarchy) o `foot`

El panel también funciona sin Omarchy, con el tema oscuro y el acelerador
`#FFD60A` de reserva.

## Desarrollo

`bin/build` compila `build/taller` con CMake y `bin/test` construye y ejecuta
las pruebas sin pantalla. Para probar la app en el lanzador de Omarchy antes
de empaquetarla:

```bash
cmake --install build --prefix ~/.local
```

El icono, el idioma y el tema se pueden revisar sin tocar el escritorio con
`omarchy agent look app -- ./build/taller` (y con `--theme catppuccin-latte`,
`--language da` o `--language ar`).
