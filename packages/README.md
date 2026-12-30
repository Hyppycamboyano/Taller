# Paquetes de Taller

Descargas directas de **Taller 0.6.2**:

| Sistema | Paquete | Descarga |
| --- | --- | --- |
| Ubuntu / Debian | `.deb` (amd64) | [Taller-0.6.2-amd64.deb](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-amd64.deb) |
| Fedora / RHEL | `.rpm` (x86_64) | [Taller-0.6.2-x86_64.rpm](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-x86_64.rpm) |
| Arch Linux | `.pkg.tar.zst` (x86_64) | [Taller-0.6.2-x86_64.pkg.tar.zst](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-x86_64.pkg.tar.zst) |
| Windows | Instalador `.exe` (x64) | [Taller-0.6.2-setup.exe](https://github.com/Hyppycamboyano/Taller/releases/download/v0.6.2/Taller-0.6.2-setup.exe) |

## Instalación

```bash
# Ubuntu / Debian
sudo apt install ./Taller-0.6.2-amd64.deb

# Fedora / RHEL
sudo dnf install ./Taller-0.6.2-x86_64.rpm

# Arch Linux
sudo pacman -U ./Taller-0.6.2-x86_64.pkg.tar.zst
```

En Windows, ejecuta `Taller-0.6.2-setup.exe` y sigue el asistente. El
instalador crea los accesos directos y no necesita permisos de administrador.

Los paquetes usan los requisitos habituales de Taller: Qt 6, `libvterm` y
`git`. Para compilarlos tú mismo o ver todos los formatos (Flatpak, AppImage),
consulta [`packaging/README.md`](../packaging/README.md).
