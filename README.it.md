🇮🇹 Italiano | [🇬🇧 English](README.md)

# archswitch — Arch Linux ARM su Nintendo Switch (bootstack Switchroot)

Toolkit per costruire un rootfs **Arch Linux ARM** da abbinare al bootstack
Linux-for-Tegra che il progetto [Switchroot](https://wiki.switchroot.org/)
già mantiene (Hekate → ATF → U-Boot → kernel Tegra X1 4.9.140-l4t + device
tree + firmware). Non riscrive kernel/bootloader: li riusa così come sono
da una release ufficiale Switchroot, sostituendo lo userspace Ubuntu con
Arch Linux ARM + KDE Plasma.

Struttura reale confermata leggendo direttamente (via `debugfs`, senza
bisogno di root/loop-mount) l'archivio
`theofficialgman-kubuntu-noble-5.1.2-2026-05-13.7z` da
[download.switchroot.org](https://download.switchroot.org/) — non assunta
a priori. Vedi [Cosa c'è dentro](#cosa-cè-dentro-davvero) per i dettagli.

## Cosa NON fa questo progetto

- Non compila un kernel Linux da zero: riusa kernel/moduli/firmware già
  pubblicati da Switchroot.
- Non scrive nulla direttamente sulla SD card o sulla console: produce un
  output (`build/output/`) che copi tu stesso sulla SD.
- Non è stato testato su hardware reale da chi ha scritto questi script:
  la verifica del boot è a tuo carico. Vedi [Limiti noti](#limiti-noti) e
  [Se qualcosa non parte](#se-qualcosa-non-parte).

## Cosa c'è dentro davvero

Analizzando l'archivio Switchroot è emerso un layout diverso da quanto si
poteva assumere leggendo solo la documentazione generale:

- **Nessun payload binario condiviso "l4t.bin"**: ogni distro ha una
  propria cartella (`switchroot/<nome>/`) con `bl31.bin` (ATF), `bl33.bin`
  (U-Boot), `boot.scr` (script U-Boot), `initramfs`, `nx-plat.dtimg`
  (device tree Tegra X1) e `uImage` (kernel, wrapping U-Boot). Sono file
  agnostici alla distro userspace: li copiamo così come sono nella nostra
  cartella `switchroot/archarm/`.
- Il file ini di Hekate usa `boot_prefixes=`, non un `payload=` condiviso.
- **Kernel: 4.9.140-l4t** (non una versione più recente: il "5.1.2" nel
  nome dell'archivio è la versione del build system Switchroot, non del
  kernel Linux).
- Il rootfs Ubuntu completo è distribuito come immagine ext4 grezza
  splittata in `switchroot/install/l4t.00`/`l4t.01` (limite 4GB per file
  su FAT32): la ricostruiamo e ne leggiamo moduli/firmware con `debugfs`,
  senza bisogno di root o loop-mount.
- **Il firmware WiFi/Bluetooth (Broadcom BCM4356A3) è già incluso
  genericamente** da Switchroot stesso (`brcmfmac4356A3-pcie.bin`,
  `BCM4356A3.hcd`, `nvram.txt`): **non serve estrarlo dalla tua console**,
  a differenza di quanto capita con altri metodi di porting. Lo script
  `files/extract-console-firmware.sh` resta come fallback opzionale nel
  caso il firmware generico dia problemi sul tuo specifico esemplare.
- **GPU: stack proprietario NVIDIA Tegra**, non mesa/nouveau open source.
  Stesso stack binario usato dai Jetson NVIDIA (kernel driver `nvgpu` +
  librerie `libEGL_nvidia`/`libGLES*_nvidia`/`libnvrm*` del 2019). Vedi
  [GPU: cosa è stato portato](#gpu-cosa-è-stato-portato-e-cosa-è-a-rischio).

## Prerequisiti

- Questo host: Arch Linux x86_64 con `arch-chroot`, `bsdtar`, `parted`,
  `mkfs.ext4`/`mkfs.vfat`, `p7zip`, `qemu-user-static` (+ `qemu-user-static-binfmt`),
  `debugfs` (pacchetto `e2fsprogs`). In alternativa puoi usare la
  [build automatica via GitHub Actions](#build-automatica-via-github-actions),
  che gira in un container Arch senza bisogno di questo setup.
- Una Switch già avviabile in Hekate/CFW (nel tuo caso: modchip hardware
  installato — il modo in cui inietti il payload Hekate non cambia nulla
  di quanto segue).
- Una SD card con almeno ~16 GB liberi.
- Connessione internet sull'host di build (i download superano i 2,5 GB
  complessivi: ~600 MB rootfs Arch + ~2,3 GB archivio kernel Switchroot).

## 1. Trova l'URL del pacchetto kernel Switchroot

```bash
export SWITCHROOT_KERNEL_PKG_URL="https://download.switchroot.org/ubuntu-noble/theofficialgman-kubuntu-noble-5.1.2-2026-05-13.7z"
```

Per controllare se esiste una release più recente:
<https://download.switchroot.org/ubuntu-noble/> (o `ubuntu-jammy`,
`fedora-42`: qualunque distro va bene, ci serve solo il bootstack).

## 2. Esegui la build

```bash
cd ~/archswitch
./scripts/build.sh
```

Chiede conferma esplicita prima dei due download pesanti. Puoi anche
eseguire solo alcuni step (utile dopo aver corretto qualcosa):

```bash
./scripts/build.sh 05 06 08 07
```

Ordine reale degli step: `00` tool host, `01` rootfs Arch, `02` kernel/GPU
Switchroot, `03` bootstrap chroot, `04` userspace (Plasma), `05` kernel,
`06` config Switch (fstab, joycond), `08` stack GPU, `07` impacchettamento
finale (va per ultimo: include tutto quello installato negli step precedenti).

Per un'immagine con sola console, esegui `ARCHSWITCH_PROFILE=minimal ./scripts/build.sh`.
Il profilo installa `base`, sudo e NetworkManager, oltre ai moduli kernel e
al firmware Switchroot. Salta Plasma, SDDM, la compilazione di joycond e lo
stack NVIDIA userspace. Per preparare la scheda SD usa `build/output-minimal/`.
I log sono in `build/logs-minimal/`. Specifica lo stesso profilo anche quando
riesegui singoli step.

Output in `build/output/` (desktop):

```
output/
├── rootfs.tar.gz              # contenuto della partizione ext4 di root
├── boot/
│   ├── bootloader/ini/archarm.ini
│   └── switchroot/archarm/
│       ├── bl31.bin  bl33.bin  boot.scr
│       ├── initramfs  nx-plat.dtimg  uImage
└── docs/extract-console-firmware.sh
```

## Build automatica via GitHub Actions

Se non hai (o non vuoi usare) una macchina Arch Linux, il workflow
[`.github/workflows/build.yml`](.github/workflows/build.yml) esegue
l'intera pipeline dentro un container Arch Linux privilegiato ospitato su
un runner `ubuntu-latest` di GitHub — non serve alcun host Arch, il
container fornisce `pacman`/`arch-chroot`/`debugfs` da solo.

Per lanciarla:

1. Vai alla tab **Actions** del repository (dopo averlo forkato/pushato su
   GitHub tuo).
2. Seleziona il workflow **"Build Arch Linux ARM image for Nintendo Switch"**.
3. Clicca **"Run workflow"**, eventualmente aggiornando l'URL
   dell'archivio Switchroot se ne esiste una release più recente su
   <https://download.switchroot.org/>.
4. Al termine, scarica gli artifact **`archswitch-output`**
   (`rootfs.tar.gz` + cartella `boot/`) dalla pagina dell'esecuzione — sono
   esattamente gli stessi file prodotti da una build locale, prosegui da
   [3. Prepara la SD card](#3-prepara-la-sd-card).

**Da sapere prima di lanciarla:**

- È **solo manuale** (`workflow_dispatch`): non parte da sola sui push,
  perché scarica diversi GB e può richiedere anche alcune ore.
- L'installazione dei pacchetti (KDE Plasma, `egl-wayland`, ecc.) avviene
  sotto emulazione `qemu-user-static`, molto più lenta di un'installazione
  nativa: **la build può richiedere ore**, non minuti. Su repository
  pubblici GitHub fornisce runner Linux gratuiti con limiti di minuti
  generosi ma non infiniti: verifica il tuo piano/utilizzo se la build
  fallisce per timeout o quota esaurita.
- Non serve `binfmt_misc`/`docker/setup-qemu-action`: ogni invocazione di
  `arch-chroot` negli script specifica esplicitamente l'interprete
  `qemu-aarch64-static` come primo argomento, quindi l'intero albero di
  processi emulato funziona anche senza registrazione a livello kernel.
- Il workflow carica anche i log (`build/logs/`) come artifact separato,
  utile per fare debug se uno step fallisce a metà.

## 3. Prepara la SD card

Schema partizioni Switchroot:

| Partizione | Filesystem | Label      | Contenuto |
|-----------|------------|------------|-----------|
| p1        | FAT32      | `hos_data` | File Hekate/CFW esistenti + `bootloader/`, `switchroot/` |
| p2        | ext4       | `SWR-ARCH` | Rootfs Arch Linux ARM |

Se la SD è già impostata per altre distro L4T, basta aggiungere una nuova
partizione ext4 per Arch e il file ini, senza toccare le altre.

```bash
# ATTENZIONE: sostituisci /dev/sdX con il device reale della SD. Verifica
# SEMPRE con `lsblk` prima di scrivere.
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

## 4. Primo avvio

1. Hekate → menu distro L4T → "Arch Linux ARM".
2. Login: `alarm`/`alarm` oppure `root`/`root`. **Cambia subito le
   password** (`passwd`).
3. Verifica:
   ```bash
   uname -a   # deve mostrare 4.9.140-l4t
   dmesg | grep -iE 'brcm|joycon|tegra|nvgpu'
   systemctl status NetworkManager sddm joycond
   ```

## GPU: cosa è stato portato e cosa è a rischio

Su richiesta esplicita, oltre al kernel driver `nvgpu` (già nei moduli
installati da `05`), lo step `08` porta anche lo stack userspace
proprietario NVIDIA Tegra estratto dall'immagine Ubuntu (pacchetti
`nvidia-l4t-core`/`3d-core`/`x11`/`wayland`):

- Librerie in `/usr/lib/tegra` e `/usr/lib/tegra-egl`, registrate nel
  linker dinamico via `/etc/ld.so.conf.d/nvidia-tegra.conf`.
- Vendor EGL/GLES via **glvnd** (`/usr/share/glvnd/egl_vendor.d/10_nvidia.json`)
  e ICD Vulkan (`/etc/vulkan/icd.d/nvidia_icd.json`): meccanismo standard,
  gli stessi file usati da Ubuntu, copiati as-is (i percorsi delle librerie
  al loro interno sono nomi relativi, non hardcoded a percorsi Debian).
  Vedi [Il "come" tecnico](#il-come-tecnico-per-chi-vuole-debuggare).
- Moduli Xorg (`nvidia_drv.so`, `libglxserver_nvidia.so`) come fallback
  per una sessione X11.
- Pacchetto Arch ufficiale `egl-wayland` per il protocollo di glue
  Wayland/EGLStream, al posto del binario Ubuntu originale (più recente,
  meglio integrato con lo stack Wayland corrente di Arch).

**Non verificato**: questo stack NVIDIA Tegra risale al 2019 ed è basato
su **EGLStream**, non su GBM (a differenza delle GPU NVIDIA desktop
moderne). Se la versione di KWin pacchettizzata oggi da Arch non ha (più)
il backend EGLStream attivo, la sessione Wayland di Plasma potrebbe non
accelerare o non partire proprio. Non ho hardware su cui verificarlo.

**Se la sessione grafica non parte**: da una TTY (Ctrl+Alt+F2 o simile,
oppure SSH):
```bash
# Rollback rapido a software rendering (llvmpipe):
sudo rm /etc/ld.so.conf.d/nvidia-tegra.conf
sudo rm /usr/share/glvnd/egl_vendor.d/10_nvidia.json
sudo ldconfig
sudo systemctl restart sddm
```
oppure, per un test rapido senza disinstallare nulla:
```bash
LIBGL_ALWAYS_SOFTWARE=1 startplasma-wayland
```
In alternativa prova una sessione X11 da SDDM (i moduli Xorg NVIDIA sono
comunque installati).

### Il "come" tecnico (per chi vuole debuggare)

- `libEGL_nvidia.so.0` e affini sono in `/usr/lib/tegra-egl`; le loro
  dipendenze (`libnvrm.so`, `libnvdc.so`, `libnvgbm.so`, ecc.) in
  `/usr/lib/tegra`. Entrambe le directory devono comparire in
  `ldconfig -p`; verificalo con `ldconfig -p | grep nvidia` dopo il boot.
- Due file presenti nel manifest dpkg originale ma assenti nell'immagine
  reale (`libdrm_nvdc.so` e una copia di `libdrm.so.2` sotto `tegra/`) non
  sono stati portati: probabilmente rimossi a monte per evitare conflitti
  con `libdrm2` di sistema. Se emergono problemi di rendering DRM/KMS,
  è il primo posto da controllare.

## Limiti noti

- **Audio/USB/risparmio energetico**: stato variabile secondo la versione
  del kernel Switchroot riusato (4.9.140-l4t): verificalo tu stesso.
- **joycond**: la build via AUR dentro l'emulazione qemu può fallire o
  essere lenta; lo script segnala l'errore senza bloccare il resto della
  build. Reinstallabile dalla console con `yay -S joycond`.
- **GPU**: vedi sezione dedicata sopra.
- **Build via GitHub Actions**: sperimentale, molto più lenta di una build
  locale a causa dell'emulazione; usala se non hai un host Arch a
  disposizione, non come metodo primario se puoi evitarlo.

## Se qualcosa non parte

Non potendo testare io stesso sull'hardware, se qualcosa non si avvia:
salva una foto dello schermo/eventuale log seriale e riportami l'errore
esatto — da lì correggiamo lo script responsabile invece di rifare la
build alla cieca.

### Blocco dopo la schermata `booting...`

Il rootfs include `/etc/switchroot_version.conf` dalla stessa release dei
file di avvio. Per aggiornare una build precedente, riesegui gli step `02 07`
con l'URL originale e installa insieme il rootfs e i file di avvio risultanti.

Il kernel Switchroot `4.9.140-l4t` è sotto il minimo supportato da
[systemd 258](https://github.com/systemd/systemd/blob/v258/README).
Controlla la versione installata in `build/logs/04_chroot_setup.log`.
Per leggere il journal dalla scheda SD montata su un altro computer, consulta
[le istruzioni di diagnostica](README.md#if-something-doesnt-boot).
