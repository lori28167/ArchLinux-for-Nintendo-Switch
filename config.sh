#!/usr/bin/env bash
# Configurazione condivisa da tutti gli script di archswitch.
# Sourced da ogni script in scripts/, non eseguito direttamente.

set -euo pipefail

# --- Percorsi ---
ARCHSWITCH_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${ARCHSWITCH_ROOT}/build"
DOWNLOAD_DIR="${BUILD_DIR}/downloads"
ROOTFS_DIR="${BUILD_DIR}/rootfs"
KERNEL_EXTRACT_DIR="${BUILD_DIR}/kernel-extract"
OUTPUT_DIR="${BUILD_DIR}/output"
LOG_DIR="${BUILD_DIR}/logs"

# Il profilo minimale usa un rootfs e output separati dalla build desktop.
ARCHSWITCH_PROFILE="${ARCHSWITCH_PROFILE:-desktop}"
case "$ARCHSWITCH_PROFILE" in
    desktop) ;;
    minimal)
        ROOTFS_DIR="${BUILD_DIR}/rootfs-minimal"
        OUTPUT_DIR="${BUILD_DIR}/output-minimal"
        LOG_DIR="${BUILD_DIR}/logs-minimal"
        ;;
    *)
        echo "ERRORE: ARCHSWITCH_PROFILE deve essere desktop o minimal." >&2
        exit 1
        ;;
esac

# --- Sorgenti upstream ---
# Tarball ufficiale Arch Linux ARM (generic aarch64).
ALARM_ROOTFS_URL="http://os.archlinuxarm.org/os/ArchLinuxARM-aarch64-latest.tar.gz"
ALARM_ROOTFS_SIG_URL="${ALARM_ROOTFS_URL}.sig"

# Archivio 7z di una release L4T Switchroot (Ubuntu/Fedora, qualsiasi
# variante) da cui estrarre: cartella boot per-distro (bl31.bin, bl33.bin,
# boot.scr, initramfs, nx-plat.dtimg, uImage) e l'immagine ext4 splittata
# in switchroot/install/l4t.NN da cui prendiamo moduli kernel + firmware.
# Va confermato/aggiornato a mano controllando l'ultima release su:
#   https://download.switchroot.org/
#   https://wiki.switchroot.org/wiki/linux/linux-distributions
# Lasciato vuoto di proposito: 02_fetch_switchroot_kernel.sh si rifiuta di
# procedere finché non viene impostato, per evitare di scaricare pacchetti
# con un URL indovinato/non verificato.
SWITCHROOT_KERNEL_PKG_URL="${SWITCHROOT_KERNEL_PKG_URL:-}"

# --- Identità del sistema ---
ARCHSWITCH_HOSTNAME="archswitch"
ARCHSWITCH_USERNAME="alarm"
ARCHSWITCH_TIMEZONE="Europe/Rome"
ARCHSWITCH_LOCALE="en_US.UTF-8"

# --- Partizione / boot Hekate ---
# Label della partizione ext4 di root, deve combaciare con "id=" nel file ini.
# Schema reale confermato dalla release Switchroot: niente "payload=" unico
# condiviso, ogni distro ha una propria cartella con bl31/bl33/boot.scr/
# initramfs/uImage/dtimg, referenziata da "boot_prefixes=" nell'ini.
ROOTFS_PART_LABEL="SWR-ARCH"
HEKATE_ENTRY_ID="SWR-ARCH"
HEKATE_BOOT_PREFIX="switchroot/archarm/"

# --- Desktop environment ---
# Pacchetti installati in 04_chroot_setup.sh
DE_PACKAGES="plasma-meta sddm konsole dolphin"

mkdir -p "$DOWNLOAD_DIR" "$ROOTFS_DIR" "$KERNEL_EXTRACT_DIR" "$OUTPUT_DIR" "$LOG_DIR"

# --- Helper privilegi ---
# Esegue il comando dato come root: se siamo già root (es. dentro il
# container Arch usato dalla CI di GitHub Actions) esegue direttamente,
# altrimenti usa sudo (con SUDO_ASKPASS se impostato, per l'uso interattivo
# su una macchina di sviluppo desktop).
as_root() {
    if [[ "$(id -u)" -eq 0 ]]; then
        "$@"
    else
        sudo -A "$@"
    fi
}
