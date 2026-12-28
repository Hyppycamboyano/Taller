# Taller

Panel de trabajo para tus proyectos locales y de GitHub sin salir del
escritorio: explorador y editor de archivos con resaltado de sintaxis,
búsqueda en todo el repositorio, vista dividida opcional, vista previa de
Markdown, HTML, imágenes y PDF, estado, diff y conflictos de git, historial con
detalle de commits, ejecución de scripts, terminal y botones para abrir
`opencode`.

![Taller con un repositorio de ejemplo abierto](docs/screenshot.png)

La aplicación sigue en vivo el tema, el idioma y el tamaño de texto de Omarchy.
Trabaja con archivos locales: al arrancar por primera vez no abre ningún
repositorio y muestra una pantalla de bienvenida para abrir uno local o conectar
una cuenta de GitHub. La ruta del repositorio se puede indicar en **Ajustes**,
en el diálogo de **GitHub** o con la variable `TALLER_REPO`.

## Uso

- **Archivos**: busca y filtra por nombre, alterna entre árbol de carpetas y
  lista plana, y usa el menú contextual (o el menú **Archivo**) para crear,
  renombrar, borrar, descartar cambios o recargar un archivo. **Recientes**
  recuerda los últimos archivos abiertos. También puedes arrastrar archivos a
  la ventana o abrir imágenes y PDF externos con `taller archivo.pdf` o
  «Abrir con Taller».
- **GitHub**: conecta un usuario de GitHub para listar todos sus proyectos
  públicos. Si añades un token personal (se guarda en los ajustes de Taller y
  nunca se muestra en la interfaz), también se incluyen los repositorios
  privados a los que tenga acceso. Puedes filtrar por nombre, descripción o
  lenguaje, abrir un proyecto ya clonado en la carpeta de proyectos (por
  defecto `~/Projects`), clonar los que falten y abrir su página en GitHub.
- **Editor**: resaltado de sintaxis, números de línea, deshacer/rehacer, buscar
  dentro del archivo (`Ctrl+F`) y tamaño de letra ajustable. Guarda con `Ctrl+S`
  de forma atómica; si cambias de archivo, de rama, de repositorio o ejecutas
  algo con cambios sin guardar, la app pregunta antes de descartarlos. Si el
  archivo cambia fuera de Taller (por ejemplo desde `opencode`) se avisa y se
  recarga solo cuando no hay cambios locales; si los hay, se conserva tu texto.
  Los borradores sin guardar se recuperan al volver a abrir la app.
- **Búsqueda y vista dividida**: `Ctrl+P` abre un buscador rápido de archivos
  del repositorio y `Ctrl+Shift+F` busca texto en todos los archivos. La vista
  dividida (`Ctrl+\`) es opcional: muestra dos archivos lado a lado o vuelve
  al editor único, y recuerda la preferencia.
- **Markdown y HTML**: **Ver Markdown** (`Ctrl+Shift+V`) muestra el archivo
  renderizado dentro de Taller, sin navegador externo.
- **Cambios**: el panel inferior muestra los archivos modificados y su diff con
  números de línea o en modo lado a lado, permite preparar/despreparar y
  descartar por archivo, escribir un mensaje y **Confirmar**, **Confirmar y
  subir**, **Traer** o **Subir**. Si un `pull` o cambio de rama produce
  conflictos, se resuelven desde la app eligiendo nuestro lado, el otro o ambos,
  y continuando o abortando la fusión.
- **Historial**: consulta los últimos commits, selecciona uno para ver sus
  archivos y diff, deshaz el último commit o enmienda su mensaje; crea o cambia
  de rama y haz `fetch` desde el diálogo de ramas.
- **Salida**: ejecuta los scripts del repositorio (`scripts/*.py` con Python y
  el resto con Bash), muestra su salida en directo y permite detenerlos.
- **Imágenes y PDF**: se abren en una vista previa integrada con fondo de
  tablero, zoom (`Ctrl+=` / `Ctrl+-`), botón **Ajustar** y tamaño de la imagen.
  Los PDF se renderizan con `poppler` y tienen botones **Anterior** /
  **Siguiente** (o `PgUp` / `PgDn`), contador de páginas, rotación, búsqueda de
  texto y copia del texto de la página.
- **Previsualizar** (`F5`) abre el archivo actual en el navegador.
- **Terminal** (`Ctrl+Shift+T`) abre una terminal en el repositorio.
- **opencode**: **Abrir opencode** (`Ctrl+O`) lo lanza en el repositorio y
  **Pedir a opencode** (`Ctrl+Shift+O`) lo abre con el archivo actual como
  contexto.
- **Ajustes**: cambia la ruta del repositorio y el tamaño de letra del editor.
  El tamaño y la posición de la ventana y de los paneles se recuerdan entre
  sesiones.

### Atajos

| Tecla | Acción |
| --- | --- |
| `Ctrl+S` | Guardar el archivo actual |
| `Ctrl+Z` / `Ctrl+Shift+Z` | Deshacer / rehacer |
| `Ctrl+F` | Buscar dentro del archivo |
| `Ctrl+P` | Abrir archivo por nombre en el repositorio |
| `Ctrl+Shift+F` | Buscar texto en todo el repositorio |
| `Ctrl+\` | Activar o desactivar la vista dividida |
| `Ctrl+Shift+V` | Ver el Markdown/HTML renderizado |
| `Ctrl+N` | Crear un archivo |
| `Ctrl+O` | Abrir opencode en el repositorio |
| `Ctrl+Shift+O` | Abrir opencode con el archivo actual |
| `Ctrl+Shift+T` | Abrir una terminal en el repositorio |
| `F5` | Abrir el archivo actual en el navegador |
| `Ctrl+=` / `Ctrl+-` | Aumentar / reducir la letra del editor o el zoom de la vista previa |
| `PgUp` / `PgDn` | Página anterior / siguiente en un PDF |
| `Ctrl+R` | Recargar el estado de git y la lista de archivos |
| `Ctrl+,` | Abrir ajustes |
| `Ctrl+Q` | Salir (pregunta si hay cambios sin guardar) |
| `F1` o `Ctrl+?` | Mostrar u ocultar los atajos |

## Requisitos

- Qt 6: `qt6-base`, `qt6-declarative`
- `git` y `opencode` en el `PATH`
- `python3` y `bash` para los scripts del repositorio
- `poppler` (`pdfinfo`, `pdftoppm` y `pdftotext`) para la vista previa,
  búsqueda y copia de texto de PDF
- Una terminal para lanzar opencode: `xdg-terminal-exec` (el lanzador de
  terminal de Omarchy) o `foot`

El panel también funciona sin Omarchy, con el tema oscuro y el acelerador
`#FFD60A` de reserva.

## Desarrollo

`bin/build` compila `build/taller` con CMake y `bin/test` construye y ejecuta
las pruebas sin pantalla. Para instalar la app en el lanzador de Omarchy:

```bash
cmake --install build --prefix ~/.local
```

El icono, el idioma y el tema se pueden revisar sin tocar el escritorio con
`omarchy agent look app -- ./build/taller` (y con `--theme catppuccin-latte`,
`--language da` o `--language ar`).
