#!/usr/bin/env bash
# QUESTO SCRIPT NON VIENE ESEGUITO AUTOMATICAMENTE DALLA BUILD.
#
# FALLBACK OPZIONALE: 05_install_kernel.sh installa già un firmware/nvram
# Broadcom BCM4356A3 generico fornito da Switchroot stesso (verificato
# nell'immagine reale: brcmfmac4356A3-pcie.bin, BCM4356A3.hcd, nvram.txt),
# quindi normalmente NON serve seguire questa procedura per avere
# WiFi/Bluetooth funzionanti. Usala solo se quel firmware generico dà
# problemi sul tuo specifico esemplare di console: in tal caso il
# firmware/calibrazione va estratto dalla TUA Switch (dati NVRAM legati
# all'hardware specifico), non scaricato da terzi o redistribuito: per
# questo qui non viene implementata una logica di parsing "a scatola
# chiusa" dei tuoi dump NAND, che rischierebbe di essere sbagliata senza
# una verifica su hardware reale.
#
# Procedura corretta, da seguire manualmente (guida aggiornata):
#   https://wiki.switchroot.org/wiki/linux
#   (sezioni WiFi/Bluetooth firmware delle guide di installazione L4T
#   Ubuntu/Fedora più recenti: usano un dump della tua Horizon OS via
#   Hekate per estrarre i file firmware/nvram Broadcom)
#
# Una volta ottenuti i file (tipicamente qualcosa come):
#   bcm4356a2.hcd
#   nvram_4356a2_pcie.txt / .cal
#
# vanno copiati a mano, dopo il primo boot di Arch sulla console, in:
#   /usr/lib/firmware/brcm/   (sul rootfs Arch, non su questo host di build)
#
# Questo file esiste solo come promemoria/puntatore nella cartella files/
# del progetto: leggi il README principale prima di procedere.

echo "Questo script è solo documentazione. Segui la guida:" >&2
echo "  https://wiki.switchroot.org/wiki/linux" >&2
exit 1
