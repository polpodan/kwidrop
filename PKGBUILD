# Maintainer: KwiDrop User
pkgname=kwidrop
pkgver=0.3.0 # doit correspondre à project(VERSION) dans CMakeLists.txt
pkgrel=1
pkgdesc="Terminal déroulant natif pour Plasma (onglets, écran partagé, île dynamique) propulsé par Kwi"
arch=('x86_64' 'aarch64')
license=('GPL-3.0-or-later')
depends=(
    'qt6-base>=6.5'
    'qt6-declarative>=6.5'
    'kconfig>=6.21'
    'kcoreaddons>=6.21'
    'kdbusaddons>=6.21'
    'kglobalaccel>=6.21'
    'ki18n>=6.21'
    'kstatusnotifieritem>=6.21'
    'kwindowsystem>=6.21'
    'kirigami>=6.21'
    'qqc2-desktop-style'
    'layer-shell-qt>=6.6'
    'kwi'
)
makedepends=(
    'cmake'
    'extra-cmake-modules>=6.21'
    'gettext'
)
optdepends=(
    "kwin: ouverture sur l'écran actif et évitement des panneaux flottants et des docks"
)

build() {
    cmake -B "$srcdir/build" -S "$startdir" \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_INSTALL_PREFIX=/usr \
        -Wno-dev
    cmake --build "$srcdir/build"
}

package() {
    DESTDIR="$pkgdir" cmake --install "$srcdir/build"
}
