Name:           omarchy-taskbar
Version:        1.0.0
Release:        1%{?dist}
Summary:        Windows 10-inspired slim taskbar & Task View for Wayland compositors

License:        MIT
URL:            https://github.com/gabenavarro/omarchy-taskbar
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

BuildArch:      noarch

Requires:       quickshell
BuildRequires:  make
BuildRequires:  nodejs
Suggests:       hyprland
Suggests:       niri
Suggests:       sway
Suggests:       ImageMagick
Suggests:       jq

%description
A Windows 10-inspired unified slim taskbar and Task View overlay built on
Quickshell with cross-compositor adapters for Hyprland (with Omarchy
integration), Niri, Sway/i3, and generic Wayland compositors.

%prep
%autosetup -n %{name}-%{version}

%build
# Pure QML/JS + shell package; nothing to compile.

%check
make test

%install
make install DESTDIR=%{buildroot} PREFIX=%{_prefix}

%files
%license LICENSE
%doc README.md
%{_bindir}/omarchy-taskbar
%{_datadir}/omarchy-taskbar/

%changelog
* Mon Nov 30 2026 Gabriel Navarro <gabenavarro@users.noreply.github.com> - 1.0.0-1
- Milestone 4: Cross-compositor adapters (Hyprland, Niri, Sway, Wayland), standalone mode, and distro packaging.
