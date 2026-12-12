#!/usr/bin/env bash
# Configura lo userspace Arch Linux ARM dentro il chroot: chiavi pacman,
# aggiornamento sistema, pacchetti desktop/Switch, utente, locale.
#
# Questo script (host, root) genera uno script "interno" ed lo esegue
# dentro arch-chroot via qemu-aarch64-static.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: esegui come root (serve arch-chroot). Rilancia con: sudo $0" >&2
    exit 1
fi

if ! mountpoint -q "${ROOTFS_DIR}/proc" 2>/dev/null; then
    echo "ERRORE: ${ROOTFS_DIR} non sembra avere i pseudo-fs montati." >&2
    echo "Esegui prima 03_bootstrap_rootfs.sh." >&2
    exit 1
fi

PACKAGES="base sudo networkmanager"
if [[ "$ARCHSWITCH_PROFILE" == desktop ]]; then
    PACKAGES="base-devel sudo networkmanager git mesa vulkan-icd-loader ${DE_PACKAGES}"
fi

INNER_SCRIPT="${ROOTFS_DIR}/root/archswitch-chroot-setup.sh"

cat > "$INNER_SCRIPT" <<EOF_INNER
#!/usr/bin/env bash
set -euo pipefail

echo "==> [chroot] Inizializzazione chiavi pacman"
pacman-key --init
pacman-key --populate archlinuxarm

echo "==> [chroot] Disabilito temporaneamente il sandbox Landlock di pacman"
# Sotto qemu-aarch64-static (user-mode emulation) le syscall Landlock usate
# dal sandbox di download di pacman (utente 'alpm') non sono supportate:
# "restricting filesystem access failed because Landlock is not supported".
# Disabilitato solo per la durata della build; 07_package_output.sh lo
# rimuove prima di impacchettare, così su hardware reale (nativo, non
# emulato) il sandbox resta attivo come da default upstream.
sed -i '/^\[options\]/a DisableSandbox' /etc/pacman.conf
# CheckSpace usa /proc/self/mountinfo per calcolare lo spazio libero: sotto
# arch-chroot (nessun mount namespace dedicato) i percorsi non combaciano e
# pacman fallisce con "could not determine cachedir mount point" anche con
# spazio disco disponibile in abbondanza. Stesso trattamento: disabilitato
# solo per la build, ripristinato da 07_package_output.sh.
sed -i 's/^CheckSpace/#CheckSpace/' /etc/pacman.conf

echo "==> [chroot] Aggiornamento sistema base"
pacman -Syyu --noconfirm

echo "==> [chroot] Installazione pacchetti del profilo ${ARCHSWITCH_PROFILE}"
pacman -S --needed --noconfirm ${PACKAGES}

echo "==> [chroot] Hostname e locale"
echo "${ARCHSWITCH_HOSTNAME}" > /etc/hostname
cat >> /etc/hosts <<EOF_HOSTS
127.0.0.1   localhost
::1         localhost
127.0.1.1   ${ARCHSWITCH_HOSTNAME}.localdomain ${ARCHSWITCH_HOSTNAME}
EOF_HOSTS

if grep -q "^${ARCHSWITCH_LOCALE}" /etc/locale.gen 2>/dev/null; then
    sed -i "s/^#${ARCHSWITCH_LOCALE}/${ARCHSWITCH_LOCALE}/" /etc/locale.gen
else
    echo "${ARCHSWITCH_LOCALE} UTF-8" >> /etc/locale.gen
fi
locale-gen
echo "LANG=${ARCHSWITCH_LOCALE}" > /etc/locale.conf

ln -sf "/usr/share/zoneinfo/${ARCHSWITCH_TIMEZONE}" /etc/localtime
hwclock --systohc || true

echo "==> [chroot] Creazione utente ${ARCHSWITCH_USERNAME}"
if ! id "${ARCHSWITCH_USERNAME}" >/dev/null 2>&1; then
    useradd -m -G wheel,video,audio,input,storage -s /bin/bash "${ARCHSWITCH_USERNAME}"
fi
echo "${ARCHSWITCH_USERNAME}:${ARCHSWITCH_USERNAME}" | chpasswd
echo "root:root" | chpasswd
sed -i 's/^# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

echo "==> [chroot] Abilitazione servizi di base"
systemctl enable NetworkManager.service
if [[ "${ARCHSWITCH_PROFILE}" == desktop ]]; then
    systemctl enable sddm.service
else
    systemctl set-default multi-user.target
fi

echo "==> [chroot] Setup completato."
echo "    ATTENZIONE: password di default 'alarm'/'root', da cambiare al primo accesso."
EOF_INNER

chmod +x "$INNER_SCRIPT"

echo "==> Esecuzione setup dentro arch-chroot (qemu-aarch64-static)"
arch-chroot "$ROOTFS_DIR" /usr/bin/qemu-aarch64-static /bin/bash /root/archswitch-chroot-setup.sh

rm -f "$INNER_SCRIPT"

echo "==> 04_chroot_setup.sh completato."
