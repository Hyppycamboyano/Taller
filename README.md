# Taller

Panel de trabajo para tus proyectos locales y de GitHub sin salir del
escritorio: explorador y editor de archivos con pestañas y resaltado de
sintaxis, búsqueda y reemplazo, vista dividida opcional, vista previa de
Markdown, HTML, imágenes y PDF, git completo con conflictos a tres columnas,
integración con GitHub, ejecución de tareas, terminal y `opencode` integrados
en pestañas inferiores.

![Taller con un repositorio de ejemplo abierto](docs/screenshot.png)

## Descargas

Descarga directa de la última versión publicada (**Taller 0.6.2**); no hace falta
buscar entre releases:

- **Ubuntu/Debian (`.deb`)**: [Taller-0.6.2-amd64.deb](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-amd64.deb)
- **Fedora/RHEL (`.rpm`)**: [Taller-0.6.2-x86_64.rpm](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-x86_64.rpm)
- **Arch Linux (`.pkg.tar.zst`)**: [Taller-0.6.2-x86_64.pkg.tar.zst](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-x86_64.pkg.tar.zst)
- **Windows (`-setup.exe`)**: [Taller-0.6.2-setup.exe](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-setup.exe)

Instalación rápida:

```bash
sudo apt install ./Taller-0.6.2-amd64.deb        # Ubuntu/Debian
sudo dnf install ./Taller-0.6.2-x86_64.rpm       # Fedora/RHEL
sudo pacman -U ./Taller-0.6.2-x86_64.pkg.tar.zst # Arch Linux
```

En Windows ejecuta `Taller-0.6.2-setup.exe` y sigue el asistente. Hay más
detalles y versiones anteriores en [`packages/README.md`](packages/README.md) y
en [GitHub Releases](https://github.com/Hyppycamboyano/Taller/releases).

La aplicación sigue en vivo el tema y el tamaño de texto de Omarchy. El idioma
de la interfaz se elige en **Ajustes** (**Castellano** por defecto, o
**Inglés**). Trabaja con archivos locales: al arrancar por primera vez no abre
ningún repositorio y muestra una pantalla de bienvenida para abrir uno local o conectar
una cuenta de GitHub. La ruta del repositorio se puede indicar en **Ajustes**,
en el diálogo de **GitHub** o con la variable `TALLER_REPO`.

## Interfaz para portátiles

La barra superior se vuelve compacta en ventanas estrechas (menos de 1080 px) y
los paneles laterales e inferiores se pueden redimensionar. El panel inferior
tiene pestañas para **Cambios**, **Historial**, **Salida**, **Terminal**,
**opencode** y **Problemas**, de modo que la terminal y el agente comparten
espacio en lugar de ocupar paneles fijos. Se recuerdan el tamaño y la posición
de la ventana, los paneles, las pestañas de archivos abiertas, la pestaña
inferior activa, el tamaño de letra, la vista dividida, el modelo de opencode y
los borradores sin guardar.

## Uso

- **Archivos y pestañas**: abre varios archivos en pestañas con indicador de
  cambios sin guardar, cambia entre ellos sin perder el texto de cada uno y
  ciérralos con confirmación si hay cambios. El menú contextual (o **Archivo**)
  permite crear, renombrar, borrar, descartar cambios o recargar; borrar y
  renombrar se pueden deshacer. **Recientes** recuerda los últimos archivos.
  También puedes arrastrar archivos a la ventana o abrir imágenes y PDF
  externos con `taller archivo.pdf` o «Abrir con Taller».
- **Editor**: resaltado de sintaxis, números de línea, deshacer/rehacer, buscar
  y reemplazar dentro del archivo (`Ctrl+F` / `Ctrl+H`), reemplazo en todo el
  repositorio, ir a la línea (`Ctrl+G`), tamaño de letra ajustable y formato al
  guardar con `clang-format`, `prettier`, `black`, `rustfmt` o `gofmt` cuando
  estén disponibles. Guarda con `Ctrl+S` de forma atómica. Si el archivo cambia
  fuera de Taller (por ejemplo desde `opencode`) se avisa y se recarga solo
  cuando no hay cambios locales; si los hay, se conserva tu texto.
- **Historial por archivo**: consulta los commits y diffs de un archivo concreto.
- **Problemas**: los diagnósticos y linters del archivo actual (JSON inválido,
  marcadores de conflicto, `eslint`, `ruff`, etc.) aparecen en la pestaña
  **Problemas**.
- **Búsqueda y vista dividida**: `Ctrl+P` abre un buscador rápido de archivos
  del repositorio y `Ctrl+Shift+F` busca texto en todos los archivos (con
  opción de reemplazar). La vista dividida (`Ctrl+\`) es opcional: muestra dos
  archivos lado a lado o vuelve al editor único, y recuerda la preferencia.
- **Paleta de comandos**: `Ctrl+Shift+P` reúne acciones de archivo, editor, git,
  GitHub, paneles y proyectos.
- **Markdown, HTML, imágenes y PDF**: **Ver Markdown** (`Ctrl+Shift+V`) muestra
  el archivo renderizado dentro de Taller. Las imágenes y PDF se abren en una
  vista previa integrada con zoom (`Ctrl+=` / `Ctrl+-`), botón **Ajustar**,
  rotación, búsqueda y copia de texto de la página.
- **Cambios**: el panel inferior muestra los archivos modificados y su diff con
  números de línea o en modo lado a lado. Permite preparar/despreparar por
  archivo y por bloque (hunk), descartar cambios, escribir un mensaje con
  sugerencias basadas en el historial y **Confirmar**, **Confirmar y subir**,
  **Traer** o **Subir**. Si un `pull` o cambio de rama produce conflictos, se
  resuelven eligiendo nuestro lado, el otro o ambos, con una vista de tres
  columnas (nuestro / base / suyo), y continuando o abortando la fusión.
- **Historial y ramas**: consulta los últimos commits con su grafo visual y
  detalle de archivos y diff, deshaz el último commit o enmienda su mensaje;
  crea, cambia y compara ramas, y haz `fetch` desde el diálogo de ramas. El
  diálogo de extras de git gestiona stashes, remotos y etiquetas.
- **GitHub**: conecta un usuario de GitHub para listar sus proyectos públicos o
  todos los accesibles con un token personal (se guarda en los ajustes y nunca
  se muestra). También se puede detectar el token de `GITHUB_TOKEN`,
  `GH_TOKEN` o `gh auth login`. Ordena por actualización, nombre, estrellas o
  favoritos, oculta forks y archivados, marca proyectos recientes y favoritos,
  indica cambios locales y clona con rama y historial superficial opcionales,
  mostrando progreso con cancelación y reintento. **Publicar** crea el
  repositorio remoto, añade `origin` y hace el primer push. **Actividad**
  muestra notificaciones, issues, pull requests y ejecuciones de GitHub
  Actions, y **Buscar** busca en todos los repositorios.
- **Salida y tareas**: ejecuta los scripts del repositorio y detecta tareas de
  `package.json`, `Makefile`, `Cargo.toml` y `pyproject.toml` para lanzarlas
  desde la pestaña **Salida**.
- **Terminal**: terminal real integrada con libvterm y PTY en la pestaña
  **Terminal** (`Ctrl+Shift+T`).
- **opencode**: chat integrado en la pestaña **opencode** (`Ctrl+O`) con
  selección de modelo, prompt libre y acciones rápidas para explicar, revisar,
  refactorizar o corregir. Las pestañas de sesión se cambian con clic del ratón,
  con los botones **‹ / Sesiones / ›** de su barra, con `Alt+↑` / `Alt+↓`, con
  `Ctrl+Tab` / `Ctrl+Shift+Tab` o con `Ctrl+1`–`Ctrl+9`; **Sesiones** abre la
  lista de conversaciones recientes. El botón de revisión prepara una
  instantánea del árbol de trabajo y, al volver a **Cambios**, permite aceptar
  o descartar los cambios hechos por el agente.
- **Nuevo proyecto**: `Ctrl+Shift+N` abre un asistente con plantillas vacía,
  web, Python, Node, Qt y Rust que crea la carpeta, inicializa git y la abre.
- **Ajustes**: cambia la ruta del repositorio, el idioma de la aplicación
  (**Castellano** o **Inglés**), el tamaño de letra, el formato al guardar,
  edita los atajos de teclado (con botón para restaurar los valores
  predeterminados) y busca actualizaciones de Taller en GitHub.

### Atajos

| Tecla | Acción |
| --- | --- |
| `Ctrl+S` | Guardar el archivo actual |
| `Ctrl+Z` / `Ctrl+Shift+Z` | Deshacer / rehacer |
| `Ctrl+F` | Buscar dentro del archivo |
| `Ctrl+H` | Reemplazar dentro del archivo |
| `F3` | Siguiente coincidencia |
| `Ctrl+G` | Ir a la línea |
| `Ctrl+P` | Abrir archivo por nombre en el repositorio |
| `Ctrl+Shift+F` | Buscar (y reemplazar) en todo el repositorio |
| `Ctrl+Shift+P` | Paleta de comandos |
| `Ctrl+\` | Activar o desactivar la vista dividida |
| `Ctrl+Shift+V` | Ver el Markdown/HTML renderizado |
| `Ctrl+N` | Crear un archivo |
| `Ctrl+Shift+N` | Nuevo proyecto |
| `Ctrl+O` | Abrir opencode integrado |
| `Ctrl+Shift+O` | Abrir opencode con el archivo actual |
| `Ctrl+Shift+T` | Abrir la terminal integrada |
| `Ctrl+Shift+G` | Abrir GitHub |
| `F5` | Abrir el archivo actual en el navegador |
| `Ctrl+=` / `Ctrl+-` | Aumentar / reducir la letra del editor o el zoom de la vista previa |
| `PgUp` / `PgDn` | Página anterior / siguiente en un PDF |
| `Ctrl+R` | Recargar el estado de git y la lista de archivos |
| `Ctrl+,` | Abrir ajustes |
| `Ctrl+Q` | Salir (pregunta si hay cambios sin guardar) |
| `F1` o `Ctrl+?` | Mostrar u ocultar los atajos |

Todos los atajos se pueden cambiar desde **Ajustes**.

## Requisitos

- Qt 6: `qt6-base`, `qt6-declarative`
- `libvterm` (`vterm` en Arch, `libvterm-dev` en Debian/Ubuntu)
- `git`
- `opencode` en el `PATH` para la pestaña de agente
- `python3` y `bash` para los scripts del repositorio
- `poppler` (`pdfinfo`, `pdftoppm` y `pdftotext`) para la vista previa,
  búsqueda y copia de texto de PDF
- Opcional: `clang-format`, `prettier`, `black`, `rustfmt` o `gofmt` para el
  formato al guardar
- Opcional: `xdg-terminal-exec` o `foot` para abrir una terminal externa desde
  algunas acciones

El panel también funciona sin Omarchy, con el tema oscuro y el acelerador
`#FFD60A` de reserva. La API de GitHub se puede cambiar con
`TALLER_GITHUB_API` (útil para pruebas o GitHub Enterprise).

## Empaquetado

- **Flatpak**: el manifiesto está en
  `packaging/flatpak/io.github.hyppycamboyano.Taller.yaml`. Compila libvterm y
  Taller con el runtime `org.kde.Platform`:

  ```bash
  flatpak-builder --user --install --force-clean \
    build-flatpak packaging/flatpak/io.github.hyppycamboyano.Taller.yaml
  flatpak run io.github.hyppycamboyano.Taller
  ```

- **AppImage**: `packaging/appimage/build-appimage.sh` compila, instala en un
  AppDir y empaqueta Qt y libvterm con `linuxdeploy`:

  ```bash
  ./packaging/appimage/build-appimage.sh
  ./dist/Taller-0.6.2-x86_64.AppImage
  ```

  La primera vez descarga las herramientas en `packaging/appimage/tools/`.

- **Paquetes de escritorio**: cada etiqueta `v*` publica en
  [GitHub Releases](https://github.com/Hyppycamboyano/Taller/releases)
  paquetes descargables para Ubuntu/Debian (`.deb`), Fedora/RHEL (`.rpm`),
  Arch Linux (`.pkg.tar.zst`) y Windows (`-setup.exe`). Los scripts para
  generarlos están en `packaging/linux/` y `packaging/windows/`.
- Más detalles en [`packaging/README.md`](packaging/README.md).

## Desarrollo

`bin/build` compila `build/taller` con CMake y `bin/test` construye y ejecuta
las pruebas sin pantalla. Para compilar sin pruebas usa
`-DTALLER_BUILD_TESTS=OFF`. Para instalar la app en el lanzador de Omarchy:

```bash
./bin/build
cmake --install build --prefix ~/.local
```

El icono y el tema se pueden revisar sin tocar el escritorio con
`omarchy agent look app -- ./build/taller` (y con `--theme catppuccin-latte`).
