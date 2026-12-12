#!/usr/bin/env bash
# Installa nel rootfs Arch lo stack GPU proprietario NVIDIA Tegra estratto
# da 02_fetch_switchroot_kernel.sh (pacchetti Debian nvidia-l4t-core,
# nvidia-l4t-3d-core, nvidia-l4t-x11, nvidia-l4t-wayland).
#
# QUESTO PASSO È IL PIÙ A RISCHIO DELL'INTERA BUILD, dichiarato come tale
# per scelta esplicita dell'utente. Porta librerie proprietarie 2019-era
# (stesso stack usato dai Jetson NVIDIA) da Ubuntu ad Arch:
#   - kernel driver "nvgpu" (già installato da 05, via moduli)
#   - libEGL/libGLES/libGLX/Vulkan ICD NVIDIA via registrazione glvnd
#     (meccanismo standard: /usr/share/glvnd/egl_vendor.d, /etc/vulkan/icd.d)
#   - libnvrm/libnvdc/libnvgbm/ecc. sotto /usr/lib/tegra, in ld.so.conf.d
#
# NON verificato: se lo stack userspace NVIDIA di questa build (2019,
# EGLStream, non GBM) sia davvero compatibile con la versione di KWin
# Wayland pacchettizzata oggi da Arch. Il pacchetto "egl-wayland" fornisce
# il protocollo di glue lato compositor, ma se KWin non avvia la sessione
# Wayland con accelerazione, il fallback documentato in README è forzare
# una sessione X11 (moduli Xorg comunque installati qui) o il software
# rendering puro (rimuovendo i file installati da questo script).

set -euo pipefail
source "$(dirname "${BASH_SOURCE[0]}")/../config.sh"

if [[ "$ARCHSWITCH_PROFILE" == minimal ]]; then
    echo "ERRORE: lo stack GPU è disponibile solo per il profilo desktop." >&2
    exit 1
fi
GPU_SRC="${KERNEL_EXTRACT_DIR}/gpu"

if [[ "$(id -u)" -ne 0 ]]; then
    echo "ERRORE: esegui come root. Rilancia con: sudo $0" >&2
    exit 1
fi

if ! mountpoint -q "${ROOTFS_DIR}/proc" 2>/dev/null; then
    echo "ERRORE: ${ROOTFS_DIR} non ha i pseudo-fs montati. Esegui 03_bootstrap_rootfs.sh." >&2
    exit 1
fi

SRC_TEGRA="${GPU_SRC}/usr/lib/aarch64-linux-gnu/tegra"
SRC_TEGRA_EGL="${GPU_SRC}/usr/lib/aarch64-linux-gnu/tegra-egl"
if [[ ! -d "$SRC_TEGRA" ]] || [[ ! -d "$SRC_TEGRA_EGL" ]]; then
    echo "ERRORE: ${SRC_TEGRA} o ${SRC_TEGRA_EGL} mancanti." >&2
    echo "Esegui 02_fetch_switchroot_kernel.sh (deve aver estratto lo stack GPU)." >&2
    exit 1
fi

echo "==> Copia librerie NVIDIA Tegra in /usr/lib/tegra e /usr/lib/tegra-egl"
mkdir -p "${ROOTFS_DIR}/usr/lib/tegra" "${ROOTFS_DIR}/usr/lib/tegra-egl"
cp -a "${SRC_TEGRA}/." "${ROOTFS_DIR}/usr/lib/tegra/"
cp -a "${SRC_TEGRA_EGL}/." "${ROOTFS_DIR}/usr/lib/tegra-egl/"
# I file .conf/.json originali di Ubuntu sono solo riferimenti locali, non
# vanno installati come lib: li rimuoviamo dalla copia in /usr/lib/tegra*.
rm -f "${ROOTFS_DIR}/usr/lib/tegra-egl/ld.so.conf" "${ROOTFS_DIR}/usr/lib/tegra-egl/nvidia.json"

echo "==> Configurazione linker dinamico (ld.so.conf.d)"
cat > "${ROOTFS_DIR}/etc/ld.so.conf.d/nvidia-tegra.conf" <<'EOF'
/usr/lib/tegra
/usr/lib/tegra-egl
EOF

echo "==> Registrazione vendor EGL (glvnd) e ICD Vulkan"
mkdir -p "${ROOTFS_DIR}/usr/share/glvnd/egl_vendor.d" "${ROOTFS_DIR}/etc/vulkan/icd.d"
if [[ -f "${GPU_SRC}/usr/share/glvnd/egl_vendor.d/10_nvidia.json" ]]; then
    cp "${GPU_SRC}/usr/share/glvnd/egl_vendor.d/10_nvidia.json" \
       "${ROOTFS_DIR}/usr/share/glvnd/egl_vendor.d/10_nvidia.json"
else
    echo "ATTENZIONE: 10_nvidia.json (glvnd EGL vendor) non trovato nell'estrazione." >&2
fi
if [[ -f "${SRC_TEGRA}/nvidia_icd.json" ]]; then
    cp "${SRC_TEGRA}/nvidia_icd.json" "${ROOTFS_DIR}/etc/vulkan/icd.d/nvidia_icd.json"
fi

echo "==> Moduli driver Xorg (fallback sessione X11)"
mkdir -p "${ROOTFS_DIR}/usr/lib/xorg/modules/drivers" "${ROOTFS_DIR}/usr/lib/xorg/modules/extensions"
[[ -f "${GPU_SRC}/usr/lib/xorg/modules/drivers/nvidia_drv.so" ]] && \
    cp "${GPU_SRC}/usr/lib/xorg/modules/drivers/nvidia_drv.so" "${ROOTFS_DIR}/usr/lib/xorg/modules/drivers/"
[[ -f "${GPU_SRC}/usr/lib/xorg/modules/extensions/libglxserver_nvidia.so" ]] && \
    cp "${GPU_SRC}/usr/lib/xorg/modules/extensions/libglxserver_nvidia.so" "${ROOTFS_DIR}/usr/lib/xorg/modules/extensions/"

echo "==> Copia licenze/marker per trasparenza redistribuzione"
mkdir -p "${ROOTFS_DIR}/usr/share/doc/nvidia-tegra-license"
find "${GPU_SRC}/usr/share/doc" -type f -exec cp {} "${ROOTFS_DIR}/usr/share/doc/nvidia-tegra-license/" \; 2>/dev/null || true
[[ -f "${GPU_SRC}/etc/nv_tegra_release" ]] && cp "${GPU_SRC}/etc/nv_tegra_release" "${ROOTFS_DIR}/etc/nv_tegra_release"

INNER_SCRIPT="${ROOTFS_DIR}/root/archswitch-gpu-setup.sh"
cat > "$INNER_SCRIPT" <<'EOF_INNER'
#!/usr/bin/env bash
set -euo pipefail
echo "==> [chroot] Installazione egl-wayland (glue protocollo Wayland/EGLStream)"
pacman -S --needed --noconfirm egl-wayland
echo "==> [chroot] Rigenerazione cache linker dinamico"
ldconfig
echo "--> libEGL_nvidia.so.0 risolto da ldconfig:"
ldconfig -p | grep -i nvidia || echo "ATTENZIONE: ldconfig non trova ancora le lib nvidia, controlla ld.so.conf.d." >&2
EOF_INNER
chmod +x "$INNER_SCRIPT"

echo "==> Esecuzione setup GPU dentro arch-chroot"
arch-chroot "$ROOTFS_DIR" /usr/bin/qemu-aarch64-static /bin/bash /root/archswitch-gpu-setup.sh
rm -f "$INNER_SCRIPT"

echo "==> 08_install_gpu_stack.sh completato."
echo "    Se la sessione grafica non parte al primo boot, vedi la sezione"
echo "    'Rollback GPU' nel README per tornare al software rendering."
