#!/usr/bin/env bash
# Orchestratore: esegue tutti gli step in ordine con log e conferme per i
# download di file grandi.
#
# Uso:
#   ./scripts/build.sh                                  # build completa
#   ./scripts/build.sh 03 04 05                          # solo step scelti
#   SWITCHROOT_KERNEL_PKG_URL="https://..." ./scripts/build.sh
#
# Alcuni step richiedono root (bootstrap/chroot/packaging): lo script usa
# as_root (config.sh) step per step, non richiede di essere lanciato per
# intero come root né come utente normale.
#
# ARCHSWITCH_ASSUME_YES=1 salta le conferme interattive dei download (usato
# dalla CI GitHub Actions, dove non c'è un terminale).

set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "${SCRIPT_DIR}/../config.sh"

mkdir -p "$LOG_DIR"

confirm() {
    local prompt="$1"
    if [[ "${ARCHSWITCH_ASSUME_YES:-0}" == "1" ]]; then
        echo "${prompt} [y/N] y   (auto-confermato: ARCHSWITCH_ASSUME_YES=1)"
        return 0
    fi
    read -rp "${prompt} [y/N] " reply
    [[ "$reply" =~ ^[Yy]$ ]]
}

run_step() {
    local num="$1" name="$2" needs_root="$3"
    local script="${SCRIPT_DIR}/${num}_${name}.sh"
    local log="${LOG_DIR}/${num}_${name}.log"

    echo
    echo "########################################################"
    echo "# Step ${num}: ${name}"
    echo "########################################################"

    if [[ "$needs_root" == "root" ]]; then
        as_root env "ARCHSWITCH_PROFILE=$ARCHSWITCH_PROFILE" bash "$script" 2>&1 | tee "$log"
    else
        bash "$script" 2>&1 | tee "$log"
    fi
}

STEPS=(00 01 02 03 04 05 06 08 07)
if [[ $# -gt 0 ]]; then
    STEPS=("$@")
elif [[ "$ARCHSWITCH_PROFILE" == minimal ]]; then
    STEPS=(00 01 02 03 04 05 06 07)
fi

for step in "${STEPS[@]}"; do
    case "$step" in
        00)
            run_step 00 check_host_tools user
            ;;
        01)
            echo
            echo "Sto per scaricare il tarball ufficiale Arch Linux ARM aarch64"
            echo "(~600 MB) da ${ALARM_ROOTFS_URL}."
            confirm "Procedere con il download?" || { echo "Saltato step 01."; continue; }
            run_step 01 fetch_alarm_rootfs user
            ;;
        02)
            if [[ -z "${SWITCHROOT_KERNEL_PKG_URL}" ]]; then
                echo "ERRORE: imposta SWITCHROOT_KERNEL_PKG_URL prima di eseguire lo step 02." >&2
                exit 1
            fi
            echo
            echo "Sto per scaricare il pacchetto kernel/firmware Switchroot da:"
            echo "  ${SWITCHROOT_KERNEL_PKG_URL}"
            echo "(dimensione non nota a priori, verificala nella pagina di release)."
            confirm "Procedere con il download?" || { echo "Saltato step 02."; continue; }
            run_step 02 fetch_switchroot_kernel user
            ;;
        03) run_step 03 bootstrap_rootfs root ;;
        04) run_step 04 chroot_setup root ;;
        05) run_step 05 install_kernel root ;;
        06) run_step 06 configure_switch root ;;
        08) run_step 08 install_gpu_stack root ;;
        07) run_step 07 package_output root ;;
        *)
            echo "Step sconosciuto: ${step}" >&2
            exit 1
            ;;
    esac
done

echo
echo "==> Build completata (o interrotta secondo le conferme date)."
echo "    Output in: ${OUTPUT_DIR}"
echo "    Prossimo passo: leggi README.md per partizionare la SD e avviare da Hekate."
