#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Build the XlinOS live ISO: an Arch Linux userspace on the pinned Xlin kernel, UEFI boot with systemd-boot.
# Run as root inside an Arch Linux container (needs: arch-install-scripts squashfs-tools libisoburn mtools dosfstools).
# Usage: build-live-iso.sh KERNEL_PKG_DIR OUT_DIR XLIN_BINARY XPM_STAGE_DIR
#   XPM_STAGE_DIR is the DESTDIR install of the pinned XPM source (see pins/xpm.env and the workflow).
#   XLIN_BINARY is the release build of the Xlin CLI (cargo build --release; see .github/workflows/live-iso.yml).
#   The privileged helper (xlin-privd) must be next to it; both come from the same build.
#   Produces OUT_DIR/xlinos-live-x86_64.iso (the image) and OUT_DIR/xlinos-selftest-x86_64.iso (identical, except
#   that its boot entry adds the serial console and the self-test; used by CI only).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
PKG=$(realpath "${1:?kernel package dir}"); OUT=$(realpath -m "${2:?output dir}")
XLIN_BIN=$(realpath "${3:?path to the xlin binary (cargo build --release)}"); [ -x "$XLIN_BIN" ] || { echo "$XLIN_BIN is not an executable file" >&2; exit 2; }
XPM_STAGE=$(realpath "${4:?path to the XPM DESTDIR install}"); [ -x "$XPM_STAGE/usr/bin/xpm" ] || { echo "$XPM_STAGE/usr/bin/xpm is missing" >&2; exit 2; }
PRIVD_BIN="$(dirname "$XLIN_BIN")/xlin-privd"; [ -x "$PRIVD_BIN" ] || { echo "$PRIVD_BIN is not an executable file" >&2; exit 2; }
W=${WORKDIR:-/var/tmp/xlinos-build}
rel=$(sed -n 's/^xlin_kernel_release=//p' "$PKG/SOURCE-PIN.txt"); [ -n "$rel" ] || { echo "no kernel release in SOURCE-PIN.txt" >&2; exit 2; }
echo "== XlinOS live ISO for Xlin $rel"
rm -rf "${W:?}"; mkdir -p "$W/rootfs" "$W/iso/arch/x86_64" "$OUT"
R=$W/rootfs

echo "== pacman keyring and root file system"
pacman-key --init >/dev/null 2>&1 || true; pacman-key --populate archlinux >/dev/null 2>&1 || true
mapfile -t pkgs < <(grep -v -E '^\s*(#|$)' "$ROOT/profiles/x86_64/packages.txt")
pacstrap -K -c "$R" "${pkgs[@]}"

echo "== install the Xlin kernel and modules"
mkdir -p "$W/mods"; tar --zstd -xf "$PKG/modules-$rel.tar.zst" -C "$W/mods"
src=$(find "$W/mods" -type d -path "*/modules/$rel" | head -n1); [ -n "$src" ] || { echo "no modules/$rel in the modules tarball" >&2; exit 1; }
mkdir -p "$R/usr/lib/modules"; cp -a "$src" "$R/usr/lib/modules/"
[ -z "$(find "$R/usr/lib/modules" -mindepth 1 -maxdepth 1 ! -name "$rel")" ] || { echo "the root file system contains another kernel's modules" >&2; exit 1; }
install -Dm644 "$PKG/vmlinuz-xlin-$rel" "$R/boot/vmlinuz-xlin"
install -Dm644 "$PKG/config-$rel" "$R/usr/lib/modules/$rel/config"

echo "== XlinOS configuration"
cp -a "$ROOT/profiles/x86_64/airootfs/." "$R/"

echo "== the xlin CLI"
# The binary must run on this userspace; its manual is embedded in it (xlin with no arguments prints it).
xlin_version=$("$XLIN_BIN" --version) || { echo "the xlin binary does not run in the build container" >&2; exit 1; }
"$XLIN_BIN" | grep -q '4. THE XLIN COMMANDS' || { echo "the xlin manual is missing from the binary" >&2; exit 1; }
install -Dm755 "$XLIN_BIN" "$R/usr/bin/xlin"
install -d "$R/usr/share/doc/xlin" "$R/usr/share/licenses/xlin"
"$XLIN_BIN" >"$R/usr/share/doc/xlin/MANUAL.txt"
install -m644 "$ROOT/crates/LICENSE-MIT" "$ROOT/crates/LICENSE-APACHE" "$R/usr/share/licenses/xlin/"
# The privileged helper: a root service that systemd starts for each connection to /run/xlin/privd.sock.
install -Dm755 "$PRIVD_BIN" "$R/usr/lib/xlin/xlin-privd"
arch-chroot "$R" /bin/bash -euc 'ldd /usr/lib/xlin/xlin-privd | grep -q "libpam.so.0 => /" || { echo "xlin-privd cannot find PAM in the image" >&2; exit 1; }; ldd /usr/lib/xlin/xlin-privd | { ! grep -q "not found"; }'
echo "== xpm (the Xlin package manager, built from the pinned source)"
cp -a "$XPM_STAGE/." "$R/"
install -d "$R/var/lib/xpm" "$R/var/cache/xpm/pkg"
arch-chroot "$R" /bin/bash -euc 'xpm --version | grep -q "Xpm v" && ldd /usr/bin/xpm | { ! grep -q "not found"; }'
xpm_version=$(arch-chroot "$R" xpm --version | grep -o "Xpm v[0-9.]* - libxlinpm v[0-9.]*")
echo "installed: $xlin_version"
cat >"$R/usr/lib/os-release" <<EOF
NAME="XlinOS"
PRETTY_NAME="XlinOS live (test image, Xlin $rel)"
ID=xlinos
ID_LIKE=arch
BUILD_ID=live-test
HOME_URL="https://github.com/madhav-sharma-co/XlinOS"
EOF
# Drop firmware this laptop class cannot use (GPU/datacentre), to keep the image small.
for d in amdgpu radeon nvidia netronome mellanox liquidio qed bnx2x cxgb4 mrvl; do rm -rf "${R:?}/usr/lib/firmware/$d"; done
# The archiso hook asks for dm_snapshot (persistent-overlay feature); Xlin does not build device-mapper. Use a copy without it.
mkdir -p "$R/etc/initcpio/install"
sed '/dm.snapshot/d' "$R/usr/lib/initcpio/install/archiso" >"$R/etc/initcpio/install/archiso"
grep -q add_runscript "$R/etc/initcpio/install/archiso"
arch-chroot "$R" /bin/bash -euxc "
depmod -a $rel
ln -sf ../usr/share/zoneinfo/UTC /etc/localtime
echo 'LANG=C.UTF-8' >/etc/locale.conf
passwd -d root
groupadd -r xlin-admin
systemctl enable xlin-privd.socket iwd.service systemd-networkd.service systemd-resolved.service bluetooth.service apparmor.service xlinos-selftest.service
mkinitcpio -c /etc/mkinitcpio-xlinos.conf -k $rel -g /boot/initramfs-xlinos.img
"
ln -sf /run/systemd/resolve/stub-resolv.conf "$R/etc/resolv.conf"
cp "$R/boot/initramfs-xlinos.img" "$R/boot/vmlinuz-xlin" "$R/boot/intel-ucode.img" "$W/"
cp "$R/usr/lib/systemd/boot/efi/systemd-bootx64.efi" "$W/BOOTX64.EFI"
pacman -r "$R" -Q >"$OUT/package-list.txt"
rm -rf "${R:?}"/boot/* "${R:?}"/var/cache/pacman/pkg/* "${R:?}"/var/log/pacman.log

echo "== squashfs"
mksquashfs "$R" "$W/iso/arch/x86_64/airootfs.sfs" -comp zstd -Xcompression-level 12 -b 1M -noappend -no-progress

make_iso() { # name extra-kernel-options
	local name=$1 extra=$2 esp="$W/esp-$1.img" mb
	mb=$(( ($(stat -c %s "$W/initramfs-xlinos.img" "$W/vmlinuz-xlin" "$W/intel-ucode.img" "$W/BOOTX64.EFI" | paste -sd+ | bc) / 1048576) * 11 / 10 + 24 ))
	rm -f "${esp:?}"; truncate -s "${mb}M" "$esp"; mkfs.fat -F 32 -n XLINOS_ESP "$esp" >/dev/null
	local opts="archisobasedir=arch archisolabel=XLINOS loglevel=5 $extra"
	mmd -i "$esp" ::/EFI ::/EFI/BOOT ::/loader ::/loader/entries
	mcopy -i "$esp" "$W/BOOTX64.EFI" ::/EFI/BOOT/BOOTX64.EFI
	mcopy -i "$esp" "$W/vmlinuz-xlin" "$W/initramfs-xlinos.img" "$W/intel-ucode.img" ::/
	printf 'default xlinos.conf\ntimeout 5\nconsole-mode keep\neditor yes\n' | mcopy -i "$esp" - ::/loader/loader.conf
	printf 'title   XlinOS live (Xlin %s)\nlinux   /vmlinuz-xlin\ninitrd  /intel-ucode.img\ninitrd  /initramfs-xlinos.img\noptions %s\n' "$rel" "$opts" | mcopy -i "$esp" - ::/loader/entries/xlinos.conf
	printf 'title   XlinOS live (Xlin %s), nomodeset\nlinux   /vmlinuz-xlin\ninitrd  /intel-ucode.img\ninitrd  /initramfs-xlinos.img\noptions %s nomodeset\n' "$rel" "$opts" | mcopy -i "$esp" - ::/loader/entries/xlinos-nomodeset.conf
	# UEFI boots from the El Torito image (CD/DVD, VMs) or from the GPT ESP partition (USB stick, dd).
	mkdir -p "$W/iso/boot"; cp "$esp" "$W/iso/boot/efiboot.img"
	xorriso -as mkisofs -iso-level 3 -full-iso9660-filenames -joliet -joliet-long -rational-rock \
		-volid XLINOS -publisher "Axion Co." -appid "XlinOS live" -preparer "scripts/build-live-iso.sh" \
		-appended_part_as_gpt -append_partition 2 C12A7328-F81F-11D2-BA4B-00A0C93EC93B "$esp" \
		-eltorito-catalog /boot/boot.cat -eltorito-platform efi -eltorito-boot /boot/efiboot.img -no-emul-boot \
		-isohybrid-gpt-basdat \
		-output "$OUT/$name.iso" "$W/iso"
	rm -f "$W/iso/boot/efiboot.img"
}
echo "== ISO images"
make_iso xlinos-live-x86_64 ""
make_iso xlinos-selftest-x86_64 "console=ttyS0,115200 xlinos.selftest"
( cd "$OUT" && sha256sum xlinos-live-x86_64.iso >xlinos-live-x86_64.iso.sha256 )
{
	echo "xlinos_image=live-test"
	echo "xlin_kernel_release=$rel"
	echo "xlin_cli=$xlin_version"
	echo "xlin_cli_sha256=$(sha256sum "$XLIN_BIN" | cut -d' ' -f1)"
	echo "xpm=$xpm_version"
	echo "xpm_source_commit=$(sed -n 's/^XPM_COMMIT=//p' "$ROOT/pins/xpm.env")"
	echo "xlin_privd_sha256=$(sha256sum "$PRIVD_BIN" | cut -d' ' -f1)"
	sed -n 's/^xlin_repository_commit=/xlin_repository_commit=/p;s/^upstream_commit=/upstream_commit=/p;s/^config_sha256=/config_sha256=/p' "$PKG/SOURCE-PIN.txt"
	echo "arch_package_count=$(wc -l <"$OUT/package-list.txt")"
	echo "iso_sha256=$(cut -d' ' -f1 "$OUT/xlinos-live-x86_64.iso.sha256")"
	echo "iso_bytes=$(stat -c %s "$OUT/xlinos-live-x86_64.iso")"
} >"$OUT/BUILD-INFO.txt"
cat "$OUT/BUILD-INFO.txt"
