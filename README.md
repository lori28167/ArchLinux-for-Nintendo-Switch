[🇮🇹 Italiano](README.it.md) | 🇬🇧 English

# archswitch — Arch Linux ARM on Nintendo Switch (Switchroot bootstack)

A toolkit to build an **Arch Linux ARM** rootfs paired with the
Linux-for-Tegra bootstack already maintained by the
[Switchroot](https://wiki.switchroot.org/) project (Hekate → ATF → U-Boot
→ Tegra X1 kernel 4.9.140-l4t + device tree + firmware). It does not
rewrite the kernel or bootloader: it reuses them as-is from an official
Switchroot release, swapping the Ubuntu userspace for Arch Linux ARM +
KDE Plasma.

The real layout described below was confirmed by directly reading (via
`debugfs`, no root/loop-mount needed) the archive
`theofficialgman-kubuntu-noble-5.1.2-2026-05-13.7z` from
[download.switchroot.org](https://download.switchroot.org/) — not assumed
up front. See [What's actually inside](#whats-actually-inside) for
details.

## What this project does NOT do

- It does not compile a Linux kernel from scratch: it reuses
  kernel/modules/firmware already published by Switchroot.
- It does not write anything directly to an SD card or the console: it
  produces an output (`build/output/`) that you copy to the SD yourself.
- It has not been tested on real hardware by whoever wrote these scripts:
  verifying the boot is on you. See [Known limitations](#known-limitations)
  and [If something doesn't boot](#if-something-doesnt-boot).

## What's actually inside

Analyzing the Switchroot archive revealed a layout different from what
you'd assume by only reading the general documentation:

- **No shared "l4t.bin" payload binary**: each distro has its own folder
  (`switchroot/<name>/`) with `bl31.bin` (ATF), `bl33.bin` (U-Boot),
  `boot.scr` (U-Boot script), `initramfs`, `nx-plat.dtimg` (Tegra X1
  device tree) and `uImage` (kernel, U-Boot-wrapped). These files are
  agnostic to the userspace distro: we copy them as-is into our own
  `switchroot/archarm/` folder.
- Hekate's ini file uses `boot_prefixes=`, not a shared `payload=`.
- **Kernel: 4.9.140-l4t** (not a newer version: the "5.1.2" in the archive
  name is the Switchroot build system version, not the Linux kernel
  version).
- The full Ubuntu rootfs is distributed as a raw ext4 image split into
  `switchroot/install/l4t.00`/`l4t.01` (4GB-per-file FAT32 limit): we
  reassemble it and read modules/firmware from it with `debugfs`, without
  needing root or a loop mount.
- **WiFi/Bluetooth firmware (Broadcom BCM4356A3) is already included
  generically** by Switchroot itself (`brcmfmac4356A3-pcie.bin`,
  `BCM4356A3.hcd`, `nvram.txt`): **you don't need to extract it from your
  own console**, unlike what other porting methods require. The
  `files/extract-console-firmware.sh` script remains as an optional
  fallback in case the generic firmware misbehaves on your specific unit.
- **GPU: proprietary NVIDIA Tegra stack**, not open-source mesa/nouveau.
  The same binary stack used on NVIDIA Jetson boards (kernel driver
  `nvgpu` + `libEGL_nvidia`/`libGLES*_nvidia`/`libnvrm*` libraries, dated
  2019). See
  [GPU: what was ported and what's at risk](#gpu-what-was-ported-and-whats-at-risk).

## Prerequisites

- This build host: Arch Linux x86_64 with `arch-chroot`, `bsdtar`,
  `parted`, `mkfs.ext4`/`mkfs.vfat`, `p7zip`, `qemu-user-static` (+
  `qemu-user-static-binfmt`), `debugfs` (`e2fsprogs` package).
  Alternatively you can use the
  [automated GitHub Actions build](#automated-build-via-github-actions),
  which runs inside an Arch container and needs none of this setup.
- A Switch that already boots into Hekate/CFW (in the original author's
  case: a hardware modchip — how you inject the Hekate payload doesn't
  change anything below).
- An SD card with at least ~16 GB free.
- Internet access on the build host (downloads add up to over 2.5 GB:
  ~600 MB Arch rootfs + ~2.3 GB Switchroot kernel archive).

## 1. Find the Switchroot kernel package URL

```bash
export SWITCHROOT_KERNEL_PKG_URL="https://download.switchroot.org/ubuntu-noble/theofficialgman-kubuntu-noble-5.1.2-2026-05-13.7z"
```

To check for a newer release:
<https://download.switchroot.org/ubuntu-noble/> (or `ubuntu-jammy`,
`fedora-42`: any distro works, we only need the bootstack).

## 2. Run the build

```bash
cd ~/archswitch
./scripts/build.sh
```

It asks for explicit confirmation before the two large downloads. You can
also run only specific steps (handy after fixing something):

```bash
./scripts/build.sh 05 06 08 07
```

Real step order: `00` host tools, `01` Arch rootfs, `02` Switchroot
kernel/GPU, `03` chroot bootstrap, `04` userspace (Plasma), `05` kernel,
`06` Switch config (fstab, joycond), `08` GPU stack, `07` final packaging
(runs last: it bundles everything installed by the previous steps).

For a console-only image, run `ARCHSWITCH_PROFILE=minimal ./scripts/build.sh`.
It installs Arch Linux ARM's `base`, sudo and NetworkManager, plus the
Switchroot kernel modules and firmware. It skips Plasma, SDDM, the Joy-Con
daemon build and the NVIDIA userspace stack. Use `build/output-minimal/`
for the SD card instructions and `build/logs-minimal/` for the build logs.
Set the same profile when rerunning individual steps.

Output in `build/output/` (desktop):

```
output/
├── rootfs.tar.gz              # content of the ext4 root partition
├── boot/
│   ├── bootloader/ini/archarm.ini
│   └── switchroot/archarm/
│       ├── bl31.bin  bl33.bin  boot.scr
│       ├── initramfs  nx-plat.dtimg  uImage
└── docs/extract-console-firmware.sh
```

## Automated build via GitHub Actions

If you don't have (or don't want to use) an Arch Linux machine, the
[`.github/workflows/build.yml`](.github/workflows/build.yml) workflow runs
the whole pipeline inside a privileged Arch Linux container hosted on a
GitHub `ubuntu-latest` runner — no Arch host needed, the container
provides `pacman`/`arch-chroot`/`debugfs` on its own.

To run it:

1. Go to the repository's **Actions** tab (after forking/pushing it to
   your own GitHub).
2. Select the **"Build Arch Linux ARM image for Nintendo Switch"**
   workflow.
3. Click **"Run workflow"**, optionally updating the Switchroot archive
   URL if a newer release exists at
   <https://download.switchroot.org/>.
4. Once it finishes, download the **`archswitch-output`** artifact
   (`rootfs.tar.gz` + `boot/` folder) from the run page — it's exactly the
   same output a local build produces, continue from
   [3. Prepare the SD card](#3-prepare-the-sd-card).

**Before you run it:**

- It's **manual only** (`workflow_dispatch`): it doesn't run on pushes,
  because it downloads several GB and can take a few hours.
- Package installation (KDE Plasma, `egl-wayland`, etc.) happens under
  `qemu-user-static` emulation, much slower than a native install: **the
  build can take hours, not minutes**. GitHub provides generous but not
  unlimited free Linux runner minutes on public repos: check your
  plan/usage if the build fails on timeout or quota.
- No `binfmt_misc`/`docker/setup-qemu-action` setup is needed: every
  `arch-chroot` invocation in these scripts explicitly passes
  `qemu-aarch64-static` as the interpreter, so the whole emulated process
  tree works even without kernel-level binfmt registration.
- The workflow also uploads logs (`build/logs/`) as a separate artifact,
  useful for debugging if a step fails partway through.

## 3. Prepare the SD card

Switchroot partition scheme:

| Partition | Filesystem | Label      | Content |
|-----------|------------|------------|---------|
| p1        | FAT32      | `hos_data` | Existing Hekate/CFW files + `bootloader/`, `switchroot/` |
| p2        | ext4       | `SWR-ARCH` | Arch Linux ARM rootfs |

If the SD card is already set up for other L4T distros, just add a new
ext4 partition for Arch and the ini file, without touching the others.

```bash
# WARNING: replace /dev/sdX with the actual SD card device. ALWAYS check
# with `lsblk` before writing.
lsblk

sudo mkfs.ext4 -L SWR-ARCH /dev/sdX2

sudo mkdir -p /mnt/archswitch-root
sudo mount /dev/sdX2 /mnt/archswitch-root
sudo bsdtar -xpf build/output/rootfs.tar.gz -C /mnt/archswitch-root
sudo umount /mnt/archswitch-root

sudo mkdir -p /mnt/hos_data
sudo mount /dev/sdX1 /mnt/hos_data
sudo mkdir -p /mnt/hos_data/bootloader/ini /mnt/hos_data/switchroot/archarm
sudo cp build/output/boot/bootloader/ini/archarm.ini /mnt/hos_data/bootloader/ini/
sudo cp -r build/output/boot/switchroot/archarm/. /mnt/hos_data/switchroot/archarm/
sudo umount /mnt/hos_data
```

## 4. First boot

1. Hekate → L4T distro menu → "Arch Linux ARM".
2. Login: `alarm`/`alarm` or `root`/`root`. **Change the passwords
   immediately** (`passwd`).
3. Sanity checks:
   ```bash
   uname -a   # should show 4.9.140-l4t
   dmesg | grep -iE 'brcm|joycon|tegra|nvgpu'
   systemctl status NetworkManager sddm joycond
   ```

## GPU: what was ported and what's at risk

At the original author's explicit request, on top of the `nvgpu` kernel
driver (already in the modules installed by `05`), step `08` also ports
the proprietary NVIDIA Tegra userspace stack extracted from the Ubuntu
image (`nvidia-l4t-core`/`3d-core`/`x11`/`wayland` packages):

- Libraries in `/usr/lib/tegra` and `/usr/lib/tegra-egl`, registered with
  the dynamic linker via `/etc/ld.so.conf.d/nvidia-tegra.conf`.
- EGL/GLES vendor registration via **glvnd**
  (`/usr/share/glvnd/egl_vendor.d/10_nvidia.json`) and a Vulkan ICD
  (`/etc/vulkan/icd.d/nvidia_icd.json`): a standard mechanism, the same
  files Ubuntu uses, copied as-is (the library paths inside them are bare
  relative names, not hardcoded to Debian paths). See
  [The technical "how"](#the-technical-how-for-debugging).
- Xorg modules (`nvidia_drv.so`, `libglxserver_nvidia.so`) as a fallback
  for an X11 session.
- Arch's official `egl-wayland` package for the Wayland/EGLStream glue
  protocol, instead of the original Ubuntu binary (newer, better
  integrated with Arch's current Wayland stack).

**Not verified**: this NVIDIA Tegra stack dates back to 2019 and is based
on **EGLStream**, not GBM (unlike modern desktop NVIDIA GPUs). If the
KWin version currently packaged by Arch no longer has the EGLStream
backend enabled, Plasma's Wayland session might fail to accelerate, or
not start at all. There is no hardware available to verify this.

**If the graphical session doesn't start**: from a TTY (Ctrl+Alt+F2 or
similar, or SSH):
```bash
# Quick rollback to software rendering (llvmpipe):
sudo rm /etc/ld.so.conf.d/nvidia-tegra.conf
sudo rm /usr/share/glvnd/egl_vendor.d/10_nvidia.json
sudo ldconfig
sudo systemctl restart sddm
```
or, for a quick test without uninstalling anything:
```bash
LIBGL_ALWAYS_SOFTWARE=1 startplasma-wayland
```
Alternatively, try an X11 session from SDDM (the NVIDIA Xorg modules are
installed either way).

### The technical "how" (for debugging)

- `libEGL_nvidia.so.0` and friends live in `/usr/lib/tegra-egl`; their
  dependencies (`libnvrm.so`, `libnvdc.so`, `libnvgbm.so`, etc.) in
  `/usr/lib/tegra`. Both directories must show up in `ldconfig -p`; check
  with `ldconfig -p | grep nvidia` after boot.
- Two files listed in the original dpkg manifest but absent from the real
  image (`libdrm_nvdc.so` and a copy of `libdrm.so.2` under `tegra/`) were
  not ported: likely dropped upstream to avoid conflicts with the system
  `libdrm2`. If DRM/KMS rendering issues show up, this is the first place
  to check.

## Known limitations

- **Audio/USB/power management**: status varies depending on the reused
  Switchroot kernel version (4.9.140-l4t): verify it yourself.
- **joycond**: the AUR build inside qemu emulation can fail or be slow;
  the script reports the error without blocking the rest of the build.
  Reinstallable from the console with `yay -S joycond`.
- **GPU**: see the dedicated section above.
- **GitHub Actions build**: experimental, much slower than a local build
  due to emulation; use it if you don't have an Arch host available, not
  as the primary method if you can avoid it.

## If something doesn't boot

The rootfs includes `/etc/switchroot_version.conf` from the same
Switchroot release as the boot files. If you built before this was included,
rerun steps `02 07` with the original archive URL, then install the matching
rootfs and boot output together.

Switchroot’s `4.9.140-l4t` kernel is below the minimum supported by
[systemd 258 (Linux 5.4)](https://github.com/systemd/systemd/blob/v258/README)
and [systemd 260 (Linux 5.10)](https://github.com/systemd/systemd/blob/v260/README).
The build updates Arch Linux ARM packages from rolling repositories, so
check the installed version in `build/logs/04_chroot_setup.log` or the
rootfs package database. If the rootfs uses systemd 258 or later, it needs
a compatible kernel before a successful boot can be expected.

If the screen stays on `booting...`, mount the root partition on another Linux
machine and read any journal written after the handoff:

```bash
sudo journalctl --root=/mnt/archswitch-root --list-boots
sudo journalctl --root=/mnt/archswitch-root -b 0 --no-pager
```

If no boot was recorded, include any available serial console output in
the report, along with the exact Switchroot archive, build profile and
the last message shown. The `booting...` splash alone does not establish
whether the kernel reached systemd.
