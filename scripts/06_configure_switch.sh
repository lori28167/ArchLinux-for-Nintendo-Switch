#!/usr/bin/env bash
# Configurazione specifica Switch: fstab, regole udev Joy-Con, joycond
# (AUR), copia dello script di riferimento per il firmware WiFi/BT.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"
FILES_DIR="${ARCHSWITCH_ROOT}/files"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: esegui come root. Rilancia con: sudo $0" >&2
    exit 1
fi

if ! mountpoint -q "${ROOTFS_DIR}/proc" 2>/dev/null; then
    echo "ERRORE: ${ROOTFS_DIR} non ha i pseudo-fs montati. Esegui 03_bootstrap_rootfs.sh." >&2
    exit 1
fi

echo "==> Scrittura /etc/fstab"
sed "s/__ROOTFS_PART_LABEL__/${ROOTFS_PART_LABEL}/" "${FILES_DIR}/fstab.tmpl" > "${ROOTFS_DIR}/etc/fstab"

echo "==> Installazione regole udev Joy-Con/Pro Controller"
cp "${FILES_DIR}/99-nintendo-switch-controllers.rules" \
   "${ROOTFS_DIR}/etc/udev/rules.d/99-nintendo-switch-controllers.rules"

if [[ "$ARCHSWITCH_PROFILE" == desktop ]]; then
    INNER_SCRIPT="${ROOTFS_DIR}/root/archswitch-joycond-setup.sh"
    cat > "$INNER_SCRIPT" <<EOF_INNER
#!/usr/bin/env bash
set -euo pipefail

echo "==> [chroot] Build joycond da AUR (utente non privilegiato: ${ARCHSWITCH_USERNAME})"
BUILD_HOME="/home/${ARCHSWITCH_USERNAME}"
BUILD_DIR_AUR="\${BUILD_HOME}/aur-build"
mkdir -p "\${BUILD_DIR_AUR}"
chown -R "${ARCHSWITCH_USERNAME}:${ARCHSWITCH_USERNAME}" "\${BUILD_DIR_AUR}"

su - "${ARCHSWITCH_USERNAME}" -c "
    set -euo pipefail
    cd '\${BUILD_DIR_AUR}'
    if [[ ! -d joycond ]]; then
        git clone https://aur.archlinux.org/joycond.git
    fi
    cd joycond
    makepkg -si --noconfirm --needed
"

echo "==> [chroot] Abilitazione servizio joycond"
systemctl enable joycond.service

echo "==> [chroot] Pulizia build AUR"
rm -rf "\${BUILD_DIR_AUR}"
EOF_INNER
    chmod +x "$INNER_SCRIPT"

    echo "==> Esecuzione setup joycond dentro arch-chroot"
    if ! arch-chroot "$ROOTFS_DIR" /usr/bin/qemu-aarch64-static /bin/bash /root/archswitch-joycond-setup.sh; then
        echo "ATTENZIONE: build di joycond fallita (comune sotto emulazione qemu," >&2
        echo "può essere molto lenta o richiedere retry). Puoi installarlo a mano" >&2
        echo "dopo il primo boot direttamente sulla console con:" >&2
        echo "  yay -S joycond && sudo systemctl enable --now joycond" >&2
    fi
    rm -f "$INNER_SCRIPT"
fi

echo "==> Copia promemoria estrazione firmware WiFi/BT nell'output"
mkdir -p "${OUTPUT_DIR}/docs"
cp "${FILES_DIR}/extract-console-firmware.sh" "${OUTPUT_DIR}/docs/"

echo "==> 06_configure_switch.sh completato."
