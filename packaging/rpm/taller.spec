%global taller_version %{?taller_version}%{!?taller_version:0.6.2}

Name:           taller
Version:        %{taller_version}
Release:        1%{?dist}
Summary:        Work on local and GitHub projects with git, editor, terminal and opencode
License:        MIT
URL:            https://github.com/Hyppycamboyano/Taller
Source0:        taller-%{version}.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  qt6-qtsvg-devel
BuildRequires:  libvterm-devel

Requires:       qt6-qtbase
Requires:       qt6-qtdeclarative
Requires:       qt6-qtsvg
Requires:       libvterm
Requires:       git

%description
Taller is a desktop workspace for local and GitHub projects: file explorer
and tabbed editor with syntax highlighting, search and replace, optional
split view, Markdown/HTML/image/PDF preview, git, GitHub integration, tasks,
and a bottom dock with terminal and opencode.

%prep
%autosetup -n taller-%{version}

%build
%cmake -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/usr -DTALLER_BUILD_TESTS=OFF
%cmake_build

%install
%cmake_install
install -Dm644 LICENSE %{buildroot}%{_datadir}/licenses/taller/LICENSE

%files
%{_bindir}/taller
%{_datadir}/applications/taller.desktop
%{_datadir}/icons/hicolor/scalable/apps/taller.svg
%{_datadir}/licenses/taller/LICENSE

%changelog
* Tue Dec 29 2026 Hyppycamboyano <hyppycamboyano@users.noreply.github.com> - 0.6.2-1
- Release 0.6.2 with language selector, opencode session switching and desktop packages.
