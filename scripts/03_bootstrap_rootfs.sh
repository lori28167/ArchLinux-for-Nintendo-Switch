#!/usr/bin/env bash
# Estrae il rootfs Arch Linux ARM e lo prepara per il chroot cross-arch
# (x86_64 host -> aarch64 target) tramite qemu-user-static + binfmt_misc.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

ROOTFS_TARBALL="${DOWNLOAD_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"

if [[ ! -f "$ROOTFS_TARBALL" ]]; then
    echo "ERRORE: $ROOTFS_TARBALL non trovato. Esegui prima 01_fetch_alarm_rootfs.sh." >&2
    exit 1
fi

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: questo script deve girare come root (preserva permessi/xattr/nodi)." >&2
    echo "Rilancia con: sudo $0" >&2
    exit 1
fi

if mountpoint -q "$ROOTFS_DIR" 2>/dev/null || [[ -n "$(ls -A "$ROOTFS_DIR" 2>/dev/null)" ]]; then
    echo "ATTENZIONE: ${ROOTFS_DIR} non è vuota."
    read -rp "Svuotarla e ripartire da zero? [y/N] " reply
    if [[ "$reply" =~ ^[Yy]$ ]]; then
        # smonta eventuali pseudo-fs rimasti da una run precedente interrotta
        for m in dev/pts dev proc sys; do
            umount -R "${ROOTFS_DIR:?}/$m" 2>/dev/null || true
        done
        rm -rf "${ROOTFS_DIR:?}"/*
    else
        echo "Interrotto."
        exit 1
    fi
fi

echo "==> Estrazione rootfs Arch Linux ARM in ${ROOTFS_DIR}"
bsdtar -xpf "$ROOTFS_TARBALL" -C "$ROOTFS_DIR"

echo "==> Copia interprete qemu-aarch64-static nel rootfs"
QEMU_BIN="$(command -v qemu-aarch64-static || true)"
if [[ -z "$QEMU_BIN" ]]; then
    echo "ERRORE: qemu-aarch64-static non trovato sull'host. Esegui 00_check_host_tools.sh." >&2
    exit 1
fi
mkdir -p "${ROOTFS_DIR}/usr/bin"
cp "$QEMU_BIN" "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"

echo "==> Verifica registrazione binfmt_misc per aarch64"
if [[ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]]; then
    echo "ERRORE: binfmt_misc per aarch64 non registrato. Esegui 00_check_host_tools.sh." >&2
    exit 1
fi

echo "==> Mount pseudo-filesystem per il chroot"
mount --types proc /proc "${ROOTFS_DIR}/proc"
mount --rbind /sys "${ROOTFS_DIR}/sys"
mount --make-rslave "${ROOTFS_DIR}/sys"
mount --rbind /dev "${ROOTFS_DIR}/dev"
mount --make-rslave "${ROOTFS_DIR}/dev"

echo "--> Sanity check: arch-chroot + qemu-aarch64-static"
arch-chroot "$ROOTFS_DIR" /usr/bin/qemu-aarch64-static /usr/bin/uname -m

echo "==> Rootfs pronto per la configurazione (04_chroot_setup.sh)."
echo "    NOTA: proc/sys/dev restano montati fino a 07_package_output.sh."
