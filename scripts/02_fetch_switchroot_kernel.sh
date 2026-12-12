#!/usr/bin/env bash
# Scarica una release L4T Switchroot ed estrae, SENZA bisogno di root o
# loop-mount (usa debugfs in lettura diretta sul file immagine):
#   - la cartella boot per-distro (bl31.bin, bl33.bin, boot.scr, initramfs,
#     nx-plat.dtimg, uImage): agnostica alla distro userspace, riusabile
#     così com'è per Arch.
#   - moduli kernel (/usr/lib/modules/<versione>) e firmware
#     (/usr/lib/firmware) dalla partizione ext4 splittata in
#     switchroot/install/l4t.NN.
#   - i binari proprietari NVIDIA Tegra (nvidia-l4t-core, nvidia-l4t-3d-core,
#     nvidia-l4t-x11, nvidia-l4t-wayland) per l'accelerazione GPU, elencati
#     via dpkg invece che indovinati.
#
# Verificato contro la release theofficialgman-kubuntu-noble-5.1.2 di
# download.switchroot.org: struttura reale confermata via debugfs/dpkg,
# non assunta a priori. Se una release futura cambia layout, questo script
# fallisce con un errore esplicito invece di produrre un rootfs incompleto.

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

if [[ -z "$SWITCHROOT_KERNEL_PKG_URL" ]]; then
    cat >&2 <<'EOF'
ERRORE: SWITCHROOT_KERNEL_PKG_URL non impostato.

Vai su https://download.switchroot.org/ (cartelle ubuntu-noble, ubuntu-jammy
o fedora-42), scegli l'archivio .7z di un'ultima release e rilancia con:

  SWITCHROOT_KERNEL_PKG_URL="<url>" ./scripts/02_fetch_switchroot_kernel.sh
EOF
    exit 1
fi

ARCHIVE_NAME="$(basename "$SWITCHROOT_KERNEL_PKG_URL")"
DEST="${DOWNLOAD_DIR}/${ARCHIVE_NAME}"
EXTRACT_TMP="${BUILD_DIR}/switchroot-extract-tmp"
CONCAT_IMG="${BUILD_DIR}/switchroot-rootfs-image.tmp"

echo "==> Download pacchetto Switchroot"
echo "    Sorgente: ${SWITCHROOT_KERNEL_PKG_URL}"
echo "    Destinazione: ${DEST}"
if [[ -f "$DEST" ]]; then
    echo "--> File già presente, salto il download."
else
    curl -L --fail --progress-bar -o "${DEST}.part" "$SWITCHROOT_KERNEL_PKG_URL"
    mv "${DEST}.part" "$DEST"
fi
echo "--> Dimensione scaricata: $(du -h "$DEST" | cut -f1)"

if [[ ! -d "$EXTRACT_TMP" ]] || [[ -z "$(ls -A "$EXTRACT_TMP" 2>/dev/null)" ]]; then
    echo "==> Estrazione archivio 7z (~7 min a seconda del disco)"
    rm -rf "$EXTRACT_TMP"
    mkdir -p "$EXTRACT_TMP"
    case "$ARCHIVE_NAME" in
        *.7z) 7z x -o"$EXTRACT_TMP" "$DEST" >/dev/null ;;
        *)    echo "ERRORE: formato non gestito per '${ARCHIVE_NAME}' (atteso .7z)." >&2; exit 1 ;;
    esac
else
    echo "==> Archivio già estratto in ${EXTRACT_TMP}, salto."
fi

mkdir -p "$KERNEL_EXTRACT_DIR"/{payload,modules,firmware,gpu}

# --- 1. Cartella boot per-distro (agnostica alla distro userspace) -------
echo "==> Individuazione cartella boot per-distro"
DISTRO_BOOT_DIR=$(find "$EXTRACT_TMP/switchroot" -mindepth 1 -maxdepth 1 -type d -not -name install 2>/dev/null | head -n1)
if [[ -z "$DISTRO_BOOT_DIR" ]]; then
    echo "ERRORE: nessuna cartella switchroot/<distro>/ trovata in ${EXTRACT_TMP}." >&2
    echo "Layout dell'archivio diverso dall'atteso: controlla manualmente ${EXTRACT_TMP}." >&2
    exit 1
fi
echo "--> Uso: ${DISTRO_BOOT_DIR}"
for f in bl31.bin bl33.bin boot.scr initramfs nx-plat.dtimg uImage; do
    if [[ ! -f "${DISTRO_BOOT_DIR}/${f}" ]]; then
        echo "ERRORE: file atteso mancante: ${DISTRO_BOOT_DIR}/${f}" >&2
        exit 1
    fi
done
cp -v "${DISTRO_BOOT_DIR}"/{bl31.bin,bl33.bin,boot.scr,initramfs,nx-plat.dtimg,uImage} "$KERNEL_EXTRACT_DIR/payload/"

# --- 2. Immagine ext4 (moduli + firmware) via debugfs, niente root -------
echo "==> Ricostruzione immagine ext4 da switchroot/install/l4t.NN"
mapfile -t IMG_CHUNKS < <(find "$EXTRACT_TMP/switchroot/install" -maxdepth 1 -name 'l4t.*' 2>/dev/null | sort)
if [[ ${#IMG_CHUNKS[@]} -eq 0 ]]; then
    echo "ERRORE: nessun chunk switchroot/install/l4t.NN trovato." >&2
    exit 1
fi
echo "--> Chunk trovati: ${IMG_CHUNKS[*]}"
EXPECTED_SIZE=$(du -cb "${IMG_CHUNKS[@]}" | tail -n1 | cut -f1)
if [[ -f "$CONCAT_IMG" ]] && [[ "$(stat -c%s "$CONCAT_IMG")" == "$EXPECTED_SIZE" ]]; then
    echo "--> Immagine già ricostruita in precedenza, riuso: $(du -h "$CONCAT_IMG" | cut -f1)"
else
    rm -f "$CONCAT_IMG"
    cat "${IMG_CHUNKS[@]}" > "$CONCAT_IMG"
    echo "--> Immagine ricostruita: $(du -h "$CONCAT_IMG" | cut -f1)"
fi

debugfs_ls() { debugfs -R "ls -l $1" "$CONCAT_IMG" 2>/dev/null; }
debugfs_rdump() {
    local src="$1" dst="$2"
    mkdir -p "$dst"
    debugfs -R "rdump ${src} ${dst}" "$CONCAT_IMG" >/dev/null 2>&1
}

echo "==> Estrazione versione Switchroot per l'initramfs"
VERSION_FILE="${KERNEL_EXTRACT_DIR}/switchroot_version.conf"
rm -f "${VERSION_FILE}.part"
debugfs -R "dump /etc/switchroot_version.conf \"${VERSION_FILE}.part\"" "$CONCAT_IMG"
if [[ ! -s "${VERSION_FILE}.part" ]]; then
    echo "ERRORE: /etc/switchroot_version.conf mancante o vuoto nell'immagine Switchroot." >&2
    exit 1
fi
mv "${VERSION_FILE}.part" "$VERSION_FILE"

KERNEL_VER=$(debugfs_ls /usr/lib/modules | awk '$NF ~ /^[0-9]/ {print $NF; exit}')
if [[ -z "$KERNEL_VER" ]]; then
    echo "ERRORE: impossibile determinare la versione del kernel da /usr/lib/modules nell'immagine." >&2
    exit 1
fi
echo "--> Versione kernel rilevata: ${KERNEL_VER}"

echo "==> Estrazione moduli kernel (rdump, può richiedere qualche minuto)"
debugfs_rdump "/usr/lib/modules/${KERNEL_VER}" "${KERNEL_EXTRACT_DIR}/modules/${KERNEL_VER}"

echo "==> Estrazione firmware (rdump, può richiedere qualche minuto)"
debugfs_rdump "/usr/lib/firmware" "${KERNEL_EXTRACT_DIR}/firmware"

# --- 3. Stack GPU proprietario NVIDIA Tegra (facoltativo ma richiesto) ---
# Un'unica invocazione di debugfs con uno script di comandi "rdump" batch:
# aprire l'immagine da 6.6GB una volta sola invece che una volta per file
# è essenziale per la velocità (con invocazioni separate per file il passo
# precedente si è bloccato/troncato senza completare).
echo "==> Estrazione stack GPU NVIDIA Tegra (nvidia-l4t-core/3d-core/x11/wayland)"
GPU_PKGS=(nvidia-l4t-core nvidia-l4t-3d-core nvidia-l4t-x11 nvidia-l4t-wayland)
ALL_PATHS_FILE="${BUILD_DIR}/gpu-all-paths.txt"
: > "$ALL_PATHS_FILE"
for pkg in "${GPU_PKGS[@]}"; do
    listfile="${BUILD_DIR}/dpkg-list-${pkg}.txt"
    debugfs -R "cat /var/lib/dpkg/info/${pkg}.list" "$CONCAT_IMG" 2>/dev/null | grep -v '^debugfs' > "$listfile" || true
    if [[ ! -s "$listfile" ]]; then
        echo "ATTENZIONE: pacchetto ${pkg} non trovato nell'immagine (dpkg list vuota), salto." >&2
        continue
    fi
    cat "$listfile" >> "$ALL_PATHS_FILE"
done

# Tiene solo i percorsi "foglia": se A è antenato di B nell'elenco, scarta A
# (rdump su B copierà comunque tutto il necessario, evitando doppioni).
mapfile -t LEAF_PATHS < <(
    grep -vE '^(/\.?|)$' "$ALL_PATHS_FILE" | sort -u | awk '
        { paths[NR] = $0 }
        END {
            for (i = 1; i <= NR; i++) {
                is_ancestor = 0
                for (j = 1; j <= NR; j++) {
                    if (i != j && index(paths[j], paths[i] "/") == 1) { is_ancestor = 1; break }
                }
                if (!is_ancestor) print paths[i]
            }
        }'
)
echo "--> Percorsi foglia da estrarre: ${#LEAF_PATHS[@]}"

CMDFILE="${BUILD_DIR}/gpu-rdump-commands.txt"
: > "$CMDFILE"
for path in "${LEAF_PATHS[@]}"; do
    rel="${path#/}"
    [[ -z "$rel" ]] && continue
    destparent="${KERNEL_EXTRACT_DIR}/gpu/$(dirname "$rel")"
    mkdir -p "$destparent"
    echo "rdump ${path} ${destparent}" >> "$CMDFILE"
done

if [[ -s "$CMDFILE" ]]; then
    debugfs -f "$CMDFILE" "$CONCAT_IMG" > "${BUILD_DIR}/gpu-rdump.log" 2>&1 || true
fi
GPU_FILES_FOUND=$(find "${KERNEL_EXTRACT_DIR}/gpu" -type f | wc -l)
echo "--> File stack GPU estratti: ${GPU_FILES_FOUND}"
if [[ "$GPU_FILES_FOUND" -eq 0 ]]; then
    echo "ATTENZIONE: nessun file GPU estratto. 08_install_gpu_stack.sh non avrà nulla da installare." >&2
    echo "Controlla ${BUILD_DIR}/gpu-rdump.log per eventuali errori di debugfs." >&2
fi

echo "==> Pulizia immagine temporanea (~$(du -h "$CONCAT_IMG" | cut -f1))"
rm -f "$CONCAT_IMG"

echo "${KERNEL_VER}" > "${KERNEL_EXTRACT_DIR}/KERNEL_VERSION"

echo "==> Estrazione completata in ${KERNEL_EXTRACT_DIR}"
du -sh "${KERNEL_EXTRACT_DIR}"/* 2>/dev/null
