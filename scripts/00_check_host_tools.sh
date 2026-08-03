#!/usr/bin/env bash
# Verifica (e se serve installa) gli strumenti necessari sull'host di build.
# Questo host è Arch Linux x86_64: usiamo pacman/yay direttamente, niente
# di distro-agnostico è necessario qui.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

echo "==> Verifica strumenti sull'host di build"

missing_pacman_pkgs=()

check_bin() {
    local bin="$1" pkg="$2"
    if ! command -v "$bin" >/dev/null 2>&1; then
        missing_pacman_pkgs+=("$pkg")
    fi
}

check_bin arch-chroot arch-install-scripts
check_bin bsdtar libarchive
check_bin mkfs.ext4 e2fsprogs
check_bin mkfs.vfat dosfstools
check_bin parted parted
check_bin 7z p7zip
check_bin curl curl
check_bin qemu-aarch64-static qemu-user-static

# binfmt_misc: serve il pacchetto che registra automaticamente gli
# interpreti qemu-user-static per i binari aarch64.
if ! grep -q aarch64 /proc/sys/fs/binfmt_misc/* 2>/dev/null; then
    missing_pacman_pkgs+=("qemu-user-static-binfmt")
fi

if [[ ${#missing_pacman_pkgs[@]} -gt 0 ]]; then
    echo "--> Pacchetti pacman mancanti: ${missing_pacman_pkgs[*]}"
    echo "    Installo con: pacman -S --needed ${missing_pacman_pkgs[*]}"
    as_root pacman -S --needed --noconfirm "${missing_pacman_pkgs[@]}"
fi

# Su un host desktop normale, systemd-binfmt.service (avviato da systemd al
# boot) applica già /usr/lib/binfmt.d/qemu-aarch64-static.conf. Dentro un
# container --privileged (es. la CI GitHub Actions, dove non gira systemd)
# nessuno lo fa: e dal kernel 6.7 in poi binfmt_misc è "mount-namespace
# aware", quindi anche una registrazione fatta sull'host non è visibile in un
# nuovo container. La registriamo quindi a mano, riusando alla lettera il
# file .conf spedito dal pacchetto (nessun magic byte scritto qui a mano).
if [[ ! -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]] && [[ "$(id -u)" -eq 0 ]]; then
    echo "--> qemu-aarch64 non registrato: provo la registrazione manuale (systemd-binfmt non attivo?)"
    mountpoint -q /proc/sys/fs/binfmt_misc 2>/dev/null || \
        mount -t binfmt_misc binfmt_misc /proc/sys/fs/binfmt_misc 2>/dev/null || true
    for conf in /usr/lib/binfmt.d/qemu-aarch64-static.conf /etc/binfmt.d/qemu-aarch64-static.conf; do
        [[ -f "$conf" ]] || continue
        grep -vE '^\s*(#|$)' "$conf" > /proc/sys/fs/binfmt_misc/register 2>/dev/null \
            && echo "--> Registrato da ${conf}" && break
    done
fi

# Verifica finale che qemu-aarch64-static sia registrato in binfmt_misc e
# funzionante (flag F = fix_binary, il file viene letto una volta e tenuto
# in memoria: necessario perché verrà copiato dentro il chroot).
if [[ -e /proc/sys/fs/binfmt_misc/qemu-aarch64 ]]; then
    grep -q '^enabled$' /proc/sys/fs/binfmt_misc/qemu-aarch64 || \
        echo "ATTENZIONE: interprete qemu-aarch64 presente ma non 'enabled'." >&2
else
    echo "ATTENZIONE: /proc/sys/fs/binfmt_misc/qemu-aarch64 non trovato." >&2
    echo "Potrebbe servire: sudo systemctl restart systemd-binfmt.service" >&2
fi

echo "==> Tutti gli strumenti host necessari sono presenti."
