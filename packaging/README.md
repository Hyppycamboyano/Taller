# Empaquetado de Taller

## Flatpak

El manifiesto está en `packaging/flatpak/io.github.hyppycamboyano.Taller.yaml` y
usa el runtime `org.kde.Platform` con Qt 6. Compila libvterm v0.3.3 como
módulo y la app desde este mismo repositorio (`type: dir`, ruta `../..`).

```bash
flatpak-builder --user --install --force-clean \
  build-flatpak packaging/flatpak/io.github.hyppycamboyano.Taller.yaml
flatpak run io.github.hyppycamboyano.Taller
```

Para generar un único archivo instalable:

```bash
flatpak-builder --repo=repo --force-clean build-flatpak \
  packaging/flatpak/io.github.hyppycamboyano.Taller.yaml
flatpak build-bundle repo Taller.flatpak io.github.hyppycamboyano.Taller
```

## AppImage

`packaging/appimage/build-appimage.sh` compila la app, instala en un AppDir,
copia libvterm y empaqueta Qt con `linuxdeploy` y su plugin de Qt. La primera
vez descarga las herramientas en `packaging/appimage/tools/` y escribe el
resultado en `dist/Taller-<versión>-x86_64.AppImage`.

```bash
chmod +x packaging/appimage/build-appimage.sh
./packaging/appimage/build-appimage.sh
./dist/Taller-0.6.1-x86_64.AppImage
```

Variables opcionales: `BUILD_DIR`, `APPDIR`, `TOOLS_DIR`, `OUTPUT_DIR`.

## Instalación local

Para instalar en el lanzador de Omarchy sin empaquetar:

```bash
./bin/build
cmake --install build --prefix ~/.local
```
