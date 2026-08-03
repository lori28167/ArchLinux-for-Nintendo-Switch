#!/usr/bin/env bash
# Installa nel rootfs Arch i moduli kernel e il firmware Tegra X1 estratti
# da 02_fetch_switchroot_kernel.sh, e rigenera le dipendenze moduli con
# depmod dentro il chroot.
#
# NOTA: kernel (uImage), initramfs e device tree (nx-plat.dtimg) NON
# vivono in questo rootfs: restano sulla partizione FAT32 (li carica
# U-Boot direttamente da lì, via boot.scr). Qui installiamo solo ciò che
# serve al kernel già in esecuzione: moduli e firmware.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: esegui come root. Rilancia con: sudo $0" >&2
    exit 1
fi

if ! mountpoint -q "${ROOTFS_DIR}/proc" 2>/dev/null; then
    echo "ERRORE: ${ROOTFS_DIR} non ha i pseudo-fs montati. Esegui 03_bootstrap_rootfs.sh." >&2
    exit 1
fi

if [[ ! -f "${KERNEL_EXTRACT_DIR}/KERNEL_VERSION" ]]; then
    echo "ERRORE: ${KERNEL_EXTRACT_DIR}/KERNEL_VERSION mancante. Esegui 02_fetch_switchroot_kernel.sh." >&2
    exit 1
fi
KERNEL_VER="$(cat "${KERNEL_EXTRACT_DIR}/KERNEL_VERSION")"

if [[ ! -d "${KERNEL_EXTRACT_DIR}/modules/${KERNEL_VER}" ]]; then
    echo "ERRORE: ${KERNEL_EXTRACT_DIR}/modules/${KERNEL_VER} mancante." >&2
    exit 1
fi

echo "==> Copia moduli kernel ${KERNEL_VER} in /usr/lib/modules"
mkdir -p "${ROOTFS_DIR}/usr/lib/modules"
cp -a "${KERNEL_EXTRACT_DIR}/modules/${KERNEL_VER}" "${ROOTFS_DIR}/usr/lib/modules/"

echo "==> Copia firmware in /usr/lib/firmware"
if [[ -n "$(ls -A "${KERNEL_EXTRACT_DIR}/firmware" 2>/dev/null)" ]]; then
    mkdir -p "${ROOTFS_DIR}/usr/lib/firmware"
    cp -a "${KERNEL_EXTRACT_DIR}/firmware/." "${ROOTFS_DIR}/usr/lib/firmware/"
else
    echo "ATTENZIONE: nessun firmware estratto in ${KERNEL_EXTRACT_DIR}/firmware." >&2
fi

echo "==> Rigenerazione dipendenze moduli per kernel ${KERNEL_VER}"
arch-chroot "$ROOTFS_DIR" /usr/bin/qemu-aarch64-static /usr/sbin/depmod -a "$KERNEL_VER"

echo "==> 05_install_kernel.sh completato (kernel ${KERNEL_VER})."
