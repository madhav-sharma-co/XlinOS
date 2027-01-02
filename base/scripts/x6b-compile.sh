#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles and installs the libraries that draw text and the window manager of the XlinOS desktop (step X6b).
# Runs inside the build chroot:
#   x6b-compile.sh SRC PREFIX SYSCONFDIR LOCALSTATEDIR
# SRC holds one unpacked source tree per name below. build-x6b.sh fetches and verifies them.
# The window manager is labwc (GPL-2.0-only), changed here so that it is installed and shows as "xde", the Xlin
# Desktop Environment; its licence and a notice saying so are kept under PREFIX/share/licenses/xde. SRC/xde-shell
# is XlinOS's own wallpaper and status bar (desktop/xde-shell).
set -euo pipefail
src=$1 prefix=$2 etc=$3 var=$4

keep_licences() {  # keep_licences DIR NAME
  local file
  for file in "$src/$1"/COPYING* "$src/$1"/LICENSE* "$src/$1"/LICENCE* "$src/$1"/Copyright*; do
    if [ -f "$file" ]; then install -Dm644 "$file" "$prefix/share/licenses/$2/${file##*/}"; fi
  done
}
build() {  # build NAME [meson options]
  local name=$1; shift
  meson setup "$src/$name/build" "$src/$name" --prefix="$prefix" --libdir=lib --sysconfdir="$etc" \
    --localstatedir="$var" --buildtype=release --wrap-mode=nodownload "$@"
  ninja -C "$src/$name/build"
  ninja -C "$src/$name/build" install
  if [ "$name" != labwc ]; then keep_licences "$name" "$name"; fi
}
autotools() {  # autotools NAME [configure options]
  local name=$1; shift
  (cd "$src/$name" && ./configure --prefix="$prefix" --libdir="$prefix/lib" "$@" && make && make install)
  keep_licences "$name" "$name"
}
rename() {  # rename FILE OLD NEW: a changed upstream line must stop the build, not be skipped
  grep -qF -- "$2" "$1" || { echo "x6b: '$2' is no longer in $1" >&2; exit 1; }
  OLD=$2 NEW=$3 perl -pi -e 's/\Q$ENV{OLD}\E/$ENV{NEW}/g' "$1"
}

build libxml2 -Dpython=disabled -Ddocs=disabled -Dreadline=disabled -Dhistory=disabled -Dicu=disabled
build glib -Dtests=false -Dintrospection=disabled -Dman-pages=disabled -Ddocumentation=false \
  -Dsysprof=disabled -Dselinux=disabled -Dnls=disabled
autotools libpng --disable-static
build freetype -Dharfbuzz=disabled -Dbrotli=disabled -Dpng=enabled -Dtests=disabled
build fontconfig -Ddoc=disabled -Dtests=disabled -Dnls=disabled -Dcache-build=disabled
build fribidi -Ddocs=false -Dtests=false -Dbin=false
build harfbuzz -Dglib=enabled -Dfreetype=enabled -Dtests=disabled -Ddocs=disabled -Dutilities=disabled \
  -Dintrospection=disabled -Dicu=disabled -Dcairo=disabled -Dgobject=disabled -Dchafa=disabled
build cairo -Dtests=disabled -Dxlib=disabled -Dxcb=disabled -Dspectre=disabled -Dsymbol-lookup=disabled \
  -Dlzo=disabled -Dgtk_doc=false -Dpng=enabled -Dfontconfig=enabled -Dfreetype=enabled -Dglib=enabled
build pango -Dintrospection=disabled -Dbuild-testsuite=false -Dbuild-examples=false -Ddocumentation=false \
  -Dman-pages=false -Dfontconfig=enabled -Dcairo=enabled -Dxft=disabled -Dlibthai=disabled -Dsysprof=disabled

# the fonts are ready-made files
install -d "$prefix/share/fonts/dejavu"
install -m644 "$src"/fonts/ttf/*.ttf "$prefix/share/fonts/dejavu/"
keep_licences fonts fonts-dejavu
fc-cache -f

wm=$src/labwc
rename "$wm/meson.build" '  meson.project_name(),' "  'xde',"
rename "$wm/src/common/dir.c" '"labwc"' '"xde"'
rename "$wm/src/main.c" 'Usage: labwc [options...]' 'Usage: xde [options...]'
rename "$wm/src/main.c" 'printf("labwc %s (' 'printf("xde %s ('
rename "$wm/src/main.c" '"labwc - %o"' '"XlinOS - %o"'
rename "$wm/src/config/rcxml.c" '".labwc_config"' '".xlin_config"'
rename "$wm/src/config/session.c" '"labwc:wlroots"' '"XDE:wlroots"'
rename "$wm/src/server.c" 'WLR_RENDERER=pixman labwc' 'WLR_RENDERER=pixman xde'
build labwc -Dman-pages=disabled -Dxwayland=disabled -Dsvg=disabled -Dicon=disabled -Dlabnag=disabled \
  -Dnls=disabled -Dsystemd-session=disabled
keep_licences labwc xde
rm -rf "$prefix/share/wayland-sessions/labwc.desktop" "$prefix/share/xdg-desktop-portal/labwc-portals.conf" \
  "$prefix/share/icons/hicolor/scalable/apps/labwc.svg" \
  "$prefix/share/icons/hicolor/scalable/apps/labwc-symbolic.svg" "$prefix/share/doc/labwc"
cat >"$prefix/share/licenses/xde/NOTICE" <<'N'
xde is built from labwc 0.20.1 (https://github.com/labwc/labwc), GPL-2.0-only, changed by Axion Co.:
the program, configuration folder and the names it shows are XlinOS's. The changes are the "rename" lines of
base/scripts/x6b-compile.sh in the XlinOS repository; that script and the upstream archive make up the source.
N

bash "$src/xde-shell/build.sh" "$wm/protocols/wlr-layer-shell-unstable-v1.xml" "$src/xde-shell/xde-shell"
install -Dm755 "$src/xde-shell/xde-shell" "$prefix/bin/xde-shell"
