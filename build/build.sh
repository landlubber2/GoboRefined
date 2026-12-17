#!/bin/bash
# build/build.sh — build the GoboRefined ISO and update file from this repository.
#
# Run as root on GoboLinux 017.01 (the stock live session or a stock install), from a checkout
# of this repository, with WORK pointing at a folder on a disk with enough free space:
#
#   WORK=/Mount/Build bash build/build.sh            (everything; same as "all")
#
# Commands:  check | fetch | programs | image | all | unmount
#   check     prerequisites only
#   fetch     find/download and verify the stock ISO and every source in build/sources.manifest
#   programs  build the added programs (spin/build-programs.sh steps): stage 1 in a build root
#             over the stock image (glibc 2.30), then stage 2 in a build root on glibc 2.38
#   image     make the ISO and update file (spin/build-iso.sh)
#   unmount   undo the mounts a stopped run left behind
#
# Environment:
#   WORK               work folder (absolute, no spaces)            [/Data/Build/GoboRefined]
#   STAGE2             folder of the stage-2 build root (absolute, no spaces; may be on another
#                      disk; LLVM alone needs several GB)           [$WORK/stage2]
#   ISO                the stock GoboLinux-017.01-x86_64.iso, a file or a DVD device. If unset:
#                      $WORK/sources, then the DVD drive (/dev/sr0), else it is downloaded.
#   VERSION            version written into the image                [spin/build-iso.sh default]
#   GOBO_SIGNING_KEY   private key (PEM) to sign the update file with. Read into memory only
#                      (a copy in /dev/shm, deleted after use); never copied into the image.
#                      A key file that is itself in /dev/shm (handed over in memory) is deleted
#                      when build.sh ends, however it ends (done, error, Ctrl+C, kill -TERM).
#                      If unset, a key pair is generated once in $WORK/keys and reused.
#   REBUILD            program steps to build again even if done, e.g. REBUILD="libfm pcmanfm"
#
# The script is restartable: downloads, finished program steps and the build roots are kept in
# WORK (and STAGE2); a later run skips what is done and still valid (a step is redone when its part
# of spin/build-programs.sh, its sources or its repository files change; every stage-2 step is
# redone when anything in stage 1 changed). See BUILDING.md.
set -euo pipefail

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO=$(cd "$HERE/.." && pwd)
MANIFEST=$HERE/sources.manifest
WORK=${WORK:-/Data/Build/GoboRefined}
CMD=${1:-all}
# 0.10.6: a key handed over in memory (GOBO_SIGNING_KEY=/dev/shm/...) is deleted at the end of
# every run. Before, only build.sh's own copy (TMPKEY) was deleted and the handed-over file stayed
# in /dev/shm until the machine was switched off (found after the 0.10.5 build).
SHMKEY=
case "${GOBO_SIGNING_KEY:-}" in
   /dev/shm/*/*|*/../*|*/..) ;;          # only a file directly in /dev/shm
   /dev/shm/?*) [ -f "$GOBO_SIGNING_KEY" ] && [ ! -L "$GOBO_SIGNING_KEY" ] && SHMKEY=$GOBO_SIGNING_KEY ;;
esac
# until on_exit (below) takes over, an early stop (bad argument, not root, ...) deletes it too;
# a signal ends the script through exit, so the EXIT trap runs
trap '[ -n "$SHMKEY" ] && rm -f "$SHMKEY"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

STOCK_VERSION=017.01
STOCK_ISO_SIZE=2433744896          # bytes of GoboLinux-017.01-x86_64.iso
KVER=$(head -n 1 "$REPO/spin/kernel-version")   # the image's kernel (0.9.1: one place for the version)
KREL=$KVER-Gobo
# 0.9.1: + linux (before rtl8852au, which is built against it), intel-microcode, firefox, ca-bundle
# 0.9.7: + glibc (the C library 2.38; installed next to the build root's 2.30, which stays in use)
# 0.10: + btrfs-progs, rsync (the btrfs A/B layout: mkfs.btrfs, snapshots; gobo-update copies with rsync)
# 0.10.3: + libva, libva-utils (VA-API 1.24 for Chromium/Electron; vainfo)
STEPS="xorriso xrandr inter jetbrains-mono papirus menu-cache libfm pcmanfm pavucontrol lxrandr
       lxdm udevil usb-modeswitch linux rtl8852au onlyoffice copyq gobofiles l3afpad dnsmasq linux-firmware sof-firmware
       sbc pulseaudio-bluetooth intel-microcode firefox ca-bundle glibc btrfs-progs rsync libva libva-utils"
LAST_STEP=libva-utils
# Stage 2 (build-environment jump, 2026-11-20): steps run after STEPS, in the stage-2 build root (the
# stage-1 root with its C library switched to 2.38, as in the image), so current prebuilt tools run.
# Build tools for 0.10.4's Mesa (llvm ... meson), then (0.10.4) the graphics stack: Python modules, SPIRV,
# the SPIR-V/LLVM translator, glslang, Vulkan loader/tools, libdrm, libglvnd, Mesa 26.3.1, glxinfo.
# The image takes LibDRM, LibGLVnd, Mesa, Vulkan-Loader, Vulkan-Tools, Mesa-Demos from the stage-2 root
# (EXTRA2 in spin/build-iso.sh); the build tools stay out of it.
# 0.10.7: + rust (Rust, bindgen, cbindgen for Mesa's NVK; build root only), directly before mesa so the
# cached SPIR-V/glslang steps stay; + cryptsetup 2.8.8 (BitLocker clear-key volumes; into the image).
# 0.10.9 (P5a base refresh): security & network core (zlib..git) after cryptsetup so Mesa stays cached.
# 0.10.10 (P5b base refresh): BlueZ, Dnsmasq 2.93, DBus, GLib/GTK 3, image/XML/SQLite/Archive libs after git.
# 0.10.12 (P5c base refresh): Xorg-Server 21.1 + ABI drivers + Python 3.13 runtime after bluez.
# 0.11.4: Wayland client libs (AppImage compat, X11 desktop), GSettings schemas, minimal GVfs (FTP/SFTP), Stage-2 LibFM (Wi-Fi File Drop sidebar).
# 0.11.6: Stage-2 PCManFM (merged HeaderBar menubar + GoboRefined flat _ [] x buttons).
# 0.11.8: the sound stack: ALSA 1.2.16 (library, UCM profiles, utilities) + PulseAudio 17.0 (docs/audio-stack-plan.md).
# 0.12.0: Unbound 1.26.2 (Private DNS) + hostapd 2.12 for the lab only (eduroam test; never in the image) (docs/network-plan.md).
# 0.13.1 stage 1: seatd 0.9.3 + Cage 0.3.1 with its private wlroots/libinput/libxkbcommon (docs/android-plan.md;
# not in the image yet: the Android test kit takes them from the stage-2 upper folder).
# 0.13.1 stage 2: LXC 7.0.0 + Waydroid 1.6.3 with its private gbinder/dbus-python/PyGObject; Cage's wlroots gains
# the X11 backend (two-monitor window mode). Also not in the image yet (Android test kit 2).
# 0.13.3: Liberation fonts, Intel's VA-API driver iHD (+ GmmLib), Polkit with Duktape and Elogind (session tracking
# only) and the polkit-gnome password window; all into the image (EXTRA2 in spin/build-iso.sh).
# 0.13.8: system-wide libevdev 1.13.7, libinput 1.32.0 and xf86-input-libinput 1.5.0 (replaces legacy synaptics/evdev).
# 0.14.01: optional Wayland Preview session (wayland-protocols, GTK 3 Wayland backend, gtk-layer-shell, swaybg, labwc 0.20.0).
STEPS2="llvm cmake python ninja meson pymods spirv-tools spirv-translator glslang vulkan libdrm libglvnd rust mesa mesa-demos cryptsetup
        zlib expat libwebp freetype openssl11 openssl sudo curl openssh wpa-supplicant nettle libtasn1 gnutls wget git
        dnsmasq2 libpng libjpeg-turbo tiff libxml2 sqlite libarchive p11-kit pcre2 dbus glib atk harfbuzz gdk-pixbuf gtk3 bluez
        xorgproto libxcvt pixman xorg-server xf86-input-evdev xf86-input-synaptics xf86-video-fbdev xf86-video-vesa python313
        wayland gsettings-desktop-schemas gvfs libfm2 pcmanfm2 alsa-lib alsa-ucm-conf alsa-utils pulseaudio unbound hostapd-lab
        seatd cage lxc waydroid liberation-fonts gmmlib intel-media-driver duktape elogind polkit polkit-gnome
        libevdev2 libinput xf86-input-libinput
        wayland-protocols gtk3-wayland gtk-layer-shell swaybg labwc"
LAST_STEP2=labwc
STAGE2_SETUP=1   # change when the way the stage-2 root is made changes (remakes it)

say() { echo "== $*"; }
die() { echo "build.sh: ERROR: $*" >&2; exit 1; }

case "$CMD" in
   check|fetch|programs|image|all|unmount) ;;
   -h|--help|help) sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
   *) die "unknown command '$CMD' (check, fetch, programs, image, all, unmount)" ;;
esac

[ "$(id -u)" = 0 ] || die "run as root (sudo bash build/build.sh)"
[[ "$WORK" =~ ^/[A-Za-z0-9._/-]+$ ]] || die "WORK must be an absolute path without spaces (got '$WORK')"
[ "$(awk '$1 == "linux" { print $2 }' "$MANIFEST")" = "$KVER" ] ||
   die "spin/kernel-version says $KVER, build/sources.manifest pins another kernel (change both)"
[ -f "$MANIFEST" ] && [ -f "$REPO/spin/build-iso.sh" ] && [ -f "$REPO/spin/build-programs.sh" ] ||
   die "$REPO does not look like a GoboRefined checkout"
case "$WORK/" in "$REPO"/*) die "WORK must not be inside the repository checkout" ;; esac
STAGE2=${STAGE2:-$WORK/stage2}
# (at least two path parts, no "..": its upper/, state/ ... are removed when stage 1 changes)
[[ "$STAGE2" =~ ^/[A-Za-z0-9._-]+/[A-Za-z0-9._/-]+$ ]] && [[ "$STAGE2" != *..* ]] && [[ "$STAGE2" != */ ]] ||
   die "STAGE2 must be an absolute path of two or more parts without spaces or '..' (got '$STAGE2')"
case "$STAGE2/" in
   "$REPO"/*) die "STAGE2 must not be inside the repository checkout" ;;
   "$WORK/") die "STAGE2 must not be WORK itself (default: \$WORK/stage2)" ;;
   "$WORK"/buildroot/*|"$WORK"/image/*|"$WORK"/mnt/*|"$WORK"/sources/*|"$WORK"/state/*|"$WORK"/output/*|"$WORK"/logs/*)
      die "STAGE2 must not be inside one of WORK's own folders" ;;
esac

SRCDIR=$WORK/sources
STATE=$WORK/state
BR=$WORK/buildroot/root           # the build root: overlay over the stock image
S2ROOT=$STAGE2/root               # the stage-2 build root: overlay over stage 1's upper + the stock image
IMG=$WORK/image
OUTDIR=$WORK/output
mkdir -p "$WORK" "$SRCDIR" "$STATE" "$WORK/logs" "$OUTDIR"

# one run at a time
exec 9> "$WORK/.lock"
flock -n 9 || die "another build.sh is running with WORK=$WORK"

LOG=$WORK/logs/build-$(date +%Y%m%d-%H%M%S)-$CMD.log
exec > >(tee -a "$LOG") 2>&1
START=$(date +%s)
echo "GoboRefined build ($CMD), $(date -u +%Y-%m-%dT%H:%M:%SZ); repository $REPO; work folder $WORK; log $LOG"

########## mounts ##########################################################################

# umount_below <dir>: every mount point at or below <dir>, deepest first
umount_below() {
   local m
   awk -v d="$1" '$2 == d || index($2, d "/") == 1 { print $2 }' /proc/mounts | sort -r | while read -r m
   do umount "$m" 2>/dev/null || umount -l "$m" 2>/dev/null || echo "could not unmount $m"
   done
}
# every mount point below $WORK and $STAGE2 (the stage-2 root first: stage 1's upper is its lower)
unmount_all() {
   umount_below "$STAGE2"
   umount_below "$WORK"
}
TMPKEY=
on_exit() {
   local rc=$?
   set +e
   [ -n "$TMPKEY" ] && rm -f "$TMPKEY"
   [ -n "$SHMKEY" ] && rm -f "$SHMKEY" && echo "build.sh: deleted the signing key $SHMKEY"
   unmount_all
   if [ $rc -ne 0 ]
   then echo "build.sh: stopped with an error (exit $rc). Fix it and run the same command again: finished parts are kept. Log: $LOG"
   fi
   exit $rc
}
trap on_exit EXIT

if [ "$CMD" = unmount ]
then unmount_all; say "nothing of this build is mounted any more"; exit 0
fi

########## prerequisites ###################################################################

check_prereqs() {
   say "checking prerequisites"
   local missing=() t need_gb free_kb mem_mb fs
   if [ "$(cat /System/Settings/GoboLinuxVersion 2>/dev/null)" != "$STOCK_VERSION" ]
   then missing+=("GoboLinux $STOCK_VERSION (this system says: '$(cat /System/Settings/GoboLinuxVersion 2>/dev/null || echo not GoboLinux)')")
   fi
   [ "$(uname -m)" = x86_64 ] || missing+=("an x86_64 machine")
   for t in wget sha256sum mount umount chroot mksquashfs openssl tar xz bzip2 unzip gcc make \
            luac lsinitrd flock awk sed grep cmp truncate stat df blockdev mountpoint
   do command -v $t > /dev/null || missing+=("the command '$t'")
   done
   for t in overlay squashfs loop
   do modprobe $t 2> /dev/null || true
   done
   grep -qw overlay /proc/filesystems || missing+=("overlay file system support in the kernel")
   grep -qw squashfs /proc/filesystems || missing+=("squashfs support in the kernel")
   # free space (first run: sources + build root + image; later runs: the image part)
   fs=$(stat -f -c %T "$WORK")
   case "$fs" in tmpfs|overlay|overlayfs|ramfs) missing+=("WORK on a real disk ($WORK is on '$fs', i.e. in memory; in the live session mount a scratch disk and set WORK to a folder on it)") ;; esac
   # (after the first run: 20 GB for making the image, 10 GB for the other commands)
   if [ ! -e "$STATE/step-dnsmasq.done" ]; then need_gb=30
   elif [ "$CMD" = image ] || [ "$CMD" = all ]; then need_gb=20
   else need_gb=10
   fi
   free_kb=$(df -Pk "$WORK" | awk 'NR==2 { print $4 }')
   [ "$free_kb" -ge $((need_gb * 1024 * 1024)) ] ||
      missing+=("$need_gb GB free in $WORK (there are $((free_kb / 1024 / 1024)) GB)")
   # a clock far behind breaks make (files "in the future") and TLS downloads
   if [ -n "$(find "$REPO" -maxdepth 2 -newermt 'now + 1 hour' 2> /dev/null | head -n 1)" ]
   then missing+=("a correct clock (files of the checkout are dated in the future; set it, e.g. date -u -s 'YYYY-MM-DD HH:MM:SS')")
   fi
   mem_mb=$(awk '/^MemTotal:/ { print int($2 / 1024) }' /proc/meminfo)
   [ "$mem_mb" -ge 1800 ] || missing+=("at least 2 GB of RAM (there are $mem_mb MB)")
   if [ ${#missing[@]} -gt 0 ]
   then
      echo "Missing:"
      printf '  - %s\n' "${missing[@]}"
      die "prerequisites not met"
   fi
   echo "ok: GoboLinux $STOCK_VERSION, $((free_kb / 1024 / 1024)) GB free in $WORK ($fs), $mem_mb MB RAM"
}

########## downloads #######################################################################

# manifest_line <step>: the manifest lines of a step
manifest_lines() { awk -v s="$1" '$1 == s' "$MANIFEST"; }

need_network() {
   wget -q --spider --timeout=20 https://github.com/ ||
      die "no internet access (wget https://github.com/ failed). In the live session: dhcpcd -b <interface>, e.g. dhcpcd -b enp0s3"
}

# fetch_file <file> <sha256> <url>
fetch_file() {
   local f=$1 sum=$2 url=$3 got
   if [ -f "$SRCDIR/$f" ]
   then
      [ "$(sha256sum < "$SRCDIR/$f" | cut -d' ' -f1)" = "$sum" ] && { echo "ok      $f"; return 0; }
      echo "bad     $f (sha256 differs, downloading again)"
      rm -f "$SRCDIR/$f"
   fi
   echo "get     $f  <- $url"
   wget -nv -c --timeout=60 --tries=10 --retry-connrefused -O "$SRCDIR/$f.part" "$url" || die "download failed: $url"
   got=$(sha256sum < "$SRCDIR/$f.part" | cut -d' ' -f1)
   if [ "$got" != "$sum" ]
   then
      rm -f "$SRCDIR/$f.part"
      die "$f: sha256 is $got, the manifest pins $sum. Not used. (Upstream changed the file, or the download was damaged.)"
   fi
   mv "$SRCDIR/$f.part" "$SRCDIR/$f"
   echo "ok      $f"
}

fetch_sources() {
   say "sources (pinned in build/sources.manifest)"
   local step ver file sum lic url missing=0
   while read -r step ver file sum lic url
   do [ "$step" = iso ] || [ -f "$SRCDIR/$file" ] || missing=1
   done < <(grep -v -e '^#' -e '^[[:space:]]*$' "$MANIFEST")
   [ $missing = 0 ] || need_network
   while read -r step ver file sum lic url
   do
      [ "$step" = iso ] && continue
      [ -n "$url" ] || die "bad manifest line for $step"
      fetch_file "$file" "$sum" "$url"
   done < <(grep -v -e '^#' -e '^[[:space:]]*$' "$MANIFEST")
}

# iso_ok <file or device>: first STOCK_ISO_SIZE bytes have the pinned sha256
iso_ok() {
   local f=$1 size sum
   sum=$(manifest_lines iso | awk '{ print $4 }')
   if [ -b "$f" ]
   then size=$(blockdev --getsize64 "$f" 2> /dev/null || echo 0)
   else size=$(stat -c %s "$f")
   fi
   [ "$size" -ge "$STOCK_ISO_SIZE" ] || return 1
   [ -b "$f" ] || [ "$size" -eq "$STOCK_ISO_SIZE" ] || return 1
   echo "checking the sha256 of $f (about a minute)"
   [ "$(head -c "$STOCK_ISO_SIZE" "$f" | sha256sum | cut -d' ' -f1)" = "$sum" ]
}

resolve_iso() {
   say "stock ISO (GoboLinux $STOCK_VERSION)"
   local file sum url stamp
   file=$(manifest_lines iso | awk '{ print $3 }')
   sum=$(manifest_lines iso | awk '{ print $4 }')
   url=$(manifest_lines iso | awk '{ print $6 }')
   if [ -n "${ISO:-}" ]
   then
      [ -e "$ISO" ] || die "ISO=$ISO does not exist"
   elif [ -f "$SRCDIR/$file" ]
   then ISO=$SRCDIR/$file
   elif [ -b /dev/sr0 ] && iso_ok /dev/sr0
   then ISO=/dev/sr0; echo "using the stock ISO in the DVD drive (/dev/sr0)"; return 0
   else
      need_network
      echo "downloading $url (2.4 GB)"
      fetch_file "$file" "$sum" "$url"
      ISO=$SRCDIR/$file
   fi
   # a file that was checked before (same size and time) is not hashed again
   if [ -f "$ISO" ]
   then
      stamp="$(readlink -f "$ISO") $(stat -c '%s %Y' "$ISO") $sum"
      if [ "$(cat "$STATE/iso.ok" 2>/dev/null)" = "$stamp" ]
      then echo "ok      $ISO (checked before)"; return 0
      fi
   fi
   iso_ok "$ISO" || die "$ISO is not the stock GoboLinux-017.01-x86_64.iso (size or sha256 differs; pinned sha256 $sum)"
   [ -f "$ISO" ] && echo "$stamp" > "$STATE/iso.ok"
   echo "ok      $ISO"
}

mount_stock() {
   mountpoint -q "$WORK/mnt/stock" && return 0
   mkdir -p "$WORK/mnt/iso" "$WORK/mnt/stock"
   mountpoint -q "$WORK/mnt/iso" || mount -o ro "$ISO" "$WORK/mnt/iso" || die "cannot mount $ISO"
   [ -f "$WORK/mnt/iso/gobolinux-live.squashfs" ] || die "$ISO has no gobolinux-live.squashfs"
   mount -t squashfs -o ro,loop "$WORK/mnt/iso/gobolinux-live.squashfs" "$WORK/mnt/stock" ||
      die "cannot mount the stock live image"
   [ -d "$WORK/mnt/stock/Programs/LiveCD" ] || die "the stock live image looks wrong"
}

########## build root and programs #########################################################

mount_buildroot() {
   mount_stock
   umount_below "$S2ROOT"     # the stage-2 root uses this root's upper as a lower layer
   mountpoint -q "$BR" && return 0
   mkdir -p "$WORK/buildroot/upper" "$WORK/buildroot/work" "$BR"
   mount -t overlay overlay \
      -o "lowerdir=$WORK/mnt/stock,upperdir=$WORK/buildroot/upper,workdir=$WORK/buildroot/work" "$BR" ||
      die "cannot mount the build root overlay"
}

# bind_root <root>: /proc, /sys, /dev, the checkout and the sources (read-only) inside a build root
bind_root() {
   local root=$1 pair mp
   for pair in Status:/proc Objects:/sys Devices:/dev
   do
      mp=$root/System/Kernel/${pair%%:*}
      mountpoint -q "$mp" && continue
      mount --rbind "${pair#*:}" "$mp"
      mount --make-rslave "$mp"
   done
   mkdir -p "$root/Data/Build/repo" "$root/Data/Build/src" "$root/Data/Build/work"
   if ! mountpoint -q "$root/Data/Build/repo"
   then mount --bind "$REPO" "$root/Data/Build/repo" && mount -o remount,bind,ro "$root/Data/Build/repo"
   fi
   if ! mountpoint -q "$root/Data/Build/src"
   then mount --bind "$SRCDIR" "$root/Data/Build/src" && mount -o remount,bind,ro "$root/Data/Build/src"
   fi
}

# stage1_fingerprint: what the stage-2 root is made from (stage-1 stamps except linux/rtl8852au,
# which stage 2 never reads — stage 2 compiles against stock Linux-Headers 5.4.15 — plus the switch).
stage1_fingerprint() {
   local s
   for s in $STEPS
   do
      case "$s" in linux|rtl8852au) continue ;; esac
      echo "$s $(cat "$STATE/step-$s.done" 2>/dev/null)"
   done
   cat "$REPO/spin/glibc-switch.sh"
   echo "stage-2 root setup $STAGE2_SETUP"
}

# mount_stage2: mount the stage-2 build root; (re)make it when stage 1 changed. Sets S2FP.
STAGE1_BUILT=no
mount_stage2() {
   local fp it fixed
   mount_stock
   umount_below "$BR"          # stage 1's upper is a lower layer here: it must not be in use
   fp=$(stage1_fingerprint | sha256sum | cut -d' ' -f1)
   if [ "$(cat "$STAGE2/stamp" 2>/dev/null)" != "$fp" ] || [ $STAGE1_BUILT = yes ]
   then
      umount_below "$S2ROOT"
      ! grep -q " $STAGE2/" /proc/mounts || die "something is still mounted below $STAGE2 (run: build.sh unmount)"
      if [ -e "$STAGE2/stamp" ]
      then echo "stage 1 changed: the stage-2 build root is made again (every stage-2 step is redone)"
      fi
      rm -rf "$STAGE2/upper" "$STAGE2/ovl-work" "$STAGE2/state" "$STAGE2/tmp" "$STAGE2/stamp"
   fi
   mkdir -p "$STAGE2/upper" "$STAGE2/ovl-work" "$STAGE2/state" "$STAGE2/tmp" "$S2ROOT"
   if ! mountpoint -q "$S2ROOT"
   then
      mount -t overlay overlay \
         -o "lowerdir=$WORK/buildroot/upper:$WORK/mnt/stock,upperdir=$STAGE2/upper,workdir=$STAGE2/ovl-work" "$S2ROOT" ||
         die "cannot mount the stage-2 build root overlay"
   fi
   bind_root "$S2ROOT"
   if [ ! -e "$STAGE2/stamp" ]
   then
      say "making the stage-2 build root $S2ROOT (C library 2.38)"
      bash "$REPO/spin/glibc-switch.sh" "$S2ROOT" "$S2ROOT" "$STAGE2/tmp" || die "the glibc switch failed in the stage-2 root"
      # gcc 14.2's include-fixed holds fixincludes copies of 2.30's headers (bits/statx.h, floatn.h ...)
      # that break compiles against 2.38's: gcc's own mkheaders makes them again from /usr/include
      # (mkheaders runs fixinc.sh with $CONFIG_SHELL or $SHELL: bash, whatever the caller's shell is)
      it=$(chroot "$S2ROOT" /usr/bin/env -i PATH=/System/Index/bin gcc -print-file-name=install-tools)
      fixed=$(chroot "$S2ROOT" /usr/bin/env -i PATH=/System/Index/bin gcc -print-file-name=include-fixed)
      [ -x "$S2ROOT$it/mkheaders" ] && [ -d "$S2ROOT$fixed" ] || die "gcc's mkheaders or include-fixed not found ($it, $fixed)"
      chroot "$S2ROOT" /usr/bin/env -i PATH=/System/Index/bin:/bin:/usr/bin CONFIG_SHELL=/bin/bash SHELL=/bin/bash \
         /bin/bash -c "cd '$it' && /bin/bash ./mkheaders" > "$WORK/logs/stage2-mkheaders.log" 2>&1 ||
         { tail -n 20 "$WORK/logs/stage2-mkheaders.log"; die "mkheaders failed in the stage-2 root"; }
      ! grep -Eq "No such file|shift count|not found|cannot|rror" "$WORK/logs/stage2-mkheaders.log" ||
         { cat "$WORK/logs/stage2-mkheaders.log"; die "mkheaders reported errors (log: $WORK/logs/stage2-mkheaders.log)"; }
      [ -f "$S2ROOT$fixed/limits.h" ] && [ -f "$S2ROOT$fixed/syslimits.h" ] || die "include-fixed has no limits.h/syslimits.h after mkheaders"
      ! grep -rlq 'Copyright (C) 2018-2019' "$S2ROOT$fixed/bits" 2> /dev/null || die "include-fixed still has 2.30's headers"
      echo "include-fixed made again for glibc 2.38: $(cd "$S2ROOT$fixed" && find . -type f | sort | tr '\n' ' ')"
      mkdir -p "$S2ROOT/Data/Build/work"
      printf '%s\n' '#ifndef _GNU_SOURCE' '#define _GNU_SOURCE' '#endif' '#include <sys/stat.h>' '#include <fcntl.h>' '#include <math.h>' \
         '#include <stdio.h>' '#include <gnu/libc-version.h>' \
         'int main(void) { struct statx s; if (statx(AT_FDCWD, "/", 0, STATX_BASIC_STATS, &s)) return 1;' \
         '   printf("stage-2 gcc: glibc %s, statx ok, %.1f\n", gnu_get_libc_version(), sqrt(4.0)); return 0; }' \
         > "$S2ROOT/Data/Build/work/s2test.c"
      chroot "$S2ROOT" /usr/bin/env -i PATH=/System/Index/bin:/bin:/usr/bin \
         /bin/bash -c 'cd /Data/Build/work && gcc -O2 -Wall -Werror -o s2test s2test.c -lm && ./s2test &&
                       g++ -O2 -x c++ -include cmath -include cstdio -o s2testxx s2test.c && ./s2testxx' ||
         die "the stage-2 root does not compile against glibc 2.38's headers"
      rm -rf "$S2ROOT/Data/Build/work" && mkdir -p "$S2ROOT/Data/Build/work"
      echo "$fp" > "$STAGE2/stamp"
   fi
   S2FP=$fp
}

# step_inputs <step>: everything a step depends on (its hash decides whether it is redone)
step_inputs() {
   local s=$1 bp=$REPO/spin/build-programs.sh
   sed -n '1,/^case "\$1" in$/p' "$bp"
   awk -v s="$s)" '$0 == s { p = 1 } p { print } p && /^   ;;$/ { exit }' "$bp"
   manifest_lines "$s"
   case "$s" in
      menu-cache) manifest_lines libfm ;;
      libfm)      cat "$REPO/spin/patches/libfm-1.2.5-gobo.patch" ;;
      pcmanfm)    cat "$REPO/spin/patches/pcmanfm-1.2.5-gobo.patch" ;;
      udevil)     cat "$REPO/spin/patches/udevil-0.4.4-gobo-monitor.patch" ;;
      usb-modeswitch) cat "$REPO/spin/gobo-wifi-switch" ;;
      linux|rtl8852au) cat "$REPO/spin/kernel-version"   # 0.9.4: + the GoboHide patch (a change rebuilds)
                       cat "$REPO/spin/patches/linux-6.12.16-gobohide.patch" ;;
      glibc)      cat "$REPO"/spin/patches/glibc-2.38-branch-*.patch ;;
      lxdm)       find "$REPO/spin/lxdm" -type f | LC_ALL=C sort | xargs cat ;;
      gobofiles)  find "$REPO/spin/gobofiles" -type f | LC_ALL=C sort | xargs cat ;;
      python313)  manifest_lines python ;;
      elogind)    manifest_lines pymods ;;   # MarkupSafe for Jinja2 (build only)
      hostapd-lab) manifest_lines hostapd ;;
      seatd)      cat "$REPO/spin/patches/seatd-0.9.3-gobo-dev-link.patch" ;;
      cage)       cat "$REPO/spin/android/gobo-cage-hello.c" "$REPO/spin/patches/cage-0.3.1-gobo-one-output.patch" ;;
      lxc)        cat "$REPO/spin/patches/lxc-7.0.0-gobo-paths.patch" ;;
      waydroid)   cat "$REPO/spin/patches/waydroid-1.6.3-gobo-firewall.patch" "$REPO/spin/patches/waydroid-1.6.3-gobo-lxc.patch" ;;
      libfm2)     manifest_lines libfm
                  cat "$REPO/spin/patches/libfm-1.2.5-gobo.patch"
                  cat "$REPO/spin/patches/libfm-1.2.5-gobo-drop.patch" ;;
      pcmanfm2)   manifest_lines pcmanfm
                  cat "$REPO/spin/patches/pcmanfm-1.2.5-gobo.patch"
                  cat "$REPO/spin/patches/pcmanfm-1.2.5-gobo-headerbar.patch"
                  cat "$REPO/spin/patches/pcmanfm-1.2.5-gobo-desktop-drag.patch" ;;
   esac
   case " $STEPS2 " in *" $s "*) cat "$REPO/spin/stage2-lib.sh" ;; esac   # stage-2 helpers
}

# run_step <root> <step>: one step of spin/build-programs.sh, chrooted into <root>
run_step() {
   local root=$1 s=$2 slog=$WORK/logs/step-$2.log
   rm -rf "$root/Data/Build/work" && mkdir -p "$root/Data/Build/work"
   # a clean environment plus GoboLinux's own environment cache (as a root login has it)
   if ! chroot "$root" /usr/bin/env -i HOME=/Users/root USER=root LOGNAME=root TERM=dumb SHELL=/bin/bash \
         PATH=/System/Index/bin:/System/Index/sbin:/bin:/usr/bin \
         SRC=/Data/Build/src WORK=/Data/Build/work SPIN=/Data/Build/repo/spin \
         /bin/bash -c '[ -f /System/Environment/Cache ] && . /System/Environment/Cache; cd /Data/Build/work &&
                       exec bash /Data/Build/repo/spin/build-programs.sh "$1"' step "$s" > "$slog" 2>&1
   then
      tail -n 25 "$slog"
      die "program step '$s' failed (full log: $slog)"
   fi
   grep -q "^STEP-DONE $s\$" "$slog" || die "program step '$s' did not finish (log: $slog)"
   rm -rf "$root/Data/Build/work" && mkdir -p "$root/Data/Build/work"
}

build_programs() {
   say "programs (spin/build-programs.sh, inside the build root $BR)"
   mount_buildroot
   bind_root "$BR"
   local s h t0 force=" ${REBUILD:-} "
   for s in $STEPS
   do
      h=$(step_inputs "$s" | sha256sum | cut -d' ' -f1)
      if [ "$(cat "$STATE/step-$s.done" 2>/dev/null)" = "$h" ] && [[ "$force" != *" $s "* ]]
      then echo "done    $s"; continue
      fi
      # LibFM is built "extra only" by menu-cache, PCManFM links against LibFM: redo what follows
      case "$s" in
         menu-cache) rm -f "$STATE/step-libfm.done" "$STATE/step-pcmanfm.done" ;;
         linux)      rm -f "$STATE/step-rtl8852au.done" ;;   # the driver is built against it
         libfm)      rm -f "$STATE/step-pcmanfm.done" ;;
      esac
      rm -f "$STATE/step-$s.done"
      t0=$(date +%s)
      echo "build   $s ..."
      run_step "$BR" "$s"
      case "$s" in
         linux|rtl8852au) ;;
         *) STAGE1_BUILT=yes ;;
      esac
      echo "$h" > "$STATE/step-$s.done"
      echo "done    $s ($(( $(date +%s) - t0 )) s)"
   done
   [ -x "$BR/Data/Build/xorriso-inst/bin/xorriso" ] || die "xorriso was not built"
   build_stage2
}

# stage 2: STEPS2 in the stage-2 build root. A step's hash = its inputs + the stage-1 fingerprint +
# the hash of the stage-2 step before it (a change redoes that step and every later one).
build_stage2() {
   [ -n "$STEPS2" ] || return 0
   say "programs, stage 2 (inside the glibc 2.38 build root $S2ROOT)"
   local fs free_kb
   mkdir -p "$STAGE2"
   fs=$(stat -f -c %T "$STAGE2")
   case "$fs" in tmpfs|overlay|overlayfs|ramfs) die "STAGE2=$STAGE2 is on '$fs' (in memory); put it on a real disk" ;; esac
   if [ ! -e "$STAGE2/state/step-llvm.done" ]
   then
      free_kb=$(df -Pk "$STAGE2" | awk 'NR==2 { print $4 }')
      [ "$free_kb" -ge $((15 * 1024 * 1024)) ] ||
         die "stage 2 needs 15 GB free in $STAGE2 (there are $((free_kb / 1024 / 1024)) GB; set STAGE2 to a folder on another disk)"
   fi
   mount_stage2
   local s h prev=$S2FP t0 force=" ${REBUILD:-} "
   for s in $STEPS2
   do
      h=$( { step_inputs "$s"; echo "stage 1: $S2FP"; echo "before: $prev"; } | sha256sum | cut -d' ' -f1)
      prev=$h
      if [ "$(cat "$STAGE2/state/step-$s.done" 2>/dev/null)" = "$h" ] && [[ "$force" != *" $s "* ]]
      then echo "done    $s (stage 2)"; continue
      fi
      rm -f "$STAGE2/state/step-$s.done"
      t0=$(date +%s)
      echo "build   $s (stage 2) ..."
      run_step "$S2ROOT" "$s"
      echo "$h" > "$STAGE2/state/step-$s.done"
      echo "done    $s (stage 2, $(( $(date +%s) - t0 )) s)"
   done
   umount_below "$S2ROOT"
}

########## image ###########################################################################

default_version() {
   sed -n 's/^VERSION=\${VERSION:-\([0-9A-Za-z.-]*\)}$/\1/p' "$REPO/spin/build-iso.sh" | head -n 1
}

prepare_key() {
   say "update signing key"
   local projpub=$REPO/spin/ab/update-signing.pub.pem
   TMPKEY=$(umask 077; mktemp /dev/shm/gobo-build-key.XXXXXXXX)
   if [ -n "${GOBO_SIGNING_KEY:-}" ]
   then
      [ -r "$GOBO_SIGNING_KEY" ] || die "GOBO_SIGNING_KEY=$GOBO_SIGNING_KEY cannot be read"
      cat "$GOBO_SIGNING_KEY" > "$TMPKEY"
      KEY_FROM="your key (GOBO_SIGNING_KEY)"
   else
      if [ ! -s "$WORK/keys/update-signing.pem" ]
      then
         (umask 077; mkdir -p "$WORK/keys"
          openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:3072 -out "$WORK/keys/update-signing.pem" 2> /dev/null) ||
            die "could not generate a key pair"
         echo "generated a new key pair: $WORK/keys/update-signing.pem (private, mode 600)"
      fi
      cat "$WORK/keys/update-signing.pem" > "$TMPKEY"
      KEY_FROM="the key generated for this work folder ($WORK/keys/update-signing.pem)"
   fi
   openssl pkey -in "$TMPKEY" -noout 2> /dev/null || die "the signing key is not a private key openssl can read"
   openssl pkey -in "$TMPKEY" -pubout -out "$IMG/update-signing.pub.pem" 2> /dev/null
   if cmp -s <(tr -d '\r' < "$projpub") "$IMG/update-signing.pub.pem"
   then KEY_PROJECT=yes
   else KEY_PROJECT=no
   fi
   echo "signing with $KEY_FROM; project key: $KEY_PROJECT"
}

build_image() {
   local v=${VERSION:-$(default_version)}
   [[ "$v" =~ ^[0-9A-Za-z.-]+$ ]] || die "bad VERSION '$v'"
   say "image GoboRefined $v (spin/build-iso.sh)"
   mount_buildroot
   [ -x "$BR/Data/Build/xorriso-inst/bin/xorriso" ] && [ -e "$STATE/step-$LAST_STEP.done" ] ||
      die "the programs are not built yet (run: build.sh programs)"
   # 0.10.4: the graphics stack comes from the stage-2 root (its upper folder: the programs built there)
   [ -e "$STAGE2/state/step-$LAST_STEP2.done" ] && [ -d "$STAGE2/upper/Programs" ] ||
      die "the stage-2 programs are not built yet (run: build.sh programs; STAGE2=$STAGE2)"
   umount_below "$S2ROOT"
   # a fresh copy-on-write layer over the stock image every time
   mountpoint -q "$IMG/rootfs" && umount -R "$IMG/rootfs"
   ! grep -q " $IMG/" /proc/mounts || die "something is still mounted below $IMG (run: build.sh unmount)"
   rm -rf "$IMG"
   mkdir -p "$IMG/upper" "$IMG/ovl-work" "$IMG/rootfs"
   mount -t overlay overlay -o "lowerdir=$WORK/mnt/stock,upperdir=$IMG/upper,workdir=$IMG/ovl-work" "$IMG/rootfs" ||
      die "cannot mount the image overlay"
   prepare_key
   B=$IMG R=$IMG/rootfs REPO=$REPO PROGRAMS_FROM=$BR PROGRAMS2_FROM=$STAGE2/upper ISO=$ISO VERSION=$v \
      XORRISO=$BR/Data/Build/xorriso-inst/bin/xorriso SIGNING_KEY=$TMPKEY PUBKEY=$IMG/update-signing.pub.pem \
      bash "$REPO/spin/build-iso.sh"
   rm -f "$TMPKEY"; TMPKEY=
   grep -q " $IMG/rootfs/" /proc/mounts && die "build-iso.sh left mounts inside the image tree"
   local n=GoboRefined-$v
   rm -f "$OUTDIR/$n".*
   mv "$IMG/$n.iso" "$IMG/$n.update" "$OUTDIR/"
   cp "$IMG/update-signing.pub.pem" "$OUTDIR/$n.update-signing.pub.pem"
   (cd "$OUTDIR" && sha256sum "$n.iso" > "$n.iso.sha256" && sha256sum "$n.update" > "$n.update.sha256")
   # the big intermediate files are not needed any more (logs stay in $IMG)
   umount "$IMG/rootfs"
   rm -rf "$IMG/upper" "$IMG/ovl-work" "$IMG/gobolinux-live.squashfs"
   cp "$LOG" "$OUTDIR/$n.build.log"
   say "done"
   ls -l "$OUTDIR"
   cat "$OUTDIR/$n.iso.sha256" "$OUTDIR/$n.update.sha256"
   echo
   if [ "$KEY_PROJECT" = yes ]
   then echo "The update file is signed with the project's key: it applies to every GoboRefined install."
   else
      echo "NOTE: the update file is signed with $KEY_FROM."
      echo "      Systems installed from THIS build's ISO accept updates signed with that key only;"
      echo "      official GoboRefined installs will refuse this update file, and this build's"
      echo "      systems will refuse official update files. Keep the private key to sign later"
      echo "      updates (GOBO_SIGNING_KEY=...). Its public key: $OUTDIR/$n.update-signing.pub.pem"
   fi
}

########## main ############################################################################

check_prereqs
case "$CMD" in
   check)    [ -e "$STATE/iso.ok" ] || echo "(the stock ISO is checked by 'fetch')" ;;
   fetch)    resolve_iso; fetch_sources ;;
   programs) resolve_iso; fetch_sources; build_programs ;;
   image)    resolve_iso; build_image ;;
   all)      resolve_iso; fetch_sources; build_programs; build_image ;;
esac
T=$(( $(date +%s) - START ))
say "finished '$CMD' in $((T / 60)) min $((T % 60)) s; disk use in $WORK (and $STAGE2):"
{ du -shx "$WORK"/* "$WORK/buildroot/upper" 2> /dev/null || true; } | sed 's/^/   /'
[ -d "$STAGE2/upper" ] && { du -shx "$STAGE2/upper" 2> /dev/null || true; } | sed 's/^/   /'
{ df -h "$WORK" "$STAGE2" 2> /dev/null || true; } | sed "s/^/   /"
exit 0
