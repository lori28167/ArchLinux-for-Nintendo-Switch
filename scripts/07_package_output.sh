#!/usr/bin/env bash
# Smonta i pseudo-fs, ripulisce il rootfs dai residui di build (qemu
# statico, cache pacman, script temporanei), e produce l'output finale:
#   build/output/rootfs.tar.gz          -> da estrarre sulla partizione ext4
#   build/output/boot/bootloader/ini/archarm.ini
#   build/output/boot/switchroot/archarm/{bl31.bin,bl33.bin,boot.scr,
#                                          initramfs,nx-plat.dtimg,uImage}

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"
FILES_DIR="${ARCHSWITCH_ROOT}/files"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: esegui come root. Rilancia con: sudo $0" >&2
    exit 1
fi

VERSION_FILE="${KERNEL_EXTRACT_DIR}/switchroot_version.conf"
if [[ ! -s "$VERSION_FILE" ]]; then
    echo "ERRORE: $VERSION_FILE mancante o vuoto. Riesegui 02_fetch_switchroot_kernel.sh." >&2
    exit 1
fi
install -m 0644 "$VERSION_FILE" "${ROOTFS_DIR}/etc/switchroot_version.conf"

# Conserva il journal sul rootfs per diagnosticare l'avvio da un altro host.
mkdir -p "${ROOTFS_DIR}/var/log/journal"

echo "==> Smontaggio pseudo-filesystem"
for m in dev/pts dev proc sys; do
    umount -R "${ROOTFS_DIR:?}/$m" 2>/dev/null || true
done

echo "==> Pulizia rootfs (qemu statico, cache pacman)"
rm -f "${ROOTFS_DIR}/usr/bin/qemu-aarch64-static"
pacman_cache="${ROOTFS_DIR}/var/cache/pacman/pkg"
if [[ -d "$pacman_cache" ]]; then
    find "$pacman_cache" -type f -delete
fi

echo "==> Riattivazione sandbox/checkspace pacman (disabilitati solo per la build sotto qemu)"
sed -i '/^DisableSandbox$/d' "${ROOTFS_DIR}/etc/pacman.conf"
sed -i 's/^#CheckSpace/CheckSpace/' "${ROOTFS_DIR}/etc/pacman.conf"

echo "==> Verifica presenza payload boot (cartella switchroot/archarm)"
PAYLOAD_DIR="${KERNEL_EXTRACT_DIR}/payload"
for f in bl31.bin bl33.bin boot.scr initramfs nx-plat.dtimg uImage; do
    if [[ ! -f "${PAYLOAD_DIR}/${f}" ]]; then
        echo "ERRORE: ${PAYLOAD_DIR}/${f} mancante, esegui 02_fetch_switchroot_kernel.sh." >&2
        exit 1
    fi
    file "${PAYLOAD_DIR}/${f}"
done

echo "==> Assemblaggio cartella boot/ per la partizione FAT32"
mkdir -p "${OUTPUT_DIR}/boot/bootloader/ini"
mkdir -p "${OUTPUT_DIR}/boot/switchroot/archarm"

sed -e "s#__HEKATE_BOOT_PREFIX__#${HEKATE_BOOT_PREFIX}#" \
    -e "s#__HEKATE_ENTRY_ID__#${HEKATE_ENTRY_ID}#" \
    "${FILES_DIR}/archarm.ini.tmpl" > "${OUTPUT_DIR}/boot/bootloader/ini/archarm.ini"

cp "${PAYLOAD_DIR}"/{bl31.bin,bl33.bin,boot.scr,initramfs,nx-plat.dtimg,uImage} \
   "${OUTPUT_DIR}/boot/switchroot/archarm/"

echo "--> Validazione sintattica base del file ini generato"
if ! grep -q '^l4t=1$' "${OUTPUT_DIR}/boot/bootloader/ini/archarm.ini"; then
    echo "ERRORE: 'l4t=1' mancante nel file ini generato." >&2
    exit 1
fi
if ! grep -q '^boot_prefixes=' "${OUTPUT_DIR}/boot/bootloader/ini/archarm.ini"; then
    echo "ERRORE: 'boot_prefixes=' mancante nel file ini generato." >&2
    exit 1
fi

echo "==> Creazione tarball rootfs (può richiedere qualche minuto)"
TARBALL="${OUTPUT_DIR}/rootfs.tar.gz"
tar --numeric-owner --xattrs -czpf "${TARBALL}.part" -C "$ROOTFS_DIR" .
mv "${TARBALL}.part" "$TARBALL"

echo "--> Verifica integrità tarball"
tar -tzf "$TARBALL" >/dev/null
echo "--> Dimensione finale: $(du -h "$TARBALL" | cut -f1)"

echo "==> Output pronto in ${OUTPUT_DIR}"
echo "    - rootfs.tar.gz          (estrai su partizione ext4 SD, vedi README)"
echo "    - boot/                  (copia contenuto su partizione FAT32 hos_data)"
echo "    - docs/extract-console-firmware.sh (fallback opzionale, vedi README)"
