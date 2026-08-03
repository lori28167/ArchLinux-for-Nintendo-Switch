#!/usr/bin/env bash
# Scarica il tarball ufficiale Arch Linux ARM (generic aarch64).
#
# ATTENZIONE: questo script effettua un download di alcune centinaia di MB
# da os.archlinuxarm.org. Non viene eseguito automaticamente da build.sh
# senza conferma esplicita: vedi build.sh per il prompt di conferma.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

DEST="${DOWNLOAD_DIR}/ArchLinuxARM-aarch64-latest.tar.gz"

echo "==> Download rootfs Arch Linux ARM aarch64"
echo "    Sorgente: ${ALARM_ROOTFS_URL}"
echo "    Destinazione: ${DEST}"

if [[ -f "$DEST" ]]; then
    echo "--> File già presente, salto il download (cancella $DEST per riscaricare)."
else
    curl -L --fail --progress-bar -o "${DEST}.part" "$ALARM_ROOTFS_URL"
    mv "${DEST}.part" "$DEST"
fi

echo "--> Dimensione scaricata: $(du -h "$DEST" | cut -f1)"

# Verifica firma GPG se disponibile (best-effort: non blocca la build se il
# tool o la chiave non sono disponibili, ma avvisa chiaramente).
if command -v gpg >/dev/null 2>&1; then
    SIG_DEST="${DEST}.sig"
    if curl -L --fail --silent -o "$SIG_DEST" "$ALARM_ROOTFS_SIG_URL"; then
        if gpg --verify "$SIG_DEST" "$DEST" 2>/tmp/alarm-gpg-verify.log; then
            echo "--> Firma GPG verificata."
        else
            echo "ATTENZIONE: verifica firma GPG fallita o chiave mancante." >&2
            cat /tmp/alarm-gpg-verify.log >&2
            echo "Importa la chiave del progetto ArchLinuxARM se vuoi verificare manualmente." >&2
        fi
    else
        echo "ATTENZIONE: impossibile scaricare la firma .sig, salto la verifica." >&2
    fi
else
    echo "ATTENZIONE: gpg non installato, salto la verifica della firma." >&2
fi

echo "==> Rootfs Arch Linux ARM pronto in ${DEST}"
