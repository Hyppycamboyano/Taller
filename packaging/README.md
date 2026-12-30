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
./dist/Taller-0.6.2-x86_64.AppImage
```

Variables opcionales: `BUILD_DIR`, `APPDIR`, `TOOLS_DIR`, `OUTPUT_DIR`.

## Paquetes de escritorio

Los paquetes publicados en GitHub Releases se generan en cada etiqueta `v*`
desde `.github/workflows/release.yml` y también se pueden construir a mano:

### Debian/Ubuntu (.deb)

`packaging/linux/build-deb.sh` necesita las dependencias de desarrollo de Qt 6,
libvterm y `dpkg-dev`. Genera `dist/Taller-<versión>-amd64.deb`, calcula las
dependencias con `dpkg-shlibdeps` y añade los módulos QML que se cargan en
tiempo de ejecución.

```bash
sudo apt-get install build-essential cmake dpkg-dev \
  qt6-base-dev qt6-declarative-dev libvterm-dev libqt6svg6-dev
./packaging/linux/build-deb.sh
sudo apt-get install ./dist/Taller-0.6.2-amd64.deb
```

### Fedora/RHEL (.rpm)

`packaging/linux/build-rpm.sh` usa `rpmbuild` y la especificación
`packaging/rpm/taller.spec`. Genera `dist/Taller-<versión>-x86_64.rpm`.

```bash
sudo dnf install rpm-build cmake gcc-c++ make git tar gzip \
  qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtsvg-devel libvterm-devel
./packaging/linux/build-rpm.sh
sudo dnf install ./dist/Taller-0.6.2-x86_64.rpm
```

### Arch Linux (.pkg.tar.zst)

`packaging/linux/build-arch.sh` empaqueta el checkout actual con `makepkg` y el
`PKGBUILD` de `packaging/arch/PKGBUILD`. Debe ejecutarse como usuario normal,
no como root. Genera `dist/Taller-<versión>-x86_64.pkg.tar.zst`.

```bash
sudo pacman -S --needed base-devel cmake git qt6-base qt6-declarative qt6-svg libvterm
./packaging/linux/build-arch.sh
sudo pacman -U ./dist/Taller-0.6.2-x86_64.pkg.tar.zst
```

### Windows (`-setup.exe`)

`packaging/windows/build-windows.sh` se ejecuta en una shell MSYS2 MINGW64 con
Qt 6, libvterm, CMake, Ninja y GCC. Compila con el backend ConPTY, ejecuta
`windeployqt` y copia las DLL de tiempo de ejecución a
`dist/Taller-<versión>-windows/`. El bundle debe incluir un `qt.conf` con
`Plugins = .` y `QmlImports = qml` (lo genera el despliegue manual o se puede
añadir al bundle).

Después hay dos instaladores posibles:

- **NSIS** (`makensis`, funciona también en Linux sin Windows):
  `packaging/windows/taller.nsi`, invocado desde
  `./packaging/windows/build-nsis.sh`.
- **Inno Setup** (`ISCC.exe` en Windows): `packaging/windows/taller.iss`, que
  usa el mismo bundle.

```bash
# Bundle + instalador NSIS (por ejemplo desde MSYS2 o un contenedor con makensis)
bash packaging/windows/build-windows.sh
./packaging/windows/build-nsis.sh
```

Variables opcionales de los scripts Linux: `VERSION`, `OUTPUT_DIR`,
`BUILD_DIR`; en Windows también `STAGE_DIR` y `OUT_FILE`.

## Instalación local

Para instalar en el lanzador de Omarchy sin empaquetar:

```bash
./bin/build
cmake --install build --prefix ~/.local
```
