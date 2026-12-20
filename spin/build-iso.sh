#!/bin/bash
# Rebuild the GoboRefined ISO (unofficial spin of GoboLinux 017.01), as root on a 017.01 system.
#
# Normally run by build/build.sh (see BUILDING.md), which prepares everything below and sets
# the variables. Every project file is taken from the repository checkout REPO; nothing is
# fetched from the network or from a lab file server.
#
# Variables (defaults in brackets):
#   REPO           the repository checkout                         [the folder above spin/]
#   B              work folder for this image build                [/Data/Build]
#   R              the stock live image tree to add to: an overlay over (or an unpacked copy of)
#                  the stock gobolinux-live.squashfs; it is changed in place   [$B/rootfs]
#   PROGRAMS_FROM  root of the tree holding the built /Programs/<Name> (build/build.sh: its
#                  build root)                                     [empty = this system's /]
#   PROGRAMS2_FROM the same for the programs of build/build.sh's stage-2 build root (0.10.4: the
#                  graphics stack, EXTRA2 below; build.sh: the stage-2 root's upper folder,
#                  where Current names the version built)          [$PROGRAMS_FROM]
#   ISO           the stock GoboLinux-017.01 ISO (file or device) [/dev/sr0]
#   XORRISO        GNU xorriso binary                              [$B/xorriso-inst/bin/xorriso]
#   SIGNING_KEY    private key for the .update file, a copy in memory (/dev/shm); DELETED when
#                  this script ends                                [/dev/shm/gobo-update-signing.pem]
#   PUBKEY         its public key, embedded in the image           [$REPO/spin/ab/update-signing.pub.pem]
#   VERSION        [0.10]
# Programs expected under $PROGRAMS_FROM/Programs: the EXTRA and MODULES lists below, built
# with spin/build-programs.sh.
#
# Writes $B/GoboRefined-$VERSION.iso and GoboRefined-$VERSION.update (the pristine system as a
# signed squashfs, for gobo-update). Needs about 13 GB free in $B.
set -e
B=${B:-/Data/Build}
R=${R:-$B/rootfs}
REPO=${REPO:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}
PROGRAMS_FROM=${PROGRAMS_FROM:-}
PROGRAMS2_FROM=${PROGRAMS2_FROM:-$PROGRAMS_FROM}
ISO=${ISO:-/dev/sr0}
XORRISO=${XORRISO:-$B/xorriso-inst/bin/xorriso}
VERSION=${VERSION:-0.13.12}
SIGNING_KEY=${SIGNING_KEY:-/dev/shm/gobo-update-signing.pem}
PUBKEY=${PUBKEY:-$REPO/spin/ab/update-signing.pub.pem}
# GoboRefined = the spin's name (unofficial, based on GoboLinux 017.01). The volume label below must
# stay GOBOLINUX_LIVE_INSTALLER: the live boot looks for the medium by it.
OUT=$B/GoboRefined-$VERSION.iso
UPDATE=$B/GoboRefined-$VERSION.update
cd $B
[[ "$VERSION" =~ ^[0-9A-Za-z.-]+$ ]] || { echo "bad VERSION"; exit 1; }
[ -s "$SIGNING_KEY" ] || { echo "no signing key at $SIGNING_KEY (see the header of this script)"; exit 1; }
trap 'rm -f "$SIGNING_KEY"' EXIT

[ -f "$REPO/spin/build-iso.sh" ] && [ -f "$REPO/installer/gobo-install" ] || { echo "REPO=$REPO is not a GoboRefined checkout"; exit 1; }
[ -d "$R/Programs/LiveCD" ] || { echo "$R is not the stock live image tree"; exit 1; }
[ -x "$XORRISO" ] || { echo "no xorriso at $XORRISO"; exit 1; }
[ -s "$PUBKEY" ] || { echo "no public key at $PUBKEY"; exit 1; }

echo "== taking installer, look and spin files from the checkout $REPO"
rm -rf gobo11 ab firmware settings browser lanes android
cp "$REPO/installer/gobo-install" gobo-install
cp "$REPO/spin/welcome.src" welcome.src
cp "$REPO/spin/gobo-command-not-found" gobo-command-not-found
cp "$REPO/spin/kernel-eol" kernel-eol
# software-install.txt rides on the ISO for users; fall back if the checkout omitted the md
if [ -f "$REPO/docs/software-install.md" ]
then cp "$REPO/docs/software-install.md" software-install.txt
else printf '%s\n' "See https://github.com/landlubber2/GoboRefined and BUILDING.md." > software-install.txt
fi
cp -r "$REPO/look/gobo11" gobo11
cp -r "$REPO/spin/ab" ab
# 0.8.2: firmware/ (regulatory.db) and settings/ (Settings app)
cp -r "$REPO/spin/firmware" firmware
cp -r "$REPO/spin/settings" settings
cp -r "$REPO/spin/browser" browser
cp -r "$REPO/spin/lanes" lanes
cp -r "$REPO/spin/android" android   # 0.13.1: the Android pieces (make-kit.sh --system and the wrappers below)
rm -rf android/__pycache__
bash -n gobo-install
bash -n browser/gobo-browser-update && bash -n lanes/gobo-lane && python3 -m py_compile browser/gobo-pgp-verify settings/gobo-drop-server && rm -rf browser/__pycache__ settings/__pycache__
bash -n settings/gobo-input-apply && bash -n settings/gobo-app-check && bash -n settings/gobo-devices-scan && sh -n settings/gobo-devices && bash -n settings/gobo-settings-helper && bash -n settings/gobo-report && sh -n settings/gobo-settings && sh -n settings/gobo-askpass && sh -n settings/gobo-bt-agent && sh -n settings/gobo-sound-profile && sh -n settings/gobo-menu-editor && sh -n settings/gobo-appimage-install && sh -n settings/gobo-boost-run && sh -n settings/gobo-gpu-env && sh -n settings/gobo-install-app && bash -n settings/gobo-archive && sh -n settings/gobo-archive-gui && sh -n settings/gobo-lxdm-splash && sh -n settings/gobo-render-splashes && sh -n settings/gobo-drop && sh -n settings/gobo-autostart-run && bash -n settings/gobo-net && bash -n settings/gobo-net-enterprise && sh -n settings/gobo-portal-signin   # 0.12.0: + network
for f in settings/*.lua settings/pages/*.lua settings/gobo-portal-settings gobo11/awesome/spin/network.lua gobo11/awesome/spin/gobonet_menu.lua; do luac -p $f; done   # 0.12.0: + the taskbar's network files
sh -n ab/gobo-system-disk && bash -n ab/gobo-update && bash -n ab/gobo-update-check && bash -n ab/gobo-make-system && bash -n ab/gobo-power-button && bash -n ab/gobo-sleep && bash -n ab/dracut/90goboab/module-setup.sh
bash -n ab/gobo-firewall && sh -n gobo11/apply.sh   # 0.9.1
for f in ab/dracut/90goboab/goboab-*.sh; do sh -n $f; done
sh -n ab/mount.ntfs   # 0.10.2
# boot menu template (0.8): numbered first line, no shell-escaped "\$" left in it
head -n 1 ab/grub.cfg.in | grep -q '^# gobo-grub-template [0-9]' && ! grep -qF '\$' ab/grub.cfg.in &&
   grep -qx 'set gobo_layout=btrfs' ab/grub.cfg.in ||
   { echo "ab/grub.cfg.in is not a valid boot menu template"; exit 1; }
openssl pkey -in "$SIGNING_KEY" -pubout 2>/dev/null | cmp -s - "$PUBKEY" ||
   { echo "the signing key does not belong to $PUBKEY"; exit 1; }
grep -q "PRIVATE KEY" "$PUBKEY" && { echo "$PUBKEY holds a private key"; exit 1; }

echo "== adding programs to the live image"
EXTRA="XRandR-Tool Inter JetBrains-Mono Papirus-Icon-Theme Menu-Cache LibFM PCManFM PaVuControl LxRandr LXDM
       Udevil USB-ModeSwitch OnlyOffice CopyQ GoboFiles L3afpad Linux-Firmware SOF-Firmware SBC
       Intel-Microcode Firefox Btrfs-Progs Rsync LibVA LibVA-Utils"   # 0.8.5: + SBC (Bluetooth audio codec); 0.9.1: + Intel-Microcode, Firefox ESR (replaces the stock 136.0); 0.10: + Btrfs-Progs, Rsync (btrfs layout); 0.10.3: + LibVA 2.24.1 (replaces the stock 2.7.0), LibVA-Utils (vainfo); 0.10.10: Dnsmasq moved to EXTRA2 (2.93)
# kernel modules are not linked by SymlinkProgram (/System/Index/lib/modules is a link into Linux)
MODULES="RTL8852AU"
# 0.9.1: the kernel is built by the step "linux" (spin/build-programs.sh); its version is the one
# line of spin/kernel-version (stock image: 6.12.16)
KVER=$(head -n 1 "$REPO/spin/kernel-version")
[[ "$KVER" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "bad spin/kernel-version"; exit 1; }
KREL=$KVER-Gobo
for prog in $EXTRA $MODULES
do
   [ -d "$PROGRAMS_FROM/Programs/$prog" ] || { echo "program $prog not built (no $PROGRAMS_FROM/Programs/$prog)"; exit 1; }
   rm -rf $R/Programs/$prog && cp -a "$PROGRAMS_FROM/Programs/$prog" $R/Programs/
done
# 0.10.4: the graphics stack, built in the stage-2 build root (C library 2.38, as the image): Mesa 26.3.1
# (replaces 19.3.3), LibDRM 2.4.134 (replaces 2.4.100), LibGLVnd 1.7.0 (replaces 1.2.0), the Vulkan
# loader and vulkaninfo, glxinfo/eglinfo/glxgears. One /Programs/<Name>/<Version> folder each, the version
# that Current names there. (Overlay attributes of the build root's upper folder are not copied.)
# 0.10.7: + CryptSetup 2.8.8 (replaces 2.3.0: BitLocker volumes with a clear key)
# 0.10.9 (P5a): + security & network core (OpenSSL 3.5 LTS + 1.1.1w compat, Sudo, Curl, OpenSSH,
# WPA_Supplicant, GnuTLS/Nettle/LibTasn1, Wget, Git, ZLib, Expat, LibWebP, FreeType)
# 0.10.10 (P5b): + BlueZ 5.88, Dnsmasq 2.93, DBus 1.16.4, GLib/ATK/HarfBuzz/GDK-Pixbuf/GTK+ 3,
# LibPNG, LibJPEG-Turbo, TIFF 4.7.2 (+ 4.1.0 compat), LibXML2 2.13.9, SQLite, LibArchive, P11-Kit, PCRE2
# 0.10.12 (P5c): + XorgProto, LibXcvt, Pixman, Xorg-Server 21.1, XF86 input/video ABI drivers, Python 3.13 runtime
# 0.11.4: + Wayland client libs, GSettings-Desktop-Schemas, minimal GVfs (FTP/FTPS/SFTP), Stage-2 LibFM (Wi-Fi File Drop sidebar)
# 0.11.6: + Stage-2 PCManFM (merged GtkHeaderBar menubar + flat GoboRefined _ [] x buttons)
# 0.11.8: + the sound stack: ALSA-Lib, ALSA-UCM-Conf, ALSA-Utils 1.2.16, PulseAudio 17.0 (replace 1.2.2/1.2.1 and 13.0)
# 0.13.3: + Liberation fonts, GmmLib + Intel-Media-Driver (VA-API iHD), Duktape + Elogind + Polkit + Polkit-Gnome (new programs)
EXTRA2="LibDRM LibGLVnd Mesa Vulkan-Loader Vulkan-Tools Mesa-Demos CryptSetup ZLib Expat LibWebP FreeType OpenSSL-Compat OpenSSL Sudo Curl OpenSSH WPA_Supplicant Nettle LibTasn1 GnuTLS Wget Git Dnsmasq LibPNG LibJPEG-Turbo TIFF LibXML2 SQLite LibArchive P11-Kit PCRE2 DBus GLib ATK HarfBuzz GDK-Pixbuf GTK+ Bluez XorgProto LibXcvt Pixman Xorg-Server XF86-Input-Evdev XF86-Input-Synaptics XF86-Video-Fbdev XF86-Video-Vesa Python Wayland GSettings-Desktop-Schemas GVfs LibFM PCManFM ALSA-Lib ALSA-UCM-Conf ALSA-Utils PulseAudio Unbound
       Liberation-Fonts GmmLib Intel-Media-Driver Duktape Elogind Polkit Polkit-Gnome"
for prog in $EXTRA2
do
   v=$(readlink "$PROGRAMS2_FROM/Programs/$prog/Current" 2> /dev/null || true)
   [[ "$v" =~ ^[0-9][0-9A-Za-z.-]*$ ]] && [ -d "$PROGRAMS2_FROM/Programs/$prog/$v" ] ||
      { echo "stage-2 program $prog not built (no $PROGRAMS2_FROM/Programs/$prog/Current)"; exit 1; }
   mkdir -p $R/Programs/$prog
   rm -rf "$R/Programs/$prog/$v"
   cp -dR --preserve=mode,ownership,timestamps,links "$PROGRAMS2_FROM/Programs/$prog/$v" $R/Programs/$prog/
   ln -sfn "$v" $R/Programs/$prog/Current
   echo "stage 2: $prog $v"
done
# 0.8.4: these two replace stock programs of the same name; the build root still has the stock
# version next to the new one (20250309-GIT, 1.4.2): keep only the new version (Current)
# (0.9.1: the same for Firefox: ESR instead of the stock 136.0_bin; 0.10.3: LibVA 2.24.1 instead of 2.7.0)
# (0.10.4: the same for Mesa, LibDRM, LibGLVnd: the stage-2 versions above instead of 017.01's)
# (0.10.7: CryptSetup 2.8.8 instead of 2.3.0; 0.10.9 P5a stock versions are dropped below AFTER
# glibc-switch.sh so stock OpenSSL 1.1.1d remains linked for glibc-switch.sh's openssl passwd check)
for prog in Linux-Firmware SOF-Firmware Firefox LibVA Mesa LibDRM LibGLVnd CryptSetup
do
   cur=$(readlink $R/Programs/$prog/Current)
   [ -n "$cur" ] && [ -d "$R/Programs/$prog/$cur" ] || { echo "$prog: no Current version"; exit 1; }
   for d in $R/Programs/$prog/*/
   do
      d=${d%/}
      case "$(basename "$d")" in "$cur"|Settings|Current) ;; *) echo "dropping stock $prog $(basename "$d")"; rm -rf "$d" ;; esac
   done
done
# 0.9.1: the new kernel replaces the stock one: program, Current, the module link in the index
# (/System/Index/lib/modules points at a version, not at Current), kernel and System.map in
# /System/Kernel/Boot (copies of the program's Unmanaged files, as SymlinkProgram makes them).
KSRC="$PROGRAMS_FROM/Programs/Linux/$KVER"
[ "$(cat "$KSRC/Resources/GoboRefinedKernel" 2>/dev/null)" = "$KREL" ] || { echo "kernel $KREL not built (step linux; no $KSRC)"; exit 1; }
OLDKV=$(readlink $R/Programs/Linux/Current)
[[ "$OLDKV" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo "unexpected /Programs/Linux/Current: $OLDKV"; exit 1; }
if [ "$OLDKV" != "$KVER" ]
then
   echo "== kernel: $OLDKV -> $KVER"
   rm -rf $R/Programs/Linux/$KVER && cp -a "$KSRC" $R/Programs/Linux/
   rm -rf $R/Programs/Linux/$OLDKV
   ln -sfn $KVER $R/Programs/Linux/Current
   [ -L $R/System/Index/lib/modules ] || { echo "/System/Index/lib/modules is not a link"; exit 1; }
   ln -sfn /Programs/Linux/$KVER/lib/modules $R/System/Index/lib/modules
   if [ -L $R/System/Index/bin/WriteBoot64 ] && [ -e $R/Programs/Linux/$KVER/bin/WriteBoot64 ]
   then ln -sfn /Programs/Linux/$KVER/bin/WriteBoot64 $R/System/Index/bin/WriteBoot64
   fi
   rm -f $R/System/Kernel/Boot/kernel* $R/System/Kernel/Boot/System.map* $R/System/Kernel/Boot/initramfs*
   cp -a $R/Programs/Linux/$KVER/Resources/Unmanaged/System/Kernel/Boot/. $R/System/Kernel/Boot/
fi
[ -f $R/System/Kernel/Boot/kernel-$KREL ] && [ "$(readlink $R/System/Kernel/Boot/kernel)" = "kernel-$KREL" ] ||
   { echo "kernel $KREL is not in /System/Kernel/Boot"; exit 1; }
# 0.11.8: PulseAudio 17.0 (stage 2, EXTRA2 above) replaces 13.0 and 0.8.5's Bluetooth modules for it (the
# pulseaudio-bluetooth step is still built in stage 1, so stage 2 stays cached, but no longer used). Its own
# configuration becomes the Settings (stock 13.0's default.pa, daemon.conf ... go): 17.0's default.pa loads
# the Bluetooth modules itself. ProfileInstall copies Resources/Defaults/Settings, which is the same.
PAV=$(readlink $R/Programs/PulseAudio/Current)
[ "$PAV" = 17.0 ] && [ -f $R/Programs/PulseAudio/17.0/Resources/Defaults/Settings/pulse/default.pa ] ||
   { echo "PulseAudio 17.0 is not the Current version (-> $PAV) or has no default configuration"; exit 1; }
rm -rf $R/Programs/PulseAudio/Settings
cp -a $R/Programs/PulseAudio/17.0/Resources/Defaults/Settings $R/Programs/PulseAudio/Settings
grep -q '^load-module module-bluetooth-discover' $R/Programs/PulseAudio/Settings/pulse/default.pa ||
   { echo "PulseAudio 17.0's default.pa does not load the Bluetooth modules"; exit 1; }
# 0.13.3: the settings of the new stage-2 programs (EXTRA2 copies only the version folder): Elogind's logind.conf /
# sleep.conf (power handling off), Polkit's rules.d and PAM file
for prog in Elogind Polkit
do
   d=$R/Programs/$prog/$(readlink $R/Programs/$prog/Current)/Resources/Defaults/Settings
   [ -d "$d" ] || { echo "$prog has no default settings ($d)"; exit 1; }
   rm -rf $R/Programs/$prog/Settings && cp -a "$d" $R/Programs/$prog/Settings
done
grep -qx 'HandlePowerKey=ignore' $R/Programs/Elogind/Settings/elogind/logind.conf &&
   grep -qx 'HandleLidSwitch=ignore' $R/Programs/Elogind/Settings/elogind/logind.conf ||
   { echo "elogind's logind.conf does not leave the power key and the lid alone"; exit 1; }
# Login screen theme files (title image "GoboRefined", wallpaper, CSS) from spin/lxdm in the
# checkout, so a theme change does not depend on the copy built into /Programs/LXDM.
install -m 644 "$REPO"/spin/lxdm/Gobo11/* $R/Programs/LXDM/0.5.3/share/lxdm/themes/Gobo11/
# 0.13.1 stage 4c: LXDM's PostLogout from the checkout as well (it now also stops Android with the session that
# started it), so the change does not need the LXDM program step built again
[ -d $R/Programs/LXDM/Settings/lxdm ] || { echo "no LXDM settings folder in the image"; exit 1; }
install -m 755 "$REPO"/spin/lxdm/PostLogout $R/Programs/LXDM/Settings/lxdm/PostLogout
# 0.13.3: LXDM's PAM file from the checkout too (+ pam_elogind: the session is registered with elogind)
for f in $R/Programs/LXDM/Settings/pam.d/lxdm $R/Programs/LXDM/0.5.3/Resources/Defaults/Settings/pam.d/lxdm
do if [ -d "$(dirname $f)" ]; then install -m 644 "$REPO"/spin/lxdm/pam.d-lxdm $f; fi
done
grep -q 'pam_elogind' $R/Programs/LXDM/Settings/pam.d/lxdm || { echo "LXDM's PAM file has no pam_elogind"; exit 1; }
# 0.10.5: the login screen starts no accessibility (AT-SPI) bus. LXDM runs its GTK greeter as root;
# GTK's accessibility bridge started a root session bus (D-Bus autolaunch) and a root
# at-spi-bus-launcher, which left AT_SPI_BUS on the X root window. The session reuses that X server,
# so every org.a11y.Bus call of the user's programs waited 25 s for it (Electron apps' first window).
# The greeter binary (lxdm.conf "greeter=", also in copies changed by Settings) becomes a wrapper.
G=$R/Programs/LXDM/0.5.3/lib/lxdm-greeter-gtk
[ -f $G ] || { echo "no LXDM greeter at $G"; exit 1; }
if ! [ -f $G.bin ]
then
   head -c 4 $G | grep -q 'ELF' || { echo "LXDM greeter is not a program: $G"; exit 1; }
   mv $G $G.bin
fi
printf '%s\n' '#!/bin/sh' \
   '# GoboRefined 0.10.5: no accessibility bus at the login screen (see spin/build-iso.sh)' \
   '# GoboRefined 0.11.3: rotate Minecraft-style login banner splash before greeter loads login.png' \
   '/System/Index/bin/gobo-lxdm-splash >/dev/null 2>&1 || true' \
   'export NO_AT_BRIDGE=1 GTK_A11Y=none' \
   'exec /Programs/LXDM/0.5.3/lib/lxdm-greeter-gtk.bin "$@"' > $G
chmod 755 $G
P=$R/Programs/GoboSpin
rm -rf $P && mkdir -p $P/1.0/bin $P/1.0/share $P/1.0/Resources
install -m 755 gobo-install $P/1.0/bin/gobo-install
install -m 755 gobo-command-not-found $P/1.0/bin/gobo-command-not-found
# 0.8 A/B system: update tool, system tree builder (used by gobo-install and below), the
# initramfs module, the update signing key (public), the cache list, the udev rule that keeps
# the GOBO_* partitions away from devmon/udevil.
install -m 755 ab/gobo-update ab/gobo-update-check $P/1.0/bin/
install -m 755 ab/gobo-make-system $P/1.0/bin/gobo-make-system
install -m 755 ab/gobo-power-button ab/gobo-sleep $P/1.0/bin/   # 0.8.1: power button; 0.11.5: suspend-to-RAM (acpid rules: gobo-make-system)
# 0.8.1: Xorg input hot-plug (X -> gobo-xorg link: gobo-make-system)
install -m 755 ab/gobo-xorg $P/1.0/bin/gobo-xorg
# 0.8.2: "is this device on the system disk?" for the udev rule below and devmon (xinitrc)
install -m 755 ab/gobo-system-disk $P/1.0/bin/gobo-system-disk
mkdir -p $P/1.0/lib
gcc -O2 -Wall -shared -fPIC -o $P/1.0/lib/gobo-udev-dev.so ab/gobo-udev-dev.c -ldl
chmod 755 $P/1.0/lib/gobo-udev-dev.so
mkdir -p $P/1.0/share/gobo-update/dracut $P/1.0/lib/udev/rules.d
cp -r ab/dracut/90goboab $P/1.0/share/gobo-update/dracut/
chmod 755 $P/1.0/share/gobo-update/dracut/90goboab/*.sh
install -m 644 ab/generated-caches ab/grub.cfg.in kernel-eol $P/1.0/share/gobo-update/
# the public key updates for this image must be signed with (the project's, or the builder's own)
install -m 644 "$PUBKEY" $P/1.0/share/gobo-update/update-signing.pub.pem
install -m 644 ab/80-gobo-internal.rules ab/81-gobo-usb-writethrough.rules $P/1.0/lib/udev/rules.d/
# 0.8.3: Intel graphics on the modesetting driver, 0.8.4: also xe, amdgpu, radeon (gobo-make-system copies it into
# /System/Settings/X11/xorg.conf.d of every system tree; the live image gets it below)
mkdir -p $P/1.0/share/gobo-xorg $P/1.0/lib/modprobe.d $P/1.0/share/icons/hicolor/128x128/apps
install -m 644 ab/gobo-install.png $P/1.0/share/icons/hicolor/128x128/apps/gobo-install.png
install -m 644 ab/20-gobo-modesetting.conf ab/30-gobo-touchpad.conf $P/1.0/share/gobo-xorg/
install -m 644 ab/gobo-touchpad-smbus.conf $P/1.0/lib/modprobe.d/gobo-touchpad-smbus.conf
mkdir -p $R/System/Settings/X11/xorg.conf.d $R/System/Settings/modprobe.d
install -m 644 ab/20-gobo-modesetting.conf ab/30-gobo-touchpad.conf $R/System/Settings/X11/xorg.conf.d/
install -m 644 ab/gobo-touchpad-smbus.conf $R/System/Settings/modprobe.d/gobo-touchpad-smbus.conf
# 0.8.2: Wi-Fi regulatory database (wireless-regdb, ISC; spin/firmware/wireless-regdb/SOURCE):
# cfg80211 loads regulatory.db(.p7s) from /lib/firmware (= /System/Index/lib/firmware)
mkdir -p $P/1.0/lib/firmware
install -m 644 firmware/wireless-regdb/regulatory.db firmware/wireless-regdb/regulatory.db.p7s $P/1.0/lib/firmware/
# 0.8.2: Settings app (Lua + lgi + GTK 3), its root helper, askpass, system report
# 0.13.3: the desktop Trash icon's command (a drop on it trashes the files), from the checkout: the GoboFiles program
# step need not be built again
# (0.13.3 build: read from "$REPO"/spin/gobofiles: $B has no copy of that folder, and the former
# "sh -n ... && install" let the missing file pass silently)
sh -n "$REPO"/spin/gobofiles/gobo-trash-drop || { echo "gobo-trash-drop is missing or has a syntax error"; exit 1; }
install -m 755 "$REPO"/spin/gobofiles/gobo-trash-drop $P/1.0/bin/gobo-trash-drop
install -m 755 settings/gobo-settings settings/gobo-settings-helper settings/gobo-askpass settings/gobo-report settings/gobo-bt-agent settings/gobo-sound-profile settings/gobo-devices settings/gobo-devices-scan settings/gobo-app-check settings/gobo-pin-to-start settings/gobo-menu-editor settings/gobo-appimage-install settings/gobo-boost-run settings/gobo-gpu-env settings/gobo-install-app settings/gobo-archive settings/gobo-archive-gui settings/gobo-portal-settings settings/gobo-lxdm-splash settings/gobo-render-splashes settings/gobo-drop settings/gobo-drop-server settings/gobo-autostart-run settings/gobo-wm-moveresize settings/gobo-screenshot-keys settings/gobo-input-apply settings/gobo-net settings/gobo-net-enterprise settings/gobo-portal-signin $P/1.0/bin/   # 0.13.8: + gobo-input-apply (mouse & touchpad scroll/momentum/speed); 0.13.6: + gobo-screenshot-keys (XInput2 Print/Win+Shift+S during app menu grabs); 0.12.0: + gobo-net (sign-in check, Private DNS), eduroam form, sign-in window; 0.11.7: + gobo-wm-moveresize (Chrome/Electron frame move+resize); 0.9.6: + gobo-pin-to-start; 0.10.6: + start menu editor, AppImage install; 0.10.7: + boost mode, GPU session env; 0.10.8: + one installer, archives; 0.10.11: + XDG portal settings; 0.11.3: + LXDM rotating splashes; 0.11.4: + Wi-Fi File Drop; 0.11.6: + autostart runner
mkdir -p $P/1.0/share/dbus-1/services
install -m 644 settings/org.freedesktop.portal.Desktop.service $P/1.0/share/dbus-1/services/
# P3: Firefox ESR browser updater + RFC 4880 RSA OpenPGP verifier + pinned Mozilla release key
install -m 755 browser/gobo-browser-update browser/gobo-pgp-verify $P/1.0/bin/
mkdir -p $P/1.0/share/gobo-browser-update
install -m 644 browser/mozilla-release-key.asc $P/1.0/share/gobo-browser-update/mozilla-release-key.asc
# 0.11.2: Rolling app lanes (pluggable standard: Firefox ESR pre-installed + Google Chrome opt-in)
install -m 755 lanes/gobo-lane $P/1.0/bin/gobo-lane
mkdir -p $P/1.0/share/gobo-lanes/firefox-esr $P/1.0/share/gobo-lanes/google-chrome
install -m 644 lanes/firefox-esr/lane.conf $P/1.0/share/gobo-lanes/firefox-esr/lane.conf
install -m 644 lanes/google-chrome/lane.conf lanes/google-chrome/signing-key.asc $P/1.0/share/gobo-lanes/google-chrome/
mkdir -p $P/1.0/share/gobo-settings/pages $P/1.0/share/applications
install -m 644 settings/main.lua settings/common.lua settings/bt-agent.lua settings/pactl.lua settings/sound-profile.lua settings/menu-editor.lua settings/install-app.lua settings/app-detect.lua settings/archive.lua settings/asar-file.py settings/appimage-meta.lua settings/appimage-fixicons.lua settings/qrcode.lua settings/gobo-drop.lua $P/1.0/share/gobo-settings/   # 0.8.4: + Bluetooth pairing agent, 0.8.5: + sound card watcher; 0.10.8: install-app.lua (replaces appimage-install.lua), app-detect, archive, asar-file.py; 0.10.11: + qrcode.lua; 0.11.4: + gobo-drop.lua
install -m 644 settings/pages/*.lua $P/1.0/share/gobo-settings/pages/
install -m 644 settings/gobo-settings.desktop settings/gobo-drop.desktop $P/1.0/share/applications/
# 0.10.8: the double click on AppImages and archives ("Install or just run once?", "Extract?"); the
# defaults for those types are written into the system mimeapps.list by gobo-settings-helper
install -m 644 settings/gobo-install-app.desktop $P/1.0/share/applications/
# 0.9.2: Device Manager (detection library, what the project knows about some hardware, lookup URLs)
install -m 644 settings/devices.lua settings/known-drivers.tsv settings/device-lookup.conf $P/1.0/share/gobo-settings/
install -m 644 settings/gobo-devices.desktop $P/1.0/share/applications/
# 0.9.1: the default programs of a Simple account; the firewall (rules in one readable file) and
# the kernel security settings (both loaded by BootUp lines from gobo-make-system)
install -m 644 settings/simple-apps.default $P/1.0/share/gobo-settings/
install -m 755 ab/gobo-firewall $P/1.0/bin/gobo-firewall
# 0.13.1 stage 4b: Android (Waydroid in a container: on screen 8, or as a window on a chosen monitor;
# docs/android-plan.md). The pieces built in stage 2 (Cage + seatd, LXC, Waydroid with its gbinder/dbus/gi
# modules) as one root-owned tree in GoboSpin, made by android/make-kit.sh --system (the layout the test kits
# had); Android's data and images on the data partition (/Data/Variable/lib/waydroid, made at the first start,
# kept over A/B updates and rollbacks). Nothing starts at boot; gobo-android (user) runs gobo-android-helper
# (root, strict arguments) through sudo (sudoers below and in gobo-make-system).
for f in android/gobo-android android/gobo-android-helper android/gobo-cage-helper android/gobo-android-images \
         android/gobo-android-report android/gobo-android-fdroid android/make-kit.sh android/gobo-android-root
do bash -n $f
done
sh -n android/gobo-android-user && sh -n android/gobo-cage-run && sh -n android/gobo-android-ui && sh -n android/gobo-android-keep
python3 -m py_compile android/gobo-android-share android/gobo-apk-info && rm -rf android/__pycache__   # 0.13.2
bash android/make-kit.sh --system "$PROGRAMS2_FROM/Programs" "$P/1.0/share/gobo-android"
grep -qx 'VAR=/Data/Variable/lib/waydroid/var' $P/1.0/share/gobo-android/etc/layout &&
   [ -x $P/1.0/share/gobo-android/cage/bin/cage ] && [ -x $P/1.0/share/gobo-android/lxc/bin/lxc-start ] &&
   [ -f $P/1.0/share/gobo-android/waydroid/lib/waydroid/waydroid.py ] || { echo "android: the system copy is incomplete"; exit 1; }
grep -q '"container_wayland_runtime_dir"' $P/1.0/share/gobo-android/waydroid/lib/waydroid/tools/config/__init__.py ||
   { echo "android: Waydroid without the 4b patch (rebuild the waydroid step)"; exit 1; }
install -m 755 android/gobo-android-user $P/1.0/bin/gobo-android
install -m 755 android/gobo-android-root $P/1.0/bin/gobo-android-helper
mkdir -p $P/1.0/share/gobo-firewall $P/1.0/share/gobo-security
install -m 644 ab/firewall.rules $P/1.0/share/gobo-firewall/firewall.rules
install -m 644 ab/gobo-sysctl.conf $P/1.0/share/gobo-security/sysctl.conf
# 0.12.0: dhcpcd's hook for gobo-net (sign-in check, Private DNS, trusted networks), in the folder that
# dhcpcd-run-hooks reads (taken from that script, so a dhcpcd with another layout stops the build here)
RH=$(find $R/Programs/DHCPCD/ -name dhcpcd-run-hooks -type f | head -n 1)
[ -n "$RH" ] || { echo "dhcpcd-run-hooks not found"; exit 1; }
DHCPCD_HOOKS=$(grep -o '/[^ ]*/dhcpcd-hooks' "$RH" | head -n 1)
[ -n "$DHCPCD_HOOKS" ] || { echo "no hook folder named in $RH"; exit 1; }
hooks_real=$(chroot $R readlink -f "$DHCPCD_HOOKS")
[ -n "$hooks_real" ] && [ -d "$R$hooks_real" ] || { echo "dhcpcd hook folder $DHCPCD_HOOKS missing"; exit 1; }
ls "$R$hooks_real" | grep -q 'resolv' || { echo "$DHCPCD_HOOKS has no resolv.conf hook: not dhcpcd's hook folder"; exit 1; }
install -m 644 settings/90-gobo-net.dhcpcd "$R$hooks_real/90-gobo-net"
echo "dhcpcd hooks: $DHCPCD_HOOKS -> $hooks_real ($(ls "$R$hooks_real" | tr '\n' ' '))"
mkdir -p $P/1.0/share/doc
install -m 644 firmware/wireless-regdb/LICENSE $P/1.0/share/doc/wireless-regdb-LICENSE
install -m 644 software-install.txt $P/1.0/share/doc/software-install.txt
# 0.9.5: the offline GoboRefined manual (Settings > Manual) and the look's New > Word document template
mkdir -p $P/1.0/share/doc/goborefined-manual
install -m 644 "$REPO/spin/manual/index.html" $P/1.0/share/doc/goborefined-manual/index.html
[ -s "gobo11/templates/New document.docx" ] || { echo "missing look template New document.docx"; exit 1; }
cp -r gobo11 $P/1.0/share/gobo11
echo "GoboRefined (independent GoboLinux desktop): installer, A/B updates, settings and desktop look." > $P/1.0/Resources/Description
echo "$VERSION" > $P/1.0/share/spin-version
ln -sfn 1.0 $P/Current
# never a private key in the image
grep -rqs -e "PRIVATE KEY" $P && { echo "a private key ended up in GoboSpin"; exit 1; }
mount -t proc proc $R/proc
# 0.9.7: the C library 2.38 (build step glibc) becomes the image's (stock 2.30 kept, nothing linked
# to it); every chroot command below runs on 2.38. The switch and its checks are shared with the
# stage-2 build root of build/build.sh (build-environment jump): spin/glibc-switch.sh.
bash "$REPO/spin/glibc-switch.sh" "$R" "${PROGRAMS_FROM:-/}" "$B"
# 0.8.4: Linux-Firmware 20261019 and SOF-Firmware 2026.09.2 replaced the stock versions above
# (20250309-GIT, 1.4.2); drop the index links that still point at the old versions so
# SymlinkProgram links the new trees (and no dangling link is left behind)
# (list first, then delete: deleting while find walks an overlay makes it report vanished entries)
find $R/System/Index/lib/firmware \( -lname '/Programs/SOF-Firmware/*' -o -lname '/Programs/Linux-Firmware/*' \) -print0 > $B/old-firmware-links
xargs -0 -r rm -f < $B/old-firmware-links
find $R/System/Index/lib/firmware -mindepth 1 -depth -type d -empty -print0 | xargs -0 -r rmdir 2>/dev/null || true
# 0.9.1: the index links of the stock Firefox (bin/firefox, menu entry, icon) go before the new
# version is linked, as for the firmware above
for d in bin share/applications share/icons
do find $R/System/Index/$d -maxdepth 1 -lname '/Programs/Firefox/*' -print0
done > $B/old-firefox-links
xargs -0 -r rm -f < $B/old-firefox-links
# 0.10.3: the same for the stock LibVA 2.7.0 (libraries, headers, pkg-config files; its folder was dropped above)
find $R/System/Index -xdev -lname '/Programs/LibVA/2.7.0/*' -print0 > $B/old-libva-links
echo "index links into LibVA 2.7.0: $(tr -cd '\0' < $B/old-libva-links | wc -c)"
xargs -0 -r rm -f < $B/old-libva-links
# 0.10.4: the same for the stock graphics stack (Mesa 19.3.3, LibDRM 2.4.100, LibGLVnd 1.2.0; folders
# dropped above) and LLVM 9.0.1, which only Mesa 19.3.3 linked (libLLVM-9.so; there is no clang in it):
# dropped too, after checking that nothing else in the image names libLLVM.so or libLLVM-9.so (Rust 1.41
# carries its own libLLVM-9-rust-1.41.0-stable.so)
: > $B/old-graphics-links
# 0.10.7 + 0.10.9 (P5a) + 0.10.10 (P5b) + 0.10.12 (P5c): drop replaced stock versions (now that glibc-switch.sh has finished)
# and remove stale index links pointing at dropped stock versions before SymlinkProgram.
# Nettle 3.5.1 (.so.7/.so.5) and TIFF 4.1.0 (.so.5) are KEPT side-by-side for stock binaries.
for prog in ZLib Expat LibWebP FreeType OpenSSL Sudo Curl OpenSSH WPA_Supplicant LibTasn1 GnuTLS Wget Git LibPNG LibJPEG-Turbo LibXML2 SQLite LibArchive P11-Kit DBus GLib ATK HarfBuzz GDK-Pixbuf GTK+ Bluez XorgProto Pixman Xorg-Server XF86-Input-Evdev XF86-Input-Synaptics XF86-Video-Fbdev XF86-Video-Vesa Python PulseAudio ALSA-Lib ALSA-UCM-Conf ALSA-Utils
do
   cur=$(readlink $R/Programs/$prog/Current)
   [ -n "$cur" ] && [ -d "$R/Programs/$prog/$cur" ] || { echo "$prog: no Current version"; exit 1; }
   for d in $R/Programs/$prog/*/
   do
      d=${d%/}
      case "$(basename "$d")" in
         "$cur"|Settings|Current) ;;
         *)
            # Carry over GoboLinux Resources/{Defaults,Tasks,Environment} (used by ProfileInstall & StartTask)
            for res in Defaults Tasks Environment
            do
               if [ -e "$d/Resources/$res" ] && [ ! -e "$R/Programs/$prog/$cur/Resources/$res" ]
               then
                  echo "carrying over $prog $(basename "$d") Resources/$res -> $cur"
                  cp -a "$d/Resources/$res" "$R/Programs/$prog/$cur/Resources/"
               fi
            done
            # Carry over GObject-Introspection typelibs (ATK, GDK-Pixbuf, GTK+) so Lua lgi / Settings keep working
            if [ -d "$d/lib/girepository-1.0" ] && [ ! -d "$R/Programs/$prog/$cur/lib/girepository-1.0" ]
            then
               echo "carrying over $prog $(basename "$d") lib/girepository-1.0 -> $cur"
               cp -a "$d/lib/girepository-1.0" "$R/Programs/$prog/$cur/lib/"
            fi
            # Carry over libgdk_pixbuf_xlib-2.0.so.0* from stock GDK-Pixbuf 2.40.0 (dropped in 2.42+)
            if [ "$prog" = "GDK-Pixbuf" ] && ls "$d"/lib/libgdk_pixbuf_xlib-2.0.so.0* >/dev/null 2>&1
            then
               echo "carrying over GDK-Pixbuf $(basename "$d") libgdk_pixbuf_xlib-2.0.so.0* -> $cur"
               cp -a "$d"/lib/libgdk_pixbuf_xlib-2.0.so.0* "$R/Programs/$prog/$cur/lib/"
            fi
            echo "dropping stock $prog $(basename "$d")"
            rm -rf "$d"
            ;;
      esac
   done
done
for prog in CryptSetup ZLib Expat LibWebP FreeType OpenSSL Sudo Curl OpenSSH WPA_Supplicant LibTasn1 GnuTLS Wget Git LibPNG LibJPEG-Turbo LibXML2 SQLite LibArchive P11-Kit DBus GLib ATK HarfBuzz GDK-Pixbuf GTK+ Bluez XorgProto Pixman Xorg-Server XF86-Input-Evdev XF86-Input-Synaptics XF86-Video-Fbdev XF86-Video-Vesa Python PulseAudio ALSA-Lib ALSA-UCM-Conf ALSA-Utils
do
   cur=$(readlink $R/Programs/$prog/Current)
   find $R/System/Index -xdev -lname "/Programs/$prog/*" ! -lname "/Programs/$prog/$cur/*" -print0 >> $B/old-graphics-links
done
# Nettle 3.5.1 and TIFF 4.1.0 are kept side-by-side: unlink only their dev/bin links, keeping old runtime SONAMEs
find $R/System/Index -xdev -lname '/Programs/Nettle/3.5.1/*' ! -name 'libnettle.so.7*' ! -name 'libhogweed.so.5*' -print0 >> $B/old-graphics-links
find $R/System/Index -xdev -lname '/Programs/TIFF/4.1.0/*' ! -name 'libtiff.so.5*' ! -name 'libtiffxx.so.5*' -print0 >> $B/old-graphics-links
echo "index links into replaced base programs: $(tr -cd '\0' < $B/old-graphics-links | wc -c)"
for old in Mesa/19.3.3 LibDRM/2.4.100 LibGLVnd/1.2.0 LLVM/9.0.1
do find $R/System/Index -xdev -lname "/Programs/$old/*" -print0 >> $B/old-graphics-links
done
echo "index links into Mesa 19.3.3, LibDRM 2.4.100, LibGLVnd 1.2.0, LLVM 9.0.1 (+ base): $(tr -cd '\0' < $B/old-graphics-links | wc -c)"
xargs -0 -r rm -f < $B/old-graphics-links
# Re-link core shared libs immediately before chroot SymlinkProgram runs so nothing sees a missing lib
ln -sfn /Programs/ZLib/$(readlink $R/Programs/ZLib/Current)/lib/libz.so.1 $R/System/Index/lib/libz.so.1
ln -sfn /Programs/Expat/$(readlink $R/Programs/Expat/Current)/lib/libexpat.so.1 $R/System/Index/lib/libexpat.so.1
ln -sfn /Programs/OpenSSL-Compat/$(readlink $R/Programs/OpenSSL-Compat/Current)/lib/libssl.so.1.1 $R/System/Index/lib/libssl.so.1.1
ln -sfn /Programs/OpenSSL-Compat/$(readlink $R/Programs/OpenSSL-Compat/Current)/lib/libcrypto.so.1.1 $R/System/Index/lib/libcrypto.so.1.1
ln -sfn /Programs/OpenSSL/$(readlink $R/Programs/OpenSSL/Current)/lib/libssl.so.3 $R/System/Index/lib/libssl.so.3
ln -sfn /Programs/OpenSSL/$(readlink $R/Programs/OpenSSL/Current)/lib/libcrypto.so.3 $R/System/Index/lib/libcrypto.so.3
ln -sfn /Programs/PCRE2/$(readlink $R/Programs/PCRE2/Current)/lib/libpcre2-8.so.0 $R/System/Index/lib/libpcre2-8.so.0
ln -sfn /Programs/GLib/$(readlink $R/Programs/GLib/Current)/lib/libglib-2.0.so.0 $R/System/Index/lib/libglib-2.0.so.0
ln -sfn /Programs/LibXML2/$(readlink $R/Programs/LibXML2/Current)/lib/libxml2.so.2 $R/System/Index/lib/libxml2.so.2
ln -sfn /Programs/LibPNG/$(readlink $R/Programs/LibPNG/Current)/lib/libpng16.so.16 $R/System/Index/lib/libpng16.so.16
ln -sfn /Programs/DBus/$(readlink $R/Programs/DBus/Current)/lib/libdbus-1.so.3 $R/System/Index/lib/libdbus-1.so.3
ln -sfn /Programs/Pixman/$(readlink $R/Programs/Pixman/Current)/lib/libpixman-1.so.0 $R/System/Index/lib/libpixman-1.so.0
ln -sfn /Programs/Python/$(readlink $R/Programs/Python/Current)/bin/python3 $R/System/Index/bin/python3
# 0.10.9 + 0.10.10 + 0.10.12: setuid bits cleared by stage2_resources chown -R root:root, plus fusermount3 & Xorg
chmod 4755 "$R/Programs/Sudo/$(readlink $R/Programs/Sudo/Current)/bin/sudo"
chmod 4755 "$R/Programs/Xorg-Server/$(readlink $R/Programs/Xorg-Server/Current)/bin/Xorg"
[ -f "$R/Programs/OpenSSH/$(readlink $R/Programs/OpenSSH/Current)/lib/ssh/ssh-keysign" ] &&
   chmod 4711 "$R/Programs/OpenSSH/$(readlink $R/Programs/OpenSSH/Current)/lib/ssh/ssh-keysign" || true
[ -f $R/Programs/Fuse/3.16.2/bin/fusermount3 ] && chmod 4755 $R/Programs/Fuse/3.16.2/bin/fusermount3
# 0.13.3: Polkit as it ships: pkexec and its PAM helper setuid root; its rules folder readable by the daemon's
# group only (polkitd, gid 31; the daemon user "polkit" is made by gobo-make-system)
PKV=$(readlink $R/Programs/Polkit/Current)
chmod 4755 "$R/Programs/Polkit/$PKV/bin/pkexec" "$R/Programs/Polkit/$PKV/lib/polkit-1/polkit-agent-helper-1"
for d in $R/Programs/Polkit/Settings/polkit-1/rules.d $R/Programs/Polkit/$PKV/Resources/Defaults/Settings/polkit-1/rules.d
do mkdir -p $d && chown 0:31 $d && chmod 750 $d
done
dbus_lh="/Programs/DBus/$(readlink $R/Programs/DBus/Current)/lib/dbus-daemon-launch-helper"
if [ -f "$R$dbus_lh" ]
then
   if chroot $R getent group messagebus >/dev/null 2>&1
   then chroot $R chown root:messagebus "$dbus_lh" && chmod 4750 "$R$dbus_lh"
   else chmod 4755 "$R$dbus_lh"
   fi
fi
# 0.13.3: system-bus activation (Polkit's polkitd, elogind) needs the launch helper. The old-style
# /System/Settings/dbus-1/system.conf (included by DBus 1.16's own /usr/share/dbus-1/system.conf) names
# /System/Index/lib/dbus/dbus-daemon-launch-helper, which does not exist (1.16 installs it as lib/dbus-daemon-launch-helper):
# every activation failed with "No such file or directory" (nothing used it before Polkit)
for f in $R/Programs/DBus/Settings/dbus-1/system.conf $R/Programs/DBus/Current/Resources/Defaults/Settings/dbus-1/system.conf
do
   [ -f "$f" ] || continue
   sed -i 's|<servicehelper>/System/Index/lib/dbus/dbus-daemon-launch-helper</servicehelper>|<servicehelper>/System/Index/lib/dbus-daemon-launch-helper</servicehelper>|' "$f"
   ! grep -q 'lib/dbus/dbus-daemon-launch-helper' "$f" || { echo "could not fix the D-Bus launch helper path in $f"; exit 1; }
done
if [ -d $R/Programs/LLVM/9.0.1 ]
then
   users=$(find $R/Programs -xdev -type f \( -name '*.so*' -o -perm -u+x \) ! -path "$R/Programs/LLVM/*" ! -path "$R/Programs/Mesa/*" -print0 |
           xargs -0 -r grep -l -a -E 'libLLVM(-9|-9\.0\.1)?\.so' 2> /dev/null | grep -v '/ld\.so\.cache$' | head -n 5 || true)
   [ -z "$users" ] || { echo "LLVM 9.0.1 is still linked by: $users"; exit 1; }
   echo "dropping stock LLVM 9.0.1 ($(du -sh $R/Programs/LLVM/9.0.1 | cut -f1); only Mesa 19.3.3 linked it)"
   rm -rf $R/Programs/LLVM
fi
for prog in $EXTRA $EXTRA2
do chroot $R SymlinkProgram $prog | tail -n 1
done
# 0.10.4: the index names the new graphics stack; nothing points at the old versions any more
for pair in libdrm.so.2:LibDRM libdrm_nouveau.so.2:LibDRM libdrm_amdgpu.so.1:LibDRM libGL.so.1:LibGLVnd libEGL.so.1:LibGLVnd \
            libGLX.so.0:LibGLVnd libGLX_mesa.so.0:Mesa libEGL_mesa.so.0:Mesa libgbm.so.1:Mesa libvulkan.so.1:Vulkan-Loader \
            dri/vmwgfx_dri.so:Mesa dri/nouveau_dri.so:Mesa dri/iris_dri.so:Mesa dri/crocus_dri.so:Mesa dri/radeonsi_dri.so:Mesa \
            dri/r600_dri.so:Mesa dri/swrast_dri.so:Mesa dri/zink_dri.so:Mesa dri/nouveau_drv_video.so:Mesa dri/radeonsi_drv_video.so:Mesa
do
   l=${pair%%:*} prog=${pair#*:}
   t=$(chroot $R readlink -f /usr/lib/$l)
   case "$t" in "/Programs/$prog/$(readlink $R/Programs/$prog/Current)/"*) ;; *) echo "/usr/lib/$l is not $prog's new version (-> $t)"; exit 1 ;; esac
done
for icd in intel_icd radeon_icd lvp_icd nouveau_icd   # 0.10.7: + NVK
do
   t=$(chroot $R readlink -f /usr/share/vulkan/icd.d/$icd.x86_64.json)
   case "$t" in /Programs/Mesa/*) ;; *) echo "Vulkan driver list $icd.x86_64.json not linked (-> $t)"; exit 1 ;; esac
done
# 0.10.7: Mesa's device-select layer (the loader reads implicit layers from /usr/share/vulkan/implicit_layer.d)
t=$(chroot $R readlink -f /usr/share/vulkan/implicit_layer.d/VkLayer_MESA_device_select.json)
case "$t" in /Programs/Mesa/*) ;; *) echo "Vulkan device-select layer not linked (-> $t)"; exit 1 ;; esac
t=$(chroot $R readlink -f /usr/sbin/cryptsetup)
case "$t" in "/Programs/CryptSetup/$(readlink $R/Programs/CryptSetup/Current)/"*) ;; *) echo "/usr/sbin/cryptsetup is not the new CryptSetup (-> $t)"; exit 1 ;; esac
left=$(find $R/System/Index -xdev \( -lname '/Programs/Mesa/19.3.3/*' -o -lname '/Programs/LibDRM/2.4.100/*' -o -lname '/Programs/LibGLVnd/1.2.0/*' -o -lname '/Programs/LLVM/9.0.1/*' \) | head -n 3)
[ -z "$left" ] || { echo "links into the old graphics stack left: $left"; exit 1; }
# Every program of the image that names a graphics library still finds all of them and their symbols
# (ldd -r). Exception: Xorg's vmware DDX needs libxatracker, which Mesa 26 no longer has; VirtualBox and
# VMware (kernel driver vmwgfx) use the modesetting driver instead (20-gobo-modesetting.conf). Only the
# graphics libraries count here: Firefox's own NSS and ONLYOFFICE's own ICU are found by their launchers.
find $R/Programs -xdev -type f \( -name '*.so*' -o -perm -u+x \) -print0 |
   xargs -0 -r grep -l -a -E 'lib(drm[a-z_]*|GL[A-Za-z_]*|EGL[a-z_]*|OpenGL|gbm|glapi|vulkan|LLVM|xatracker|OSMesa|kms)\.so' 2> /dev/null |
   grep -v '/ld\.so\.cache$' > $B/graphics-users || true
n=0 bad=
while read -r f
do
   [ "$(head -c 4 "$f" | od -An -c | tr -d ' ')" = '177ELF' ] || continue
   n=$((n + 1))
   out=$(chroot $R ldd -r "${f#$R}" < /dev/null 2>&1 | grep -E 'lib(drm|GL|EGL|OpenGL|gbm|glapi|vulkan|LLVM|OSMesa|kms|xatracker)[^ ]*\.so[^ ]* (=> )?not found|(lib(drm|GL|EGL|OpenGL|gbm|vulkan)[^ ]*\.so[^ ]*: version .* not found)|undefined symbol: (gl[A-Z]|egl[A-Z]|drm[A-Z]|gbm_|glX[A-Z]|vk[A-Z]|_glapi|nouveau_|amdgpu_|radeon_)' | head -n 3 || true)
   case "$f" in
      */XF86-Video-VMware/*) [ -z "$out" ] || echo "NOTE (not used, see above): ${f#$R}: $(echo $out)" ;;
      *) [ -z "$out" ] || bad="$bad ${f#$R}: $(echo $out);" ;;
   esac
done < $B/graphics-users
echo "programs naming a graphics library: $n ELF files checked with ldd -r"
[ -z "$bad" ] || { echo "graphics libraries or their symbols not found:$bad"; exit 1; }
! chroot $R ldd /System/Index/bin/glxinfo /System/Index/bin/eglinfo /System/Index/bin/vulkaninfo | grep 'not found' ||
   { echo "glxinfo/eglinfo/vulkaninfo miss a library"; exit 1; }
# 0.10.9 (P5a) + 0.10.10 (P5b): verify refreshed binaries, dual runtime libs, typelibs, and bluetoothd
for pair in openssl:OpenSSL sudo:Sudo curl:Curl ssh:OpenSSH sshd:OpenSSH wpa_supplicant:WPA_Supplicant gnutls-cli:GnuTLS wget:Wget git:Git \
            dnsmasq:Dnsmasq xmllint:LibXML2 sqlite3:SQLite bsdtar:LibArchive dbus-daemon:DBus bluetoothctl:Bluez
do
   b=${pair%%:*} prog=${pair#*:}
   t=$(chroot $R readlink -e /System/Index/bin/$b 2>/dev/null || chroot $R readlink -e /System/Index/sbin/$b 2>/dev/null || true)
   case "$t" in "/Programs/$prog/$(readlink $R/Programs/$prog/Current)/"*) ;; *) echo "$b is not $prog's new version (-> $t)"; exit 1 ;; esac
   ! chroot $R ldd "$t" | grep -q 'not found' || { chroot $R ldd "$t"; echo "$b misses a library"; exit 1; }
done
chroot $R test -x /usr/lib/bluez/bluetooth/bluetoothd || { echo "missing /usr/lib/bluez/bluetooth/bluetoothd"; exit 1; }
! chroot $R ldd /usr/lib/bluez/bluetooth/bluetoothd | grep -q 'not found' || { chroot $R ldd /usr/lib/bluez/bluetooth/bluetoothd; exit 1; }
for so in libssl.so.3 libcrypto.so.3 libssl.so.1.1 libcrypto.so.1.1 libnettle.so.8 libnettle.so.7 libhogweed.so.6 libhogweed.so.5 \
          libtasn1.so.6 libgnutls.so.30 libwebp.so.7 libfreetype.so.6 libz.so.1 libexpat.so.1 \
          libpng16.so.16 libjpeg.so.62 libturbojpeg.so.0 libtiff.so.6 libtiff.so.5 libxml2.so.2 libsqlite3.so.0 \
          libarchive.so.13 libp11-kit.so.0 libpcre2-8.so.0 libdbus-1.so.3 libglib-2.0.so.0 libgobject-2.0.so.0 \
          libgio-2.0.so.0 libatk-1.0.so.0 libharfbuzz.so.0 libharfbuzz-icu.so.0 libgdk_pixbuf-2.0.so.0 \
          libgtk-3.so.0 libgdk-3.so.0 libbluetooth.so.3
do
   chroot $R test -e "/System/Index/lib/$so" || { echo "missing /System/Index/lib/$so"; exit 1; }
done
for tl in Atk-1.0 GdkPixbuf-2.0 Gdk-3.0 GdkX11-3.0 Gtk-3.0 GLib-2.0 Gio-2.0 GObject-2.0
do
   chroot $R test -e "/System/Index/lib/girepository-1.0/$tl.typelib" || { echo "missing typelib $tl.typelib"; exit 1; }
done
[ "$(stat -c %a "$R/Programs/Sudo/$(readlink $R/Programs/Sudo/Current)/bin/sudo")" = "4755" ] || { echo "sudo is not setuid root (4755)"; exit 1; }
[ "$(stat -c %a "$R/Programs/Fuse/3.16.2/bin/fusermount3")" = "4755" ] || { echo "fusermount3 is not setuid root (4755)"; exit 1; }
echo "P5a + P5b stacks verified (OpenSSL 3.5+1.1, Nettle 3.10+3.5, TIFF 4.7+4.1, GLib/GTK3/BlueZ/DBus + typelibs)"
# 0.10.4 (here, after the index names the new graphics stack: run earlier, fixincludes walked index
# links into the dropped Mesa 19.3.3/LibDRM 2.4.100 headers and failed): gcc 14.2's include-fixed holds fixincludes copies of 2.30's headers (bits/statx.h, floatn.h ...)
# that break compiles against 2.38's headers on installed systems (the "-include fix.h" workaround of
# 0.10.2/0.10.3). gcc's own mkheaders makes them again from the image's /usr/include, as build/build.sh
# does for its stage-2 root (fixinc.sh runs with $CONFIG_SHELL or $SHELL: bash, whatever ours is).
it=$(chroot $R /usr/bin/env -i PATH=/System/Index/bin gcc -print-file-name=install-tools)
fixed=$(chroot $R /usr/bin/env -i PATH=/System/Index/bin gcc -print-file-name=include-fixed)
[ -x "$R$it/mkheaders" ] && [ -d "$R$fixed" ] || { echo "gcc's mkheaders or include-fixed not found ($it, $fixed)"; exit 1; }
chroot $R /usr/bin/env -i PATH=/System/Index/bin:/bin:/usr/bin CONFIG_SHELL=/bin/bash SHELL=/bin/bash \
   /bin/bash -c "cd '$it' && /bin/bash ./mkheaders" > $B/mkheaders.log 2>&1 || { tail -n 20 $B/mkheaders.log; echo "mkheaders failed"; exit 1; }
! grep -Eq "No such file|shift count|not found|cannot|rror" $B/mkheaders.log || { cat $B/mkheaders.log; echo "mkheaders reported errors"; exit 1; }
[ -f "$R$fixed/limits.h" ] && [ -f "$R$fixed/syslimits.h" ] || { echo "include-fixed has no limits.h/syslimits.h after mkheaders"; exit 1; }
! grep -rlq 'Copyright (C) 2018-2019' "$R$fixed/bits" 2> /dev/null || { echo "include-fixed still has 2.30's headers"; exit 1; }
echo "include-fixed made again for glibc 2.38: $(cd "$R$fixed" && find . -type f | sort | tr '\n' ' ')"
T=$R/.gobo-cc-test   # a fixed folder in the image root (the image's /tmp may be a link); removed below
rm -rf "$T" && mkdir "$T"
printf '%s\n' '#ifndef _GNU_SOURCE' '#define _GNU_SOURCE' '#endif' '#include <sys/stat.h>' '#include <fcntl.h>' '#include <math.h>' \
   '#include <stdio.h>' '#include <gnu/libc-version.h>' \
   'int main(void) { struct statx s; if (statx(AT_FDCWD, "/", 0, STATX_BASIC_STATS, &s)) return 1;' \
   '   printf("image gcc: glibc %s, statx ok, %.1f\n", gnu_get_libc_version(), sqrt(4.0)); return 0; }' > $T/t.c
chroot $R /usr/bin/env -i PATH=/System/Index/bin:/bin:/usr/bin /bin/bash -c "cd '${T#$R}' && gcc -O2 -Wall -Werror -o t t.c -lm && ./t &&
   g++ -O2 -x c++ -include cmath -include cstdio -o txx t.c && ./txx" || { echo "the image's gcc does not compile against glibc 2.38's headers"; exit 1; }
rm -rf "$T"
# 0.10.3: VA-API 1.24 for Chromium/Electron; FFmpeg (the only stock user) still finds every libva symbol
[ "$(chroot $R readlink -f /System/Index/lib/libva.so.2)" = "/Programs/LibVA/2.24.1/lib/libva.so.2.2400.0" ] ||
   { echo "libva.so.2 is not LibVA 2.24.1's"; exit 1; }
left=$(find $R/System/Index -xdev -lname '/Programs/LibVA/2.7.0/*' | head -n 3)
[ -z "$left" ] || { echo "links into LibVA 2.7.0 left: $left"; exit 1; }
for f in $R/Programs/FFmpeg/*/lib/libav*.so.*.*
do
   [ -f "$f" ] && [ ! -L "$f" ] || continue
   bad=$(chroot $R ldd -r "${f#$R}" 2>&1 | grep -E 'libva.*not found|undefined symbol: va' | head -n 3)
   [ -z "$bad" ] || { echo "FFmpeg with LibVA 2.24.1: $bad"; exit 1; }
done
chroot $R ldd /System/Index/bin/vainfo | grep -q 'not found' && { echo "vainfo misses a library"; exit 1; }
# 0.9.1: Firefox ESR is the browser; Intel microcode where dracut looks for it; nothing in the
# index or the boot folder still points at the old kernel
[ "$(chroot $R readlink -f /System/Index/bin/firefox)" = "/Programs/Firefox/$(readlink $R/Programs/Firefox/Current)/bin/firefox" ] ||
   { echo "firefox is not linked to the new version"; exit 1; }
# 0.11.6: Enable Firefox CSD tabs-in-titlebar by default (matches AwesomeWM requests_no_titlebar)
ff_ver=$(readlink "$R/Programs/Firefox/Current")
mkdir -p "$R/Programs/Firefox/$ff_ver/package/distribution"
printf '%s\n' \
   '{' \
   '  "policies": {' \
   '    "DisableAppUpdate": true,' \
   '    "Preferences": {' \
   '      "browser.tabs.inTitlebar": {' \
   '        "Value": 1,' \
   '        "Status": "default"' \
   '      }' \
   '    }' \
   '  }' \
   '}' > "$R/Programs/Firefox/$ff_ver/package/distribution/policies.json"
if [ -f "$R/Programs/Firefox/$ff_ver/bin/firefox" ] && ! grep -q MOZ_GTK_TITLEBAR_DECORATION "$R/Programs/Firefox/$ff_ver/bin/firefox"
then sed -i '2i export MOZ_GTK_TITLEBAR_DECORATION="${MOZ_GTK_TITLEBAR_DECORATION:-client}"' "$R/Programs/Firefox/$ff_ver/bin/firefox"
fi
chroot $R test -e /System/Index/share/applications/firefox.desktop || { echo "firefox.desktop not linked"; exit 1; }
[ -n "$(chroot $R sh -c 'ls /lib/firmware/intel-ucode/ 2>/dev/null | head -n 1')" ] || { echo "Intel microcode not linked into /lib/firmware"; exit 1; }
stale=$(find $R/System/Index $R/System/Kernel/Boot -maxdepth 3 -lname "*Programs/Linux/*" ! -lname "*Programs/Linux/$KVER/*" ! -lname "*Programs/Linux/Current/*" | head -n 5)
[ -z "$stale" ] || { echo "links to another kernel version: $stale"; exit 1; }
# 0.9.1: current certificate authorities (build step ca-bundle) over the image's bundle files:
# CAcerts' ca-bundle.crt (2016; both copies because of ProfileInstall) and the bundle curl and
# git read (/System/Settings/ssl/certs/ca-certificates.crt, 2024). The single-certificate
# folder next to it (OpenSSL's CApath, 2024) stays as it is.
CAB="$PROGRAMS_FROM/Programs/CA-Bundle/Current/share/ca-bundle/ca-bundle.crt"
[ -s "$CAB" ] || { echo "CA bundle not built (step ca-bundle)"; exit 1; }
for f in $R/Programs/CAcerts/Settings/ssl/ca-bundle.crt $R/Programs/CAcerts/Current/Resources/Defaults/Settings/ssl/ca-bundle.crt \
         $R/System/Settings/ssl/certs/ca-certificates.crt
do
   if [ -f $f ] && [ ! -L $f ]
   then install -m 644 "$CAB" $f; echo "certificate bundle refreshed: ${f#$R}"
   else echo "certificate bundle NOT refreshed (no plain file): ${f#$R}"
   fi
done
# 0.9.8: one session bus address. DBus 1.12's own session.conf (share/dbus-1) includes the "legacy" file
# /System/Settings/dbus-1/session.conf, which in 017.01 is a full copy of it with its own <listen>: the
# session bus listened twice and DBUS_SESSION_BUS_ADDRESS held two addresses ("a;b"). Valid D-Bus, but
# the Dart dbus package (Flutter apps such as AppImage Pool) refuses it ("duplicate key 'guid'") and the
# app stays a white window. The legacy file becomes an empty configuration (both copies: ProfileInstall).
for f in $R/Programs/DBus/Settings/dbus-1/session.conf $R/Programs/DBus/Current/Resources/Defaults/Settings/dbus-1/session.conf
do
   [ -f $f ] && [ ! -L $f ] || { echo "no plain D-Bus session.conf: ${f#$R}"; exit 1; }
   cat > $f <<'DBUSCONF'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<!-- GoboRefined: empty on purpose. The session bus configuration is DBus's own share/dbus-1/session.conf,
     which includes this file; a copy of it here made the session bus listen on two addresses. -->
<busconfig>
</busconfig>
DBUSCONF
done
n=$(chroot $R sh -c 'grep -c "<listen>" /usr/share/dbus-1/session.conf /System/Settings/dbus-1/session.conf' | awk -F: '{ s += $2 } END { print s }')
[ "$n" = 1 ] || { echo "the session bus would listen on $n addresses"; exit 1; }
chroot $R SymlinkProgram GoboSpin | tail -n 1
chroot $R test -e /System/Index/lib/firmware/regulatory.db.p7s || { echo "regulatory.db not linked into lib/firmware"; exit 1; }
# 0.8.2: the hotspot (Settings > Hotspot) needs dnsmasq; Bluetooth uses the stock BlueZ 5.54
chroot $R sh -c "command -v dnsmasq" > /dev/null || { echo "dnsmasq not linked"; exit 1; }
chroot $R test -e /System/Index/bin/bluetoothctl || { echo "bluetoothctl missing"; exit 1; }
# 0.11.8: the sound stack (PulseAudio 17.0, ALSA 1.2.16) reachable where programs look, old versions gone
M=/usr/lib/pulseaudio/modules
for m in module-alsa-card module-udev-detect module-bluez5-device module-bluez5-discover module-bluetooth-discover module-bluetooth-policy
do chroot $R test -e $M/$m.so || { echo "PulseAudio module $m not reachable in $M"; exit 1; }
done
chroot $R sh -c "ldd /System/Index/bin/pulseaudio /System/Index/bin/pactl $M/module-alsa-card.so $M/module-bluez5-device.so $M/libbluez5-util.so | grep -q 'not found'" &&
   { echo "PulseAudio 17.0: a library is missing"; exit 1; }
chroot $R /System/Index/bin/pulseaudio --version | grep -q 'pulseaudio 17.0' || { echo "pulseaudio is not 17.0"; exit 1; }
chroot $R /System/Index/sbin/alsactl --version | grep -q '1.2.16' || { echo "alsactl is not 1.2.16"; exit 1; }
for pair in libpulse.so.0:PulseAudio libpulse-simple.so.0:PulseAudio libasound.so.2:ALSA-Lib
do
   l=${pair%%:*} prog=${pair#*:}
   t=$(chroot $R readlink -f /usr/lib/$l)
   case "$t" in "/Programs/$prog/$(readlink $R/Programs/$prog/Current)/"*) ;; *) echo "/usr/lib/$l is not $prog's new version (-> $t)"; exit 1 ;; esac
done
chroot $R test -f /usr/share/alsa/alsa.conf -a -f /usr/share/alsa/ucm2/conf.d/sof-hda-dsp/sof-hda-dsp.conf ||
   { echo "ALSA configuration or the SOF UCM profile not reachable in /usr/share/alsa"; exit 1; }
chroot $R test -f /usr/lib/udev/rules.d/90-alsa-restore.rules || { echo "alsactl's udev restore rule not linked"; exit 1; }
left=$(find $R/System/Index -xdev \( -lname '/Programs/PulseAudio/13.0/*' -o -lname '/Programs/ALSA-Lib/1.2.2/*' -o -lname '/Programs/ALSA-UCM-Conf/1.2.2/*' -o -lname '/Programs/ALSA-Utils/1.2.1/*' \) | head -n 3)
[ -z "$left" ] || { echo "links into the old sound stack left: $left"; exit 1; }
users=$(find $R/Programs -xdev -type f \( -name '*.so*' -o -perm -u+x \) -print0 | xargs -0 -r grep -l -a 'libpulsecommon-13\.0\.so' 2> /dev/null | head -n 5 || true)
[ -z "$users" ] || { echo "still linked to PulseAudio 13.0's libpulsecommon: $users"; exit 1; }
# 0.12.0: advanced network settings (docs/network-plan.md): Unbound, gobo-net, the dhcpcd hook, firewall trust
chroot $R /System/Index/sbin/unbound -V | grep -q 'Version 1.26.2' || { echo "unbound is not 1.26.2"; exit 1; }
chroot $R sh -c "ldd /System/Index/sbin/unbound /System/Index/sbin/unbound-host | grep -q 'not found'" && { echo "Unbound: a library is missing"; exit 1; }
for b in gobo-net gobo-net-enterprise gobo-portal-signin; do chroot $R test -x /System/Index/bin/$b || { echo "$b not linked"; exit 1; }; done
chroot $R test -f "$DHCPCD_HOOKS/90-gobo-net" || { echo "dhcpcd hook 90-gobo-net missing in $DHCPCD_HOOKS"; exit 1; }
grep -q 'trusted-networks' $R/Programs/GoboSpin/1.0/bin/gobo-firewall || { echo "gobo-firewall without trusted networks"; exit 1; }
chroot $R id nobody > /dev/null || { echo "no user nobody (Unbound runs as nobody)"; exit 1; }
# 0.8.4: Intel SOF firmware reachable where the kernel looks (/lib/firmware/intel/...)
for f in sof/sof-tgl.ri sof-tplg/sof-hda-generic-2ch.tplg sof-ipc4/tgl/sof-tgl.ri sof-ipc4-tplg sof-ace-tplg
do chroot $R test -e /lib/firmware/intel/$f || { echo "SOF firmware: /lib/firmware/intel/$f missing"; exit 1; }
done
# 0.8.4: the new firmware collection is linked (Intel AX210 Wi-Fi/Bluetooth as samples), and no
# link in lib/firmware points at a program version that is gone
for f in iwlwifi-ty-a0-gf-a0-89.ucode.zst intel/ibt-0041-0041.sfi.zst
do chroot $R test -e /lib/firmware/$f || { echo "linux-firmware: /lib/firmware/$f missing"; exit 1; }
done
dangling=$(chroot $R find /System/Index/lib/firmware -xtype l | head -n 5)
[ -z "$dangling" ] || { echo "dangling firmware links: $dangling"; exit 1; }
echo "== Wi-Fi driver (RTL8852AU) into the kernel's updates directory, module index"
for prog in $MODULES
do
   for ko in $R/Programs/$prog/Current/lib/modules/$KREL/updates/*.ko
   do
      mkdir -p $R/Programs/Linux/Current/lib/modules/$KREL/updates
      ln -sfn /Programs/$prog/Current/lib/modules/$KREL/updates/$(basename $ko) \
         $R/Programs/Linux/Current/lib/modules/$KREL/updates/$(basename $ko)
   done
done
chroot $R depmod -a $KREL
chroot $R modinfo -k $KREL -F alias 8852au | grep -qi 'v2357p013F' || { echo "8852au not in the module index"; exit 1; }
echo "== command-not-found hint: name commands that work (sudo Compile), not InstallPackage"
sed -i 's/^\(\s*\)CommandNotFound \$command$/\1gobo-command-not-found $command/' \
   $R/Programs/Scripts/Current/Functions/CommandNotFound
for f in $R/Programs/Scripts/Settings/bashrc $R/Programs/Scripts/Current/Resources/Defaults/Settings/bashrc
do sed -i 's/^\(\s*\)CommandNotFound \$1 ||/\1gobo-command-not-found $1 ||/' $f
done
grep -q gobo-command-not-found $R/Programs/Scripts/Current/Functions/CommandNotFound
grep -q gobo-command-not-found $R/Programs/Scripts/Settings/bashrc
echo "== refreshing the font cache and the icon caches"
chroot $R fc-cache -f > /dev/null
# 0.13.3: Arial, Times New Roman and Courier New are Liberation Sans, Serif and Mono (fontconfig's metric aliases)
for pair in Arial:LiberationSans-Regular "Times New Roman:LiberationSerif-Regular" "Courier New:LiberationMono-Regular"
do chroot $R fc-match "${pair%%:*}" | grep -q "^${pair#*:}\.ttf" || { chroot $R fc-match "${pair%%:*}"; echo "fc-match ${pair%%:*} is not ${pair#*:}"; exit 1; }
done
echo "== rendering rotating LXDM login banners (GoboRefined $VERSION)"
chroot $R /System/Index/bin/gobo-render-splashes "$VERSION" /Programs/GoboSpin/1.0/share/gobo-lxdm/splashes
mkdir -p $R/Data/Variable/lib/gobo-lxdm
ln -sfn /Programs/GoboSpin/Current/share/gobo-lxdm/splashes/00.png $R/Data/Variable/lib/gobo-lxdm/login.png
ln -sfn /Data/Variable/lib/gobo-lxdm/login.png $R/Programs/LXDM/0.5.3/share/lxdm/themes/Gobo11/login.png
for t in Papirus Papirus-Dark Papirus-Light hicolor
do chroot $R gtk-update-icon-cache -q -f /System/Index/share/icons/$t
done
echo "== refreshing the MIME, GDK-Pixbuf, GTK 3 IM, and GLib schema caches"
[ -f $R/System/Environment/Cache ] && sed -i '/GDK_PIXBUF_MODULEDIR=.*gtk-3\.0\/3\.0\.0\/loaders/d' $R/System/Environment/Cache
chroot $R update-mime-database /System/Index/share/mime
rm -f $R/System/Index/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache $R/System/Index/lib/gtk-3.0/3.0.0/immodules.cache
chroot $R env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders --update-cache
chroot $R grep -q 'libpixbufloader-svg\.so' /usr/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache ||
   { chroot $R env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | head -n 20; echo "SVG loader missing from gdk-pixbuf loaders.cache!"; exit 1; }
chroot $R env -u GTK_PATH gtk-query-immodules-3.0 --update-cache
chroot $R grep -q '/usr/lib/gtk-3.0/3.0.0/immodules' /usr/lib/gtk-3.0/3.0.0/immodules.cache ||
   { echo "GTK 3 immodules.cache missing /usr/lib/gtk-3.0/3.0.0/immodules!"; exit 1; }
chroot $R glib-compile-schemas /System/Index/share/glib-2.0/schemas
chroot $R gio-querymodules /usr/lib/gio/modules
chroot $R grep -q 'libgvfsdbus\.so' /usr/lib/gio/modules/giomodule.cache ||
   { echo "GVfs module libgvfsdbus.so missing from /usr/lib/gio/modules/giomodule.cache!"; exit 1; }
# GoboNet's backend must be setuid root (its upstream "make install" does chmod 4755);
# the 017.01 package lost the bit, so Wi-Fi from the taskbar fails for normal users.
chmod 4755 $R/Programs/GoboNet/Current/bin/gobonet_backend
# udevil mounts USB drives for normal users: setuid root (cp -a keeps it; make sure)
chmod 4755 $R/Programs/Udevil/Current/bin/udevil
echo "== release gate (Layer A): GoboLinux contract audit (ldd sweep, no prefix bleed, caches, setuid, tasks)"
for bin in /System/Index/bin/pcmanfm /System/Index/bin/l3afpad /System/Index/bin/copyq /System/Index/bin/pavucontrol \
           /System/Index/bin/lxrandr /System/Index/bin/awesome /System/Index/bin/pulseaudio \
           /Programs/LXDM/0.5.3/lib/lxdm-greeter-gtk.bin /System/Index/bin/dbus-daemon \
           /usr/lib/bluez/bluetooth/bluetoothd /System/Index/bin/bluetoothctl /System/Index/sbin/wpa_supplicant \
           /System/Index/bin/sshd /System/Index/bin/sudo /System/Index/bin/bsdtar /System/Index/sbin/dnsmasq \
           /System/Index/bin/openssl /System/Index/bin/curl /System/Index/bin/wget /System/Index/bin/git \
           /System/Index/bin/xmllint /System/Index/bin/sqlite3 /System/Index/bin/Xorg /System/Index/bin/python3
do
   chroot $R test -x "$bin" || { echo "Layer A: missing binary $bin"; exit 1; }
   ! chroot $R ldd "$bin" 2>&1 | grep -q 'not found' || { chroot $R ldd "$bin"; echo "Layer A: $bin misses a shared library"; exit 1; }
done
# No-prefix-bleed checks on plugin/service hosts (prevents 0.10.10 --prefix=/Programs/... regression)
chroot $R env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | grep -q '^# LoaderDir = /usr/lib/gdk-pixbuf-2\.0/2\.10\.0/loaders$' ||
   { chroot $R env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | head -n 5; echo "Layer A: GDK-Pixbuf LoaderDir is not /usr/lib/..."; exit 1; }
chroot $R grep -q '^giomoduledir=/usr/lib/gio/modules$' /usr/lib/pkgconfig/gio-2.0.pc ||
   { echo "Layer A: gio-2.0.pc giomoduledir is not /usr/lib/gio/modules"; exit 1; }
chroot $R test -e /usr/lib/gio/modules/libgiognutls.so || { echo "Layer A: missing libgiognutls.so in /usr/lib/gio/modules"; exit 1; }
chroot $R strings /System/Index/bin/dbus-daemon | grep -q '/usr/share/dbus-1' ||
   { echo "Layer A: dbus-daemon does not reference /usr/share/dbus-1"; exit 1; }
for hostbin in /System/Index/bin/dbus-daemon /usr/lib/libgio-2.0.so.0 /usr/lib/libgtk-3.so.0 /usr/lib/libp11-kit.so.0 /usr/lib/bluez/bluetooth/bluetoothd /System/Index/bin/Xorg
do
   ! chroot $R strings "$hostbin" | grep -q '/Programs/' || { echo "Layer A: $hostbin hardcoded a /Programs/ path!"; exit 1; }
done
# P5c Xorg 21.1 modules & Python 3.13 runtime checks
for xmod in /usr/lib/xorg/modules/drivers/modesetting_drv.so /usr/lib/xorg/modules/libglamoregl.so \
            /usr/lib/xorg/modules/input/evdev_drv.so /usr/lib/xorg/modules/input/synaptics_drv.so \
            /usr/lib/xorg/modules/drivers/fbdev_drv.so /usr/lib/xorg/modules/drivers/vesa_drv.so \
            /usr/share/X11/xorg.conf.d/70-synaptics.conf
do
   chroot $R test -e "$xmod" || { echo "Layer A: missing Xorg module/config $xmod"; exit 1; }
done
chroot $R python3 -c 'import ssl, sqlite3, zlib, bz2, lzma, PythonUtils; assert "3.5." in ssl.OPENSSL_VERSION, ssl.OPENSSL_VERSION' ||
   { echo "Layer A: Python 3.13 runtime check failed"; exit 1; }
chroot $R test -s /System/Index/share/glib-2.0/schemas/gschemas.compiled ||
   { echo "Layer A: missing or empty gschemas.compiled"; exit 1; }
chroot $R test -e /usr/share/dbus-1/system.conf && chroot $R test -e /usr/share/dbus-1/session.conf ||
   { echo "Layer A: missing DBus system.conf/session.conf in /usr/share/dbus-1"; exit 1; }
chroot $R test -e /usr/share/dbus-1/services/org.freedesktop.portal.Desktop.service && chroot $R test -x /System/Index/bin/gobo-portal-settings ||
   { echo "Layer A: missing gobo-portal-settings or its D-Bus service file"; exit 1; }
chroot $R test -x /System/Index/bin/gobo-update-check && chroot $R test -s /Programs/GoboSpin/Current/share/gobo-update/kernel-eol ||
   { echo "Layer A: missing gobo-update-check or kernel-eol"; exit 1; }
chroot $R test -x /System/Index/bin/gobo-lane &&
   chroot $R test -s /Programs/GoboSpin/Current/share/gobo-lanes/firefox-esr/lane.conf &&
   chroot $R test -s /Programs/GoboSpin/Current/share/gobo-lanes/google-chrome/lane.conf &&
   chroot $R test -s /Programs/GoboSpin/Current/share/gobo-lanes/google-chrome/signing-key.asc ||
   { echo "Layer A: missing gobo-lane or built-in lane definitions"; exit 1; }
chroot $R test -x /System/Index/bin/gobo-lxdm-splash &&
   chroot $R test -s /Programs/GoboSpin/Current/share/gobo-lxdm/splashes/00.png &&
   chroot $R test -s /Programs/GoboSpin/Current/share/gobo-lxdm/splashes/11.png &&
   chroot $R test -s /Programs/LXDM/0.5.3/share/lxdm/themes/Gobo11/login.png ||
   { echo "Layer A: missing LXDM rotating splash banners"; exit 1; }
# 0.11.4: Wayland client libs (AppImage compat), minimal GVfs (FTP/FTPS/SFTP), Wi-Fi File Drop + PCManFM sidebar
for wso in libwayland-client.so.0 libwayland-cursor.so.0 libwayland-egl.so.1 libwayland-server.so.0
do
   chroot $R test -e "/System/Index/lib/$wso" || { echo "Layer A: missing Wayland library /System/Index/lib/$wso"; exit 1; }
   ! chroot $R ldd "/System/Index/lib/$wso" 2>&1 | grep -q 'not found' || { chroot $R ldd "/System/Index/lib/$wso"; echo "Layer A: $wso misses a library"; exit 1; }
done
for gf in /usr/lib/gio/modules/libgvfsdbus.so /usr/lib/gvfs/gvfsd /usr/lib/gvfs/gvfsd-ftp /usr/lib/gvfs/gvfsd-sftp
do
   chroot $R test -e "$gf" || { echo "Layer A: missing GVfs binary/module $gf"; exit 1; }
   ! chroot $R ldd "$gf" 2>&1 | grep -q 'not found' || { chroot $R ldd "$gf"; echo "Layer A: $gf misses a library"; exit 1; }
   ! chroot $R strings "$gf" | grep -q '/Programs/' || { echo "Layer A: $gf hardcoded a /Programs/ path!"; exit 1; }
done
chroot $R test -f /usr/share/dbus-1/services/org.gtk.vfs.Daemon.service &&
   chroot $R test -f /usr/share/gvfs/mounts/ftp.mount &&
   chroot $R test -f /usr/share/gvfs/mounts/sftp.mount ||
   { echo "Layer A: missing GVfs D-Bus service or FTP/SFTP mount files"; exit 1; }
chroot $R test -x /System/Index/bin/gobo-drop &&
   chroot $R test -x /System/Index/bin/gobo-drop-server &&
   chroot $R test -f /System/Index/share/applications/gobo-drop.desktop &&
   chroot $R test -x /System/Index/bin/gobo-sleep &&
   chroot $R strings /Programs/LibFM/1.2.5/lib/libfm-gtk3.so.4 | grep -q 'Wi-Fi File Drop' ||
   { echo "Layer A: missing gobo-drop, gobo-sleep, or LibFM Wi-Fi File Drop sidebar entry"; exit 1; }
# 0.11.6: Installed apps + autostart launcher + PCManFM merged HeaderBar + CSD GTK CSS
chroot $R test -x /System/Index/bin/gobo-autostart-run &&
   chroot $R test -f /Programs/GoboSpin/Current/share/gobo-settings/pages/installed.lua &&
   chroot $R test -f /Programs/GoboSpin/Current/share/gobo11/gtk-3.0/gtk.css &&
   chroot $R strings /Programs/PCManFM/1.2.5/bin/pcmanfm | grep -q 'gobo-pcmanfm-hb' ||
   { echo "Layer A: missing 0.11.6 installed apps, autostart runner, gtk.css, or PCManFM HeaderBar"; exit 1; }
# 0.11.7: Chrome/Electron frame move+resize helper, firewall open ports, microphone rule
# 0.13.6: XInput2 raw-key helper for Print / Win+Shift+S during app menu grabs
chroot $R test -x /System/Index/bin/gobo-wm-moveresize &&
   chroot $R test -x /System/Index/bin/gobo-screenshot-keys &&
   chroot $R python3 -I -c 'import ctypes, ctypes.util; ctypes.cdll.LoadLibrary(ctypes.util.find_library("X11")); ctypes.cdll.LoadLibrary(ctypes.util.find_library("Xi"))' &&
   grep -q 'open-ports' $R/Programs/GoboSpin/1.0/bin/gobo-firewall &&
   grep -q 'Dmic' $R/Programs/GoboSpin/Current/share/gobo-settings/sound-profile.lua ||
   { echo "Layer A: missing 0.11.7/0.13.6 X11 helpers (or python3 ctypes/libX11/libXi), firewall ports, or microphone rule"; exit 1; }
# Setuid and boot-task checks
for suid in "$R/Programs/Sudo/$(readlink $R/Programs/Sudo/Current)/bin/sudo" \
            "$R/Programs/Xorg-Server/$(readlink $R/Programs/Xorg-Server/Current)/bin/Xorg" \
            "$R/Programs/Fuse/3.16.2/bin/fusermount3"             "$R/Programs/Polkit/$PKV/bin/pkexec" "$R/Programs/Polkit/$PKV/lib/polkit-1/polkit-agent-helper-1" \
            "$R/Programs/GoboNet/Current/bin/gobonet_backend" \
            "$R/Programs/Udevil/Current/bin/udevil"
do
   [ "$(stat -c %a "$suid")" = "4755" ] || { echo "Layer A: $suid is not 4755 (got $(stat -c %a "$suid"))"; exit 1; }
done
dbus_lh_mode=$(stat -c %a "$R/Programs/DBus/$(readlink $R/Programs/DBus/Current)/lib/dbus-daemon-launch-helper")
case "$dbus_lh_mode" in 4750|4755) ;; *) echo "Layer A: dbus-daemon-launch-helper has bad mode $dbus_lh_mode"; exit 1 ;; esac
# 0.13.3: the launch helper the system bus is told to use exists (system-bus activation: polkitd)
chroot $R test -u "$(sed -n 's|.*<servicehelper>\(.*\)</servicehelper>.*|\1|p' $R/Programs/DBus/Settings/dbus-1/system.conf)" ||
   { echo "Layer A: the D-Bus launch helper named in system.conf is missing"; exit 1; }
chroot $R test -e /usr/share/dbus-1/system-services/org.freedesktop.PolicyKit1.service && chroot $R test -e /usr/lib/polkit-1/polkitd &&
   chroot $R test -e /System/Index/lib/security/pam_elogind.so && chroot $R test -e /usr/lib/dri/iHD_drv_video.so ||
   { echo "Layer A: Polkit, elogind's PAM module or the iHD driver is not linked into the index"; exit 1; }
for task in MessageBus Bluetooth OpenSSH
do
   chroot $R test -e "/System/Tasks/$task" || { echo "Layer A: missing boot task /System/Tasks/$task"; exit 1; }
done
echo "Layer A contract audit passed (24 core binaries ldd OK, zero prefix bleed, Xorg 21.1 + Python 3.13, SVG/IM/GLib caches, setuid & tasks OK)"
# 0.10.2: its NTFS helper (mount(8) runs /sbin/mount.ntfs for "-t ntfs"): ntfs3, read-only when
# Windows is hibernated or the volume is dirty (spin/ab/mount.ntfs; also used by boot-disks)
install -m 755 ab/mount.ntfs $R/Programs/Udevil/Current/sbin/mount.ntfs
# 0.6: the desktop session may run the Wi-Fi adapter switch (gobo-wifi-switch, in USB-ModeSwitch)
# as root, with exactly this argument and nothing else. The live user is root; installed users
# are in group "users". The installer's ProfileInstall replaces every program's Settings with
# Current/Resources/Defaults/Settings, so the rule goes into both copies (0.6 ISO test: with only
# Settings/sudoers, installed systems had no rule).
for SUDOERS in $R/Programs/Sudo/Settings/sudoers $R/Programs/Sudo/Current/Resources/Defaults/Settings/sudoers
do
   grep -q gobo-wifi-switch $SUDOERS || \
      echo '%users ALL=(root) NOPASSWD: /System/Index/bin/gobo-wifi-switch --session' >> $SUDOERS
   grep -q 'gobo-settings-helper drop-port' $SUDOERS || \
      echo '%users ALL=(root) NOPASSWD: /System/Index/bin/gobo-settings-helper drop-port open, /System/Index/bin/gobo-settings-helper drop-port close' >> $SUDOERS
   grep -q '/System/Index/bin/gobo-sleep' $SUDOERS || \
      echo '%users ALL=(root) NOPASSWD: /System/Index/bin/gobo-sleep' >> $SUDOERS
   # 0.13.1 stage 4b: Android (spin/android/gobo-android-root checks every argument); "remove" asks the password
   grep -q 'gobo-android-helper start' $SUDOERS || \
      printf '%s\n' '%users,!%simple ALL=(root) NOPASSWD: /System/Index/bin/gobo-android-helper start, /System/Index/bin/gobo-android-helper start *, /System/Index/bin/gobo-android-helper stop, /System/Index/bin/gobo-android-helper status, /System/Index/bin/gobo-android-helper switch, /System/Index/bin/gobo-android-helper space, /System/Index/bin/gobo-android-helper update, /System/Index/bin/gobo-android-helper report, /System/Index/bin/gobo-android-helper move *, /System/Index/bin/gobo-android-helper apps *, /System/Index/bin/gobo-android-helper fdroid install, /System/Index/bin/gobo-android-helper fdroid open, /System/Index/bin/gobo-android-helper pause, /System/Index/bin/gobo-android-helper resume' \
         '%users,!%simple ALL=(root) /System/Index/bin/gobo-android-helper remove' >> $SUDOERS
   chroot $R visudo -c -f ${SUDOERS#$R} > /dev/null
done
[ -x $R/Programs/USB-ModeSwitch/Current/bin/gobo-wifi-switch ] || { echo "gobo-wifi-switch missing"; exit 1; }
grep -q 'gobo-wifi-switch --udev' $R/Programs/USB-ModeSwitch/Current/lib/udev/rules.d/40-gobo-realtek-wifi.rules
# 0.6 file tools: Trash window + purge, folder colours (PCManFM menu entry = libfm custom action)
for f in bin/gobo-trash bin/gobo-trash-purge bin/gobo-folder-colour share/file-manager/actions/gobo-folder-colour.desktop
do [ -e $R/Programs/GoboFiles/Current/$f ] || { echo "GoboFiles: $f missing"; exit 1; }
done
# (inside the chroot: GoboLinux links are absolute and would resolve against the build machine)
chroot $R test -e /System/Index/share/file-manager/actions/gobo-folder-colour.desktop || { echo "folder colour action not linked"; exit 1; }
# no stray link inside /Mount/Media (USB drives are mounted there; see gobo-install)
[ -L $R/Mount/Media/Media ] && rm -f $R/Mount/Media/Media
# 0.10: eudev's 64-btrfs.rules runs '${exec_prefix}/bin/udevadm' (a configure variable left unexpanded in
# 017.01): "failed to execute" for every btrfs device event, and with a btrfs disk the boot's udev start
# took about 11 s longer. Fixed in the image (dracut copies the rule into the initramfs below).
BTRULE=$(ls $R/Programs/Eudev/*/lib/udev/rules.d/64-btrfs.rules 2>/dev/null | head -n 1)
[ -f "$BTRULE" ] || { echo "no eudev 64-btrfs.rules in the image"; exit 1; }
sed -i 's|\${exec_prefix}/bin/udevadm|/System/Index/bin/udevadm|' "$BTRULE"
grep -q 'exec_prefix' "$BTRULE" && { echo "64-btrfs.rules not fixed"; exit 1; }
grep -q 'RUN+="/System/Index/bin/udevadm trigger' "$BTRULE" || { echo "64-btrfs.rules: unexpected content"; exit 1; }
chroot $R test -x /System/Index/bin/mkfs.btrfs && chroot $R test -x /System/Index/bin/btrfs && chroot $R test -x /System/Index/bin/rsync ||
   { echo "btrfs-progs or rsync not linked in the image"; exit 1; }
echo "== initramfs with the A/B root (dracut module goboab; same modules as the stock image + goboab)"
DRACUT_MODS=$R/Programs/Dracut/Current/lib/dracut/modules.d
ln -sfn /Programs/GoboSpin/Current/share/gobo-update/dracut/90goboab $DRACUT_MODS/90goboab
mount --rbind /sys $R/System/Kernel/Objects && mount --make-rslave $R/System/Kernel/Objects
# 0.9.7: dracut 103's dracut-install climbs from each /sys/devices/platform node with realpath() until the
# result is "/sys/devices". Through GoboLinux's /sys link it is "/System/Kernel/Objects/devices", so the
# loop only ends when realpath() fails on the ever longer path: glibc 2.30's did, 2.38's does not (it
# hung for 80 minutes). So during this dracut run /sys is a real folder with sysfs on it; the link
# comes back right after.
[ "$(readlink $R/sys)" = System/Kernel/Objects ] || { echo "unexpected /sys in the image"; exit 1; }
rm $R/sys && mkdir $R/sys && mount --rbind /sys $R/sys && mount --make-rslave $R/sys
mount --rbind /dev $R/System/Kernel/Devices && mount --make-rslave $R/System/Kernel/Devices
IMG=/Programs/Linux/Current/Resources/Unmanaged/System/Kernel/Boot/initramfs-$KREL.img
chroot $R dracut --kver $KREL --force --no-hostonly --early-microcode -L 4 --add goboab $IMG > $B/dracut.log 2>&1 ||
   { tail -n 20 $B/dracut.log; exit 1; }
umount -R $R/System/Kernel/Devices; umount -R $R/System/Kernel/Objects
umount -R $R/sys && rmdir $R/sys && ln -s System/Kernel/Objects $R/sys
[ "$(readlink $R/sys)" = System/Kernel/Objects ] || { echo "/sys link not restored"; exit 1; }
cp $R$IMG $R/System/Kernel/Boot/initramfs-$KREL.img
chroot $R lsinitrd $IMG > $B/lsinitrd.log
grep -q 'bin/goboab-root' $B/lsinitrd.log && grep -q 'overlay.ko' $B/lsinitrd.log ||
   { echo "goboab missing from the initramfs"; exit 1; }
# 0.10: the btrfs layout - btrfs module, goboab's btrfs path, the fixed udev rule
grep -q '/btrfs.ko' $B/lsinitrd.log || { echo "btrfs module missing from the initramfs"; exit 1; }
GR=$(grep -o '[^ ]*bin/goboab-root$' $B/lsinitrd.log | head -n 1)
chroot $R lsinitrd -f "$GR" $IMG | grep -q 'subvol=@system-' || { echo "the initramfs's goboab-root ($GR) has no btrfs path"; exit 1; }
if grep -q '64-btrfs.rules' $B/lsinitrd.log
then
   chroot $R lsinitrd -f "${BTRULE#$R/}" $IMG | grep -q exec_prefix && { echo "the initramfs has the unfixed 64-btrfs.rules"; exit 1; }
fi
# 0.9.1: processor microcode for both makers at the front of the initramfs, modules of the new kernel
grep -q 'kernel/x86/microcode/GenuineIntel.bin' $B/lsinitrd.log && grep -q 'kernel/x86/microcode/AuthenticAMD.bin' $B/lsinitrd.log ||
   { echo "early microcode missing from the initramfs"; exit 1; }
grep -q "lib/modules/$KREL/" $B/lsinitrd.log || { echo "the initramfs has no modules of $KREL"; exit 1; }

echo "== live medium: kernel $KREL with the stock live initramfs, its modules replaced"
# The ISO starts /isolinux/kernel with /isolinux/initramfs (the BIOS and UEFI menus name these two
# files); the live image now holds only the modules of the new kernel, so both are replaced. The
# stock live initramfs (dracut, dmsquash-live) is kept as it is, except: the modules it carries
# are taken from the new kernel (the same list, plus what they newly depend on), and the
# microcode part in front is the one made above (Intel + AMD).
LIVE=$B/live-initramfs
SKIPCPIO=$R/Programs/Dracut/Current/lib/dracut/skipcpio
[ -x $SKIPCPIO ] || { echo "no skipcpio in the image's dracut"; exit 1; }
rm -rf $LIVE && mkdir -p $LIVE/root
"$XORRISO" -osirrox on -indev "stdio:$ISO" -extract /isolinux/initramfs $LIVE/initramfs.stock > $B/xorriso-extract.log 2>&1 ||
   { tail -n 20 $B/xorriso-extract.log; exit 1; }
chmod 600 $LIVE/initramfs.stock
$SKIPCPIO $LIVE/initramfs.stock | zstd -dc | (cd $LIVE/root && cpio -id --quiet) || { echo "could not unpack the stock live initramfs"; exit 1; }
OLDM=$(ls -d $LIVE/root/Programs/Linux/*/lib/modules/*)
[ -d "$OLDM/kernel" ] || { echo "stock live initramfs: no kernel modules where expected ($OLDM)"; exit 1; }
LIVEOLD=$(basename "${OLDM%/lib/modules/*}")
NEWM=$LIVE/root/Programs/Linux/$KVER/lib/modules/$KREL
SRCM=$R/Programs/Linux/$KVER/lib/modules/$KREL
if [ "$LIVEOLD" != "$KVER" ]
then
   (cd "$OLDM" && find kernel -type f -name '*.ko*') > $LIVE/modules.stock
   awk -v list=$LIVE/modules.stock '
      BEGIN { while ((getline l < list) > 0) want[l] = 1 }
      { m = $1; sub(/:$/, "", m); dep[m] = $0 }
      END {
         do {
            added = 0
            for (m in dep) if (m in want) { n = split(dep[m], a, " "); for (i = 2; i <= n; i++) if (!(a[i] in want)) { want[a[i]] = 1; added = 1 } }
         } while (added)
         for (m in want) print m
      }' $SRCM/modules.dep | LC_ALL=C sort > $LIVE/modules.new
   mkdir -p $NEWM
   gone=0
   while IFS= read -r m
   do
      if [ -f "$SRCM/$m" ]
      then install -D -m 644 "$SRCM/$m" "$NEWM/$m"
      else echo "live initramfs: $m is not in kernel $KREL"; gone=$((gone + 1))
      fi
   done < $LIVE/modules.new
   [ "$gone" -le 15 ] || { echo "live initramfs: $gone modules of the stock list are missing in $KREL"; exit 1; }
   install -m 644 $SRCM/modules.builtin $SRCM/modules.builtin.modinfo $SRCM/modules.order $NEWM/
   rm -rf "$LIVE/root/Programs/Linux/$LIVEOLD"
   depmod -b $LIVE/root/Programs/Linux/$KVER $KREL
   find $LIVE/root -lname "*Programs/Linux/$LIVEOLD/*" > $LIVE/links
   [ -s $LIVE/links ] || { echo "live initramfs: no module link to retarget"; exit 1; }
   while IFS= read -r l
   do t=$(readlink "$l"); ln -sfn "${t/Programs\/Linux\/$LIVEOLD\//Programs/Linux/$KVER/}" "$l"
   done < $LIVE/links
   [ -f $LIVE/root/System/Index/lib/modules/$KREL/modules.dep ] || { echo "live initramfs: the modules of $KREL are not reachable"; exit 1; }
fi
total=$(stat -c %s $R$IMG); rest=$($SKIPCPIO $R$IMG | wc -c)
[ "$rest" -gt 0 ] && [ "$rest" -lt "$total" ] || { echo "the new initramfs has no early microcode part"; exit 1; }
head -c $((total - rest)) $R$IMG > $LIVE/initramfs
(cd $LIVE/root && find . -mindepth 1 -print0 | LC_ALL=C sort -z | cpio -o -0 -H newc --quiet | zstd -q -15 -T0) >> $LIVE/initramfs
cp $LIVE/initramfs $R/gobo-live-initramfs.tmp
chroot $R lsinitrd /gobo-live-initramfs.tmp > $B/lsinitrd-live.log || true
rm -f $R/gobo-live-initramfs.tmp
grep -q "lib/modules/$KREL/kernel/.*squashfs" $B/lsinitrd-live.log && grep -q 'dmsquash-live' $B/lsinitrd-live.log ||
   { echo "the live initramfs is not complete"; exit 1; }
cp $R/System/Kernel/Boot/kernel-$KREL $LIVE/kernel
rm -rf $LIVE/root
ls -l $LIVE
umount $R/proc

echo "== look for the live user and for new users (both are copied from the skeleton)"
for skel in $R/Programs/EnhancedSkel/017.01/Resources/Defaults/Settings/skel $R/Programs/EnhancedSkel/Settings/skel
do [ -d $skel ] && GOBO_APPDIR=$R/System/Index/share/applications sh gobo11/apply.sh $skel system
done

echo "== welcome text"
printf "$(cat welcome.src)\n" > $R/Programs/LiveCD/017.01/Data/Language/Welcome_en_US
# 0.13.11: replace stock 017.01 Live CD "Install GoboLinux.desktop" (which tried to launch the
# broken legacy graphical installer) with "Install GoboRefined" running gobo-install in urxvt.
# Lives under Programs/LiveCD/017.01/Data/Users_gobo/ so it only appears on the Live CD.
LIVE_APPS=$R/Programs/LiveCD/017.01/Data/Users_gobo/.local/share/applications
if [ -d "$LIVE_APPS" ]; then
   rm -f "$LIVE_APPS/Install GoboLinux.desktop"
   cat > "$LIVE_APPS/Install-GoboRefined.desktop" <<'EOF'
[Desktop Entry]
Type=Application
Name=Install GoboRefined
Comment=Install GoboRefined to this computer (runs gobo-install)
Exec=urxvt -title "Install GoboRefined" -e sh -c 'gobo-install; echo ""; echo "Press Enter to close..."; read _'
Icon=/System/Index/share/icons/hicolor/128x128/apps/gobo-install.png
Categories=System;
Terminal=false
EOF
fi

echo "== packing the live image"
# nothing may stay mounted inside the image tree (a stopped earlier run can leave proc behind)
grep -q " $R/" /proc/mounts && { echo "still mounted inside $R:"; grep " $R/" /proc/mounts; exit 1; }
rm -f $B/gobolinux-live.squashfs $OUT
mksquashfs $R $B/gobolinux-live.squashfs -comp zstd -b 131072 -noappend -no-progress > $B/mksquashfs.log

echo "== system update file: the pristine system tree, made the way gobo-install makes slot A"
rm -rf $B/system $UPDATE $B/update.manifest $B/update.trailer
mkdir $B/system
bash $R/Programs/GoboSpin/1.0/bin/gobo-make-system --log $B/make-system.log $B/gobolinux-live.squashfs $B/system
INSTALLED=$(du -sb $B/system | cut -f1)
mksquashfs $B/system $UPDATE -comp zstd -b 131072 -noappend -no-progress -xattrs > $B/mksquashfs-update.log
rm -rf $B/system
IMAGE_SIZE=$(stat -c %s $UPDATE)
{
   echo "GOBOREFINED-UPDATE 2"   # 0.10: format 2 (btrfs layout); 0.9.x gobo-update accepts only 1 and refuses this file
   echo "name=GoboRefined"
   echo "layout=btrfs"
   echo "version=$VERSION"
   echo "image_size=$IMAGE_SIZE"
   echo "image_sha256=$(sha256sum $UPDATE | cut -d' ' -f1)"
   echo "installed_bytes=$INSTALLED"
   echo "created=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
} > $B/update.manifest
openssl dgst -sha256 -sign "$SIGNING_KEY" -out $B/update.sig $B/update.manifest
rm -f "$SIGNING_KEY"
openssl dgst -sha256 -verify $R/Programs/GoboSpin/1.0/share/gobo-update/update-signing.pub.pem \
   -signature $B/update.sig $B/update.manifest
{
   cat $B/update.manifest
   echo "-----BEGIN SIGNATURE-----"
   openssl base64 -A < $B/update.sig; echo
   echo "-----END SIGNATURE-----"
} > $B/update.trailer
[ "$(stat -c %s $B/update.trailer)" -le 8192 ] || { echo "update trailer too long"; exit 1; }
truncate -s 8192 $B/update.trailer
cat $B/update.trailer >> $UPDATE
rm -f $B/update.sig $B/update.trailer
ls -la $UPDATE
sha256sum $UPDATE

echo "== writing the ISO (boot records are replayed from the stock ISO)"
"$XORRISO" -indev "stdio:$ISO" -outdev $OUT \
   -boot_image any replay \
   -rm /gobolinux-live.squashfs /isolinux/kernel /isolinux/initramfs -- \
   -map $B/gobolinux-live.squashfs /gobolinux-live.squashfs \
   -map $LIVE/kernel /isolinux/kernel \
   -map $LIVE/initramfs /isolinux/initramfs \
   -volid GOBOLINUX_LIVE_INSTALLER > $B/xorriso.log 2>&1 || { tail -n 20 $B/xorriso.log; exit 1; }

ls -la $OUT
sha256sum $OUT
echo BUILD-DONE
