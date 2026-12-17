#!/bin/bash
# Build the programs GoboRefined adds to the stock GoboLinux 017.01 image, one step at a time,
# GoboLinux style: each one goes to /Programs/<Name>/<Version> (settings in
# /Programs/<Name>/Settings) and is activated with SymlinkProgram. Run as root on a 017.01
# system. build/build.sh runs every step, in order, inside its own build root (a chroot of the
# stock image), so nothing here touches the computer the build runs on.
#
#   bash build-programs.sh <step>
#
# Steps, in this order (later ones need earlier ones):
#   xorriso xrandr inter jetbrains-mono papirus menu-cache libfm pcmanfm pavucontrol lxrandr
#   lxdm udevil usb-modeswitch rtl8852au onlyoffice copyq gobofiles l3afpad dnsmasq linux-firmware
#   sof-firmware
# (menu-cache builds LibFM "extra only" first, so libfm and pcmanfm must follow it.)
#
# Environment:
#   SRC   folder holding the downloaded sources (file names as in build/sources.manifest;
#         build/build.sh downloads and checks them). Default /Data/Build/src3.
#   WORK  scratch folder for unpacked sources. Default /Data/Build/work3.
#   SPIN  the repository's spin/ folder (patches, LXDM theme, gobo-wifi-switch, gobofiles).
#         Default: the folder this script is in.
set -e
SRC=${SRC:-/Data/Build/src3}
WORK=${WORK:-/Data/Build/work3}
SPIN=${SPIN:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}
[ -d "$SPIN/patches" ] || { echo "SPIN=$SPIN is not the repository's spin/ folder"; exit 1; }
mkdir -p $WORK

# need <file>...: the sources must be there (build/build.sh fetches them)
need() {
   local f
   for f in "$@"
   do [ -f "$SRC/$f" ] || { echo "missing source $SRC/$f (run build/build.sh fetch)"; exit 1; }
   done
}
# gcc 14 turns several old warnings into errors; these 2016-era sources need them as warnings again
CF="-O2 -fcommon -Wno-error=incompatible-pointer-types -Wno-error=implicit-function-declaration -Wno-error=int-conversion"

# gobo_configure <Name> <Version> [extra configure options...]
gobo_configure() {
   local name=$1 ver=$2; shift 2
   ./configure --prefix=/Programs/$name/$ver \
      --sysconfdir=/Programs/$name/Settings \
      --localstatedir=/Data/Variable \
      --mandir=/Programs/$name/$ver/share/man \
      --disable-static "$@"
}

# unpack <tarball> [<folder it unpacks to>]: fresh source tree, cd into it
unpack() {
   local t=$1 d=${2:-}
   need $t
   [ -n "$d" ] || d=$(basename $t | sed -E 's/\.tar\.(xz|gz|bz2)$//')
   rm -rf $WORK/$d
   tar xf $SRC/$t -C $WORK
   cd $WORK/$d
}

# resources <Name> <Version> <Summary> <Licence> <Homepage>: Resources for data-only programs
resources() {
   local P=/Programs/$1/$2
   mkdir -p $P/Resources
   echo x86_64 > $P/Resources/Architecture
   : > $P/Resources/Dependencies
   printf '[Name] %s\n[Summary] %s\n[License] %s\n[Homepage] %s\n' "$1" "$3" "$4" "$5" > $P/Resources/Description
   ln -sfn $2 /Programs/$1/Current
}

# finish <Name> <Version> <Description>: make install, Resources, Current link, SymlinkProgram
finish() {
   local name=$1 ver=$2
   make -j2
   make install
   [ "$(type -t post_install)" = function ] && post_install
   ln -sfn $ver /Programs/$name/Current
   mkdir -p /Programs/$name/$ver/Resources
   echo "$3" > /Programs/$name/$ver/Resources/Description
   if [ -d /Programs/$name/Settings ]
   then
      mkdir -p /Programs/$name/$ver/Resources/Defaults
      rm -rf /Programs/$name/$ver/Resources/Defaults/Settings
      cp -a /Programs/$name/Settings /Programs/$name/$ver/Resources/Defaults/Settings
   fi
   SymlinkProgram $name $ver | tail -n 1
}

case "$1" in
xorriso)
   # GNU xorriso, only a build tool (writes the ISO; 017.01 has no ISO authoring tool).
   # Not part of the image: installed to /Data/Build/xorriso-inst.
   unpack xorriso-1.5.6.pl02.tar.gz xorriso-1.5.6
   ./configure --prefix=/Data/Build/xorriso-inst
   make -j2
   make install
   /Data/Build/xorriso-inst/bin/xorriso -version | head -n 1
   ;;
xrandr)
   # the xrandr command (017.01 ships only the XRandR library); needed by displays.sh and LxRandr
   unpack xrandr-1.5.2.tar.xz
   ./configure --prefix=/Programs/XRandR-Tool/1.5.2
   finish XRandR-Tool 1.5.2 "xrandr command-line tool (X.Org), built from source."
   ;;
inter)
   # Inter 4.1, the static TTFs of the text family (Light to Bold, with italics)
   need Inter-4.1.zip
   P=/Programs/Inter/4.1 D=$WORK/inter
   rm -rf $D $P && mkdir -p $D $P/share/fonts/Inter $P/doc
   unzip -q $SRC/Inter-4.1.zip -d $D
   for w in Light Regular Medium SemiBold Bold
   do
      [ $w = Regular ] && it=Italic || it=${w}Italic
      install -m 644 $D/extras/ttf/Inter-$w.ttf $D/extras/ttf/Inter-$it.ttf $P/share/fonts/Inter/
   done
   install -m 644 $D/LICENSE.txt $P/doc/LICENSE
   resources Inter 4.1 "Inter UI typeface (static TTF, text family)" "SIL Open Font License 1.1" "https://rsms.me/inter/"
   SymlinkProgram Inter 4.1 | tail -n 1
   ;;
jetbrains-mono)
   need JetBrainsMono-2.304.zip
   P=/Programs/JetBrains-Mono/2.304 D=$WORK/jbmono
   rm -rf $D $P && mkdir -p $D $P/share/fonts/JetBrainsMono $P/doc
   unzip -q $SRC/JetBrainsMono-2.304.zip -d $D
   for s in Regular Italic Medium MediumItalic Bold BoldItalic
   do install -m 644 $D/fonts/ttf/JetBrainsMono-$s.ttf $P/share/fonts/JetBrainsMono/
   done
   install -m 644 $D/OFL.txt $P/doc/LICENSE
   resources JetBrains-Mono 2.304 "JetBrains Mono monospace typeface" "SIL Open Font License 1.1" "https://www.jetbrains.com/lp/mono/"
   SymlinkProgram JetBrains-Mono 2.304 | tail -n 1
   ;;
papirus)
   # Papirus, Papirus-Dark, Papirus-Light: only the sizes 16-64 (no 8, 18, 42, 84, 96, 128,
   # no @2x HiDPI folders); index.theme lists only the folders that are kept.
   unpack papirus-icon-theme-20260801.tar.gz
   P=/Programs/Papirus-Icon-Theme/20260801
   rm -rf $P && mkdir -p $P/share/icons $P/doc
   for t in Papirus Papirus-Dark Papirus-Light
   do
      mkdir -p $P/share/icons/$t
      for s in 16x16 22x22 24x24 32x32 48x48 64x64
      do if [ -d $t/$s ]; then cp -a $t/$s $P/share/icons/$t/; fi
      done
      awk -F= '
         /^Directories=/ {
            n = split($2, a, ","); s = ""
            for (i = 1; i <= n; i++) { split(a[i], b, "/"); if (b[1] ~ /^(16|22|24|32|48|64)x/) s = s (s == "" ? "" : ",") a[i] }
            print "Directories=" s; next }
         /^ScaledDirectories=/ { print "ScaledDirectories="; next }
         { print }' $t/index.theme > $P/share/icons/$t/index.theme
   done
   install -m 644 AUTHORS LICENSE $P/doc/
   resources Papirus-Icon-Theme 20260801 "Papirus icon theme (sizes 16-64 only, no HiDPI @2x)" "GPL-3.0" "https://github.com/PapirusDevelopmentTeam/papirus-icon-theme"
   SymlinkProgram Papirus-Icon-Theme 20260801 | tail -n 1
   for t in Papirus Papirus-Dark Papirus-Light
   do gtk-update-icon-cache -q -f $P/share/icons/$t || true
   done
   ;;
menu-cache)
   # menu-cache needs libfm-extra (part of libfm, built "extra only" first; the libfm step replaces it)
   unpack libfm-1.2.5.tar.xz
   gobo_configure LibFM 1.2.5 --with-extra-only
   finish LibFM 1.2.5 "File management library used by PCManFM (GTK 3 build)."
   unpack menu-cache-1.0.2.tar.xz
   gobo_configure Menu-Cache 1.0.2 --libexecdir=/Programs/Menu-Cache/1.0.2/lib CFLAGS="$CF"
   finish Menu-Cache 1.0.2 "Freedesktop.org menu cache library and daemon (LXDE)."
   ;;
libfm)
   unpack libfm-1.2.5.tar.xz
   # 0.6 (spin/patches/libfm-1.2.5-gobo.patch, served by vm/serve.js): fixed "USB drives"
   # side-pane entry + one entry per mounted stick; folder icons from <folder>/.directory
   # (folder colours); only files on the home file system go to the trash (others: asked,
   # then deleted for good). Custom actions are on again (0.6, folder colours): the tarball
   # ships the C files generated from Vala, so no Vala compiler is needed. 0.10.8: the file
   # menu's actions in a fixed order (Install, Extract here, Extract to folder, Compress, ...);
   # a double click on an executable AppImage outside ~/Applications asks gobo-install-app --ask
   # ("Install or just run once?") instead of the stock "Execute?" question.
   patch -p1 < $SPIN/patches/libfm-1.2.5-gobo.patch
   gobo_configure LibFM 1.2.5 --with-gtk=3 --disable-exif CFLAGS="$CF"
   grep -q '^#define HAVE_ACTIONS 1' config.h
   finish LibFM 1.2.5 "File management library used by PCManFM (GTK 3 build)."
   # the shortcut editor is not useful as a menu entry (after "make install": the lab build
   # once wrote this before it, which only worked because the file was there from a build before)
   grep -q '^NoDisplay=true' /Programs/LibFM/1.2.5/share/applications/lxshortcut.desktop ||
      echo "NoDisplay=true" >> /Programs/LibFM/1.2.5/share/applications/lxshortcut.desktop
   ;;
pcmanfm)
   unpack pcmanfm-1.2.5.tar.xz
   # 0.6 (spin/patches/pcmanfm-1.2.5-gobo.patch): simple search on Ctrl+F and a toolbar
   # button ("this folder only" / "this folder and all folders inside it"); the old dialog
   # stays as Tools -> Advanced Search (Ctrl+Shift+F). Desktop mode (0.6, desktop icons): a right
   # click on an empty spot runs $GOBO_DESKTOP_MENU_COMMAND (Awesome's menu; Ctrl+right click =
   # PCManFM's own), and the icon area follows _NET_WORKAREA read directly (set by the look).
   # 0.10.8: folders opened from other programs, the desktop, the USB notice and the Files button
   # become tabs of the file manager window of the current desktop; "Move Tab to New Window" in
   # the tab's right-click menu and tabs dragged out of the window (GtkNotebook detachable tabs)
   patch -p1 < $SPIN/patches/pcmanfm-1.2.5-gobo.patch
   gobo_configure PCManFM 1.2.5 --with-gtk=3 CFLAGS="$CF"
   finish PCManFM 1.2.5 "Lightweight file manager (GTK 3 build)."
   # Awesome owns the wallpaper: hide the "Desktop Preferences" entry (it manages desktop icons)
   echo "NoDisplay=true" >> /Programs/PCManFM/1.2.5/share/applications/pcmanfm-desktop-pref.desktop
   ;;
pavucontrol)
   unpack pavucontrol-4.0.tar.xz
   gobo_configure PaVuControl 4.0 --disable-lynx CXXFLAGS="-O2 -std=c++11"
   finish PaVuControl 4.0 "PulseAudio volume control window."
   ;;
lxrandr)
   unpack lxrandr-0.3.1.tar.xz
   gobo_configure LxRandr 0.3.1 --enable-gtk3 CFLAGS="$CF"
   finish LxRandr 0.3.1 "Monitor configuration tool (LXDE, GTK 3 build)."
   # "video-display" is not found by the Awesome menu in Papirus-Dark; use the settings icon
   sed -i "s/^Icon=.*/Icon=preferences-desktop-display/" /Programs/LxRandr/0.3.1/share/applications/lxrandr.desktop
   ;;
lxdm)
   # LXDM installs its settings straight into /etc/lxdm and /etc/pam.d; move them into
   # /Programs/LXDM/Settings (SymlinkProgram links them back) and replace them with the
   # spin's files from spin/lxdm.
   post_install() {
      local S=/Programs/LXDM/Settings
      mkdir -p $S/lxdm $S/pam.d
      mv /etc/lxdm/* $S/lxdm/ && rmdir /etc/lxdm
      rm -f /etc/pam.d/lxdm
      local F=$SPIN/lxdm
      install -m 640 $F/lxdm.conf $S/lxdm/lxdm.conf
      install -m 755 $F/Xsession $S/lxdm/Xsession
      install -m 755 $F/PostLogout $S/lxdm/PostLogout
      install -m 644 $F/pam.d-lxdm $S/pam.d/lxdm
      local T=/Programs/LXDM/0.5.3/share/lxdm/themes
      rm -rf $T/Gobo11 && cp -a $T/Industrial $T/Gobo11
      rm -f $T/Gobo11/wave.svg $T/Gobo11/gtkrc $T/Gobo11/greeter.ui
      install -m 644 $F/Gobo11/* $T/Gobo11/
      # 0.10.8: with the list of accounts (more than 3) LXDM stretches the row; keep the name
      # label and the password field at their own height, centred
      for id in login_entry prompt
      do
         sed -i "/<object class=\"Gtk[A-Za-z]*\" id=\"$id\">/a\                            <property name=\"valign\">center</property>" $T/Gobo11/greeter-gtk3.ui
         grep -A1 "id=\"$id\"" $T/Gobo11/greeter-gtk3.ui | grep -q 'name="valign">center' || { echo "greeter-gtk3.ui: $id not centred"; exit 1; }
      done
   }
   unpack lxdm-0.5.3.tar.xz
   gobo_configure LXDM 0.5.3 --enable-gtk3 --with-pam --disable-consolekit \
      --libexecdir=/Programs/LXDM/0.5.3/lib CFLAGS="$CF"
   finish LXDM 0.5.3 "Lightweight X11 display manager (GTK 3 build, PAM, no ConsoleKit)."
   ;;
udevil)
   # USB sticks without udisks/gvfs/polkit (0.5): udevil is a small setuid mount helper,
   # devmon (shell script, same package) the automounter started from ~/.xinitrc.
   post_install() {
      local C=/Programs/Udevil/Settings/udevil/udevil.conf
      # Mount under /Mount/Media/<label> (GoboLinux's place for removable media; /media links there).
      # GoboLinux's /dev is /System/Kernel/Devices, which udevil sees after resolving links.
      # The kernel's exfat and ntfs3 drivers do not take the FUSE-only options of the stock file.
      sed -i \
         -e 's|^allowed_media_dirs = .*|allowed_media_dirs = /Mount/Media, /media, /run/media/$USER|' \
         -e 's|^allowed_devices = .*|allowed_devices = /dev/*, /System/Kernel/Devices/*|' \
         -e 's|^default_options_exfat .*|default_options_exfat     = nosuid, noexec, nodev, noatime, fmask=0133, dmask=0022, uid=$UID, gid=$GID, iocharset=utf8|' \
         -e 's|^default_options_ntfs .*|default_options_ntfs      = nosuid, noexec, nodev, noatime, fmask=0133, dmask=0022, uid=$UID, gid=$GID, iocharset=utf8|' \
         $C
      chown root:root $C && chmod 644 $C
      chmod 4755 /Programs/Udevil/0.4.4/bin/udevil
      # The 6.12 kernel has only the ntfs3 driver; its legacy "ntfs" type mounts read-only.
      # mount(8) runs /sbin/mount.<type> helpers, so "ntfs" is sent to ntfs3 (read-write).
      mkdir -p /Programs/Udevil/0.4.4/sbin
      printf '%s\n' '#!/bin/sh' \
         '# udevil/devmon mount NTFS as "ntfs"; use the read-write ntfs3 kernel driver instead.' \
         'exec /bin/mount -i -t ntfs3 "$@"' > /Programs/Udevil/0.4.4/sbin/mount.ntfs
      chmod 755 /Programs/Udevil/0.4.4/sbin/mount.ntfs
   }
   unpack udevil-0.4.4.tar.gz
   # libudev ignores "udev" event monitors on GoboLinux (/dev is a link, not a devtmpfs mount),
   # so devmon never heard of new drives: listen to kernel events and wait for udevd instead.
   # (spin/patches/udevil-0.4.4-gobo-monitor.patch)
   patch -p1 < $SPIN/patches/udevil-0.4.4-gobo-monitor.patch
   gobo_configure Udevil 0.4.4 --disable-systemd CFLAGS="$CF"
   finish Udevil 0.4.4 "Mounts removable drives as a normal user (setuid helper) and devmon automounter."
   ;;
usb-modeswitch)
   # Realtek Wi-Fi USB adapters (TP-Link Archer TX20U Plus, ...) first appear as a "driver CD"
   # with ID 0bda:1a2b and must be switched to Wi-Fi mode. Only the usb_modeswitch binary is
   # installed (no Tcl dispatcher, no data package): our own udev rule calls it for 0bda:1a2b.
   V=2.6.1 P=/Programs/USB-ModeSwitch/2.6.1
   unpack usb-modeswitch-2.6.1.tar.bz2
   make usb_modeswitch CFLAGS="-O2"
   rm -rf $P && mkdir -p $P/bin $P/share/man/man1 $P/lib/udev/rules.d $P/Resources
   install -m 755 usb_modeswitch $P/bin/
   install -m 644 usb_modeswitch.1 $P/share/man/man1/
   # 0.6: the rule starts gobo-wifi-switch (spin/gobo-wifi-switch): it
   # leaves udev at once, waits, retries the switch and logs to /var/log/gobo-wifi-switch.log.
   # (0.5 ran usb_modeswitch straight from the rule; on the real PC nothing happened, while the
   # same command typed later worked.) The desktop session runs it too (sudo rule: build-iso.sh).
   bash -n $SPIN/gobo-wifi-switch
   install -m 755 $SPIN/gobo-wifi-switch $P/bin/gobo-wifi-switch
   cat > $P/lib/udev/rules.d/40-gobo-realtek-wifi.rules <<'RULES'
# GoboRefined: Realtek Wi-Fi USB adapters (e.g. TP-Link Archer TX20U Plus) first show up
# as a virtual "driver CD" with ID 0bda:1a2b. Switch them (gobo-wifi-switch ejects the CD in
# the background, with retries), so the adapter re-appears with its Wi-Fi ID (e.g. 2357:013f,
# handled by the 8852au driver), and keep devmon from mounting the CD.
# Two triggers: the USB device itself, and its CD drive once usb-storage has set it up
# (gobo-wifi-switch runs one copy at a time; the second finds nothing left to do).
# Rules are read from /usr/lib/udev/rules.d (= /System/Index/lib/udev/rules.d), where
# SymlinkProgram links this file; "add" also matches the coldplug at boot (Eudev's Udev task).
ACTION=="add", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="0bda", ATTR{idProduct}=="1a2b", RUN+="/System/Index/bin/gobo-wifi-switch --udev"
ACTION=="add", SUBSYSTEM=="block", KERNEL=="sr*", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="1a2b", RUN+="/System/Index/bin/gobo-wifi-switch --udev"
SUBSYSTEM=="block", ATTRS{idVendor}=="0bda", ATTRS{idProduct}=="1a2b", ENV{UDISKS_PRESENTATION_NOPOLICY}="1", ENV{UDISKS_IGNORE}="1"
RULES
   echo "Switches USB devices out of their 'driver CD' mode (binary only, spin udev rule + gobo-wifi-switch for Realtek Wi-Fi)." > $P/Resources/Description
   ln -sfn $V /Programs/USB-ModeSwitch/Current
   SymlinkProgram USB-ModeSwitch $V | tail -n 1
   ;;
rtl8852au)
   # Out-of-tree driver for RTL8852AU/RTL8832AU USB Wi-Fi (TP-Link Archer TX20U Plus 2357:013f/0141);
   # the 6.12 kernel's rtw89 has no USB support. Built against the image's own kernel tree.
   # The kernel tree lacks include/config/kernel.release, so KERNELRELEASE is passed by hand,
   # and the driver's Makefile is used through kbuild directly (it needs TopDIR for that).
   # Source: GitHub's archive of commit 865ab0f (same files as a git checkout of that commit).
   # 0.9.1: against the kernel of the step "linux" (version in spin/kernel-version), which stays
   # next to the build root's own stock kernel (/Programs/Linux/Current is not changed here).
   KVER=$(head -n 1 $SPIN/kernel-version); KREL=$KVER-Gobo
   REV=865ab0f V=20240506 P=/Programs/RTL8852AU/20240506
   KM=/Programs/Linux/$KVER/lib/modules/$KREL
   [ -f $KM/build/Module.symvers ] || { echo "kernel $KREL is not built (step linux)"; exit 1; }
   FULL=865ab0fa91471d595c283d2f3db323f7f15455f5
   unpack rtl8852au-$FULL.tar.gz rtl8852au-$FULL
   # Newer 6.12.y kernels carry the 6.13 change that gives cfg80211's set_monitor_channel a
   # "struct net_device *dev" argument; the driver (2024) does not know it. Add the (unused)
   # argument when this kernel's header has it.
   if grep -A1 '(\*set_monitor_channel)' $KM/build/include/net/cfg80211.h | grep -q 'struct net_device \*dev'; then
      sed -i 's/^static int cfg80211_rtw_set_monitor_channel(struct wiphy \*wiphy$/&, struct net_device *dev/' os_dep/linux/ioctl_cfg80211.c
      grep -q '^static int cfg80211_rtw_set_monitor_channel(struct wiphy \*wiphy, struct net_device \*dev$' os_dep/linux/ioctl_cfg80211.c \
         || { echo "could not adapt set_monitor_channel to this kernel"; exit 1; }
   fi
   make -j2 LD=ld.bfd -C $KM/build M=$PWD KERNELRELEASE=$KREL TopDIR=$PWD CONFIG_RTL8852AU=m modules
   [ "$(modinfo -F vermagic ./8852au.ko | cut -d' ' -f1)" = "$KREL" ] || { echo "8852au.ko is not for $KREL"; exit 1; }
   rm -rf $P && mkdir -p $P/lib/modules/$KREL/updates $P/Resources $P/doc
   install -m 644 8852au.ko $P/lib/modules/$KREL/updates/
   cp README.md $P/doc/
   echo "Realtek RTL8852AU/RTL8832AU USB Wi-Fi driver (lwfinger/rtl8852au $REV) for kernel $KREL." > $P/Resources/Description
   ln -sfn $V /Programs/RTL8852AU/Current
   # /System/Index/lib/modules is a link into the Linux program, so SymlinkProgram cannot
   # merge modules: link the .ko into the kernel's "updates" directory instead.
   mkdir -p $KM/updates
   ln -sfn /Programs/RTL8852AU/Current/lib/modules/$KREL/updates/8852au.ko $KM/updates/8852au.ko
   depmod -b /Programs/Linux/$KVER $KREL
   ;;
linux)
   # 0.9.1: the newest kernel of the 6.12 long-term series (the stock image has 6.12.16 from
   # February 2025), built with the stock kernel's own configuration; "make olddefconfig" gives
   # options that are new since 6.12.16 their default. Laid out like the stock Linux program:
   # lib/modules/<release>, kernel and System.map under Resources/Unmanaged/System/Kernel/Boot,
   # and a "build" tree with what compiling a driver against this kernel needs (headers, scripts,
   # Module.symvers: not the whole source as the stock program has, which was 756 MB).
   # The version is the one line of spin/kernel-version. /Programs/Linux/Current of the build
   # root stays the stock kernel; spin/build-iso.sh switches the image over.
   # The compile takes 1-2 hours on 2 processors. The tree is unpacked outside the scratch folder
   # (/Data/Build/linux-<version>) so that a stopped or repeated run goes on where it was; it is
   # removed at the end unless the file /Data/Build/keep-linux-tree exists.
   # 0.9.3: apply upstream GoboHide (Recipes Linux/6.12.16/01-gobohide.patch). Without it the
   # FHS compatibility links (/bin, /etc, /usr, ...) show again — the point of GoboLinux.
   KVER=$(head -n 1 $SPIN/kernel-version); KREL=$KVER-Gobo
   OLDV=6.12.16 OLD=/Programs/Linux/6.12.16 P=/Programs/Linux/$KVER
   [[ "$KVER" =~ ^6\.12\.[0-9]+$ ]] || { echo "spin/kernel-version: '$KVER' is not a 6.12.y version"; exit 1; }
   [ "$KVER" != "$OLDV" ] || { echo "spin/kernel-version is the stock kernel"; exit 1; }
   need linux-$KVER.tar.xz
   T=/Data/Build/linux-$KVER
   if [ ! -f $T/.gobo-unpacked ]
   then
      rm -rf $T
      tar xf $SRC/linux-$KVER.tar.xz -C /Data/Build
      : > $T/.gobo-unpacked
   fi
   cd $T
   if [ ! -f .gobo-gobohide-applied ]
   then
      patch -p1 < $SPIN/patches/linux-6.12.16-gobohide.patch > /Data/Build/linux-gobohide-patch.log 2>&1 || {
         echo "GoboHide patch failed on linux-$KVER (see /Data/Build/linux-gobohide-patch.log)";
         tail -n 40 /Data/Build/linux-gobohide-patch.log; exit 1; }
      # reused tree from a build without GoboHide: drop old objects so namei/readdir rebuild
      if [ -f .config ]
      then make LD=ld.bfd clean > /Data/Build/linux-clean-after-gobohide.log 2>&1 || true
      fi
      : > .gobo-gobohide-applied
   fi
   [ -f .config ] || cp $OLD/lib/modules/$OLDV-Gobo/build/.config .config
   # (the image's "ld" is the gold linker, which cannot link a kernel: GNU ld by name)
   make LD=ld.bfd olddefconfig > /Data/Build/linux-olddefconfig.log 2>&1 || { tail -n 20 /Data/Build/linux-olddefconfig.log; exit 1; }
   # GoboHide defaults to y in the patch; force it if olddefconfig left it unset
   if ! grep -q '^CONFIG_GOBOHIDE_FS=y$' .config
   then
      sed -i '/CONFIG_GOBOHIDE_FS/d' .config
      echo 'CONFIG_GOBOHIDE_FS=y' >> .config
      make LD=ld.bfd olddefconfig > /Data/Build/linux-olddefconfig-gobohide.log 2>&1 || {
         tail -n 20 /Data/Build/linux-olddefconfig-gobohide.log; exit 1; }
   fi
   grep -q '^CONFIG_GOBOHIDE_FS=y$' .config || { echo "CONFIG_GOBOHIDE_FS=y missing after olddefconfig"; exit 1; }
   [ "$(make -s LD=ld.bfd kernelrelease)" = "$KREL" ] || { echo "the kernel calls itself $(make -s LD=ld.bfd kernelrelease), expected $KREL"; exit 1; }
   echo "compiling Linux $KREL with $(nproc) jobs (log: /Data/Build/linux-make.log in the build root)"
   make LD=ld.bfd -j$(nproc) bzImage modules > /Data/Build/linux-make.log 2>&1 || { grep -B 5 -A 5 -m 3 'Error ' /Data/Build/linux-make.log; tail -n 30 /Data/Build/linux-make.log; exit 1; }
   rm -rf $P && mkdir -p $P/Resources/Unmanaged/System/Kernel/Boot $P/doc/linux-$KVER
   make -s LD=ld.bfd INSTALL_MOD_PATH=$P modules_install > /Data/Build/linux-modules-install.log 2>&1 || { tail -n 30 /Data/Build/linux-modules-install.log; exit 1; }
   KM=$P/lib/modules/$KREL
   [ -f $KM/modules.dep ] && [ -d $KM/kernel ] || { echo "modules_install left no modules in $KM"; exit 1; }
   UB=$P/Resources/Unmanaged/System/Kernel/Boot
   install -m 644 arch/x86/boot/bzImage $UB/kernel-$KREL
   install -m 644 System.map $UB/System.map-$KREL
   ln -s kernel-$KREL $UB/kernel
   ln -s System.map-$KREL $UB/System.map
   # the "build" tree: what compiling an out-of-tree module needs
   rm -rf $KM/build $KM/source && mkdir -p $KM/build
   b=$KM/build
   install -m 644 .config Makefile Module.symvers System.map $b/
   install -D -m 644 kernel/Makefile $b/kernel/Makefile
   install -D -m 644 arch/x86/Makefile $b/arch/x86/Makefile
   cp -a scripts $b/
   install -D -m 755 tools/objtool/objtool $b/tools/objtool/objtool
   cp -a include $b/
   cp -a arch/x86/include $b/arch/x86/
   install -D -m 644 arch/x86/kernel/asm-offsets.s $b/arch/x86/kernel/asm-offsets.s
   find . -name 'Kconfig*' -not -path './Documentation/*' | while IFS= read -r f; do install -D -m 644 "$f" "$b/$f"; done
   find $b -type f \( -name '*.o' -o -name '.*.cmd' -o -name '*.a' \) -delete
   find -L $b -type l -delete 2>/dev/null || true
   # never the key the modules were signed with (made for this build only)
   rm -f $b/certs/signing_key.pem $b/certs/signing_key.x509
   ln -s build $KM/source
   chown -R root:root $P
   # Resources: as the stock program, with this version's source
   for f in Architecture Dependencies BuildDependencies Description UseFlags UnmanagedFiles
   do if [ -f $OLD/Resources/$f ]; then cp $OLD/Resources/$f $P/Resources/$f; fi
   done
   echo "[File] https://cdn.kernel.org/pub/linux/kernel/v6.x/linux-$KVER.tar.xz" > $P/Resources/PackageSource
   if [ -d $OLD/bin ]; then cp -a $OLD/bin $P/bin; fi
   install -m 644 COPYING README $P/doc/linux-$KVER/
   # a marker for spin/build-iso.sh: this tree is complete
   echo "$KREL" > $P/Resources/GoboRefinedKernel
   du -sh $P $KM/kernel $KM/build
   cd /
   if [ ! -e /Data/Build/keep-linux-tree ]; then rm -rf $T; fi
   ;;
intel-microcode)
   # 0.9.1: Intel's processor microcode updates (security and stability fixes the processor
   # loads at every start). dracut puts them, with AMD's from linux-firmware, at the front of
   # the initramfs ("early microcode"). Data only; Intel's licence allows redistribution.
   V=20261110 P=/Programs/Intel-Microcode/20261110
   D=Intel-Linux-Processor-Microcode-Data-Files-microcode-$V
   unpack intel-microcode-$V.tar.gz $D
   rm -rf $P && mkdir -p $P/lib/firmware/intel-ucode $P/share/doc/intel-microcode
   install -m 644 intel-ucode/* $P/lib/firmware/intel-ucode/
   install -m 644 license releasenote.md $P/share/doc/intel-microcode/
   [ "$(ls $P/lib/firmware/intel-ucode | wc -l)" -ge 50 ] || { echo "intel-ucode: too few files"; exit 1; }
   chown -R root:root $P
   resources Intel-Microcode $V "Intel processor microcode updates (loaded early at every start)" \
      "Intel microcode licence (redistributable; share/doc/intel-microcode/license)" "https://github.com/intel/Intel-Linux-Processor-Microcode-Data-Files"
   du -sh $P
   ;;
firefox)
   # 0.9.1: the current Firefox ESR (extended support release: security fixes without feature
   # changes), Mozilla's official Linux x86_64 build, laid out like the stock Firefox 136.0
   # program (package/ = the tarball, bin/firefox = the stock launcher, menu entry and icon).
   # Its own updater is switched off (programs are read-only here; a new version comes with a
   # system update). Profiles made by the stock 136.0 open in it (it is newer).
   V=153.7.0esr P=/Programs/Firefox/153.7.0esr OLD=/Programs/Firefox/136.0_bin
   need firefox-$V.tar.xz
   [ -x $OLD/bin/firefox ] && [ -f $OLD/share/applications/firefox.desktop ] || { echo "the stock Firefox program looks different"; exit 1; }
   rm -rf $P && mkdir -p $P/bin $P/Resources $P/share/applications $P/share/icons
   tar xf $SRC/firefox-$V.tar.xz -C $P
   mv $P/firefox $P/package
   [ -x $P/package/firefox ] && [ -f $P/package/libxul.so ] || { echo "unexpected Firefox tarball layout"; exit 1; }
   chown -R root:root $P
   chmod -R go-w $P
   mkdir -p $P/package/distribution
   printf '%s\n' '{' '  "policies": {' '    "DisableAppUpdate": true' '  }' '}' > $P/package/distribution/policies.json
   # Launcher. Left alone, the ESR build starts an empty profile of its own ("default-esr") next
   # to the one the stock Firefox 136 used, and the bookmarks seem gone. So: one fixed profile,
   # ~/.mozilla/firefox/goborefined-esr, made at the first start as a copy of the person's old
   # default profile (bookmarks, passwords, history, add-ons). The old profile is not touched:
   # after a rollback the old Firefox opens it as before (it refuses profiles of a newer version).
   cat > $P/bin/firefox <<'LAUNCHER'
#!/bin/bash
# GoboRefined launcher for Firefox ESR (see spin/build-programs.sh, step firefox).
pkgdir=$(readlink -f $(dirname $(which firefox))/../package)
for a in "$@"
do case "$a" in
      -P|--P|-profile|--profile|-ProfileManager|--ProfileManager|-v|--version|-h|--help) exec "$pkgdir/firefox" "$@" ;;
   esac
done
[ -n "$HOME" ] || exec "$pkgdir/firefox" "$@"
base="$HOME/.mozilla/firefox"
prof="$base/goborefined-esr"
if [ ! -d "$prof" ]
then
   mkdir -p "$base"
   old=
   if [ -f "$base/profiles.ini" ]
   then
      # the profile marked Default=1 (the stock image's skeleton has one: gobolinux017.01.default)
      rel=$(awk -F= '/^\[/ { if (d && p != "") { print p; exit } p = ""; d = 0 }
                     $1 == "Path" { p = $2 } $1 == "Default" && $2 == "1" { d = 1 }
                     END { if (d && p != "") print p }' "$base/profiles.ini" | head -n 1)
      case "$rel" in
         "") ;;
         /*) old="$rel" ;;
         *)  old="$base/$rel" ;;
      esac
   fi
   [ -n "$old" ] && [ -f "$old/places.sqlite" ] || old=
   tmp="$prof.new.$$"
   rm -rf "$tmp"
   if [ -n "$old" ] && cp -a "$old" "$tmp" 2>/dev/null
   then rm -f "$tmp/lock" "$tmp/.parentlock"
   else rm -rf "$tmp"; mkdir -p "$tmp"
   fi
   chmod 700 "$tmp"
   mv "$tmp" "$prof" 2>/dev/null || rm -rf "$tmp"
fi
[ -d "$prof" ] || exec "$pkgdir/firefox" "$@"
exec "$pkgdir/firefox" --profile "$prof" "$@"
LAUNCHER
   chmod 755 $P/bin/firefox
   bash -n $P/bin/firefox
   install -m 644 $OLD/share/applications/firefox.desktop $P/share/applications/firefox.desktop
   # the ESR build names its windows "firefox-esr"
   sed -i 's/^StartupWMClass=.*/StartupWMClass=firefox-esr/' $P/share/applications/firefox.desktop
   install -m 644 $P/package/browser/chrome/icons/default/default128.png $P/share/icons/firefox.png
   for f in Architecture Dependencies Description UseFlags Wrappers
   do if [ -f $OLD/Resources/$f ]; then cp $OLD/Resources/$f $P/Resources/$f; fi
   done
   echo "[File] https://ftp.mozilla.org/pub/firefox/releases/$V/linux-x86_64/en-US/firefox-$V.tar.xz" > $P/Resources/PackageSource
   ln -sfn $V /Programs/Firefox/Current
   $P/package/firefox --version
   ;;
ca-bundle)
   # 0.9.1: current certificate authorities (Mozilla's list as published by the curl project).
   # Only a carrier: spin/build-iso.sh copies the file over the image's old bundle files.
   V=2026-11-05 P=/Programs/CA-Bundle/2026-11-05
   need cacert-$V.pem
   rm -rf $P && mkdir -p $P/share/ca-bundle
   install -m 644 $SRC/cacert-$V.pem $P/share/ca-bundle/ca-bundle.crt
   [ "$(grep -c 'BEGIN CERTIFICATE' $P/share/ca-bundle/ca-bundle.crt)" -ge 100 ] || { echo "ca-bundle: too few certificates"; exit 1; }
   resources CA-Bundle $V "Certificate authorities trusted for TLS (Mozilla's list, from curl.se)" "MPL-2.0" "https://curl.se/docs/caextract.html"
   ;;
onlyoffice)
   # ONLYOFFICE Desktop Editors (AGPL-3.0), the official x64 binary tarball (needs only glibc 2.17;
   # the image has 2.30). Downloaded from the ONLYOFFICE GitHub releases into $SRC.
   V=10.0.0 P=/Programs/OnlyOffice/10.0.0
   T=onlyoffice-desktopeditors-x64-$V.tar.xz
   need $T
   rm -rf $WORK/onlyoffice && mkdir -p $WORK/onlyoffice && tar xJf $SRC/$T -C $WORK/onlyoffice
   cd $WORK/onlyoffice
   rm -rf $P && mkdir -p $P/bin $P/lib $P/share $P/Resources
   cp -a opt/onlyoffice/desktopeditors $P/lib/desktopeditors
   cp -a usr/share/icons usr/share/doc usr/share/licenses $P/share/
   # launcher: their script, pointed at /Programs/OnlyOffice/Current instead of /opt, and using
   # the window manager's title bar (under Awesome its own title bar's restore button does nothing)
   sed -e 's|/opt/onlyoffice/desktopeditors|/Programs/OnlyOffice/Current/lib/desktopeditors|g' \
       -e 's|^exec $APP_PATH/DesktopEditors "$@"|exec $APP_PATH/DesktopEditors --system-title-bar "$@"|' \
      usr/bin/onlyoffice-desktopeditors > $P/bin/onlyoffice-desktopeditors
   grep -q -e '--system-title-bar "\$@"' $P/bin/onlyoffice-desktopeditors
   chmod 755 $P/bin/onlyoffice-desktopeditors
   # menu entry (Office category). Plain text, Markdown and PDF stay with the editors/viewers
   # that already open them; OnlyOffice is offered for office formats.
   mkdir -p $P/share/applications
   sed -e 's|/usr/bin/onlyoffice-desktopeditors|onlyoffice-desktopeditors|g' \
       -e '/^MimeType=/s#text/plain;##; /^MimeType=/s#text/markdown;##; /^MimeType=/s#application/pdf;##' \
       usr/share/applications/onlyoffice-desktopeditors.desktop > $P/share/applications/onlyoffice-desktopeditors.desktop
   echo "ONLYOFFICE Desktop Editors: documents, spreadsheets, presentations (official binary build)." > $P/Resources/Description
   ln -sfn $V /Programs/OnlyOffice/Current
   SymlinkProgram OnlyOffice $V | tail -n 1
   gtk-update-icon-cache -q -f /System/Index/share/icons/hicolor || true
   update-desktop-database -q /System/Index/share/applications 2>/dev/null || true
   ;;
copyq)
   # 0.6: clipboard history (Win+Shift+V shows it in the look's own popup, spin/cliphist.lua).
   # CopyQ 6.4.0 is the last release series that builds with Qt 5.14 and cmake 3.16 (7.x wants
   # Qt 5.15+). No KDE Frameworks on the image: Qt's own notifications instead of KNotifications.
   # Source: https://github.com/hluk/CopyQ/archive/refs/tags/v6.4.0.tar.gz -> $SRC/CopyQ-6.4.0.tar.gz
   V=6.4.0 P=/Programs/CopyQ/6.4.0
   need CopyQ-$V.tar.gz
   rm -rf $WORK/CopyQ-$V && tar xzf $SRC/CopyQ-$V.tar.gz -C $WORK
   # X11 only: its Wayland clipboard needs extra-cmake-modules, Wayland and QtWaylandClient,
   # none of which the image has. Drop that part (it is used only when not running on X11).
   cd $WORK/CopyQ-$V/src/platform/x11
   sed -i '/^# Wayland clipboard/,/^list(APPEND copyq_LIBRARIES systemclipboard)/d' x11platform.cmake
   sed -i -e '/#include "systemclipboard\/waylandclipboard.h"/d' \
      -e 's|m_selectionSupported = WaylandClipboard::instance()->isSelectionSupported();|m_selectionSupported = false;|' \
      -e '/connect(WaylandClipboard::instance(), &WaylandClipboard::changed,/,+1d' \
      -e 's|WaylandClipboard::instance()->setMimeData(data, qmode);|delete data;|' \
      -e 's|return WaylandClipboard::instance()->mimeData( modeToQClipboardMode(mode) );|return DummyClipboard::mimeData(mode);|' \
      x11platformclipboard.cpp
   ! grep -q -e WaylandClipboard -e systemclipboard x11platformclipboard.cpp x11platform.cmake
   mkdir -p $WORK/CopyQ-$V/build && cd $WORK/CopyQ-$V/build
   # Qt 5.14 was built for prefix /usr; its cmake files then want /usr/mkspecs, /usr/plugins...,
   # which the image does not have (/usr holds only links). Temporary links for the build only.
   # (/usr/plugins already exists, holding webkit/: link Qt's plugin directories one by one)
   tmp_links=
   trap 'rm -f $tmp_links' EXIT
   for d in mkspecs qml $(cd /Programs/Qt/Current && ls -d plugins/*)
   do [ -e /usr/$d ] || { ln -s /Programs/Qt/Current/$d /usr/$d; tmp_links="$tmp_links /usr/$d"; }
   done
   cmake .. -DCMAKE_INSTALL_PREFIX=$P -DCMAKE_BUILD_TYPE=Release -DWITH_TESTS=OFF \
      -DWITH_NATIVE_NOTIFICATIONS=OFF -DPLUGIN_INSTALL_PREFIX=$P/lib/copyq/plugins
   make -j2
   rm -rf $P && make install
   mkdir -p $P/Resources
   echo "CopyQ clipboard manager: keeps the last copied texts and pictures (used by the desktop's Win+Shift+V)." > $P/Resources/Description
   # no autostart entry from the program itself (~/.xinitrc starts it), menu entry kept
   rm -rf $P/etc
   ln -sfn $V /Programs/CopyQ/Current
   SymlinkProgram CopyQ $V | tail -n 1
   ;;
gobofiles)
   # 0.6: the spin's own file tools (sources in spin/gobofiles/):
   # gobo-trash (Trash window, GTK 3, C), gobo-trash-purge (all deleting from the Trash, age
   # limit), gobo-folder-colour + the PCManFM menu entry "Folder colour..." (libfm custom action).
   V=0.6 P=/Programs/GoboFiles/0.6
   rm -rf $WORK/gobofiles && cp -r $SPIN/gobofiles $WORK/gobofiles
   cd $WORK/gobofiles
   for s in gobo-trash-purge gobo-folder-colour; do bash -n $s; done
   gcc -O2 -Wall -o gobo-trash gobo-trash.c $(pkg-config --cflags --libs gtk+-3.0)
   rm -rf $P && mkdir -p $P/bin $P/share/applications $P/share/file-manager/actions $P/Resources
   install -m 755 gobo-trash gobo-trash-purge gobo-folder-colour $P/bin/
   install -m 644 gobo-trash.desktop $P/share/applications/gobo-trash.desktop
   install -m 644 gobo-folder-colour.action.desktop $P/share/file-manager/actions/gobo-folder-colour.desktop
   echo "GoboRefined file tools: Trash window with automatic clean-up, folder colours for PCManFM." > $P/Resources/Description
   ln -sfn $V /Programs/GoboFiles/Current
   SymlinkProgram GoboFiles $V | tail -n 1
   ;;
dnsmasq)
   # 0.8.2: DHCP (and DNS forwarding) for the devices that join the Wi-Fi hotspot (Settings >
   # Hotspot; started by gobo-hotspot with its own command line, never as a system service).
   # Plain Makefile, no dependencies. Source: https://thekelleys.org.uk/dnsmasq/dnsmasq-2.91.tar.xz
   V=2.91 P=/Programs/Dnsmasq/2.91
   need dnsmasq-$V.tar.xz
   rm -rf $WORK/dnsmasq-$V && tar xf $SRC/dnsmasq-$V.tar.xz -C $WORK
   cd $WORK/dnsmasq-$V
   make -j2 PREFIX=$P COPTS="-O2"
   rm -rf $P && make install PREFIX=$P
   mkdir -p $P/Resources $P/share/doc
   cp COPYING $P/share/doc/dnsmasq-COPYING
   echo "dnsmasq: small DHCP and DNS server (gives addresses to devices on the Wi-Fi hotspot)." > $P/Resources/Description
   ln -sfn $V /Programs/Dnsmasq/Current
   SymlinkProgram Dnsmasq $V | tail -n 1
   ;;
l3afpad)
   # 0.8.1: plain text editor (GTK 3 fork of Leafpad), the default for text/plain (apply.sh)
   unpack l3afpad-0.8.18.1.11.tar.gz
   ./autogen.sh
   ./configure --prefix=/Programs/L3afpad/0.8.18.1.11
   finish L3afpad 0.8.18.1.11 "L3afpad: simple GTK 3 text editor (Leafpad fork)."
   ;;
linux-firmware)
   # 0.8.4: current firmware collection from kernel.org (017.01 ships linux-firmware 20250309):
   # newer Wi-Fi, Bluetooth, GPU and audio firmware for recent laptops. Installed the way its own
   # "make install-zst" does (copy-firmware.sh --zstd: the 6.12 kernel loads .zst firmware), into
   # /Programs/Linux-Firmware/20261019/lib/firmware; build-iso.sh replaces the stock version with it.
   # Left out (not for x86_64 PCs, 476 MB): qcom (Qualcomm phone/ARM SoCs), mellanox (Spectrum
   # switch ASICs), mrvl/prestera (Marvell switches), netronome, qed, liquidio (server NICs),
   # dpaa2 (NXP ARM networking). Files of the stock 20250309 set that upstream has since dropped
   # are kept (copied from the stock image), so nothing the image had goes missing.
   V=20261019 P=/Programs/Linux-Firmware/20261019 OLD=/Programs/Linux-Firmware/20250309-GIT/lib/firmware
   need linux-firmware-$V.tar.xz
   rm -rf $WORK/linux-firmware-$V $P && tar xf $SRC/linux-firmware-$V.tar.xz -C $WORK
   cd $WORK/linux-firmware-$V
   mkdir -p $P/lib/firmware $P/share/doc/linux-firmware
   sh ./copy-firmware.sh --zstd $P/lib/firmware > $WORK/copy-firmware.log 2>&1 ||
      { tail -n 20 $WORK/copy-firmware.log; exit 1; }
   cp -a WHENCE README.md LICENSE* LICENSES $P/share/doc/linux-firmware/ 2>/dev/null ||
      cp -a WHENCE LICEN* $P/share/doc/linux-firmware/
   F=$P/lib/firmware
   rm -rf $F/qcom $F/mellanox $F/mrvl/prestera $F/netronome $F/qed $F/liquidio $F/dpaa2
   # links that pointed into the trees left out
   find $F -xtype l -delete
   # Sound Open Firmware comes from sof-bin (step sof-firmware), the regulatory database from
   # wireless-regdb (GoboSpin): never two versions of the same file
   rm -rf $F/intel/sof $F/intel/sof-tplg $F/intel/sof-ipc4 $F/intel/sof-ipc4-lib $F/intel/sof-ipc4-tplg $F/intel/sof-ace-tplg
   rm -f $F/regulatory.db $F/regulatory.db.p7s $F/regulatory.db.zst $F/regulatory.db.p7s.zst
   if [ -d $OLD ]
   then
      kept=0
      while IFS= read -r f
      do
         [ -e "$F/$f" ] || [ -e "$F/$f.zst" ] || [ -e "$F/${f%.zst}" ] || [ -L "$F/$f" ] || { mkdir -p "$F/$(dirname "$f")"; cp -a "$OLD/$f" "$F/$f"; kept=$((kept + 1)); }
      done < <(cd $OLD && find . \( -type f -o -type l \) ! -path './qcom/*' ! -path './mellanox/*' ! -path './mrvl/prestera/*' \
                  ! -path './netronome/*' ! -path './qed/*' ! -path './liquidio/*' ! -path './dpaa2/*' ! -path './intel/sof*' | sed 's#^\./##')
      echo "kept $kept files of the stock 20250309 set that upstream dropped"
      find $F -xtype l -delete
   fi
   chown -R root:root $P
   resources Linux-Firmware $V "Firmware for devices supported by the Linux kernel (linux-firmware from kernel.org)" \
      "Various redistributable licences (see share/doc/linux-firmware/WHENCE)" "https://git.kernel.org/pub/scm/linux/kernel/git/firmware/linux-firmware.git"
   du -sh $P
   ;;
sof-firmware)
   # 0.8.4: Sound Open Firmware for Intel laptops (Tiger Lake and newer need it for the built-in
   # speakers/microphones; 017.01 ships SOF 1.4.2 from 2020, which has no Tiger Lake firmware).
   # Official release tarball of thesofproject/sof-bin, installed the way its install.sh does
   # (every sof* tree under lib/firmware/intel, relative links kept: IPC3 "sof"/"sof-tplg" and
   # IPC4 "sof-ipc4"/"sof-ipc4-lib"/"sof-ipc4-tplg"/"sof-ace-tplg"); the debugging tools are
   # left out. Data only. Replaces the stock SOF-Firmware 1.4.2 in the image (build-iso.sh).
   V=2026.09.2 P=/Programs/SOF-Firmware/2026.09.2
   need sof-bin-$V.tar.gz
   rm -rf $WORK/sof-bin-$V $P && tar xzf $SRC/sof-bin-$V.tar.gz -C $WORK
   mkdir -p $P/lib/firmware/intel $P/share/doc/sof-firmware
   for d in $WORK/sof-bin-$V/sof*
   do cp -a $d $P/lib/firmware/intel/
   done
   for f in LICENCE.Intel LICENCE.NXP Notice.NXP README.Intel README.md manifest.txt
   do install -m 644 $WORK/sof-bin-$V/$f $P/share/doc/sof-firmware/
   done
   # what Tiger Lake laptops with an HDA codec load (kernel 6.12: IPC3 by default)
   for f in sof/sof-tgl.ri sof-tplg/sof-hda-generic-2ch.tplg sof-ipc4/tgl/sof-tgl.ri sof-ace-tplg
   do [ -e $P/lib/firmware/intel/$f ] || { echo "sof-bin: $f missing"; exit 1; }
   done
   chown -R root:root $P
   resources SOF-Firmware $V "Sound Open Firmware (Intel audio DSP firmware and topologies)" \
      "BSD-3-Clause (Intel/NXP firmware release licence, see share/doc/sof-firmware)" "https://github.com/thesofproject/sof-bin"
   du -sh $P
   ;;
sbc)
   # 0.8.5: the SBC codec library (Bluetooth A2DP audio), needed by PulseAudio's Bluetooth modules.
   # (Steps added in 0.8.5, after sof-firmware: sbc pulseaudio-bluetooth; the list in the header
   # is left as it was because the header is part of every step's hash in build/build.sh.)
   unpack sbc-2.0.tar.xz
   gobo_configure SBC 2.0 --disable-tester
   finish SBC 2.0 "SBC (Bluetooth low-complexity subband codec) library."
   ;;
pulseaudio-bluetooth)
   # 0.8.5: the Bluetooth modules of PulseAudio 13.0. The stock PulseAudio 13.0 (UseFlags "bluez")
   # was built without them because the SBC library was missing. Same version and the same layout
   # as the stock program (prefix /usr = /System/Index, modules in /usr/lib/pulse-13.0/modules,
   # the same RPATH); only the Bluetooth modules are built and kept. They go into
   # /Programs/PulseAudio-Bluetooth/13.0 (not linked with SymlinkProgram: /System/Index/lib/pulse-13.0
   # is a link to the stock program); build-iso.sh copies them next to the stock modules.
   unpack pulseaudio-13.0.tar.xz
   CFLAGS="$CF" ./configure --prefix=/usr --sysconfdir=/System/Settings --localstatedir=/Data/Variable \
      --enable-bluez5 --enable-bluez5-native-headset --disable-bluez5-ofono-headset > $WORK/pa-configure.out
   grep -E 'Enable BlueZ 5|native headset|Enable D-Bus' $WORK/pa-configure.out
   grep -q 'Enable BlueZ 5: *yes' $WORK/pa-configure.out || { echo "configure did not enable BlueZ 5"; exit 1; }
   BT="libbluez5-util.la module-bluez5-discover.la module-bluez5-device.la module-bluetooth-discover.la module-bluetooth-policy.la"
   # (the ORC header is a generated source; make builds it only for "all", so first)
   make -C src pulsecore/svolume-orc-gen.h
   make -C src -j2 $BT
   D=$WORK/pa-dest P=/Programs/PulseAudio-Bluetooth/13.0
   rm -rf $D $P
   make -C src install-modlibexecLTLIBRARIES DESTDIR=$D modlibexec_LTLIBRARIES="$BT"
   mkdir -p $P/lib/pulse-13.0/modules $P/share/doc/pulseaudio-bluetooth
   for m in $BT
   do
      f=$D/usr/lib/pulse-13.0/modules/${m%.la}.so
      [ -f $f ] || { echo "missing $f"; exit 1; }
      install -m 755 $f $P/lib/pulse-13.0/modules/
   done
   # the stock modules' search path (RPATH there; gcc 14's linker writes it as RUNPATH):
   # libbluez5-util.so is found next to the modules; libsbc linked
   readelf -d $P/lib/pulse-13.0/modules/module-bluez5-device.so | grep -q 'path: \[/usr/lib/pulseaudio:/usr/lib/pulse-13.0/modules\]' ||
      { echo "unexpected RPATH"; readelf -d $P/lib/pulse-13.0/modules/module-bluez5-device.so; exit 1; }
   readelf -d $P/lib/pulse-13.0/modules/libbluez5-util.so | grep -q 'libsbc.so.1' || { echo "libbluez5-util without libsbc"; exit 1; }
   install -m 644 LICENSE LGPL $P/share/doc/pulseaudio-bluetooth/
   mkdir -p $P/Resources
   echo x86_64 > $P/Resources/Architecture
   printf 'PulseAudio 13.0\nSBC 2.0\n' > $P/Resources/Dependencies
   printf '[Name] PulseAudio-Bluetooth\n[Summary] %s\n[License] LGPL-2.1-or-later\n[Homepage] https://www.freedesktop.org/wiki/Software/PulseAudio/\n' \
      "Bluetooth modules (A2DP, HSP) of PulseAudio 13.0, built for the stock PulseAudio" > $P/Resources/Description
   ln -sfn 13.0 /Programs/PulseAudio-Bluetooth/Current
   ls -l $P/lib/pulse-13.0/modules
   ;;
glibc)
   # 0.9.7: the GNU C library 2.38 (017.01 has 2.30), so that current ready-made programs
   # (AppImages, VS Code, Steam ...: glibc >= 2.34) run. The 2.38 release plus the fixes of its stable
   # branch (spin/patches/glibc-2.38-branch-*.patch: CVE-2023-4911 and many more), configured like the
   # stock 2.30 (gobolinux/Recipes Glibc/2.30: prefix /usr, sysconfdir /System/Settings, slibdir /lib)
   # so every compiled-in path stays where 2.30 has it. libcrypt is built (--enable-crypt): logins
   # read the same $6$ hashes. Installed to /Programs/Glibc/2.38 ONLY: the build root keeps running
   # its own 2.30 (no SymlinkProgram, Current stays); spin/build-iso.sh switches the image over.
   V=2.38 P=/Programs/Glibc/2.38 OLD=/Programs/Glibc/2.30
   PATCH=$(ls $SPIN/patches/glibc-2.38-branch-*.patch)
   [ "$(readlink /Programs/Glibc/Current)" = 2.30 ] && [ -d $OLD/lib ] || { echo "the build root's C library is not the stock 2.30"; exit 1; }
   [ -f "$PATCH" ] || { echo "no glibc branch patch in $SPIN/patches"; exit 1; }
   unpack glibc-$V.tar.xz
   patch -p1 -s < "$PATCH"
   # Gobo: /usr/include/net and scsi are links into the index (installing goes to an install root,
   # nothing is clobbered); FHS paths as in the recipe's glibc-2.30-fhs-1.patch
   sed -i 's,test -L \${ac_prefix}/include/\(net\|scsi\),false,' sysdeps/unix/sysv/linux/configure
   grep -q 'include/net is a symlink' sysdeps/unix/sysv/linux/configure && ! grep -q 'test -L ${ac_prefix}/include' sysdeps/unix/sysv/linux/configure ||
      { echo "the include/net check was not switched off"; exit 1; }
   sed -i 's,"/var/db/nscd/,"/var/cache/nscd/,' nscd/nscd.h
   sed -i 's,^VAR_DB = /var/db$,VAR_DB = /var/lib/nss_db,' nss/db-Makefile
   sed -i 's,"/var/db/","/var/lib/nss_db/",' sysdeps/generic/paths.h sysdeps/unix/sysv/linux/paths.h
   sed -i 's,^vardbdir = \$(localstatedir)/db$,vardbdir = $(localstatedir)/lib/nss_db,' Makeconfig
   ! grep -q '/var/db' nscd/nscd.h sysdeps/unix/sysv/linux/paths.h || { echo "FHS path change failed"; exit 1; }
   mkdir _build && cd _build
   GB=$(pwd)
   # (the image's "ld" is gold: glibc needs GNU ld)
   CC="gcc -fuse-ld=bfd" LD=ld.bfd CFLAGS="-O2 -pipe" CXXFLAGS="-O2 -pipe" \
   ../configure --prefix=/usr --sysconfdir=/System/Settings --localstatedir=/var --libexecdir=/usr/lib \
      --enable-kernel=3.2 --with-headers=/Programs/Linux-Headers/Current/include \
      --enable-stack-protector=strong --disable-profile --disable-werror --enable-crypt \
      libc_cv_slibdir=/lib
   NJ=$(nproc)
   make -j$NJ
   # quick checks (not the whole test suite: hours, and parts need a container setup)
   # glibc's own tests of libcrypt (a FAIL stops the build; the comparison below is the main gate)
   make -C ../crypt objdir=$GB check > /Data/Build/glibc-check-crypt.log 2>&1 || echo "make check in crypt returned an error (see the summary)"
   if [ -f crypt/subdir-tests.sum ]
   then
      cut -d: -f1 crypt/subdir-tests.sum | sort | uniq -c
      ! grep -q '^FAIL:' crypt/subdir-tests.sum || { grep '^FAIL:' crypt/subdir-tests.sum; tail -n 30 /Data/Build/glibc-check-crypt.log; echo "glibc crypt tests failed"; exit 1; }
   else echo "NOTE: the crypt tests did not run (no crypt/subdir-tests.sum); log: /Data/Build/glibc-check-crypt.log"; tail -n 15 /Data/Build/glibc-check-crypt.log
   fi
   ./testrun.sh /System/Index/bin/bash -c 'echo "new C library runs bash"'
   ./testrun.sh /System/Index/bin/python3 -c 'import sys; print("new C library runs python", sys.version.split()[0])'
   h_new=$(./testrun.sh /System/Index/bin/python3 -c 'import ctypes; c = ctypes.CDLL("libcrypt.so.1"); c.crypt.argtypes = [ctypes.c_char_p, ctypes.c_char_p]; c.crypt.restype = ctypes.c_char_p; print(c.crypt(b"Gobo test 1", b"$6$gobosalt1234567").decode())')
   h_ref=$(openssl passwd -6 -salt gobosalt1234567 'Gobo test 1')
   [ -n "$h_ref" ] && [ "$h_new" = "$h_ref" ] || { echo "libcrypt 2.38 gives another SHA-512 hash: '$h_new' vs '$h_ref'"; exit 1; }
   echo "libcrypt 2.38: SHA-512 crypt matches openssl"
   ./testrun.sh ./elf/ldconfig -V | head -n 1
   DEST=/Data/Build/glibc-dest
   rm -rf $DEST && mkdir -p $DEST
   make install install_root=$DEST
   make -j$NJ localedata/install-locales install_root=$DEST > /Data/Build/glibc-locales.log 2>&1 || { tail -n 30 /Data/Build/glibc-locales.log; exit 1; }
   # the gconv module cache (make install does not write it; 2.30 has one): iconvconfig of the new
   # build, on the install root's usr/lib/gconv
   ./testrun.sh ./iconv/iconvconfig --prefix=$DEST
   [ -f $DEST/usr/lib/gconv/gconv-modules.cache ] || { echo "iconvconfig wrote no gconv-modules.cache"; exit 1; }
   # lay out like the stock 2.30 program
   rm -rf $P && mkdir -p $P/bin $P/lib $P/Resources
   cp -a $DEST/lib/. $P/lib/
   cp -a $DEST/usr/lib/. $P/lib/
   for d in usr/bin usr/sbin sbin bin
   do [ -d $DEST/$d ] && cp -a $DEST/$d/. $P/bin/
   done
   cp -a $DEST/usr/include $P/include
   cp -a $DEST/usr/share $P/share
   # library links of the install root (../../lib/libX.so.N) become links inside lib/
   find $P/lib -maxdepth 1 -type l | while read -r l
   do t=$(readlink "$l"); case "$t" in */*) ln -sfn "$(basename "$t")" "$l" ;; esac
   done
   # (bin/ld.so -> ../../lib/ld-linux-x86-64.so.2 in the install root)
   find $P/bin -maxdepth 1 -type l | while read -r l
   do t=$(readlink "$l"); case "$t" in ../../lib/*) ln -sfn "../lib/${t#../../lib/}" "$l" ;; esac
   done
   ln -sfn ld-linux-x86-64.so.2 $P/lib/ld-lsb-x86-64.so.3
   dangling=$(find $P -xtype l | head -n 5)
   [ -z "$dangling" ] || { echo "dangling links in $P: $dangling"; exit 1; }
   # the linker scripts name /lib/... and /usr/lib/... (links to /System/Index/lib), as in 2.30
   grep -q 'GROUP ( /lib/libc.so.6 /usr/lib/libc_nonshared.a' $P/lib/libc.so || { echo "unexpected libc.so linker script"; cat $P/lib/libc.so; exit 1; }
   # debug info off the shared libraries and programs (2.30 is stripped the same way)
   find $P/bin $P/lib -type f \( -name '*.so*' -o -perm -u+x \) | while read -r f
   do if [ "$(head -c 4 "$f" | tail -c 3)" = ELF ]; then strip --strip-debug "$f" || echo "could not strip $f"; fi
   done
   find $P/lib -maxdepth 1 -name '*.a' -exec strip --strip-debug {} \; 2>/dev/null || true
   for f in ld-linux-x86-64.so.2 libc.so.6 libm.so.6 libcrypt.so.1 libpthread.so.0 libdl.so.2 librt.so.1 libresolv.so.2 libnss_files.so.2 libnss_dns.so.2 libnss_db.so.2 libnss_compat.so.2 libutil.so.1 libanl.so.1
   do [ -e $P/lib/$f ] || { echo "glibc 2.38: lib/$f missing"; exit 1; }
   done
   [ -e $P/lib/libnsl.so.1 ] || echo "NOTE: glibc 2.38 has no libnsl.so.1 (2.30 had it; spin/build-iso.sh checks that nothing needs it)"
   for f in ldd ldconfig locale localedef iconv getent getconf
   do [ -x $P/bin/$f ] || { echo "glibc 2.38: bin/$f missing"; exit 1; }
   done
   [ -s $P/lib/locale/locale-archive ] && [ -f $P/lib/gconv/gconv-modules.cache ] || { echo "no locale archive or gconv cache"; ls $P/lib/locale $P/lib/gconv | head; exit 1; }
   ls -la $P/lib/ld-linux-x86-64.so.2 $P/lib/libc.so.6 $P/lib/libcrypt.so.1
   # locales: the archive is read with the new library
   n=$($GB/testrun.sh $GB/locale/localedef --list-archive $P/lib/locale/locale-archive | tee /Data/Build/glibc-locales.list | wc -l)
   grep -qx en_US.utf8 /Data/Build/glibc-locales.list && grep -qx pl_PL.utf8 /Data/Build/glibc-locales.list || { echo "en_US.utf8 / pl_PL.utf8 not in the archive"; exit 1; }
   echo "locales in the archive: $n"
   # Resources and settings as in 2.30 (Settings are shared: ld.so.conf, nsswitch.conf, rpc)
   mkdir -p $P/Resources/Defaults/Settings
   for f in ld.so.conf nsswitch.conf rpc
   do cp -a $OLD/Resources/Defaults/Settings/$f $P/Resources/Defaults/Settings/
   done
   cp -a $OLD/Resources/Unmanaged $OLD/Resources/UnmanagedFiles $P/Resources/
   echo x86_64 > $P/Resources/Architecture
   printf 'BinUtils 2.33.1\nGCC 14.2.0\nLinux-Headers 5.4.15\n' > $P/Resources/Dependencies
   printf '[Name] Glibc\n[Summary] %s\n[License] LGPL-2.1-or-later\n[Homepage] https://www.gnu.org/software/libc/\n' \
      "The GNU C library 2.38 with the fixes of its stable branch (595fe1fd, GoboRefined 0.10.13)" > $P/Resources/Description
   echo "[File] https://ftp.gnu.org/gnu/glibc/glibc-$V.tar.xz" > $P/Resources/PackageSource
   chown -R root:root $P
   rm -rf $DEST
   [ "$(readlink /Programs/Glibc/Current)" = 2.30 ] && [ "$(readlink -f /System/Index/lib/libc.so.6)" = "$(readlink -f $OLD/lib/libc.so.6)" ] ||
      { echo "the build root's own C library changed"; exit 1; }
   du -sh $P $P/lib/locale
   ;;
btrfs-progs)
   # 0.10: the btrfs tools (mkfs.btrfs, btrfs subvolume/property/filesystem, btrfs check) for the
   # btrfs A/B layout (docs/ab-btrfs-plan.md): the installer makes the pool and its subvolumes,
   # gobo-update snapshots and sets subvolumes read-only. The kernel's btrfs is a module of the
   # 6.12 kernel already. Needs libuuid/libblkid (Util-Linux), zlib, LZO, Zstd (all on 017.01);
   # checksums use the built-in code (no crypto library). Zoned support detects itself off
   # (Linux-Headers 5.4 is older than the 5.10 it needs). No btrfs-convert, no Python module,
   # no documentation (would need sphinx). Its udev rules stay inside the program.
   V=7.3 P=/Programs/Btrfs-Progs/7.3
   unpack btrfs-progs-v$V.tar.xz btrfs-progs-v$V
   rm -rf $P
   ./configure --prefix=$P --disable-convert --disable-documentation --disable-python \
      --disable-static --disable-libudev > /Data/Build/btrfs-progs-configure.log 2>&1 ||
      { tail -n 30 /Data/Build/btrfs-progs-configure.log; exit 1; }
   make -j$(nproc) > /Data/Build/btrfs-progs-make.log 2>&1 || { grep -m 5 -B 3 -A 3 'error' /Data/Build/btrfs-progs-make.log; tail -n 30 /Data/Build/btrfs-progs-make.log; exit 1; }
   make install udevdir=$P/lib/udev > /Data/Build/btrfs-progs-install.log 2>&1 || { tail -n 30 /Data/Build/btrfs-progs-install.log; exit 1; }
   ln -sfn $V /Programs/Btrfs-Progs/Current
   mkdir -p $P/Resources $P/doc
   install -m 644 COPYING $P/doc/
   echo x86_64 > $P/Resources/Architecture
   printf 'Util-Linux\nZLib\nLZO\nZstd\n' > $P/Resources/Dependencies
   printf '[Name] Btrfs-Progs\n[Summary] %s\n[License] GPL-2.0-only (libbtrfsutil: LGPL-2.1-or-later)\n[Homepage] https://btrfs.readthedocs.io/\n' \
      "Btrfs file system tools: mkfs.btrfs, btrfs (subvolumes, snapshots, check)" > $P/Resources/Description
   echo "[File] https://mirrors.edge.kernel.org/pub/linux/kernel/people/kdave/btrfs-progs/btrfs-progs-v$V.tar.xz" > $P/Resources/PackageSource
   chown -R root:root $P
   SymlinkProgram Btrfs-Progs $V | tail -n 1
   $P/bin/btrfs --version
   $P/bin/mkfs.btrfs --version | head -n 1
   ;;
rsync)
   # 0.10: rsync, for gobo-update on the btrfs layout (the new version's files are copied over a
   # snapshot of the running one, so files that did not change stay shared). Uses the image's
   # popt, zlib, zstd, lz4, OpenSSL 1.1, ACL and attr libraries; no xxhash (not on 017.01), no man
   # pages (they need a Markdown tool).
   V=3.5.2 P=/Programs/Rsync/3.5.2
   unpack rsync-$V.tar.gz rsync-$V
   rm -rf $P
   ./configure --prefix=$P --sysconfdir=/Programs/Rsync/Settings --disable-xxhash --disable-md2man \
      --without-included-popt --without-included-zlib > /Data/Build/rsync-configure.log 2>&1 ||
      { tail -n 30 /Data/Build/rsync-configure.log; exit 1; }
   make -j$(nproc) > /Data/Build/rsync-make.log 2>&1 || { tail -n 30 /Data/Build/rsync-make.log; exit 1; }
   make install > /Data/Build/rsync-install.log 2>&1 || { tail -n 30 /Data/Build/rsync-install.log; exit 1; }
   ln -sfn $V /Programs/Rsync/Current
   mkdir -p $P/Resources $P/doc
   install -m 644 COPYING $P/doc/
   echo x86_64 > $P/Resources/Architecture
   printf 'Popt\nZLib\nZstd\nLZ4\nOpenSSL\nACL\nAttr\n' > $P/Resources/Dependencies
   printf '[Name] Rsync\n[Summary] %s\n[License] GPL-3.0-or-later\n[Homepage] https://rsync.samba.org/\n' \
      "Fast incremental file copy (used by gobo-update on the btrfs layout)" > $P/Resources/Description
   echo "[File] https://download.samba.org/pub/rsync/src/rsync-$V.tar.gz" > $P/Resources/PackageSource
   chown -R root:root $P
   SymlinkProgram Rsync $V | tail -n 1
   $P/bin/rsync --version | head -n 3
   ;;
libva)
   # 0.10.3: LibVA 2.24.1 (VA-API 1.24) instead of 017.01's 2.7.0 (VA-API 1.7): Chromium/Electron
   # (Chrome, Electron AppImages) refuse VA-API below 1.17 ("Installed VAAPI version is too old").
   # Same library names (libva.so.2, -drm, -x11, -glx), same driver folder (/usr/lib/dri, where
   # 017.01's Mesa 19.3 VA drivers are: nouveau, r600, radeonsi; they still load, VA-API keeps the
   # old driver entry points) and the same /etc/libva.conf as the stock build. No Wayland (017.01
   # has none). The newest release still ships configure (autotools; meson does not work here).
   # Installed and linked in the build root too (libva-utils builds against it); the image step
   # drops 2.7.0 (only FFmpeg 4.2 links libva, through the unchanged sonames).
   V=2.24.1 P=/Programs/LibVA/2.24.1
   unpack libva-$V.tar.bz2 libva-$V
   rm -rf $P
   ./configure --prefix=$P --sysconfdir=/etc --disable-static --enable-drm --enable-x11 --enable-glx \
      --disable-wayland --with-drivers-path=/usr/lib/dri > /Data/Build/libva-configure.log 2>&1 ||
      { tail -n 30 /Data/Build/libva-configure.log; exit 1; }
   grep -q 'Extra window systems .*: drm x11 glx' /Data/Build/libva-configure.log || { tail -n 12 /Data/Build/libva-configure.log; echo "libva: drm/x11/glx not all found"; exit 1; }
   make -j$(nproc) > /Data/Build/libva-make.log 2>&1 || { grep -m 5 -B 3 -A 3 'error' /Data/Build/libva-make.log; tail -n 30 /Data/Build/libva-make.log; exit 1; }
   make install > /Data/Build/libva-install.log 2>&1 || { tail -n 30 /Data/Build/libva-install.log; exit 1; }
   rm -f $P/lib/*.la
   mkdir -p $P/Resources $P/doc
   install -m 644 COPYING $P/doc/
   echo x86_64 > $P/Resources/Architecture
   printf 'LibDRM\nLibX11\nLibXext\nLibXfixes\nLibGLVnd\n' > $P/Resources/Dependencies
   printf '[Name] LibVA\n[Summary] %s\n[License] MIT\n[Homepage] https://github.com/intel/libva\n' \
      "Video Acceleration API (VA-API) library" > $P/Resources/Description
   echo "[File] https://github.com/intel/libva/releases/download/$V/libva-$V.tar.bz2" > $P/Resources/PackageSource
   chown -R root:root $P
   # the stock 2.7.0's index links go first, so that nothing is left pointing at it
   find /System/Index -xdev -lname '/Programs/LibVA/2.7.0/*' -print0 > /Data/Build/libva-old-links
   xargs -0 -r rm -f < /Data/Build/libva-old-links
   ln -sfn $V /Programs/LibVA/Current
   SymlinkProgram LibVA $V | tail -n 1
   [ "$(readlink -f /System/Index/lib/libva.so.2)" = "$P/lib/libva.so.2.2400.0" ] || { echo "libva.so.2 is not $V's"; exit 1; }
   grep -q 'VA_MINOR_VERSION *24' $P/include/va/va_version.h || { echo "not VA-API 1.24"; exit 1; }
   ;;
libva-utils)
   # 0.10.3: vainfo (and the VA-API test programs of libva-utils) to check video acceleration:
   # "vainfo" shows the driver and what it can decode. Built against LibVA 2.24.1 (step libva).
   V=2.24.0 P=/Programs/LibVA-Utils/2.24.0
   [ "$(readlink /Programs/LibVA/Current)" = 2.24.1 ] || { echo "LibVA 2.24.1 is not built (step libva)"; exit 1; }
   unpack libva-utils-$V.tar.bz2 libva-utils-$V
   rm -rf $P
   ./configure --prefix=$P --enable-drm --enable-x11 --disable-wayland --disable-tests \
      > /Data/Build/libva-utils-configure.log 2>&1 || { tail -n 30 /Data/Build/libva-utils-configure.log; exit 1; }
   make -j$(nproc) > /Data/Build/libva-utils-make.log 2>&1 || { grep -m 5 -B 3 -A 3 'error' /Data/Build/libva-utils-make.log; tail -n 30 /Data/Build/libva-utils-make.log; exit 1; }
   make install > /Data/Build/libva-utils-install.log 2>&1 || { tail -n 30 /Data/Build/libva-utils-install.log; exit 1; }
   ln -sfn $V /Programs/LibVA-Utils/Current
   mkdir -p $P/Resources $P/doc
   install -m 644 COPYING $P/doc/
   echo x86_64 > $P/Resources/Architecture
   printf 'LibVA >= 2.24.1\nLibDRM\nLibX11\n' > $P/Resources/Dependencies
   printf '[Name] LibVA-Utils\n[Summary] %s\n[License] MIT\n[Homepage] https://github.com/intel/libva-utils\n' \
      "VA-API tools: vainfo (video acceleration driver and profiles) and test programs" > $P/Resources/Description
   echo "[File] https://github.com/intel/libva-utils/releases/download/$V/libva-utils-$V.tar.bz2" > $P/Resources/PackageSource
   chown -R root:root $P
   SymlinkProgram LibVA-Utils $V | tail -n 1
   lib=$(ldd $P/bin/vainfo | awk '$1 == "libva.so.2" { print $3 }')
   [ -n "$lib" ] && [ "$(readlink -f "$lib")" = /Programs/LibVA/2.24.1/lib/libva.so.2.2400.0 ] || { ldd $P/bin/vainfo; echo "vainfo does not use LibVA 2.24.1"; exit 1; }
   ;;
########## stage 2 ##########################################################################
# The steps below run in build/build.sh's stage-2 build root (STEPS2): the stage-1 build root with
# its C library switched to Glibc 2.38 (spin/glibc-switch.sh) and gcc's include-fixed made again for
# the 2.38 headers. They are build tools for the graphics stack (0.10.4: Mesa); none is in the image.
llvm)
   # Build-environment jump: llvm.org's prebuilt LLVM + clang 23.1.6 (needs GLIBC_2.34, so stage 2 only).
   # Mesa (0.10.4) needs LLVM >= 18 for radeonsi/radv and clang + libclang-cpp for its CLC shaders.
   # (llvm.org packs it with a 1 GiB zstd window: zstd 1.4.4 needs --memory to unpack it.)
   # Unpacked as a Gobo program; in this root the index links of the stock LLVM 9.0.1 make room for it
   # (llvm-config, libLTO, headers), the 9.0.1 folder itself stays.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=23.1.6 P=/Programs/LLVM/23.1.6 T=LLVM-23.1.6-Linux-X64.tar.zst
   need $T
   top=$(zstd -dc --memory=2048MB $SRC/$T 2>/dev/null | tar tf - 2>/dev/null | head -n 1 || true)
   [ "${top%%/*}" = LLVM-$V-Linux-X64 ] || { echo "unexpected first entry in $T: '$top'"; exit 1; }
   rm -rf $P && mkdir -p $P
   zstd -dcq --memory=2048MB $SRC/$T | tar xf - -C $P --strip-components=1 --no-same-owner
   [ -x $P/bin/clang ] && [ -x $P/bin/llvm-config ] && [ -d $P/include/llvm ] || { ls $P $P/bin | head -n 30; echo "LLVM $V: clang/llvm-config/headers missing"; exit 1; }
   stage2_resources LLVM $V "LLVM $V and clang (the llvm.org release build): compilers and libraries for building Mesa" \
      "Apache-2.0 WITH LLVM-exception" https://llvm.org/ \
      https://github.com/llvm/llvm-project/releases/download/llvmorg-$V/$T "Glibc >= 2.34" GCC
   # The static LLVM wants a static zstd, which 017.01 does not have: "llvm-config --system-libs" names the
   # build machine's /usr/lib/x86_64-linux-gnu/libzstd.a (compiled in), and LLVM's cmake files need the
   # target zstd::libzstd_static (their Findzstd looks for libzstd.a). Two added files in the program, a
   # linker script lib/libzstd.a and a link lib/x86_64-linux-gnu/libzstd.a to it, point both at 017.01's
   # libzstd.so.1 (1.4.4; LLVM uses its 1.4 API): programs linking LLVM then need libzstd.so.1, which the
   # image has. SymlinkProgram links them into the index of this root.
   [ "$($P/bin/llvm-config --system-libs)" = "-lrt -ldl -lm -lz /usr/lib/x86_64-linux-gnu/libzstd.a -lxml2" ] ||
      { $P/bin/llvm-config --system-libs; echo "llvm-config --system-libs changed: check the libzstd.a link script"; exit 1; }
   [ -e /System/Index/lib/libzstd.so.1 ] && [ -e /System/Index/lib/libxml2.so ] || { echo "no libzstd.so.1 or libxml2.so in the root"; exit 1; }
   [ ! -e /System/Index/lib/libzstd.a ] || { ls -la /System/Index/lib/libzstd.a; echo "a libzstd.a is already in the index"; exit 1; }
   mkdir -p $P/lib/x86_64-linux-gnu
   printf '/* GoboRefined: the llvm.org LLVM build wants a static zstd; use the system libzstd.so.1 */\nINPUT ( /usr/lib/libzstd.so.1 )\n' > $P/lib/libzstd.a
   ln -sfn ../libzstd.a $P/lib/x86_64-linux-gnu/libzstd.a
   stage2_unlink /Programs/LLVM/9.0.1/
   ln -sfn $V /Programs/LLVM/Current
   SymlinkProgram LLVM $V | tail -n 1
   [ "$(readlink -f /usr/lib/x86_64-linux-gnu/libzstd.a)" = $P/lib/libzstd.a ] && [ "$(readlink -f /usr/lib/libzstd.a)" = $P/lib/libzstd.a ] ||
      { ls -la /usr/lib/libzstd* /usr/lib/x86_64-linux-gnu/ 2>&1 | head; echo "the libzstd.a link script is not linked into the index"; exit 1; }
   # checks
   clang --version | head -n 1 | grep -q "clang version $V" || { clang --version; echo "clang is not $V"; exit 1; }
   [ "$(llvm-config --version)" = $V ] || { echo "llvm-config is not $V"; exit 1; }
   # llvm.org's Linux build is a STATIC LLVM: no libLLVM.so, the LLVM libraries are .a files (Mesa links
   # them into its drivers: meson -Dshared-llvm=disabled). Shared: libclang-cpp.so (clang's C++ API, with
   # its own copy of LLVM), libclang.so (C API), libLTO, liblldb.
   [ "$(llvm-config --shared-mode)" = static ] || echo "NOTE: llvm-config --shared-mode says $(llvm-config --shared-mode)"
   echo "llvm-config: $(llvm-config --shared-mode), libdir $(llvm-config --libdir), $(llvm-config --libs | wc -w) libraries in --libs, targets: $(llvm-config --targets-built)"
   for c in core amdgpu x86 mcjit orcjit bitwriter ipo coroutines lto passes
   do llvm-config --libs $c > /dev/null || { echo "llvm-config does not know the component $c"; exit 1; }
   done
   for f in libLLVMCore.a libLLVMAMDGPUCodeGen.a libLLVMX86CodeGen.a libclangCodeGen.a libclangFrontend.a libclang-cpp.so.23.1 libclang.so.23.1
   do [ -e $P/lib/$f ] || { echo "LLVM $V: lib/$f missing"; exit 1; }
   done
   for f in $P/bin/clang-23 $P/bin/llvm-config $P/lib/libclang-cpp.so.23.1 $P/lib/libclang.so.23.1
   do
      ! ldd "$f" | grep -q 'not found' || { ldd "$f"; echo "$f misses libraries"; exit 1; }
      ! ldd -r "$f" 2>&1 | grep -q 'undefined symbol' || { ldd -r "$f" 2>&1 | grep 'undefined symbol' | head; echo "$f: undefined symbols"; exit 1; }
   done
   echo "libclang-cpp.so.23.1 needs: $(ldd $P/lib/libclang-cpp.so.23.1 | awk '{ print $1 }' | tr '\n' ' ')"
   echo "highest GLIBC_ and GLIBCXX_ versions the LLVM binaries need: $(objdump -T $P/bin/clang-23 $P/lib/libclang-cpp.so.23.1 2>/dev/null | grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -n 1) $(objdump -T $P/bin/clang-23 $P/lib/libclang-cpp.so.23.1 2>/dev/null | grep -o 'GLIBCXX_[0-9.]*' | sort -uV | tail -n 1)"
   mkdir -p /Data/Build/work/llvmtest && cd /Data/Build/work/llvmtest
   printf '#include <stdio.h>\n#include <gnu/libc-version.h>\nint main(void) { printf("C by clang, glibc %%s\\n", gnu_get_libc_version()); return 0; }\n' > hello.c
   printf '#include <iostream>\n#include <vector>\n#include <string>\nint main() { std::vector<std::string> v{"C++", "by", "clang"}; for (auto &s : v) std::cout << s << " "; std::cout << __cplusplus << std::endl; }\n' > hello.cpp
   clang -O2 -o hello hello.c && ./hello
   clang++ -O2 -std=c++17 -o hellocpp hello.cpp && ./hellocpp
   # a program linked against the static LLVM, as Mesa will be (llvm-config --libs core)
   printf '#include <llvm/IR/LLVMContext.h>\n#include <llvm/IR/Module.h>\n#include <llvm/Config/llvm-config.h>\n#include <iostream>\nint main() { llvm::LLVMContext c; llvm::Module m("t", c); std::cout << "linked LLVM " << LLVM_VERSION_STRING << std::endl; }\n' > llvmapi.cpp
   g++ -O1 $(llvm-config --cxxflags) -o llvmapi llvmapi.cpp $(llvm-config --ldflags --libs core --system-libs) && ./llvmapi
   ls -la llvmapi
   du -sh $P $P/bin $P/lib $P/include
   du -ch $P/lib/libLLVM*.a | tail -n 1 | sed 's/total/static LLVM libraries (lib\/libLLVM*.a)/'
   ;;
cmake)
   # The prebuilt CMake 3.31.12 from Kitware (017.01 has 3.16.4): the LLVM-based and Khronos builds for
   # Mesa (SPIRV-Tools, SPIRV-LLVM-Translator, glslang) need >= 3.20. Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=3.31.12 P=/Programs/CMake/3.31.12 T=cmake-3.31.12-linux-x86_64.tar.gz
   need $T
   rm -rf $P && mkdir -p $P
   tar xzf $SRC/$T -C $P --strip-components=1 --no-same-owner
   [ -x $P/bin/cmake ] || { echo "no bin/cmake in $T"; exit 1; }
   stage2_resources CMake $V "Cross-platform build system generator (the Kitware binary release)" \
      "BSD-3-Clause" https://cmake.org/ https://github.com/Kitware/CMake/releases/download/v$V/$T
   stage2_unlink /Programs/CMake/3.16.4/
   ln -sfn $V /Programs/CMake/Current
   SymlinkProgram CMake $V | tail -n 1
   cmake --version | head -n 1 | grep -qx "cmake version $V" || { cmake --version; echo "cmake is not $V"; exit 1; }
   # the way SPIRV-LLVM-Translator finds LLVM (0.10.4): find_package(LLVM CONFIG), link the static libraries
   if [ -d /Programs/LLVM/23.1.6/lib/cmake/llvm ]
   then
      T=/Data/Build/work/cmaketest
      rm -rf $T && mkdir -p $T && cd $T
      printf 'cmake_minimum_required(VERSION 3.20)\nproject(t CXX)\nfind_package(LLVM 23.1 REQUIRED CONFIG)\nmessage(STATUS "LLVM ${LLVM_PACKAGE_VERSION} in ${LLVM_DIR}")\ninclude_directories(${LLVM_INCLUDE_DIRS})\nllvm_map_components_to_libnames(L core support)\nadd_executable(t t.cpp)\ntarget_link_libraries(t ${L})\n' > CMakeLists.txt
      printf '#include <llvm/IR/LLVMContext.h>\n#include <llvm/Config/llvm-config.h>\n#include <iostream>\nint main() { llvm::LLVMContext c; std::cout << "cmake + LLVM " << LLVM_VERSION_STRING << std::endl; }\n' > t.cpp
      cmake -S . -B b > cmake.log 2>&1 || { tail -n 30 cmake.log; exit 1; }
      grep 'LLVM 23' cmake.log
      cmake --build b -j$(nproc) > build.log 2>&1 || { tail -n 30 build.log; exit 1; }
      ./b/t
   fi
   du -sh $P
   ;;
python)
   # Python 3.13.18 (017.01 has 3.8.1): meson >= 1.12 and Mesa 26 need Python >= 3.10. Installed with
   # "altinstall" (python3.13 only): python3 stays the stock 3.8.1, which GoboLinux's own scripts use.
   # Build root only. No PGO/LTO (build time); ensurepip off (packages come from pinned sources).
   . $SPIN/stage2-lib.sh
   stage2_check
   V=3.13.18 P=/Programs/Python/3.13.18
   unpack Python-$V.tar.xz Python-$V
   rm -rf $P
   ./configure --prefix=$P --enable-shared --with-ensurepip=no --without-static-libpython \
      LDFLAGS="-Wl,-rpath,$P/lib" > /Data/Build/python-configure.log 2>&1 || { tail -n 30 /Data/Build/python-configure.log; exit 1; }
   make -j$(nproc) > /Data/Build/python-make.log 2>&1 || { grep -m 5 -B 3 -A 3 'error' /Data/Build/python-make.log; tail -n 30 /Data/Build/python-make.log; exit 1; }
   grep -A 12 -i 'modules were not found\|failed to build\|could not build' /Data/Build/python-make.log | head -n 30 || true
   make altinstall > /Data/Build/python-install.log 2>&1 || { tail -n 30 /Data/Build/python-install.log; exit 1; }
   rm -rf $P/lib/python3.13/test $P/lib/python3.13/idlelib/idle_test
   stage2_resources Python $V "The Python 3.13 interpreter (python3.13; build tool for meson and Mesa)" \
      "PSF-2.0" https://www.python.org/ https://www.python.org/ftp/python/$V/Python-$V.tar.xz OpenSSL ZLib LibFFI
   [ "$(readlink /Programs/Python/Current)" = 3.8.1 ] || ln -sfn 3.8.1 /Programs/Python/Current   # the stock interpreter stays the default
   SymlinkProgram Python $V | tail -n 1
   [ "$(readlink -f /System/Index/bin/python3)" = /Programs/Python/3.8.1/bin/python3.8 ] || { echo "python3 is no longer the stock 3.8.1"; exit 1; }
   # (no _bz2: 017.01 has no libbz2 library, only the bzip2 program; no _tkinter: no Tk. Neither is needed here.)
   python3.13 -c 'import sys, zlib, hashlib, json, ctypes, xml.etree.ElementTree, lzma, sqlite3, decimal; print("Python", sys.version.split()[0], "modules ok")'
   python3.13 -c 'import ssl; print(ssl.OPENSSL_VERSION)' || echo "NOTE: python3.13 has no ssl module (not needed for meson/Mesa)"
   du -sh $P
   ;;
ninja)
   # The ninja build tool 1.13.2, the Linux binary of its release. The stock bin/ninja is a stub of a
   # pip package that is not there (/System/Aliens/PIP/3.8): its index link is replaced. Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=1.13.2 P=/Programs/Ninja/1.13.2 T=ninja-linux-1.13.2.zip
   need $T
   rm -rf $P && mkdir -p $P/bin
   unzip -q -o $SRC/$T -d $P/bin
   chmod 755 $P/bin/ninja
   stage2_resources Ninja $V "Small build system (the backend of meson)" "Apache-2.0" https://ninja-build.org/ \
      https://github.com/ninja-build/ninja/releases/download/v$V/ninja-linux.zip
   stage2_unlink /System/Aliens/PIP/3.8/bin/ninja
   ln -sfn $V /Programs/Ninja/Current
   SymlinkProgram Ninja $V | tail -n 1
   [ "$(ninja --version)" = $V ] || { echo "ninja is not $V"; exit 1; }
   ;;
meson)
   # Meson 1.12.1 (pure Python), run from its source tree by Python 3.13 (step python): no pip, no
   # setuptools needed. Mesa 26 needs meson >= 1.5 (017.01 has none that works: bin/meson is a stub
   # of a missing pip package, replaced here). Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=1.12.1 P=/Programs/Meson/1.12.1 PY=/Programs/Python/3.13.18/bin/python3.13
   [ -x $PY ] || { echo "Python 3.13.18 is not built (step python)"; exit 1; }
   [ -x /Programs/Ninja/1.13.2/bin/ninja ] || { echo "Ninja 1.13.2 is not there (step ninja)"; exit 1; }
   unpack meson-$V.tar.gz meson-$V
   rm -rf $P && mkdir -p $P/bin $P/lib/meson $P/doc
   cp -a meson.py mesonbuild $P/lib/meson/
   install -m 644 COPYING $P/doc/
   $PY -m compileall -q $P/lib/meson/mesonbuild > /dev/null
   printf '#!/bin/sh\n# Meson %s, run by Python 3.13 (GoboRefined stage-2 build root)\nexec %s %s/lib/meson/meson.py "$@"\n' $V $PY $P > $P/bin/meson
   chmod 755 $P/bin/meson
   stage2_resources Meson $V "Meson build system (run by Python 3.13)" "Apache-2.0" https://mesonbuild.com/ \
      https://github.com/mesonbuild/meson/releases/download/$V/meson-$V.tar.gz "Python >= 3.10" Ninja
   stage2_unlink /System/Aliens/PIP/3.8/bin/meson
   ln -sfn $V /Programs/Meson/Current
   SymlinkProgram Meson $V | tail -n 1
   [ "$(meson --version)" = $V ] || { echo "meson is not $V"; exit 1; }
   # a tiny project, configured, built and run: once with gcc, once with clang (step llvm)
   T=/Data/Build/work/mesontest
   rm -rf $T && mkdir -p $T && cd $T
   printf "project('hello', 'c', 'cpp', version : '1.0')\nm = meson.get_compiler('c').find_library('m')\nexecutable('hello', 'hello.c', dependencies : m)\nexecutable('hellocpp', 'hello.cpp')\n" > meson.build
   printf '#include <stdio.h>\n#include <math.h>\n#include <gnu/libc-version.h>\nint main(void) { printf("meson C: sqrt(2)=%%.3f glibc %%s\\n", sqrt(2.0), gnu_get_libc_version()); return 0; }\n' > hello.c
   printf '#include <iostream>\nint main() { std::cout << "meson C++ " << __VERSION__ << std::endl; }\n' > hello.cpp
   meson setup build-gcc > meson-gcc.log 2>&1 || { tail -n 30 meson-gcc.log; exit 1; }
   meson compile -C build-gcc && ./build-gcc/hello && ./build-gcc/hellocpp
   if command -v clang > /dev/null
   then
      CC=clang CXX=clang++ meson setup build-clang > meson-clang.log 2>&1 || { tail -n 30 meson-clang.log; exit 1; }
      ninja -C build-clang && ./build-clang/hello && ./build-clang/hellocpp
   fi
   ;;
########## stage 2: the graphics stack (0.10.4) #############################################
# Mesa 26.3.1 and what it needs. Build tools (Python modules, SPIRV-Headers/-Tools, the SPIR-V/LLVM
# translator, glslang, Vulkan-Headers) stay in the build root. LibDRM, LibGLVnd, Mesa, Vulkan-Loader,
# Vulkan-Tools and Mesa-Demos go into the image: spin/build-iso.sh copies them from the stage-2
# root (EXTRA2) and they replace 017.01's LibDRM 2.4.100, LibGLVnd 1.2.0 and Mesa 19.3.3.
# Every step logs to /Data/Build/<step>-<part>.log in the stage-2 root; s2run shows the errors.
# Linker: 017.01's "ld" is GNU gold 2.33.1. Gold resolves a call through an undefined weak hidden
# symbol to the library's own load address instead of 0 (Mesa's Vulkan entry-point tables: vulkaninfo
# crashed at libvulkan_intel.so+0x47; a 5-line test shows the same: gold gives the base address, ld.bfd
# gives 0). The steps whose programs go into the image link with ld.bfd (LDFLAGS=-fuse-ld=bfd).
pymods)
   # The Python modules Mesa's build runs with (mako; MarkupSafe for mako; PyYAML; packaging), pure
   # Python, unpacked into Python 3.13's site-packages (that Python has no pip). Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   PY=/Programs/Python/3.13.18/bin/python3.13
   [ -x $PY ] || { echo "Python 3.13.18 is not built (step python)"; exit 1; }
   SP=$($PY -c 'import sysconfig; print(sysconfig.get_paths()["purelib"])')
   [ "$SP" = /Programs/Python/3.13.18/lib/python3.13/site-packages ] || { echo "unexpected site-packages: $SP"; exit 1; }
   need mako-1.4.3-py3-none-any.whl markupsafe-3.0.4.tar.gz pyyaml-6.0.3.tar.gz packaging-26.3-py3-none-any.whl
   rm -rf $SP/mako $SP/mako-*.dist-info $SP/markupsafe $SP/yaml $SP/packaging $SP/packaging-*.dist-info
   unzip -q -o $SRC/mako-1.4.3-py3-none-any.whl -d $SP
   unzip -q -o $SRC/packaging-26.3-py3-none-any.whl -d $SP
   tar xzf $SRC/markupsafe-3.0.4.tar.gz -C $WORK
   cp -r $WORK/markupsafe-3.0.4/src/markupsafe $SP/
   rm -f $SP/markupsafe/_speedups.c   # its C speed-up is optional: the pure Python code is used
   tar xzf $SRC/pyyaml-6.0.3.tar.gz -C $WORK
   cp -r $WORK/pyyaml-6.0.3/lib/yaml $SP/
   chown -R root:root $SP/mako $SP/markupsafe $SP/yaml $SP/packaging $SP/mako-*.dist-info $SP/packaging-*.dist-info
   $PY -m compileall -q $SP/mako $SP/markupsafe $SP/yaml $SP/packaging > /dev/null
   $PY -c 'import mako, markupsafe, yaml, packaging; from packaging.version import Version; from mako.template import Template
assert Version(mako.__version__) >= Version("0.8.0")
print("mako", mako.__version__, "yaml", yaml.__version__, "packaging", packaging.__version__, Template("${x}").render(x="(mako renders)"))'
   ;;
spirv-tools)
   # SPIRV-Headers (a commit of 2026-10 that SPIRV-LLVM-Translator v23.1.3 asks for; newer than the
   # Vulkan SDK 1.4.363 tag) and SPIRV-Tools of the Vulkan SDK 1.4.363 (Mesa: >= 2024.1, for its CLC
   # shaders). Static libraries only reach Mesa's build-time compiler (mesa_clc). Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   HC=cb42dec3830d3ac67fa449ecdc0c0f73d5e74498 HV=1.4.363.0-git-cb42dec PH=/Programs/SPIRV-Headers/1.4.363.0-git-cb42dec
   V=1.4.363.0 P=/Programs/SPIRV-Tools/1.4.363.0 PY=/Programs/Python/3.13.18/bin/python3.13
   unpack SPIRV-Headers-$HC.tar.gz SPIRV-Headers-$HC
   rm -rf $PH
   s2run /Data/Build/spirv-headers-cmake.log cmake -S . -B build -G Ninja -DCMAKE_INSTALL_PREFIX=$PH -DCMAKE_INSTALL_LIBDIR=lib \
      -DSPIRV_HEADERS_ENABLE_TESTS=OFF -DSPIRV_HEADERS_ENABLE_INSTALL=ON
   s2run /Data/Build/spirv-headers-install.log sh -c 'cmake --build build && cmake --install build'
   mkdir -p $PH/doc && install -m 644 LICENSE $PH/doc/
   stage2_resources SPIRV-Headers $HV "SPIR-V headers (Khronos; build root only)" "MIT" \
      https://github.com/KhronosGroup/SPIRV-Headers https://github.com/KhronosGroup/SPIRV-Headers/archive/$HC.tar.gz
   ln -sfn $HV /Programs/SPIRV-Headers/Current
   SymlinkProgram SPIRV-Headers $HV | tail -n 1
   [ -f $PH/include/spirv/unified1/spirv.hpp ] || { echo "SPIRV-Headers: no include/spirv/unified1/spirv.hpp"; exit 1; }
   unpack SPIRV-Tools-vulkan-sdk-$V.tar.gz SPIRV-Tools-vulkan-sdk-$V
   rm -rf $P
   s2run /Data/Build/spirv-tools-cmake.log cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$P \
      -DCMAKE_INSTALL_LIBDIR=lib -DSPIRV-Headers_SOURCE_DIR=$PH -DSPIRV_SKIP_TESTS=ON -DSPIRV_WERROR=OFF \
      -DSPIRV_TOOLS_BUILD_STATIC=ON -DBUILD_SHARED_LIBS=OFF -DPython3_EXECUTABLE=$PY
   s2run /Data/Build/spirv-tools-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/spirv-tools-install.log cmake --install build
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources SPIRV-Tools $V "SPIR-V tools and libraries (Khronos, Vulkan SDK $V; build root only)" "Apache-2.0" \
      https://github.com/KhronosGroup/SPIRV-Tools https://github.com/KhronosGroup/SPIRV-Tools/archive/refs/tags/vulkan-sdk-$V.tar.gz SPIRV-Headers
   ln -sfn $V /Programs/SPIRV-Tools/Current
   SymlinkProgram SPIRV-Tools $V | tail -n 1
   [ -f $P/lib/libSPIRV-Tools.a ] && [ -f $P/lib/libSPIRV-Tools-opt.a ] || { ls $P/lib; echo "SPIRV-Tools: static libraries missing"; exit 1; }
   echo "pkg-config SPIRV-Tools $(pkg-config --modversion SPIRV-Tools), $(spirv-val --version | head -n 1)"
   ;;
spirv-translator)
   # SPIRV-LLVM-Translator v23.1.3 (LLVM 23.1, step llvm): Mesa's CLC compiler (mesa_clc, needed by
   # iris, crocus and anv) turns OpenCL C into SPIR-V with it. A static library, build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=23.1.3 P=/Programs/SPIRV-LLVM-Translator/23.1.3 PH=/Programs/SPIRV-Headers/1.4.363.0-git-cb42dec
   [ -f $PH/include/spirv/unified1/spirv.hpp ] || { echo "SPIRV-Headers missing (step spirv-tools)"; exit 1; }
   [ "$(llvm-config --version)" = 23.1.6 ] || { echo "LLVM 23.1.6 is not the LLVM here (step llvm)"; exit 1; }
   unpack SPIRV-LLVM-Translator-$V.tar.gz SPIRV-LLVM-Translator-$V
   rm -rf $P
   s2run /Data/Build/spirv-translator-cmake.log cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$P \
      -DCMAKE_INSTALL_LIBDIR=lib -DLLVM_DIR=/Programs/LLVM/23.1.6/lib/cmake/llvm -DLLVM_EXTERNAL_SPIRV_HEADERS_SOURCE_DIR=$PH \
      -DLLVM_SPIRV_INCLUDE_TESTS=OFF -DBUILD_SHARED_LIBS=OFF -DCCACHE_ALLOWED=OFF
   s2run /Data/Build/spirv-translator-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/spirv-translator-install.log cmake --install build
   mkdir -p $P/doc && install -m 644 LICENSE.TXT $P/doc/
   stage2_resources SPIRV-LLVM-Translator $V "LLVM/SPIR-V translator for LLVM 23.1 (Khronos; build root only)" \
      "Apache-2.0 WITH LLVM-exception" https://github.com/KhronosGroup/SPIRV-LLVM-Translator \
      https://github.com/KhronosGroup/SPIRV-LLVM-Translator/archive/refs/tags/v$V.tar.gz "LLVM 23.1" SPIRV-Headers
   ln -sfn $V /Programs/SPIRV-LLVM-Translator/Current
   SymlinkProgram SPIRV-LLVM-Translator $V | tail -n 1
   [ -f $P/lib/libLLVMSPIRVLib.a ] || { ls $P/lib; echo "no libLLVMSPIRVLib.a"; exit 1; }
   v=$(pkg-config --modversion LLVMSPIRVLib)
   case "$v" in 23.1.*) echo "pkg-config LLVMSPIRVLib $v" ;; *) echo "LLVMSPIRVLib reports version '$v' (Mesa wants 23.1.x)"; exit 1 ;; esac
   ;;
glslang)
   # glslang (Vulkan SDK 1.4.363): Mesa's Vulkan drivers (anv, radv) compile internal GLSL shaders with
   # glslangValidator while they are built. Against SPIRV-Tools of the same SDK. Build root only.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.4.363.0 P=/Programs/Glslang/1.4.363.0 PY=/Programs/Python/3.13.18/bin/python3.13
   unpack glslang-vulkan-sdk-$V.tar.gz glslang-vulkan-sdk-$V
   rm -rf $P
   s2run /Data/Build/glslang-cmake.log cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$P \
      -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_PREFIX_PATH=/Programs/SPIRV-Tools/$V -DBUILD_EXTERNAL=OFF -DALLOW_EXTERNAL_SPIRV_TOOLS=ON \
      -DENABLE_OPT=ON -DGLSLANG_TESTS=OFF -DBUILD_SHARED_LIBS=OFF -DPython3_EXECUTABLE=$PY
   s2run /Data/Build/glslang-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/glslang-install.log cmake --install build
   mkdir -p $P/doc && install -m 644 LICENSE.txt $P/doc/
   stage2_resources Glslang $V "GLSL/HLSL to SPIR-V compiler glslangValidator (Khronos, Vulkan SDK $V; build root only)" \
      "BSD-3-Clause AND others (see doc/LICENSE.txt)" https://github.com/KhronosGroup/glslang \
      https://github.com/KhronosGroup/glslang/archive/refs/tags/vulkan-sdk-$V.tar.gz SPIRV-Tools
   # 017.01 has glslang 8.13 as the program "GSLLang" (sic): its index links make room in this root
   stage2_unlink /Programs/GSLLang/
   ln -sfn $V /Programs/Glslang/Current
   SymlinkProgram Glslang $V | tail -n 1
   glslangValidator --version | head -n 1
   printf '#version 450\nlayout(local_size_x = 8) in;\nlayout(binding = 0) buffer B { uint v[]; };\nvoid main() { v[gl_GlobalInvocationID.x] *= 2u; }\n' > $WORK/t.comp
   glslangValidator -V --target-env vulkan1.2 -o $WORK/t.spv $WORK/t.comp > /dev/null && spirv-val --target-env vulkan1.2 $WORK/t.spv &&
      echo "glslang: test compute shader compiled and validated" || { echo "glslang test shader failed"; exit 1; }
   ;;
vulkan)
   # The Vulkan loader (libvulkan.so.1) and vulkaninfo, with the headers they are built from (all of the
   # Vulkan SDK 1.4.363). 017.01 has Mesa's Intel/AMD Vulkan drivers but no loader. X11 only (no
   # Wayland in 017.01). Loader and vulkaninfo go into the image; the headers stay in the build root.
   # 0.10.7: the loader's fallback data folders are only /usr/share. Its default "/usr/local/share:/usr/share"
   # names the same index twice in GoboLinux (both are /System/Index/share), so 0.10.4-0.10.6 listed every
   # Vulkan driver and device twice.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   S=vulkan-sdk-1.4.363.0 V=1.4.363 PH=/Programs/Vulkan-Headers/1.4.363 PL=/Programs/Vulkan-Loader/1.4.363 PT=/Programs/Vulkan-Tools/1.4.363
   U=https://github.com/KhronosGroup
   unpack Vulkan-Headers-$S.tar.gz Vulkan-Headers-$S
   rm -rf $PH
   s2run /Data/Build/vulkan-headers-cmake.log cmake -S . -B build -G Ninja -DCMAKE_INSTALL_PREFIX=$PH -DCMAKE_INSTALL_LIBDIR=lib
   s2run /Data/Build/vulkan-headers-install.log sh -c 'cmake --build build && cmake --install build'
   mkdir -p $PH/doc && install -m 644 LICENSE.md $PH/doc/
   stage2_resources Vulkan-Headers $V "Vulkan headers and registry (Khronos; build root only)" "Apache-2.0 OR MIT" \
      $U/Vulkan-Headers $U/Vulkan-Headers/archive/refs/tags/$S.tar.gz
   ln -sfn $V /Programs/Vulkan-Headers/Current
   SymlinkProgram Vulkan-Headers $V | tail -n 1
   unpack Vulkan-Loader-$S.tar.gz Vulkan-Loader-$S
   rm -rf $PL
   s2run /Data/Build/vulkan-loader-cmake.log cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PL \
      -DCMAKE_INSTALL_LIBDIR=lib -DVulkanHeaders_DIR=$PH/share/cmake/VulkanHeaders -DSYSCONFDIR=/etc \
      -DFALLBACK_DATA_DIRS=/usr/share -DBUILD_WSI_WAYLAND_SUPPORT=OFF -DBUILD_WSI_XCB_SUPPORT=ON -DBUILD_WSI_XLIB_SUPPORT=ON -DBUILD_TESTS=OFF
   s2run /Data/Build/vulkan-loader-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/vulkan-loader-install.log cmake --install build
   mkdir -p $PL/doc && install -m 644 LICENSE.txt $PL/doc/
   stage2_resources Vulkan-Loader $V "Vulkan loader libvulkan.so.1 (Khronos, Vulkan SDK $V)" "Apache-2.0" \
      $U/Vulkan-Loader $U/Vulkan-Loader/archive/refs/tags/$S.tar.gz LibX11 LibXCB LibXrandr
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $PL/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Vulkan-Loader/Current
   SymlinkProgram Vulkan-Loader $V | tail -n 1
   [ -e $PL/lib/libvulkan.so.1 ] || { ls $PL/lib; echo "no libvulkan.so.1"; exit 1; }
   unpack Vulkan-Tools-$S.tar.gz Vulkan-Tools-$S
   rm -rf $PT
   s2run /Data/Build/vulkan-tools-cmake.log cmake -S . -B build -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$PT \
      -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_PREFIX_PATH="$PH;$PL" -DVulkanHeaders_DIR=$PH/share/cmake/VulkanHeaders \
      -DBUILD_CUBE=OFF -DBUILD_ICD=OFF -DBUILD_TESTS=OFF -DBUILD_VULKANINFO=ON -DBUILD_WSI_WAYLAND_SUPPORT=OFF \
      -DBUILD_WSI_XCB_SUPPORT=ON -DBUILD_WSI_XLIB_SUPPORT=ON
   s2run /Data/Build/vulkan-tools-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/vulkan-tools-install.log cmake --install build
   mkdir -p $PT/doc && install -m 644 LICENSE.txt $PT/doc/
   stage2_resources Vulkan-Tools $V "vulkaninfo: Vulkan devices and drivers (Khronos, Vulkan SDK $V)" "Apache-2.0" \
      $U/Vulkan-Tools $U/Vulkan-Tools/archive/refs/tags/$S.tar.gz Vulkan-Loader
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $PT/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Vulkan-Tools/Current
   SymlinkProgram Vulkan-Tools $V | tail -n 1
   [ -x $PT/bin/vulkaninfo ] || { ls $PT/bin; echo "no vulkaninfo"; exit 1; }
   # vulkaninfo loads libvulkan.so.1 at run time (dlopen), it does not link it
   ! ldd $PT/bin/vulkaninfo | grep -q 'not found' || { ldd $PT/bin/vulkaninfo; echo "vulkaninfo misses libraries"; exit 1; }
   strings $PT/bin/vulkaninfo | grep -qx 'libvulkan.so.1' || { echo "vulkaninfo does not name libvulkan.so.1"; exit 1; }
   case "$(readlink -f /System/Index/lib/libvulkan.so.1)" in $PL/lib/*) ;; *) echo "libvulkan.so.1 is not the new loader's"; exit 1 ;; esac
   ! strings $PL/lib/libvulkan.so.1 | grep -q '/usr/local/share' || { echo "the loader still names /usr/local/share (FALLBACK_DATA_DIRS)"; exit 1; }
   ;;
libdrm)
   # libdrm 2.4.134 (017.01: 2.4.100; Mesa 26 needs >= 2.4.133 for radeonsi/radv). Same sonames
   # (libdrm.so.2, _amdgpu.so.1, _intel.so.1, _nouveau.so.2, _radeon.so.1); 2.4.100's libkms.so.1 is
   # gone upstream (nothing in 017.01 links it). Goes into the image in place of 2.4.100.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.4.134 P=/Programs/LibDRM/2.4.134
   unpack libdrm-$V.tar.xz libdrm-$V
   rm -rf $P
   s2run /Data/Build/libdrm-meson.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      -Dintel=enabled -Dradeon=enabled -Damdgpu=enabled -Dnouveau=enabled -Dvmwgfx=enabled \
      -Domap=disabled -Dexynos=disabled -Dfreedreno=disabled -Dtegra=disabled -Dvc4=disabled -Detnaviv=disabled \
      -Dcairo-tests=disabled -Dman-pages=disabled -Dvalgrind=disabled -Dtests=false -Dudev=false -Dinstall-test-programs=false
   s2run /Data/Build/libdrm-build.log ninja -C build
   s2run /Data/Build/libdrm-install.log ninja -C build install
   mkdir -p $P/doc && sed -n '1,/\*\//p' xf86drm.c > $P/doc/COPYING
   stage2_resources LibDRM $V "Userspace interface to the kernel's direct rendering manager (DRM)" "MIT" \
      https://dri.freedesktop.org/ https://dri.freedesktop.org/libdrm/libdrm-$V.tar.xz LibPCIAccess
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $P/Resources/GoboRefinedStage
   stage2_unlink /Programs/LibDRM/2.4.100/
   ln -sfn $V /Programs/LibDRM/Current
   SymlinkProgram LibDRM $V | tail -n 1
   for l in libdrm.so.2 libdrm_amdgpu.so.1 libdrm_intel.so.1 libdrm_nouveau.so.2 libdrm_radeon.so.1
   do
      case "$(readlink -f /System/Index/lib/$l)" in $P/lib/*) ;; *) echo "$l is not LibDRM $V's"; exit 1 ;; esac
   done
   [ "$(pkg-config --modversion libdrm)" = $V ] || { echo "pkg-config libdrm is not $V"; exit 1; }
   ;;
libglvnd)
   # libglvnd 1.7.0 (017.01: 1.2.0; Mesa 26 needs >= 1.3.2): libGL, libEGL, libGLX, libGLES*, libOpenGL
   # dispatch to the vendor library (Mesa). Same sonames. The EGL vendor folders are the ones 017.01's
   # build uses (/System/Settings/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d); libglvnd installs
   # nothing into them. Goes into the image in place of 1.2.0.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.7.0 P=/Programs/LibGLVnd/1.7.0
   unpack libglvnd-v$V.tar.gz libglvnd-v$V
   rm -rf $P
   touch $WORK/libglvnd-stamp
   s2run /Data/Build/libglvnd-meson.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      --sysconfdir=/System/Settings --datadir=/usr/share -Dx11=enabled -Dglx=enabled -Degl=true -Dgles1=true -Dgles2=true -Dheaders=true
   s2run /Data/Build/libglvnd-build.log ninja -C build
   s2run /Data/Build/libglvnd-install.log ninja -C build install
   [ -z "$(find /System/Settings/glvnd /System/Index/share/glvnd -newer $WORK/libglvnd-stamp 2> /dev/null)" ] ||
      { echo "libglvnd installed files outside its program folder"; exit 1; }
   mkdir -p $P/doc && install -m 644 README.md $P/doc/
   stage2_resources LibGLVnd $V "GL Vendor-Neutral Dispatch library (libGL, libEGL, libGLX, libGLES, libOpenGL)" "MIT" \
      https://gitlab.freedesktop.org/glvnd/libglvnd https://gitlab.freedesktop.org/glvnd/libglvnd/-/archive/v$V/libglvnd-v$V.tar.gz LibX11 LibXext
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $P/Resources/GoboRefinedStage
   stage2_unlink /Programs/LibGLVnd/1.2.0/
   ln -sfn $V /Programs/LibGLVnd/Current
   SymlinkProgram LibGLVnd $V | tail -n 1
   for l in libGL.so.1 libEGL.so.1 libGLX.so.0 libGLdispatch.so.0 libOpenGL.so.0 libGLESv2.so.2 libGLESv1_CM.so.1
   do
      case "$(readlink -f /System/Index/lib/$l)" in $P/lib/*) ;; *) echo "$l is not LibGLVnd $V's"; exit 1 ;; esac
   done
   strings $P/lib/libEGL.so.1 | grep -qx '/System/Settings/glvnd/egl_vendor.d:/usr/share/glvnd/egl_vendor.d' ||
      { strings $P/lib/libEGL.so.1 | grep egl_vendor; echo "libEGL looks for EGL vendors elsewhere"; exit 1; }
   ;;
mesa)
   # Mesa 26.3.1 (017.01: 19.3.3), X11 only: Gallium nouveau (NVIDIA), iris + crocus (Intel), radeonsi +
   # r600 (AMD), svga (VirtualBox/VMware), zink (GL on Vulkan), llvmpipe + softpipe (software); Vulkan
   # anv (Intel), radv (AMD), lavapipe (software); VA-API for nouveau/radeonsi/r600 (free codecs only:
   # Mesa's default "all_free"). LLVM 23.1.6 is static (llvm.org's build):
   # linked into Mesa's libraries (libgallium, libvulkan_*), nothing named libLLVM goes into the image.
   # GLX on X11 is DRI3-only since Mesa 25; for Xorg 1.20's AIGLX Mesa still builds the "dril" loader
   # stubs (lib/dri/<name>_dri.so). No libxatracker any more (Xorg's vmware DDX needs it): VirtualBox
   # and VMware go to the modesetting driver (spin/ab/20-gobo-modesetting.conf).
   # 0.10.7: + NVK (Vulkan for NVIDIA, Kepler and newer; written partly in Rust: step rust gives rustc,
   # bindgen, cbindgen) and Mesa's device-select layer (DRI_PRIME then also picks the GPU of a Vulkan
   # program: "Launch in boost mode"). NVK's Rust crates (syn, proc-macro2, quote, unicode-ident, paste,
   # rustc-hash) are pinned in build/sources.manifest and put into subprojects/packagecache; meson runs
   # with --wrap-mode=nodownload, so nothing is fetched while building.
   # Which OpenGL driver an NVIDIA GPU gets (Mesa 26.3.1, src/loader/loader.c nouveau_zink_predicate):
   # zink (OpenGL on Vulkan, i.e. on NVK) when the kernel has NOUVEAU_GETPARAM_HAS_VMA_TILEMODE and the
   # chipset is >= 0x160 (Turing and newer); always zink from 0x1a0 (Blackwell); else Gallium nouveau
   # (Pascal GTX 10xx = 0x13x stays on nouveau). NOUVEAU_USE_ZINK=0/1 overrides below Blackwell. If NVK
   # cannot take a Turing+ card, GLX's fallback runs zink without a device and lands on another GPU:
   # gobo-gpu-env (session start) sets NOUVEAU_USE_ZINK=0 then (spin/gobo-gpu-env).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=26.3.1 P=/Programs/Mesa/26.3.1
   # 017.01's Rust 1.41.0 is a rustup install whose Environment puts its proxies first in PATH ("no default
   # toolchain configured"): the stage-2 Rust (step rust) goes before it
   export PATH=/Programs/Rust/1.100.0/bin:$PATH
   [ "$(rustc --version | cut -d' ' -f2)" = 1.100.0 ] && command -v bindgen > /dev/null && command -v cbindgen > /dev/null ||
      { echo "rustc 1.100.0 / bindgen / cbindgen missing (step rust)"; exit 1; }
   [ "$(readlink /Programs/LibDRM/Current)" = 2.4.134 ] && [ "$(readlink /Programs/LibGLVnd/Current)" = 1.7.0 ] ||
      { echo "LibDRM 2.4.134 / LibGLVnd 1.7.0 are not built (steps libdrm, libglvnd)"; exit 1; }
   command -v glslangValidator > /dev/null && pkg-config --exists LLVMSPIRVLib SPIRV-Tools ||
      { echo "glslang / SPIRV-LLVM-Translator / SPIRV-Tools missing (steps glslang, spirv-translator, spirv-tools)"; exit 1; }
   unpack mesa-$V.tar.xz mesa-$V
   rm -rf $P
   # NVK's crates: each wrap's source_filename, from the pinned .crate files (same bytes; meson checks
   # the wrap's source_hash)
   mkdir -p subprojects/packagecache
   for w in syn-2 proc-macro2-1 quote-1 unicode-ident-1 paste-1 rustc-hash-2
   do
      f=$(sed -n 's/^source_filename = //p' subprojects/$w-rs.wrap)
      need ${f%.tar.gz}.crate
      cp $SRC/${f%.tar.gz}.crate subprojects/packagecache/$f
   done
   # the llvm.org LLVM is built without RTTI: Mesa's C++ must be too (cpp_rtti=false)
   [ "$(llvm-config --has-rtti)" = NO ] || { echo "LLVM has RTTI now: drop -Dcpp_rtti=false"; exit 1; }
   # TLS: Mesa picks -mtls-dialect=gnu2 when the toolchain runs it, but gold (017.01's default ld) then
   # failed on gcc 14's code ("TLS relocation against invalid instruction"). Kept on the classic dialect
   # with ld.bfd too (proven in the VM; gnu2 is only a speed-up)
   s2run /Data/Build/mesa-meson.log meson setup build --prefix=$P --libdir=lib --sysconfdir=/etc --buildtype=release \
      -Db_ndebug=true -Dbackend_max_links=2 -Dcpp_rtti=false -Dc_args=-mtls-dialect=gnu -Dcpp_args=-mtls-dialect=gnu \
      -Dplatforms=x11 -Dglx=dri -Degl=enabled -Dgbm=enabled -Dglvnd=enabled -Dopengl=true -Dgles1=enabled -Dgles2=enabled \
      -Dgallium-drivers=nouveau,iris,crocus,radeonsi,r600,llvmpipe,softpipe,svga,zink \
      -Dvulkan-drivers=intel,amd,swrast,nouveau -Dvulkan-layers=device-select -Dtools=[] --wrap-mode=nodownload \
      -Dgallium-va=enabled -Dvideo-codecs=all_free -Dgallium-rusticl=false -Dmicrosoft-clc=disabled \
      -Dllvm=enabled -Dshared-llvm=disabled -Dzstd=enabled -Dexpat=enabled -Dxmlconfig=enabled \
      -Dvalgrind=disabled -Dlibunwind=disabled -Dlmsensors=disabled -Dbuild-tests=false -Dhtml-docs=disabled
   sed -n '/^Message: Configuration summary\|^mesa [0-9]/,$p' /Data/Build/mesa-meson.log | grep -v '^ *$' | head -n 80
   t0=$(date +%s)
   s2run /Data/Build/mesa-build.log ninja -C build
   echo "mesa: compiled in $(( $(date +%s) - t0 )) s"
   s2run /Data/Build/mesa-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 docs/license.rst $P/doc/
   stage2_resources Mesa $V "OpenGL, EGL, GBM, Vulkan and VA-API drivers (Gallium, Intel/AMD/NVIDIA/software Vulkan)" "MIT AND others (see doc/license.rst)" \
      https://www.mesa3d.org/ https://archive.mesa3d.org/mesa-$V.tar.xz LibDRM LibGLVnd LibVA Expat ZLib Zstd ELFUtils LibXML2 LibXshmfence
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $P/Resources/GoboRefinedStage
   stage2_unlink /Programs/Mesa/19.3.3/
   ln -sfn $V /Programs/Mesa/Current
   SymlinkProgram Mesa $V | tail -n 1
   # checks: the drivers named above, nothing of LLVM/clang/SPIRV needed at run time
   for f in lib/libGLX_mesa.so.0 lib/libEGL_mesa.so.0 lib/libgbm.so.1 lib/libvulkan_intel.so lib/libvulkan_radeon.so lib/libvulkan_lvp.so \
            lib/dri/nouveau_dri.so lib/dri/iris_dri.so lib/dri/crocus_dri.so lib/dri/radeonsi_dri.so lib/dri/r600_dri.so \
            lib/dri/swrast_dri.so lib/dri/kms_swrast_dri.so lib/dri/vmwgfx_dri.so lib/dri/zink_dri.so \
            lib/dri/nouveau_drv_video.so lib/dri/radeonsi_drv_video.so lib/dri/r600_drv_video.so \
            share/vulkan/icd.d/intel_icd.x86_64.json share/vulkan/icd.d/radeon_icd.x86_64.json share/vulkan/icd.d/lvp_icd.x86_64.json             lib/libvulkan_nouveau.so share/vulkan/icd.d/nouveau_icd.x86_64.json             lib/libVkLayer_MESA_device_select.so share/vulkan/implicit_layer.d/VkLayer_MESA_device_select.json
   do [ -e $P/$f ] || { echo "Mesa $V: $f missing"; ls $P/lib $P/lib/dri; exit 1; }
   done
   for f in $(find $P/lib -name '*.so*' -type f)
   do
      ! ldd "$f" | grep -q 'not found' || { ldd "$f" | grep 'not found'; echo "$f misses libraries"; exit 1; }
      ! readelf -d "$f" | grep -E 'NEEDED.*(libLLVM|libclang|libSPIRV|libLTO)' || { echo "$f needs a build-root library"; exit 1; }
   done
   # the Vulkan drivers load and answer (no display needed): lavapipe lists its device; anv/radv find no
   # GPU in the build root and must say so, not crash (the gold link of 0.10.4's first build crashed)
   VK_DRIVER_FILES=$P/share/vulkan/icd.d/lvp_icd.x86_64.json vulkaninfo --summary > /Data/Build/mesa-vk-lvp.log 2>&1 &&
      grep -q 'llvmpipe' /Data/Build/mesa-vk-lvp.log || { tail -n 20 /Data/Build/mesa-vk-lvp.log; echo "vulkaninfo with lavapipe failed"; exit 1; }
   grep -m 1 'deviceName' /Data/Build/mesa-vk-lvp.log
   for d in intel radeon nouveau
   do
      rc=0; VK_DRIVER_FILES=$P/share/vulkan/icd.d/${d}_icd.x86_64.json vulkaninfo --summary > /Data/Build/mesa-vk-$d.log 2>&1 || rc=$?
      [ $rc -lt 128 ] || { tail -n 20 /Data/Build/mesa-vk-$d.log; echo "vulkaninfo with the $d driver crashed (exit $rc)"; exit 1; }
      echo "vulkaninfo with the $d driver and no such GPU: exit $rc (no crash)"
   done
   # all drivers at once, through the index as on an installed system: the software device once (0.10.4-0.10.6
   # listed every device twice, see step vulkan), the device-select layer found by the loader
   vulkaninfo --summary > /Data/Build/mesa-vk-all.log 2>&1 || true
   n=$(grep -c 'deviceName *= *llvmpipe' /Data/Build/mesa-vk-all.log || true)
   [ "$n" = 1 ] || { grep -m 8 -E 'deviceName|ERROR' /Data/Build/mesa-vk-all.log; echo "vulkaninfo lists llvmpipe $n times (want 1)"; exit 1; }
   grep -q 'VK_LAYER_MESA_device_select' /Data/Build/mesa-vk-all.log || { echo "the loader does not find the device-select layer"; exit 1; }
   echo "vulkaninfo (all drivers): llvmpipe listed once, VK_LAYER_MESA_device_select found"
   echo "libgallium needs: $(readelf -d $P/lib/libgallium-$V.so | sed -n 's/.*NEEDED.*\[\(.*\)\]/\1/p' | tr '\n' ' ')"
   du -sh $P $P/lib/libgallium-$V.so $P/lib/libvulkan_*.so $P/lib/libVkLayer_MESA_device_select.so
   ;;
mesa-demos)
   # glxinfo, eglinfo and glxgears from mesa-demos 9.0.0 (017.01 has none of them): "glxinfo -B" shows
   # the OpenGL driver in use. Only these three programs are installed. Goes into the image.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=9.0.0 P=/Programs/Mesa-Demos/9.0.0
   [ "$(readlink /Programs/Mesa/Current)" = 26.3.1 ] || { echo "Mesa 26.3.1 is not built (step mesa)"; exit 1; }
   unpack mesa-demos-$V.tar.xz mesa-demos-$V
   rm -rf $P
   s2run /Data/Build/mesa-demos-meson.log meson setup build --prefix=$P --buildtype=release \
      -Degl=enabled -Dx11=enabled -Dgles1=disabled -Dgles2=disabled -Dglut=disabled -Dosmesa=disabled \
      -Dlibdrm=enabled -Dvulkan=disabled -Dwayland=disabled
   s2run /Data/Build/mesa-demos-build.log ninja -C build src/xdemos/glxinfo src/xdemos/glxgears src/egl/opengl/eglinfo
   mkdir -p $P/bin $P/doc
   install -m 755 build/src/xdemos/glxinfo build/src/xdemos/glxgears build/src/egl/opengl/eglinfo $P/bin/
   sed -n '1,/\*\//p' src/xdemos/glxinfo.c > $P/doc/COPYING
   stage2_resources Mesa-Demos $V "glxinfo, eglinfo, glxgears (OpenGL information and test)" "MIT" \
      https://gitlab.freedesktop.org/mesa/demos https://archive.mesa3d.org/demos/mesa-demos-$V.tar.xz LibGLVnd LibX11
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.4)" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Mesa-Demos/Current
   SymlinkProgram Mesa-Demos $V | tail -n 1
   for b in glxinfo eglinfo glxgears
   do ! ldd $P/bin/$b | grep -q 'not found' || { ldd $P/bin/$b; echo "$b misses libraries"; exit 1; }
   done
   ;;
rust)
   # 0.10.7: Rust 1.100.0 (the official standalone installer: rustc, cargo, the x86_64 standard library),
   # with bindgen 0.72.1 and cbindgen 0.29.2 built by that cargo from their crates.io sources: Mesa's NVK
   # (step mesa) needs Rust >= 1.85, bindgen >= 0.71.1 (not 0.72.0/0.73.0/0.73.1) and cbindgen >= 0.28.
   # Every crate is a pinned file of build/sources.manifest (step rust; each crate's sha256 is the one the
   # crate's Cargo.lock / crates.io names); they are put into a cargo "vendor" folder here and cargo runs
   # --offline --locked: nothing is fetched while building. Build root only (nothing of Rust in the image).
   # bindgen loads LLVM 23.1.6's libclang.so (step llvm) at run time.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=1.100.0 P=/Programs/Rust/1.100.0 T=rust-1.100.0-x86_64-unknown-linux-gnu.tar.xz
   BG=0.72.1 CB=0.29.2 M=$SPIN/../build/sources.manifest
   [ -f $M ] || { echo "no build/sources.manifest next to spin/"; exit 1; }
   [ -e /Programs/LLVM/23.1.6/lib/libclang.so ] || { echo "LLVM 23.1.6 has no lib/libclang.so (step llvm): bindgen needs it"; exit 1; }
   unpack $T rust-$V-x86_64-unknown-linux-gnu
   rm -rf $P
   ./install.sh --prefix=$P --components=rustc,cargo,rust-std-x86_64-unknown-linux-gnu --disable-ldconfig > /Data/Build/rust-install.log 2>&1 ||
      { tail -n 20 /Data/Build/rust-install.log; exit 1; }
   mkdir -p $P/doc && install -m 644 LICENSE-APACHE LICENSE-MIT COPYRIGHT $P/doc/
   rm -rf $P/share/doc
   # the crates: one folder per crate in a vendor folder (cargo checks each against its .cargo-checksum.json)
   VD=$WORK/vendor CH=$WORK/cargo-home
   rm -rf $VD $CH && mkdir -p $VD $CH
   n=0
   while read -r st ver file sum rest
   do
      case "$file" in *.crate) ;; *) continue ;; esac
      need $file
      [ "$(sha256sum $SRC/$file | cut -d' ' -f1)" = "$sum" ] || { echo "$file: sha256 differs from the manifest"; exit 1; }
      d=${file%.crate}
      tar xzf $SRC/$file -C $VD --no-same-owner
      [ -f $VD/$d/Cargo.toml ] || { echo "$file did not unpack to $d/"; exit 1; }
      printf '{"files":{},"package":"%s"}\n' "$sum" > $VD/$d/.cargo-checksum.json
      n=$((n + 1))
   done < <(awk '$1 == "rust"' $M)
   echo "crates for bindgen/cbindgen: $n"
   printf '[source.crates-io]\nreplace-with = "vendored"\n[source.vendored]\ndirectory = "%s"\n[net]\noffline = true\n' $VD > $CH/config.toml
   export CARGO_HOME=$CH PATH=$P/bin:$PATH RUSTFLAGS="-C link-arg=-fuse-ld=bfd"   # ld.bfd: see the note above pymods
   [ "$(rustc --version | cut -d' ' -f2)" = $V ] || { rustc --version; echo "rustc is not $V"; exit 1; }
   for c in bindgen-cli-$BG cbindgen-$CB
   do
      [ -d $VD/$c ] || { echo "crate $c is not in the manifest"; exit 1; }
      rm -rf $WORK/$c && cp -a $VD/$c $WORK/$c
      ( cd $WORK/$c && cargo install --path . --root $WORK/inst --locked --offline --jobs $(nproc) ) > /Data/Build/rust-$c.log 2>&1 ||
         { grep -m 10 -B 2 -A 6 'error' /Data/Build/rust-$c.log | head -n 60; tail -n 20 /Data/Build/rust-$c.log; exit 1; }
   done
   install -m 755 $WORK/inst/bin/bindgen $WORK/inst/bin/cbindgen $P/bin/
   stage2_resources Rust $V "Rust compiler and cargo (official build), bindgen $BG and cbindgen $CB: for building Mesa's NVK (build root only)" \
      "MIT OR Apache-2.0" https://www.rust-lang.org/ https://static.rust-lang.org/dist/$T "Glibc >= 2.17" GCC LLVM
   for d in /Programs/Rust/*/
   do
      case "$(basename $d)" in $V|Settings|Current) ;; *) stage2_unlink $d ;; esac
   done
   ln -sfn $V /Programs/Rust/Current
   SymlinkProgram Rust $V | tail -n 1
   unset RUSTFLAGS CARGO_HOME
   # checks: the index names the new tools; bindgen runs with libclang 23; rustc builds and links a program
   for b in rustc cargo bindgen cbindgen
   do case "$(readlink -f /System/Index/bin/$b)" in $P/bin/*) ;; *) echo "$b in the index is not Rust $V's"; exit 1 ;; esac
   done
   echo "$(rustc --version); $(cargo --version); $(bindgen --version); $(cbindgen --version)"
   [ "$(bindgen --version)" = "bindgen $BG" ] && [ "$(cbindgen --version)" = "cbindgen $CB" ] || { echo "bindgen/cbindgen versions differ"; exit 1; }
   cd $WORK && printf 'struct gobo_point { int x; int y; };\nint gobo_add(int a, int b);\n' > t.h
   bindgen t.h -o t.rs > /Data/Build/rust-bindgen-test.log 2>&1 && grep -q 'pub struct gobo_point' t.rs && grep -q 'pub fn gobo_add' t.rs ||
      { cat /Data/Build/rust-bindgen-test.log; echo "bindgen test failed (libclang?)"; exit 1; }
   printf 'fn main() { let v: Vec<u32> = (1..=4).collect(); println!("rustc: sum {}", v.iter().sum::<u32>()); }\n' > t.rs
   rustc -O -C link-arg=-fuse-ld=bfd t.rs -o trs && ./trs
   du -sh $P
   ;;
cryptsetup)
   # 0.10.7: cryptsetup 2.8.8 (017.01: 2.3.0). 2.8.2 and later open BitLocker volumes whose key is stored
   # in the clear ("VMK protected with clear key": BitLocker suspended or waiting for activation, common on
   # new Windows laptops); 2.3.0 skips that entry. gobo-settings-helper maps such volumes read-only.
   # Same library soname (libcryptsetup.so.12). OpenSSL backend, internal Argon2; no SSH token plugin, no
   # external token plugins, no OPAL. Goes into the image in place of 2.3.0.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"   # not 017.01's default ld (gold): see the note above pymods
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.8.8 P=/Programs/CryptSetup/2.8.8
   old=$(ls -d /Programs/CryptSetup/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   echo "CryptSetup in the root before: $(ls /Programs/CryptSetup 2> /dev/null | tr '\n' ' ')"
   unpack cryptsetup-$V.tar.xz cryptsetup-$V
   rm -rf $P
   s2run /Data/Build/cryptsetup-configure.log ./configure --prefix=$P --libdir=$P/lib --sysconfdir=/System/Settings \
      --with-crypto_backend=openssl --disable-asciidoc --disable-ssh-token --disable-external-tokens --disable-hw-opal \
      --disable-selinux --disable-static --disable-nls --disable-fips --disable-pwquality --disable-passwdqc
   s2run /Data/Build/cryptsetup-build.log make -j$(nproc)
   s2run /Data/Build/cryptsetup-install.log make install
   rm -rf $P/lib/tmpfiles.d
   mkdir -p $P/doc && install -m 644 COPYING README.licensing $P/doc/
   stage2_resources CryptSetup $V "Disk encryption tools (dm-crypt, LUKS, BitLocker, TrueCrypt) and libcryptsetup" \
      "GPL-2.0-or-later AND LGPL-2.1-or-later" https://gitlab.com/cryptsetup/cryptsetup \
      https://cdn.kernel.org/pub/linux/utils/cryptsetup/v2.8/cryptsetup-$V.tar.xz LVM2 JSON-C Popt OpenSSL Util-Linux
   echo "built in the stage-2 build root (glibc 2.38) of GoboRefined's build/build.sh; in the image (0.10.7)" > $P/Resources/GoboRefinedStage
   for d in $old
   do stage2_unlink $d
   done
   ln -sfn $V /Programs/CryptSetup/Current
   SymlinkProgram CryptSetup $V | tail -n 1
   [ "$(cryptsetup --version | cut -d' ' -f2)" = $V ] || { cryptsetup --version; echo "cryptsetup is not $V"; exit 1; }
   case "$(readlink -f /System/Index/sbin/cryptsetup)" in $P/*) ;; *) echo "/System/Index/sbin/cryptsetup is not $V's"; exit 1 ;; esac
   [ -e $P/lib/libcryptsetup.so.12 ] || { ls $P/lib; echo "no libcryptsetup.so.12"; exit 1; }
   for f in $P/sbin/cryptsetup $P/lib/libcryptsetup.so.12
   do ! ldd "$f" | grep -q 'not found' || { ldd "$f"; echo "$f misses libraries"; exit 1; }
   done
   cryptsetup --help | grep -q 'bitlk' || { echo "cryptsetup knows no BITLK"; exit 1; }
   # LUKS2 header and key slot (Argon2id) on a plain file: no device-mapper needed (the passphrase is a test string)
   cd $WORK && truncate -s 32M luks.img
   printf 'gobo-build-test' | cryptsetup luksFormat --type luks2 --batch-mode --pbkdf argon2id --pbkdf-memory 32768 \
      --pbkdf-force-iterations 4 --key-file=- luks.img > /Data/Build/cryptsetup-test.log 2>&1 &&
   cryptsetup isLuks luks.img && cryptsetup luksDump luks.img | grep -q '^Version:[[:space:]]*2' &&
   printf 'gobo-build-test' | cryptsetup open --test-passphrase --key-file=- luks.img >> /Data/Build/cryptsetup-test.log 2>&1 ||
      { cat /Data/Build/cryptsetup-test.log; echo "cryptsetup LUKS2 test failed"; exit 1; }
   echo "cryptsetup $V: LUKS2 format, dump and passphrase test passed"
   ;;
# --- 0.10.9 (P5a base refresh): security & network core in stage 2 (glibc 2.38, ld.bfd) -------------
zlib)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.4 P=/Programs/ZLib/1.4
   old=$(ls -d /Programs/ZLib/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack zlib-$V.tar.xz zlib-$V
   rm -rf $P
   s2run /Data/Build/zlib-configure.log ./configure --prefix=$P --libdir=$P/lib
   s2run /Data/Build/zlib-build.log make -j$(nproc)
   s2run /Data/Build/zlib-install.log make install
   rm -f $P/lib/libz.a
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources ZLib $V "Compression library (zlib)" "Zlib" https://zlib.net/ \
      https://github.com/madler/zlib/releases/download/v$V/zlib-$V.tar.xz Glibc
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/ZLib/Current
   SymlinkProgram ZLib $V | tail -n 1
   [ -e $P/lib/libz.so.1 ] || { ls -la $P/lib; exit 1; }
   ;;
expat)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.11.0 P=/Programs/Expat/2.11.0
   old=$(ls -d /Programs/Expat/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack expat-$V.tar.xz expat-$V
   rm -rf $P
   s2run /Data/Build/expat-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static --without-docbook
   s2run /Data/Build/expat-build.log make -j$(nproc)
   s2run /Data/Build/expat-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Expat $V "Stream-oriented XML parser library" "MIT" https://libexpat.github.io/ \
      https://github.com/libexpat/libexpat/releases/download/R_2_11_0/expat-$V.tar.xz Glibc
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Expat/Current
   SymlinkProgram Expat $V | tail -n 1
   [ -e $P/lib/libexpat.so.1 ] || { ls -la $P/lib; exit 1; }
   ;;
libwebp)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.6.0 P=/Programs/LibWebP/1.6.0
   old=$(ls -d /Programs/LibWebP/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libwebp-$V.tar.gz libwebp-$V
   rm -rf $P
   s2run /Data/Build/libwebp-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --enable-libwebpmux --enable-libwebpdemux --enable-libwebpdecoder --enable-libwebpextras
   s2run /Data/Build/libwebp-build.log make -j$(nproc)
   s2run /Data/Build/libwebp-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibWebP $V "WebP image codec library" "BSD-3-Clause" https://developers.google.com/speed/webp \
      https://storage.googleapis.com/downloads.webmproject.org/releases/webp/libwebp-$V.tar.gz Glibc
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibWebP/Current
   SymlinkProgram LibWebP $V | tail -n 1
   for so in libwebp.so.7 libwebpdecoder.so.3 libwebpdemux.so.2 libwebpmux.so.3; do
      [ -e $P/lib/$so ] || { ls -la $P/lib; echo "missing $so"; exit 1; }
   done
   ;;
freetype)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.15.0 P=/Programs/FreeType/2.15.0
   old=$(ls -d /Programs/FreeType/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack freetype-$V.tar.xz freetype-$V
   rm -rf $P
   s2run /Data/Build/freetype-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --enable-freetype-config --with-harfbuzz=no --with-zlib=yes --with-png=yes --with-bzip2=auto --with-brotli=no
   s2run /Data/Build/freetype-build.log make -j$(nproc)
   s2run /Data/Build/freetype-install.log make install
   mkdir -p $P/doc && install -m 644 LICENSE.TXT docs/FTL.TXT $P/doc/
   stage2_resources FreeType $V "Font rendering library" "FTL OR GPL-2.0-or-later" https://freetype.org/ \
      https://download.savannah.gnu.org/releases/freetype/freetype-$V.tar.xz Glibc ZLib LibPNG
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/FreeType/Current
   SymlinkProgram FreeType $V | tail -n 1
   [ -e $P/lib/libfreetype.so.6 ] || { ls -la $P/lib; exit 1; }
   ;;
openssl11)
   # Final 1.1.1 security release (runtime .so.1.1 ONLY, no headers/CLI/unversioned .so) so
   # stock 017.01 binaries (Qt 5.14, PulseAudio 13, Python 3.8, Eudev, Kmod, LibArchive...) keep running.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.1.1w P=/Programs/OpenSSL-Compat/1.1.1w
   unpack openssl-$V.tar.gz openssl-$V
   rm -rf $P && mkdir -p $P/lib $P/doc
   s2run /Data/Build/openssl11-configure.log ./Configure linux-x86_64 --prefix=$P --libdir=lib \
      --openssldir=/System/Settings/ssl shared no-tests -fuse-ld=bfd
   s2run /Data/Build/openssl11-build.log make -j$(nproc) build_libs
   install -m 755 libcrypto.so.1.1 libssl.so.1.1 $P/lib/
   install -m 644 LICENSE $P/doc/
   stage2_resources OpenSSL-Compat $V "OpenSSL 1.1.1w runtime compatibility libraries (libssl.so.1.1, libcrypto.so.1.1)" \
      "OpenSSL" https://www.openssl.org/ https://github.com/openssl/openssl/releases/download/OpenSSL_1_1_1w/openssl-$V.tar.gz Glibc
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   rm -f /System/Index/lib/libssl.so.1.1 /System/Index/lib/libcrypto.so.1.1
   ln -sfn $V /Programs/OpenSSL-Compat/Current
   SymlinkProgram OpenSSL-Compat $V | tail -n 1
   case "$(readlink -f /System/Index/lib/libssl.so.1.1)" in $P/lib/*) ;; *) echo "libssl.so.1.1 not linked to $P"; exit 1 ;; esac
   ;;
openssl)
   # OpenSSL 3.5 LTS (supported to 2030): default libssl.so.3, libcrypto.so.3, headers, openssl CLI.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.5.9 P=/Programs/OpenSSL/3.5.9
   old=$(ls -d /Programs/OpenSSL/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack openssl-$V.tar.gz openssl-$V
   rm -rf $P
   s2run /Data/Build/openssl-configure.log ./Configure linux-x86_64 --prefix=$P --libdir=lib \
      --openssldir=/System/Settings/ssl shared zlib no-tests -fuse-ld=bfd
   s2run /Data/Build/openssl-build.log make -j$(nproc)
   s2run /Data/Build/openssl-install.log make install_sw
   rm -f $P/lib/libcrypto.a $P/lib/libssl.a
   mkdir -p $P/doc && install -m 644 LICENSE.txt $P/doc/
   stage2_resources OpenSSL $V "OpenSSL 3.5 LTS cryptography and TLS toolkit" "Apache-2.0" https://www.openssl.org/ \
      https://github.com/openssl/openssl/releases/download/openssl-$V/openssl-$V.tar.gz Glibc ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/OpenSSL/Current
   SymlinkProgram OpenSSL $V | tail -n 1
   openssl version | grep -q "^OpenSSL $V " || { openssl version; exit 1; }
   [ -e /System/Index/lib/libssl.so.3 ] && [ -e /System/Index/lib/libssl.so.1.1 ] || { ls -la /System/Index/lib/libssl*; exit 1; }
   ;;
sudo)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.9.17p2 P=/Programs/Sudo/1.9.17p2
   old=$(ls -d /Programs/Sudo/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack sudo-$V.tar.gz sudo-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/sudo-configure.log ./configure --prefix=$P --libdir=$P/lib --libexecdir=$P/lib \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable \
      --with-runas-default=#0 --without-sendmail --with-mailto= --with-pam \
      --with-logpath=/Data/Variable/log/sudo.log --with-rundir=/Data/Variable/run/sudo \
      --enable-log-host --with-env-editor --with-all-insults
   s2run /Data/Build/sudo-build.log make -j$(nproc)
   s2run /Data/Build/sudo-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest$P $P
   chmod 4755 $P/bin/sudo
   mkdir -p $P/doc && install -m 644 LICENSE.md $P/doc/
   stage2_resources Sudo $V "Execute commands as another user" "ISC AND BSD-3-Clause" https://www.sudo.ws/ \
      https://www.sudo.ws/dist/sudo-$V.tar.gz Glibc Linux-PAM ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Sudo/Current
   SymlinkProgram Sudo $V | tail -n 1
   sudo --version | head -n 1 | grep -q "Sudo version $V" || { sudo --version; exit 1; }
   ! ldd $P/bin/sudo | grep -q 'not found' || { ldd $P/bin/sudo; exit 1; }
   ;;
curl)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=8.23.0 P=/Programs/Curl/8.23.0
   old=$(ls -d /Programs/Curl/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack curl-$V.tar.xz curl-$V
   rm -rf $P
   s2run /Data/Build/curl-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --with-openssl --with-ca-bundle=/etc/ssl/certs/ca-certificates.crt \
      --without-libpsl --without-libidn2 --disable-ldap --disable-ldaps
   s2run /Data/Build/curl-build.log make -j$(nproc)
   s2run /Data/Build/curl-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Curl $V "Command-line tool and library for transferring data with URLs" "curl" https://curl.se/ \
      https://github.com/curl/curl/releases/download/curl-8_23_0/curl-$V.tar.xz Glibc OpenSSL ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Curl/Current
   SymlinkProgram Curl $V | tail -n 1
   curl --version | head -n 1 | grep -q "curl $V " || { curl --version; exit 1; }
   curl --version | head -n 1 | grep -q "OpenSSL/3.5" || { curl --version; exit 1; }
   ;;
openssh)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=10.6p2 P=/Programs/OpenSSH/10.6p2
   old=$(ls -d /Programs/OpenSSH/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack openssh-$V.tar.gz openssh-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/openssh-configure.log ./configure --prefix=$P --sbindir=$P/bin --libexecdir=$P/lib/ssh \
      --sysconfdir=/System/Settings/ssh --with-privsep-path=/Data/Variable/empty --with-privsep-user=nobody \
      --with-pid-dir=/Data/Variable/run --with-pam --with-ssl-dir=/System/Index
   s2run /Data/Build/openssh-build.log make -j$(nproc)
   s2run /Data/Build/openssh-install.log make install-nokeys DESTDIR=$WORK/dest
   mv $WORK/dest$P $P
   [ -f $P/lib/ssh/ssh-keysign ] && chmod 4711 $P/lib/ssh/ssh-keysign || true
   mkdir -p $P/doc && install -m 644 LICENCE $P/doc/
   stage2_resources OpenSSH $V "OpenSSH SSH client and server" "SSH-OpenSSH" https://www.openssh.com/ \
      https://cdn.openbsd.org/pub/OpenBSD/OpenSSH/portable/openssh-$V.tar.gz Glibc OpenSSL ZLib Linux-PAM
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/OpenSSH/Current
   SymlinkProgram OpenSSH $V | tail -n 1
   ssh -V 2>&1 | grep -q "OpenSSH_$V" || { ssh -V; exit 1; }
   ! ldd $P/bin/sshd | grep -q 'not found' || { ldd $P/bin/sshd; exit 1; }
   ;;
wpa-supplicant)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.12 P=/Programs/WPA_Supplicant/2.12
   old=$(ls -d /Programs/WPA_Supplicant/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack wpa_supplicant-$V.tar.gz wpa_supplicant-$V
   cd wpa_supplicant
   cat > .config <<'WPACFG'
CONFIG_BACKEND=file
CONFIG_CTRL_IFACE=y
CONFIG_DRIVER_NL80211=y
CONFIG_DRIVER_WEXT=y
CONFIG_DRIVER_WIRED=y
CONFIG_DRIVER_NONE=y
CONFIG_LIBNL32=y
CONFIG_AP=y
CONFIG_IEEE8021X_EAPOL=y
CONFIG_EAP_MD5=y
CONFIG_EAP_MSCHAPV2=y
CONFIG_EAP_TLS=y
CONFIG_EAP_PEAP=y
CONFIG_EAP_TTLS=y
CONFIG_EAP_GTC=y
CONFIG_EAP_OTP=y
CONFIG_EAP_LEAP=y
CONFIG_PKCS12=y
CONFIG_TLS=openssl
CONFIG_SAE=y
CONFIG_IEEE80211W=y
CONFIG_IEEE80211N=y
CONFIG_IEEE80211AC=y
CONFIG_IEEE80211AX=y
CONFIG_WPS=y
CONFIG_P2P=y
CONFIG_BGSCAN_SIMPLE=y
CONFIG_WPA_CLI_EDIT=y
CFLAGS += -I/System/Index/include/libnl3
LDFLAGS += -fuse-ld=bfd
WPACFG
   s2run /Data/Build/wpa-build.log make -j$(nproc) BINDIR=$P/sbin LIBDIR=$P/lib
   rm -rf $P && mkdir -p $P/sbin $P/doc
   install -m 755 wpa_supplicant wpa_cli wpa_passphrase $P/sbin/
   install -m 644 ../COPYING $P/doc/
   stage2_resources WPA_Supplicant $V "WPA/WPA2/WPA3 Wi-Fi supplicant and AP helper" "BSD-3-Clause" https://w1.fi/wpa_supplicant/ \
      https://w1.fi/releases/wpa_supplicant-$V.tar.gz Glibc OpenSSL LibNL Readline
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/WPA_Supplicant/Current
   SymlinkProgram WPA_Supplicant $V | tail -n 1
   wpa_supplicant -v | head -n 1 | grep -q "v$V" || { wpa_supplicant -v; exit 1; }
   wpa_supplicant -h 2>&1 | grep -q "nl80211" || { wpa_supplicant -h; exit 1; }
   printf 'testpass1234\n' | wpa_passphrase TestNet | grep -q 'psk=' || exit 1
   ;;
nettle)
   # Side-by-side with stock Nettle 3.5.1 (libnettle.so.7/libhogweed.so.5 stay for stock binaries).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.10.2 P=/Programs/Nettle/3.10.2
   unpack nettle-$V.tar.gz nettle-$V
   rm -rf $P
   s2run /Data/Build/nettle-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static --disable-documentation
   s2run /Data/Build/nettle-build.log make -j$(nproc)
   s2run /Data/Build/nettle-install.log make install
   chmod 755 $P/lib/libnettle.so* $P/lib/libhogweed.so*
   mkdir -p $P/doc && install -m 644 COPYINGv2 COPYING.LESSERv3 $P/doc/
   stage2_resources Nettle $V "Low-level cryptographic library" "LGPL-3.0-or-later OR GPL-2.0-or-later" \
      https://www.lysator.liu.se/~nisse/nettle/ https://ftp.gnu.org/gnu/nettle/nettle-$V.tar.gz Glibc GMP
   echo "built in stage 2 (0.10.9 P5a); in the image (side-by-side with 3.5.1)" > $P/Resources/GoboRefinedStage
   # Unlink old dev links/headers/binaries of 3.5.1, but KEEP libnettle.so.7* and libhogweed.so.5*
   find /System/Index -xdev -lname '/Programs/Nettle/3.5.1/*' ! -name 'libnettle.so.7*' ! -name 'libhogweed.so.5*' -delete
   ln -sfn $V /Programs/Nettle/Current
   SymlinkProgram Nettle $V | tail -n 1
   [ -e /System/Index/lib/libnettle.so.8 ] && [ -e /System/Index/lib/libnettle.so.7 ] || { ls -la /System/Index/lib/libnettle*; exit 1; }
   ;;
libtasn1)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=4.21.0 P=/Programs/LibTasn1/4.21.0
   old=$(ls -d /Programs/LibTasn1/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libtasn1-$V.tar.gz libtasn1-$V
   rm -rf $P
   s2run /Data/Build/libtasn1-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static --disable-doc
   s2run /Data/Build/libtasn1-build.log make -j$(nproc)
   s2run /Data/Build/libtasn1-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING.LESSERv2 $P/doc/
   stage2_resources LibTasn1 $V "ASN.1 library" "LGPL-2.1-or-later" https://www.gnu.org/software/libtasn1/ \
      https://ftp.gnu.org/gnu/libtasn1/libtasn1-$V.tar.gz Glibc
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibTasn1/Current
   SymlinkProgram LibTasn1 $V | tail -n 1
   [ -e $P/lib/libtasn1.so.6 ] || { ls -la $P/lib; exit 1; }
   ;;
gnutls)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.8.14 P=/Programs/GnuTLS/3.8.14
   old=$(ls -d /Programs/GnuTLS/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gnutls-$V.tar.xz gnutls-$V
   rm -rf $P
   s2run /Data/Build/gnutls-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --disable-doc --disable-gtk-doc --disable-guile --disable-tests --without-idn --without-brotli --without-zstd \
      --with-included-unistring --with-default-trust-store-file=/etc/ssl/certs/ca-certificates.crt
   s2run /Data/Build/gnutls-build.log make -j$(nproc)
   s2run /Data/Build/gnutls-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING COPYING.LESSERv2 $P/doc/
   stage2_resources GnuTLS $V "GnuTLS Transport Layer Security library" "LGPL-2.1-or-later" https://www.gnutls.org/ \
      https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-$V.tar.xz Glibc Nettle LibTasn1 P11-Kit ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GnuTLS/Current
   SymlinkProgram GnuTLS $V | tail -n 1
   gnutls-cli --version | head -n 1 | grep -q "$V" || { gnutls-cli --version; exit 1; }
   [ -e $P/lib/libgnutls.so.30 ] || { ls -la $P/lib; exit 1; }
   ;;
wget)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.25.0 P=/Programs/Wget/1.25.0
   old=$(ls -d /Programs/Wget/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack wget-$V.tar.gz wget-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/wget-configure.log ./configure --prefix=$P --sysconfdir=/System/Settings --with-ssl=openssl --disable-nls --without-libpsl
   s2run /Data/Build/wget-build.log make -j$(nproc)
   s2run /Data/Build/wget-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest$P $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Wget $V "Non-interactive network retriever" "GPL-3.0-or-later" https://www.gnu.org/software/wget/ \
      https://ftp.gnu.org/gnu/wget/wget-$V.tar.gz Glibc OpenSSL ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Wget/Current
   SymlinkProgram Wget $V | tail -n 1
   wget --version | head -n 1 | grep -q "GNU Wget $V" || { wget --version; exit 1; }
   ;;
git)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.56.1 P=/Programs/Git/2.56.1
   old=$(ls -d /Programs/Git/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack git-$V.tar.xz git-$V
   rm -rf $P
   s2run /Data/Build/git-build.log make -j$(nproc) prefix=$P NO_TCLTK=1 NO_GETTEXT=1 NO_RUST=1 LDFLAGS="-fuse-ld=bfd" all
   s2run /Data/Build/git-install.log make prefix=$P NO_TCLTK=1 NO_GETTEXT=1 NO_RUST=1 LDFLAGS="-fuse-ld=bfd" install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Git $V "Distributed version control system" "GPL-2.0-only" https://git-scm.com/ \
      https://mirrors.edge.kernel.org/pub/software/scm/git/git-$V.tar.xz Glibc OpenSSL Curl Expat ZLib
   echo "built in stage 2 (0.10.9 P5a); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Git/Current
   SymlinkProgram Git $V | tail -n 1
   git --version | grep -q "git version $V" || { git --version; exit 1; }
   ! ldd $P/libexec/git-core/git-remote-https | grep -q 'not found' || { ldd $P/libexec/git-core/git-remote-https; exit 1; }
   ;;
# --- 0.10.10 (P5b base refresh): BlueZ, Dnsmasq 2.93, DBus, GLib/GTK 3, image/XML/SQLite/Archive libs ---
dnsmasq2)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.93 P=/Programs/Dnsmasq/2.93
   old=$(ls -d /Programs/Dnsmasq/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack dnsmasq-$V.tar.xz dnsmasq-$V
   rm -rf $P
   s2run /Data/Build/dnsmasq2-build.log make -j$(nproc) PREFIX=$P COPTS="-O2" LDFLAGS="-fuse-ld=bfd"
   s2run /Data/Build/dnsmasq2-install.log make install PREFIX=$P
   mkdir -p $P/doc && install -m 644 COPYING COPYING-v3 $P/doc/
   stage2_resources Dnsmasq $V "Lightweight DHCP and DNS server (for Wi-Fi hotspot)" "GPL-2.0-only OR GPL-3.0-only" \
      https://thekelleys.org.uk/dnsmasq/doc.html https://thekelleys.org.uk/dnsmasq/dnsmasq-$V.tar.xz Glibc
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Dnsmasq/Current
   SymlinkProgram Dnsmasq $V | tail -n 1
   dnsmasq --version | head -n 1 | grep -q "version $V" || { dnsmasq --version; exit 1; }
   ;;
libpng)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.6.59 P=/Programs/LibPNG/1.6.59
   old=$(ls -d /Programs/LibPNG/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libpng-$V.tar.xz libpng-$V
   rm -rf $P
   s2run /Data/Build/libpng-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static
   s2run /Data/Build/libpng-build.log make -j$(nproc)
   s2run /Data/Build/libpng-install.log make install
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources LibPNG $V "Official PNG reference library" "libpng-2.0" http://www.libpng.org/pub/png/libpng.html \
      https://downloads.sourceforge.net/project/libpng/libpng16/$V/libpng-$V.tar.xz Glibc ZLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibPNG/Current
   SymlinkProgram LibPNG $V | tail -n 1
   [ -e $P/lib/libpng16.so.16 ] || { ls -la $P/lib; exit 1; }
   ;;
libjpeg-turbo)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.2.1 P=/Programs/LibJPEG-Turbo/3.2.1
   old=$(ls -d /Programs/LibJPEG-Turbo/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libjpeg-turbo-$V.tar.gz libjpeg-turbo-$V
   rm -rf $P
   s2run /Data/Build/libjpeg-turbo-configure.log cmake -B build -G Ninja \
      -DCMAKE_INSTALL_PREFIX=$P -DCMAKE_INSTALL_LIBDIR=lib -DCMAKE_BUILD_TYPE=Release \
      -DENABLE_STATIC=FALSE -DWITH_JAVA=FALSE \
      -DCMAKE_EXE_LINKER_FLAGS="-fuse-ld=bfd" -DCMAKE_SHARED_LINKER_FLAGS="-fuse-ld=bfd"
   s2run /Data/Build/libjpeg-turbo-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/libjpeg-turbo-install.log cmake --install build
   mkdir -p $P/doc && install -m 644 LICENSE.md README.ijg $P/doc/
   stage2_resources LibJPEG-Turbo $V "SIMD-accelerated JPEG image codec" "IJG AND BSD-3-Clause AND Zlib" \
      https://libjpeg-turbo.org/ https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/$V/libjpeg-turbo-$V.tar.gz Glibc
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibJPEG-Turbo/Current
   SymlinkProgram LibJPEG-Turbo $V | tail -n 1
   [ -e $P/lib/libjpeg.so.62 ] && [ -e $P/lib/libturbojpeg.so.0 ] || { ls -la $P/lib; exit 1; }
   ;;
tiff)
   # Side-by-side with stock TIFF 4.1.0 (libtiff.so.5/libtiffxx.so.5 stay for stock CUPS-Filters/ImageMagick/etc.).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=4.7.2 P=/Programs/TIFF/4.7.2
   unpack tiff-$V.tar.xz tiff-$V
   rm -rf $P
   s2run /Data/Build/tiff-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static --disable-docs
   s2run /Data/Build/tiff-build.log make -j$(nproc)
   s2run /Data/Build/tiff-install.log make install
   mkdir -p $P/doc && install -m 644 LICENSE.md $P/doc/
   stage2_resources TIFF $V "Tag Image File Format library and tools" "libtiff" https://libtiff.gitlab.io/libtiff/ \
      https://download.osgeo.org/libtiff/tiff-$V.tar.xz Glibc ZLib LibJPEG-Turbo LibWebP
   echo "built in stage 2 (0.10.10 P5b); in the image (side-by-side with 4.1.0)" > $P/Resources/GoboRefinedStage
   find /System/Index -xdev -lname '/Programs/TIFF/4.1.0/*' ! -name 'libtiff.so.5*' ! -name 'libtiffxx.so.5*' -delete
   ln -sfn $V /Programs/TIFF/Current
   SymlinkProgram TIFF $V | tail -n 1
   [ -e /System/Index/lib/libtiff.so.6 ] && [ -e /System/Index/lib/libtiff.so.5 ] || { ls -la /System/Index/lib/libtiff*; exit 1; }
   ;;
libxml2)
   # 2.13.x keeps libxml2.so.2 SONAME (100% drop-in ABI compatible across all stock binaries).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.13.9 P=/Programs/LibXML2/2.13.9
   old=$(ls -d /Programs/LibXML2/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libxml2-$V.tar.xz libxml2-$V
   rm -rf $P
   s2run /Data/Build/libxml2-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --with-history=no --with-python=no --with-legacy
   s2run /Data/Build/libxml2-build.log make -j$(nproc)
   s2run /Data/Build/libxml2-install.log make install
   mkdir -p $P/doc && install -m 644 Copyright $P/doc/
   stage2_resources LibXML2 $V "GNOME XML C parser and toolkit" "MIT" https://gitlab.gnome.org/GNOME/libxml2 \
      https://download.gnome.org/sources/libxml2/2.13/libxml2-$V.tar.xz Glibc ZLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibXML2/Current
   SymlinkProgram LibXML2 $V | tail -n 1
   [ -e $P/lib/libxml2.so.2 ] || { ls -la $P/lib; exit 1; }
   xmllint --version 2>&1 | grep -q "21309" || { xmllint --version; exit 1; }
   ;;
sqlite)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.54.1 TARV=3540100 P=/Programs/SQLite/3.54.1
   old=$(ls -d /Programs/SQLite/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack sqlite-autoconf-$TARV.tar.gz sqlite-autoconf-$TARV
   rm -rf $P
   s2run /Data/Build/sqlite-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static-shell \
      CFLAGS="-O2 -DSQLITE_ENABLE_FTS4 -DSQLITE_ENABLE_FTS5 -DSQLITE_ENABLE_COLUMN_METADATA -DSQLITE_ENABLE_UNLOCK_NOTIFY -DSQLITE_ENABLE_DBSTAT_VTAB -DSQLITE_SECURE_DELETE"
   s2run /Data/Build/sqlite-build.log make -j$(nproc)
   s2run /Data/Build/sqlite-install.log make install
   rm -f $P/lib/libsqlite3.a
   mkdir -p $P/doc && install -m 644 README.txt $P/doc/
   stage2_resources SQLite $V "Self-contained SQL database engine" "blessing" https://www.sqlite.org/ \
      https://www.sqlite.org/2026/sqlite-autoconf-$TARV.tar.gz Glibc ZLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/SQLite/Current
   SymlinkProgram SQLite $V | tail -n 1
   [ -e $P/lib/libsqlite3.so.0 ] || { ls -la $P/lib; exit 1; }
   sqlite3 --version | grep -q "^$V " || { sqlite3 --version; exit 1; }
   ;;
libarchive)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.8.11 P=/Programs/LibArchive/3.8.11
   old=$(ls -d /Programs/LibArchive/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libarchive-$V.tar.xz libarchive-$V
   rm -rf $P
   bz2flag=""
   if [ -e /System/Index/lib/libbz2.so.1.0 ]; then
      mkdir -p $WORK/bz2 && ln -sfn /System/Index/lib/libbz2.so.1.0 $WORK/bz2/libbz2.so
      export LDFLAGS="-L$WORK/bz2 -fuse-ld=bfd"
   else
      bz2flag="--without-bz2lib"
   fi
   s2run /Data/Build/libarchive-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static --without-nettle $bz2flag
   s2run /Data/Build/libarchive-build.log make -j$(nproc)
   s2run /Data/Build/libarchive-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibArchive $V "Multi-format archive and compression library" "BSD-2-Clause" https://www.libarchive.org/ \
      https://github.com/libarchive/libarchive/releases/download/v$V/libarchive-$V.tar.xz Glibc OpenSSL ZLib Expat LibXML2
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibArchive/Current
   SymlinkProgram LibArchive $V | tail -n 1
   [ -e $P/lib/libarchive.so.13 ] || { ls -la $P/lib; exit 1; }
   bsdtar --version | grep -q "libarchive $V" || { bsdtar --version; exit 1; }
   bsdtar -tf $SRC/gtk-3.24.52.tar.bz2 2>/dev/null | head -n 1 | grep -q "gtk-3.24.52" || { echo "bsdtar bz2 test failed"; exit 1; }
   ;;
p11-kit)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.26.6 P=/Programs/P11-Kit/0.26.6
   old=$(ls -d /Programs/P11-Kit/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack p11-kit-$V.tar.xz p11-kit-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/p11-kit-configure.log meson setup build --prefix=/usr --libdir=lib --sysconfdir=/System/Settings --buildtype=release \
      -Dtrust_paths=/etc/ssl/certs/ca-certificates.crt -Dsystemd=disabled \
      -Dbash_completion=disabled -Dzsh_completion=disabled -Dgtk_doc=false -Dman=false -Dtest=false \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/p11-kit-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/p11-kit-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources P11-Kit $V "PKCS#11 module loader and trust policy tool" "BSD-3-Clause" https://p11-glue.github.io/p11-glue/p11-kit.html \
      https://github.com/p11-glue/p11-kit/releases/download/$V/p11-kit-$V.tar.xz Glibc LibFFI LibTasn1
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/P11-Kit/Current
   SymlinkProgram P11-Kit $V | tail -n 1
   [ -e $P/lib/libp11-kit.so.0 ] || { ls -la $P/lib; exit 1; }
   ;;
pcre2)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=10.49 P=/Programs/PCRE2/10.49
   old=$(ls -d /Programs/PCRE2/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack pcre2-$V.tar.gz pcre2-$V
   rm -rf $P
   s2run /Data/Build/pcre2-configure.log ./configure --prefix=$P --libdir=$P/lib --disable-static \
      --enable-unicode --enable-jit --enable-pcre2-16 --enable-pcre2-32
   s2run /Data/Build/pcre2-build.log make -j$(nproc)
   s2run /Data/Build/pcre2-install.log make install
   mkdir -p $P/doc && install -m 644 COPYING LICENCE.md $P/doc/
   stage2_resources PCRE2 $V "Perl-compatible regular expressions library (v2)" "BSD-3-Clause" https://www.pcre.org/ \
      https://github.com/PCRE2Project/pcre2/releases/download/pcre2-$V/pcre2-$V.tar.gz Glibc ZLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/PCRE2/Current
   SymlinkProgram PCRE2 $V | tail -n 1
   [ -e $P/lib/libpcre2-8.so.0 ] || { ls -la $P/lib; exit 1; }
   ;;
dbus)
   # Built with --prefix=/usr + DESTDIR so dbus-daemon scans /usr/share/dbus-1/{services,system-services} (GVFS, BlueZ, etc.).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.16.4 P=/Programs/DBus/1.16.4
   old=$(ls -d /Programs/DBus/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack dbus-$V.tar.xz dbus-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/dbus-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable --buildtype=release \
      -Druntime_dir=/Data/Variable/run -Dsystem_pid_file=/Data/Variable/run/dbus/pid \
      -Dsystem_socket=/Data/Variable/run/dbus/system_bus_socket -Ddbus_user=messagebus \
      -Dsystemd=disabled -Dapparmor=disabled -Dselinux=disabled -Dmodular_tests=disabled \
      -Dxml_docs=disabled -Ddoxygen_docs=disabled -Dducktype_docs=disabled -Dqt_help=disabled \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/dbus-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/dbus-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources DBus $V "Freedesktop.org D-Bus message bus system" "AFL-2.1 OR GPL-2.0-or-later" \
      https://www.freedesktop.org/wiki/Software/dbus/ https://dbus.freedesktop.org/releases/dbus/dbus-$V.tar.xz Glibc Expat
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/DBus/Current
   SymlinkProgram DBus $V | tail -n 1
   [ -e $P/lib/libdbus-1.so.3 ] || { ls -la $P/lib; exit 1; }
   dbus-daemon --version | head -n 1 | grep -q "$V" || { dbus-daemon --version; exit 1; }
   ;;
glib)
   # Built with --prefix=/usr + DESTDIR so GLib finds /usr/share/{mime,glib-2.0/schemas,applications} and /usr/lib/gio/modules.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.88.4 P=/Programs/GLib/2.88.4
   old=$(ls -d /Programs/GLib/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack glib-$V.tar.xz glib-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/glib-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dgio_module_dir=/usr/lib/gio/modules -Dintrospection=disabled \
      -Dman-pages=disabled -Ddocumentation=false -Dtests=false \
      -Dselinux=disabled -Dsysprof=disabled -Ddtrace=disabled -Dsystemtap=disabled \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/glib-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/glib-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   rm -f $P/share/glib-2.0/schemas/gschemas.compiled
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GLib $V "Low-level core library for GNOME and GTK" "LGPL-2.1-or-later" https://docs.gtk.org/glib/ \
      https://download.gnome.org/sources/glib/2.88/glib-$V.tar.xz Glibc PCRE2 LibFFI ZLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GLib/Current
   SymlinkProgram GLib $V | tail -n 1
   for so in libglib-2.0.so.0 libgobject-2.0.so.0 libgio-2.0.so.0 libgmodule-2.0.so.0 libgthread-2.0.so.0; do
      [ -e $P/lib/$so ] || { ls -la $P/lib; echo "missing $so"; exit 1; }
   done
   ;;
atk)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.38.0 P=/Programs/ATK/2.38.0
   old=$(ls -d /Programs/ATK/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack atk-$V.tar.xz atk-$V
   rm -rf $P
   s2run /Data/Build/atk-configure.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      -Ddocs=false -Dintrospection=false -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/atk-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/atk-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources ATK $V "Accessibility Toolkit library" "LGPL-2.0-or-later" https://gitlab.gnome.org/GNOME/atk \
      https://download.gnome.org/sources/atk/2.38/atk-$V.tar.xz Glibc GLib
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/ATK/Current
   SymlinkProgram ATK $V | tail -n 1
   [ -e $P/lib/libatk-1.0.so.0 ] || { ls -la $P/lib; exit 1; }
   ;;
harfbuzz)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=15.2.0 P=/Programs/HarfBuzz/15.2.0
   old=$(ls -d /Programs/HarfBuzz/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack harfbuzz-$V.tar.xz harfbuzz-$V
   rm -rf $P
   s2run /Data/Build/harfbuzz-configure.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      -Dglib=enabled -Dgobject=enabled -Dicu=enabled -Dfreetype=enabled -Dcairo=enabled \
      -Dintrospection=disabled -Dtests=disabled -Ddocs=disabled -Dbenchmark=disabled \
      -Dc_link_args=-fuse-ld=bfd -Dcpp_link_args=-fuse-ld=bfd
   s2run /Data/Build/harfbuzz-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/harfbuzz-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources HarfBuzz $V "OpenType text shaping engine" "MIT" https://harfbuzz.github.io/ \
      https://github.com/harfbuzz/harfbuzz/releases/download/$V/harfbuzz-$V.tar.xz Glibc GLib FreeType Cairo ICU
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/HarfBuzz/Current
   SymlinkProgram HarfBuzz $V | tail -n 1
   for so in libharfbuzz.so.0 libharfbuzz-gobject.so.0 libharfbuzz-icu.so.0 libharfbuzz-subset.so.0; do
      [ -e $P/lib/$so ] || { ls -la $P/lib; echo "missing $so"; exit 1; }
   done
   ;;
gdk-pixbuf)
   # Built with --prefix=/usr + DESTDIR so LoaderDir is /usr/lib/gdk-pixbuf-2.0/2.10.0/loaders (finding LibRSVG's libpixbufloader-svg.so!).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.44.8 P=/Programs/GDK-Pixbuf/2.44.8
   old=$(ls -d /Programs/GDK-Pixbuf/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gdk-pixbuf-$V.tar.xz gdk-pixbuf-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/gdk-pixbuf-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dglycin=disabled -Dpng=enabled -Djpeg=enabled -Dtiff=enabled -Dgif=enabled -Dothers=enabled \
      -Dbuiltin_loaders=png,jpeg -Dintrospection=disabled -Dman=false -Ddocumentation=false \
      -Dtests=false -Dinstalled_tests=false -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/gdk-pixbuf-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gdk-pixbuf-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GDK-Pixbuf $V "Image loading library for GTK" "LGPL-2.1-or-later" https://docs.gtk.org/gdk-pixbuf/ \
      https://download.gnome.org/sources/gdk-pixbuf/2.44/gdk-pixbuf-$V.tar.xz Glibc GLib LibPNG LibJPEG-Turbo TIFF
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GDK-Pixbuf/Current
   SymlinkProgram GDK-Pixbuf $V | tail -n 1
   [ -e $P/lib/libgdk_pixbuf-2.0.so.0 ] || { ls -la $P/lib; exit 1; }
   gdk-pixbuf-query-loaders --version >/dev/null 2>&1 || true
   env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | grep -q 'LoaderDir = /usr/lib/gdk-pixbuf-2.0/2.10.0/loaders' || { env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | head -n 5; exit 1; }
   env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | grep -q 'libpixbufloader-svg\.so' || { env -u GDK_PIXBUF_MODULEDIR gdk-pixbuf-query-loaders | head -n 20; echo "SVG loader missing!"; exit 1; }
   ;;
gtk3)
   # Built with --prefix=/usr + DESTDIR so GTK 3 finds /usr/share/{themes,icons,glib-2.0/schemas} and /usr/lib/gtk-3.0/3.0.0/immodules.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.24.52 P=/Programs/GTK+/3.24.52
   old=$(ls -d /Programs/GTK+/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gtk-$V.tar.bz2 gtk-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/gtk3-configure.log meson setup build --prefix=/usr --libdir=lib --sysconfdir=/System/Settings --buildtype=release \
      -Dx11_backend=true -Dwayland_backend=false -Dbroadway_backend=false -Dintrospection=false \
      -Ddemos=false -Dexamples=false -Dtests=false -Dinstalled_tests=false -Dgtk_doc=false -Dman=false \
      -Dcolord=no -Dtracker3=false -Dcloudproviders=false -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/gtk3-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gtk3-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   rm -f $P/share/glib-2.0/schemas/gschemas.compiled
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GTK+ $V "Multi-platform toolkit for creating graphical user interfaces (GTK 3)" "LGPL-2.0-or-later" \
      https://www.gtk.org/ https://gitlab.gnome.org/GNOME/gtk/-/archive/$V/gtk-$V.tar.bz2 Glibc GLib ATK GDK-Pixbuf Pango Cairo LibEpoxy
   # Clean Resources/Environment (do not inherit stock 3.24.13's bogus GDK_PIXBUF_MODULEDIR=.../gtk-3.0/3.0.0/loaders)
   printf 'export GTK_PATH=$goboLibraries/gtk-3.0\n' > $P/Resources/Environment
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GTK+/Current
   SymlinkProgram GTK+ $V | tail -n 1
   for so in libgtk-3.so.0 libgdk-3.so.0 libgailutil-3.so.0; do
      [ -e $P/lib/$so ] || { ls -la $P/lib; echo "missing $so"; exit 1; }
   done
   env -u GTK_PATH gtk-query-immodules-3.0 | grep -q '/usr/lib/gtk-3.0/3.0.0/immodules' || { env -u GTK_PATH gtk-query-immodules-3.0 | head -n 10; exit 1; }
   ;;
bluez)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=5.88 P=/Programs/Bluez/5.88
   old=$(ls -d /Programs/Bluez/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack bluez-$V.tar.xz bluez-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/bluez-configure.log ./configure --prefix=/usr --libdir=/usr/lib --libexecdir=/usr/lib/bluez \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable \
      --enable-library --enable-tools --enable-deprecated --enable-obex \
      --disable-systemd --disable-manpages --disable-mesh --disable-cups \
      CFLAGS="-O2 -std=gnu17"
   s2run /Data/Build/bluez-build.log make -j$(nproc)
   s2run /Data/Build/bluez-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING COPYING.LIB $P/doc/
   stage2_resources Bluez $V "Official Linux Bluetooth protocol stack" "GPL-2.0-or-later AND LGPL-2.1-or-later" \
      https://www.bluez.org/ https://cdn.kernel.org/pub/linux/bluetooth/bluez-$V.tar.xz Glibc GLib DBus Eudev Readline LibiCal
   echo "built in stage 2 (0.10.10 P5b); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Bluez/Current
   SymlinkProgram Bluez $V | tail -n 1
   bluetoothctl --version | grep -q "$V" || { bluetoothctl --version; exit 1; }
   $P/lib/bluez/bluetooth/bluetoothd -v | grep -q "$V" || { $P/lib/bluez/bluetooth/bluetoothd -v; exit 1; }
   [ -e $P/lib/libbluetooth.so.3 ] || { ls -la $P/lib; exit 1; }
   ;;
# --- 0.10.12 (P5c base refresh): Xorg-Server 21.1 + ABI drivers + Python 3.13 runtime ---
xorgproto)
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2026.1 P=/Programs/XorgProto/2026.1
   old=$(ls -d /Programs/XorgProto/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xorgproto-$V.tar.xz xorgproto-$V
   rm -rf $P
   s2run /Data/Build/xorgproto-configure.log meson setup build --prefix=$P -Dlegacy=true
   s2run /Data/Build/xorgproto-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/xorgproto-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 COPYING-x11proto $P/doc/ 2>/dev/null || true
   stage2_resources XorgProto $V "X.Org combined protocol headers" "MIT" https://gitlab.freedesktop.org/xorg/proto/xorgproto \
      https://xorg.freedesktop.org/archive/individual/proto/xorgproto-$V.tar.xz
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XorgProto/Current
   SymlinkProgram XorgProto $V | tail -n 1
   pkg-config --modversion xproto fixesproto | head -n 2
   ;;
libxcvt)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.1.3 P=/Programs/LibXcvt/0.1.3
   old=$(ls -d /Programs/LibXcvt/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libxcvt-$V.tar.xz libxcvt-$V
   rm -rf $P
   s2run /Data/Build/libxcvt-configure.log meson setup build --prefix=$P --libdir=lib --buildtype=release -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/libxcvt-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/libxcvt-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibXcvt $V "VESA CVT standard timing modelines library and cvt utility" "MIT" https://gitlab.freedesktop.org/xorg/lib/libxcvt \
      https://xorg.freedesktop.org/archive/individual/lib/libxcvt-$V.tar.xz Glibc
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibXcvt/Current
   SymlinkProgram LibXcvt $V | tail -n 1
   [ -e $P/lib/libxcvt.so.0 ] && pkg-config --exists libxcvt || { ls -la $P/lib; exit 1; }
   ;;
pixman)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.46.4 P=/Programs/Pixman/0.46.4
   old=$(ls -d /Programs/Pixman/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack pixman-$V.tar.gz pixman-$V
   rm -rf $P
   s2run /Data/Build/pixman-configure.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      -Dtests=disabled -Ddemos=disabled -Dgtk=disabled -Dlibpng=enabled -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/pixman-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/pixman-install.log ninja -C build install
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Pixman $V "Low-level pixel manipulation library" "MIT" https://www.pixman.org/ \
      https://www.cairographics.org/releases/pixman-$V.tar.gz Glibc LibPNG
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Pixman/Current
   SymlinkProgram Pixman $V | tail -n 1
   [ -e $P/lib/libpixman-1.so.0 ] || { ls -la $P/lib; exit 1; }
   ;;
xorg-server)
   # Built with --prefix=/usr + DESTDIR so Xorg scans /usr/lib/xorg/modules/{drivers,input,extensions}
   # and /usr/share/X11/{xorg.conf.d,xkb} cleanly with zero /Programs/ prefix bleed.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=21.1.26 P=/Programs/Xorg-Server/21.1.26
   old=$(ls -d /Programs/Xorg-Server/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xorg-server-$V.tar.xz xorg-server-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/xorg-server-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable --buildtype=release \
      -Dxorg=true -Dglamor=true -Dglx=true -Ddri1=false -Ddri2=true -Ddri3=true \
      -Dudev=true -Dudev_kms=true -Dsystemd_logind=false -Dsuid_wrapper=false -Dhal=false \
      -Dxselinux=false -Dsecure-rpc=false -Dxephyr=false -Dxnest=false -Dxvfb=false \
      -Dsha1=libcrypto -Dlog_dir=/Data/Variable/log -Dxkb_dir=/usr/share/X11/xkb \
      -Dxkb_bin_dir=/usr/bin -Dxkb_output_dir=/Data/Variable/lib/xkb \
      -Dfallback_input_driver=evdev -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/xorg-server-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/xorg-server-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   ln -sfn Xorg $P/bin/X
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Xorg-Server $V "X.Org X11 display server" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/xserver/xorg-server-$V.tar.xz Glibc Mesa LibDRM Pixman LibEpoxy LibXcvt OpenSSL Eudev
   chmod 4755 $P/bin/Xorg
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Xorg-Server/Current
   SymlinkProgram Xorg-Server $V | tail -n 1
   $P/bin/Xorg -version 2>&1 | grep -q "X.Org X Server 1\.$V" || { $P/bin/Xorg -version; exit 1; }
   [ -e $P/lib/xorg/modules/drivers/modesetting_drv.so ] && [ -e $P/lib/xorg/modules/libglamoregl.so ] || { ls -la $P/lib/xorg/modules; exit 1; }
   ! strings $P/bin/Xorg | grep -q '/Programs/' || { echo "Xorg hardcoded /Programs/ path!"; exit 1; }
   ! ldd $P/bin/Xorg | grep -q 'not found' || { ldd $P/bin/Xorg; exit 1; }
   ;;
xf86-input-evdev)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.11.0 P=/Programs/XF86-Input-Evdev/2.11.0
   old=$(ls -d /Programs/XF86-Input-Evdev/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xf86-input-evdev-$V.tar.xz xf86-input-evdev-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/evdev-configure.log ./configure --prefix=/usr --libdir=/usr/lib \
      --with-sdkdir=/usr/include/xorg --with-xorg-module-dir=/usr/lib/xorg/modules
   s2run /Data/Build/evdev-build.log make -j$(nproc)
   s2run /Data/Build/evdev-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources XF86-Input-Evdev $V "X.Org generic Linux evdev input driver" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/driver/xf86-input-evdev-$V.tar.xz Xorg-Server LibEvdev Eudev
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XF86-Input-Evdev/Current
   SymlinkProgram XF86-Input-Evdev $V | tail -n 1
   [ -e $P/lib/xorg/modules/input/evdev_drv.so ] || { ls -la $P/lib/xorg/modules/input; exit 1; }
   ;;
xf86-input-synaptics)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.10.0 P=/Programs/XF86-Input-Synaptics/1.10.0
   old=$(ls -d /Programs/XF86-Input-Synaptics/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xf86-input-synaptics-$V.tar.xz xf86-input-synaptics-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/synaptics-configure.log ./configure --prefix=/usr --libdir=/usr/lib \
      --with-sdkdir=/usr/include/xorg --with-xorg-module-dir=/usr/lib/xorg/modules \
      --with-xorg-conf-dir=/usr/share/X11/xorg.conf.d
   s2run /Data/Build/synaptics-build.log make -j$(nproc)
   s2run /Data/Build/synaptics-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources XF86-Input-Synaptics $V "X.Org Synaptics touchpad driver" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/driver/xf86-input-synaptics-$V.tar.xz Xorg-Server LibEvdev
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XF86-Input-Synaptics/Current
   SymlinkProgram XF86-Input-Synaptics $V | tail -n 1
   [ -e $P/lib/xorg/modules/input/synaptics_drv.so ] && [ -e $P/share/X11/xorg.conf.d/70-synaptics.conf ] || { ls -la $P/lib/xorg/modules/input; exit 1; }
   ;;
xf86-video-fbdev)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.5.1 P=/Programs/XF86-Video-Fbdev/0.5.1
   old=$(ls -d /Programs/XF86-Video-Fbdev/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xf86-video-fbdev-$V.tar.xz xf86-video-fbdev-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/fbdev-configure.log ./configure --prefix=/usr --libdir=/usr/lib \
      --with-xorg-module-dir=/usr/lib/xorg/modules
   s2run /Data/Build/fbdev-build.log make -j$(nproc)
   s2run /Data/Build/fbdev-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources XF86-Video-Fbdev $V "X.Org framebuffer fallback video driver" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/driver/xf86-video-fbdev-$V.tar.xz Xorg-Server
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XF86-Video-Fbdev/Current
   SymlinkProgram XF86-Video-Fbdev $V | tail -n 1
   [ -e $P/lib/xorg/modules/drivers/fbdev_drv.so ] || { ls -la $P/lib/xorg/modules/drivers; exit 1; }
   ;;
xf86-video-vesa)
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.6.0 P=/Programs/XF86-Video-Vesa/2.6.0
   old=$(ls -d /Programs/XF86-Video-Vesa/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xf86-video-vesa-$V.tar.xz xf86-video-vesa-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/vesa-configure.log ./configure --prefix=/usr --libdir=/usr/lib \
      --with-xorg-module-dir=/usr/lib/xorg/modules
   s2run /Data/Build/vesa-build.log make -j$(nproc)
   s2run /Data/Build/vesa-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources XF86-Video-Vesa $V "X.Org VESA fallback video driver" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/driver/xf86-video-vesa-$V.tar.xz Xorg-Server
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XF86-Video-Vesa/Current
   SymlinkProgram XF86-Video-Vesa $V | tail -n 1
   [ -e $P/lib/xorg/modules/drivers/vesa_drv.so ] || { ls -la $P/lib/xorg/modules/drivers; exit 1; }
   ;;
python313)
   # Full Python 3.13.18 system runtime (replaces EOL stock 3.8.1 in the image), linked against
   # Stage-2 OpenSSL 3.5.9 LTS, SQLite 3.54.1, ZLib 1.4, Expat 2.11.0, LibFFI, XZ, and libbz2.so.1.0.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.13.18 P=/Programs/Python/3.13.18
   old=$(ls -d /Programs/Python/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack Python-$V.tar.xz Python-$V
   mkdir -p $WORK/bz2
   ln -sf /System/Index/lib/libbz2.so.1.0 $WORK/bz2/libbz2.so
   rm -rf $P
   s2run /Data/Build/python313-configure.log ./configure --prefix=$P --enable-shared \
      --with-ensurepip=no --without-static-libpython --with-openssl=/System/Index \
      --with-system-expat --with-system-ffi \
      LDFLAGS="-fuse-ld=bfd -L$WORK/bz2 -Wl,-rpath,$P/lib"
   s2run /Data/Build/python313-build.log make -j$(nproc)
   s2run /Data/Build/python313-install.log make install
   rm -rf $P/lib/python3.13/test $P/lib/python3.13/idlelib/idle_test
   # Keep GoboLinux Scripts' pure-Python helpers (PythonUtils.py, GuessProgramCase.py, etc.) importable
   printf '/Programs/Scripts/Current/lib/python3.8/site-packages\n' > $P/lib/python3.13/site-packages/gobo-scripts.pth
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources Python $V "Python 3.13 programming language runtime" "PSF-2.0" https://www.python.org/ \
      https://www.python.org/ftp/python/$V/Python-$V.tar.xz Glibc OpenSSL SQLite ZLib Expat LibFFI XZ Readline
   printf 'export PYTHONPATH=/System/Index/lib/python3.13/site-packages:/System/Index/lib/python3.8/site-packages\n' > $P/Resources/Environment
   echo "built in stage 2 (0.10.12 P5c); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Python/Current
   SymlinkProgram Python $V | tail -n 1
   python3 --version | grep -qx "Python $V" || { python3 --version; exit 1; }
   python3 -c 'import ssl, sqlite3, zlib, bz2, lzma, ctypes, json, xml.etree.ElementTree, PythonUtils; assert "3.5." in ssl.OPENSSL_VERSION, ssl.OPENSSL_VERSION; print("Python 3.13 runtime OK:", ssl.OPENSSL_VERSION, "SQLite", sqlite3.sqlite_version)'
   ;;
wayland)
   # 0.11.4: Wayland client/cursor/egl/server shared libraries so modern Flutter/SDL2/Qt6/Electron
   # AppImages (e.g. LocalSend) that dynamically link libwayland-cursor.so.0 / libwayland-client.so.0
   # start cleanly on our X11 desktop (no compositor installed; stays 100% X11).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.26.0 P=/Programs/Wayland/1.26.0
   old=$(ls -d /Programs/Wayland/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack wayland-$V.tar.xz wayland-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/wayland-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dlibraries=true -Dscanner=true -Dtests=false -Ddocumentation=false -Ddtd_validation=true \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/wayland-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/wayland-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/Wayland
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Wayland $V "Wayland client and cursor libraries (AppImage compatibility)" "MIT" https://wayland.freedesktop.org/ \
      https://gitlab.freedesktop.org/wayland/wayland/-/releases/$V/downloads/wayland-$V.tar.xz Glibc LibFFI Expat LibXML2
   echo "built in stage 2 (0.11.4); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Wayland/Current
   SymlinkProgram Wayland $V | tail -n 1
   for so in libwayland-client.so.0 libwayland-cursor.so.0 libwayland-egl.so.1 libwayland-server.so.0
   do
      [ -e $P/lib/$so ] || { ls -la $P/lib; exit 1; }
      ! ldd $P/lib/$so | grep -q 'not found' || { ldd $P/lib/$so; exit 1; }
   done
   ;;
gsettings-desktop-schemas)
   # 0.11.4: standard GNOME desktop GSettings schemas (required by GVfs and modern GTK apps).
   . $SPIN/stage2-lib.sh
   stage2_check
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=50.1 P=/Programs/GSettings-Desktop-Schemas/50.1
   old=$(ls -d /Programs/GSettings-Desktop-Schemas/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gsettings-desktop-schemas-$V.tar.xz gsettings-desktop-schemas-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/gsettings-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dintrospection=false
   s2run /Data/Build/gsettings-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gsettings-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/GSettings-Desktop-Schemas
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GSettings-Desktop-Schemas $V "Shared GSettings schemas for desktop applications" "LGPL-2.1-or-later" \
      https://gitlab.gnome.org/GNOME/gsettings-desktop-schemas \
      https://download.gnome.org/sources/gsettings-desktop-schemas/50/gsettings-desktop-schemas-$V.tar.xz GLib
   echo "built in stage 2 (0.11.4); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GSettings-Desktop-Schemas/Current
   SymlinkProgram GSettings-Desktop-Schemas $V | tail -n 1
   [ -f $P/share/pkgconfig/gsettings-desktop-schemas.pc ] || { find $P -maxdepth 3; exit 1; }
   glib-compile-schemas /System/Index/share/glib-2.0/schemas
   ;;
gvfs)
   # 0.11.4: minimal GVfs (FTP/FTPS/SFTP/Trash) built with --prefix=/usr + DESTDIR so GLib 2.88.4
   # loads libgvfsdbus.so from /usr/lib/gio/modules and D-Bus activates gvfsd from /usr/share/dbus-1/services
   # with zero /Programs/ prefix bleed. Enables ftp:// (anonymous + user/password) and sftp:// in PCManFM.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.62.0 P=/Programs/GVfs/1.62.0
   old=$(ls -d /Programs/GVfs/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gvfs-$V.tar.xz gvfs-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/gvfs-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib/gvfs \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable --buildtype=release \
      -Dsystemduserunitdir=no -Dtmpfilesdir=no \
      -Dadmin=false -Dafc=false -Dafp=false -Darchive=false -Dcdda=false -Ddnssd=false \
      -Dgoa=false -Dgoogle=false -Dgphoto2=false -Dhttp=false -Dmtp=false -Dnfs=false \
      -Donedrive=false -Dsftp=true -Dsmb=false -Dudisks2=false -Dwsdd=false \
      -Dbluray=false -Dfuse=false -Dgcr=false -Dgcrypt=false -Dgudev=false \
      -Dkeyring=false -Dlogind=false -Dlibusb=false \
      -Ddevel_utils=false -Dinstalled_tests=false -Dman=false -Dunit_tests=false \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/gvfs-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gvfs-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/GVfs
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GVfs $V "Virtual filesystem implementation for GIO (FTP/FTPS/SFTP)" "LGPL-2.0-or-later" \
      https://wiki.gnome.org/Projects/gvfs \
      https://download.gnome.org/sources/gvfs/1.62/gvfs-$V.tar.xz Glibc GLib DBus GSettings-Desktop-Schemas
   echo "built in stage 2 (0.11.4); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GVfs/Current
   SymlinkProgram GVfs $V | tail -n 1
   gio-querymodules /usr/lib/gio/modules
   for f in $P/lib/gio/modules/libgvfsdbus.so $P/lib/gvfs/gvfsd $P/lib/gvfs/gvfsd-ftp $P/lib/gvfs/gvfsd-sftp
   do
      [ -e "$f" ] || { echo "missing $f"; exit 1; }
      ! ldd "$f" | grep -q 'not found' || { ldd "$f"; exit 1; }
      ! strings "$f" | grep -q '/Programs/' || { echo "$f hardcoded /Programs/ path!"; exit 1; }
   done
   [ -f $P/share/dbus-1/services/org.gtk.vfs.Daemon.service ] && [ -f $P/share/gvfs/mounts/ftp.mount ] && [ -f $P/share/gvfs/mounts/sftp.mount ] ||
      { find $P/share -maxdepth 3; exit 1; }
   ;;
libfm2)
   # 0.11.4: Stage-2 LibFM 1.2.5 (built against glibc 2.38 + GLib 2.88.4 + GTK 3.24.52) with the
   # base GoboRefined patch plus the Wi-Fi File Drop left-pane shortcut (spin/patches/libfm-1.2.5-gobo-drop.patch).
   # Kept in Stage 2 so updating PCManFM's Places sidebar never invalidates Stage 1 or Mesa/LLVM/GTK caches.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.2.5 P=/Programs/LibFM/1.2.5
   unpack libfm-$V.tar.xz libfm-$V
   patch -p1 < $SPIN/patches/libfm-1.2.5-gobo.patch
   patch -p1 < $SPIN/patches/libfm-1.2.5-gobo-drop.patch
   rm -rf $P
   s2run /Data/Build/libfm2-configure.log ./configure --prefix=$P --sysconfdir=/Programs/LibFM/Settings \
      --localstatedir=/Data/Variable --mandir=$P/share/man --disable-static --with-gtk=3 --disable-exif \
      CFLAGS="$CF" LDFLAGS="-fuse-ld=bfd"
   grep -q '^#define HAVE_ACTIONS 1' config.h
   s2run /Data/Build/libfm2-build.log make -j$(nproc)
   s2run /Data/Build/libfm2-install.log make install
   grep -q '^NoDisplay=true' $P/share/applications/lxshortcut.desktop ||
      echo "NoDisplay=true" >> $P/share/applications/lxshortcut.desktop
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibFM $V "File management library used by PCManFM (GTK 3 build)" "GPL-2.0-or-later" \
      https://github.com/lxde/libfm \
      https://downloads.sourceforge.net/pcmanfm/libfm-$V.tar.xz Glibc GLib GTK+ Menu-Cache
   if [ -d /Programs/LibFM/Settings ]
   then
      mkdir -p $P/Resources/Defaults
      rm -rf $P/Resources/Defaults/Settings
      cp -a /Programs/LibFM/Settings $P/Resources/Defaults/Settings
   fi
   echo "built in stage 2 (0.11.4); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/LibFM/Current
   SymlinkProgram LibFM $V | tail -n 1
   ! ldd $P/lib/libfm-gtk3.so.4 | grep -q 'not found' || { ldd $P/lib/libfm-gtk3.so.4; exit 1; }
   ;;
pcmanfm2)
   # 0.11.6: Stage-2 PCManFM 1.2.5 (built against glibc 2.38 + Stage-2 LibFM + GTK 3.24.52)
   # with the base GoboRefined patch plus the merged GtkHeaderBar menubar & flat _ [] x buttons
   # (spin/patches/pcmanfm-1.2.5-gobo-headerbar.patch).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.2.5 P=/Programs/PCManFM/1.2.5
   unpack pcmanfm-$V.tar.xz pcmanfm-$V
   patch -p1 < $SPIN/patches/pcmanfm-1.2.5-gobo.patch
   patch -p1 < $SPIN/patches/pcmanfm-1.2.5-gobo-headerbar.patch
   patch -p1 < $SPIN/patches/pcmanfm-1.2.5-gobo-desktop-drag.patch   # 0.11.7: dragged desktop icons reappear after the drop
   rm -rf $P
   s2run /Data/Build/pcmanfm2-configure.log ./configure --prefix=$P --sysconfdir=/Programs/PCManFM/Settings \
      --localstatedir=/Data/Variable --mandir=$P/share/man --disable-static --with-gtk=3 \
      CFLAGS="$CF" LDFLAGS="-fuse-ld=bfd"
   s2run /Data/Build/pcmanfm2-build.log make -j$(nproc)
   s2run /Data/Build/pcmanfm2-install.log make install
   grep -q '^NoDisplay=true' $P/share/applications/pcmanfm-desktop-pref.desktop ||
      echo "NoDisplay=true" >> $P/share/applications/pcmanfm-desktop-pref.desktop
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources PCManFM $V "Lightweight file manager (GTK 3 build, merged headerbar)" "GPL-2.0-or-later" \
      https://github.com/lxde/pcmanfm \
      https://downloads.sourceforge.net/pcmanfm/pcmanfm-$V.tar.xz Glibc GLib GTK+ LibFM
   echo "built in stage 2 (0.11.6); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/PCManFM/Current
   SymlinkProgram PCManFM $V | tail -n 1
   ! ldd $P/bin/pcmanfm | grep -q 'not found' || { ldd $P/bin/pcmanfm; exit 1; }
   strings $P/bin/pcmanfm | grep -q 'gobo-pcmanfm-hb' || { echo "pcmanfm missing gobo-pcmanfm-hb"; exit 1; }
   ;;
# --- 0.11.8: the sound stack (docs/audio-stack-plan.md): ALSA 1.2.16 + PulseAudio 17.0 replace 1.2.2 + 13.0 ---
alsa-lib)
   # libasound.so.2 (same ABI as 1.2.2). --prefix=/usr + DESTDIR as for DBus: its configuration is read from
   # /usr/share/alsa (= the index), where ALSA-UCM-Conf's profiles are linked next to it.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.2.16.1 P=/Programs/ALSA-Lib/1.2.16.1
   old=$(ls -d /Programs/ALSA-Lib/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack alsa-lib-$V.tar.bz2 alsa-lib-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/alsa-lib-configure.log ./configure --prefix=/usr --libdir=/usr/lib --sysconfdir=/System/Settings \
      --localstatedir=/Data/Variable --disable-static --disable-python --without-debug CFLAGS="-O2"
   s2run /Data/Build/alsa-lib-build.log make -j$(nproc)
   s2run /Data/Build/alsa-lib-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   left=$(cd $WORK/dest && find . -mindepth 1 | head -n 5)
   [ -z "$left" ] || { echo "alsa-lib installed outside /usr: $left"; exit 1; }
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources ALSA-Lib $V "Advanced Linux Sound Architecture library" "LGPL-2.1-or-later" https://www.alsa-project.org/ \
      https://www.alsa-project.org/files/pub/lib/alsa-lib-$V.tar.bz2 Glibc
   echo "built in stage 2 (0.11.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/ALSA-Lib/Current
   SymlinkProgram ALSA-Lib $V | tail -n 1
   [ -e $P/lib/libasound.so.2 ] && [ -f $P/share/alsa/alsa.conf ] || { ls -la $P/lib $P/share/alsa; exit 1; }
   [ "$(readlink -f /usr/lib/libasound.so.2)" = "$(readlink -f $P/lib/libasound.so.2)" ] || { ls -l /usr/lib/libasound.so.2; exit 1; }
   pkg-config --modversion alsa | grep -qx "$V" || { pkg-config --modversion alsa; exit 1; }
   ;;
alsa-ucm-conf)
   # The sound cards' use-case profiles (data only): current SOF, AMD ACP, HDA and USB profiles. Needs alsa-lib >= 1.2.16.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=1.2.16.1 P=/Programs/ALSA-UCM-Conf/1.2.16.1
   old=$(ls -d /Programs/ALSA-UCM-Conf/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack alsa-ucm-conf-$V.tar.bz2 alsa-ucm-conf-$V
   rm -rf $P
   mkdir -p $P/share/alsa $P/doc
   cp -a ucm2 $P/share/alsa/
   [ -d ucm ] && cp -a ucm $P/share/alsa/
   install -m 644 LICENSE README.md $P/doc/
   stage2_resources ALSA-UCM-Conf $V "ALSA use case manager profiles for sound cards" "BSD-3-Clause" https://github.com/alsa-project/alsa-ucm-conf \
      https://www.alsa-project.org/files/pub/lib/alsa-ucm-conf-$V.tar.bz2 ALSA-Lib
   echo "built in stage 2 (0.11.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/ALSA-UCM-Conf/Current
   SymlinkProgram ALSA-UCM-Conf $V | tail -n 1
   # the profile of the Intel SOF laptops (the owner's ThinkPad) is reachable where alsa-lib looks
   [ -f /usr/share/alsa/ucm2/conf.d/sof-hda-dsp/sof-hda-dsp.conf ] || { ls -la /usr/share/alsa/ucm2/conf.d | head; exit 1; }
   [ -f /usr/share/alsa/ucm2/ucm.conf ] || { echo "no ucm2/ucm.conf"; exit 1; }
   ;;
alsa-utils)
   # alsactl (saves and restores the mixer; runs UCM boot sequences for a card without a saved state; the udev
   # rule 90-alsa-restore.rules restores each card as it appears), amixer, alsamixer, aplay/arecord, alsaucm.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.2.16 P=/Programs/ALSA-Utils/1.2.16
   old=$(ls -d /Programs/ALSA-Utils/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   echo "stock udev rule: $(find /Programs/ALSA-Utils -name '*.rules' 2> /dev/null | head -n 3 | tr '\n' ' ')"
   unpack alsa-utils-$V.tar.bz2 alsa-utils-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/alsa-utils-configure.log ./configure --prefix=/usr --libdir=/usr/lib --sysconfdir=/System/Settings \
      --localstatedir=/Data/Variable --with-asound-state-dir=/Data/Variable/lib/alsa \
      --with-udev-rules-dir=/usr/lib/udev/rules.d --with-systemdsystemunitdir=no \
      --disable-alsaconf --disable-bat --disable-xmlto --disable-rst2man --disable-nls CFLAGS="-O2"
   s2run /Data/Build/alsa-utils-build.log make -j$(nproc)
   s2run /Data/Build/alsa-utils-install.log make install DESTDIR=$WORK/dest
   mv $WORK/dest/usr $P
   left=$(cd $WORK/dest && find . -mindepth 1 -not -path './Data*' | head -n 5)
   [ -z "$left" ] || { echo "alsa-utils installed outside /usr: $left"; exit 1; }
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources ALSA-Utils $V "ALSA utilities (alsactl, amixer, alsamixer, aplay, arecord, alsaucm)" "GPL-2.0-or-later" \
      https://www.alsa-project.org/ https://www.alsa-project.org/files/pub/utils/alsa-utils-$V.tar.bz2 Glibc ALSA-Lib NCurses
   echo "built in stage 2 (0.11.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/ALSA-Utils/Current
   SymlinkProgram ALSA-Utils $V | tail -n 1
   [ -f $P/lib/udev/rules.d/90-alsa-restore.rules ] || { find $P -name '*.rules'; exit 1; }
   grep -q '/usr/sbin/alsactl' $P/lib/udev/rules.d/90-alsa-restore.rules || { cat $P/lib/udev/rules.d/90-alsa-restore.rules; exit 1; }
   alsactl --version | grep -q "$V" || { alsactl --version; exit 1; }
   ! ldd $P/sbin/alsactl $P/bin/amixer | grep -q 'not found' || { ldd $P/sbin/alsactl $P/bin/amixer; exit 1; }
   ;;
pulseaudio)
   # PulseAudio 17.0 (replaces the stock 13.0 and 0.8.5's Bluetooth modules for it): UCM devices without a
   # JackControl are no longer tied to a jack of the same name (13.0 marked the SOF digital microphone
   # "unplugged"); the native Bluetooth backend does HFP (headset microphones; mSBC wideband). Same paths as
   # the stock program (/System/Settings/pulse); per-user databases stay gdbm, so saved volumes are kept.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=17.0 P=/Programs/PulseAudio/17.0
   old=$(ls -d /Programs/PulseAudio/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack pulseaudio-$V.tar.xz pulseaudio-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/pulseaudio-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable --buildtype=release \
      -Ddatabase=gdbm -Dtests=false -Ddoxygen=false -Dman=false -Dgcov=false \
      -Dudevrulesdir=/usr/lib/udev/rules.d -Dbashcompletiondir=no -Dzshcompletiondir=no \
      -Dalsa=enabled -Dbluez5=enabled -Dbluez5-native-headset=true -Dbluez5-ofono-headset=false -Dbluez5-gstreamer=disabled \
      -Ddbus=enabled -Dglib=enabled -Dgsettings=disabled -Dudev=enabled -Dx11=enabled -Dspeex=enabled -Dorc=enabled \
      -Dasyncns=disabled -Davahi=disabled -Dconsolekit=disabled -Delogind=disabled -Dsystemd=disabled -Dfftw=disabled \
      -Dgstreamer=disabled -Dgtk=disabled -Dhal-compat=false -Djack=disabled -Dlirc=disabled -Dopenssl=disabled \
      -Doss-output=disabled -Dsoxr=disabled -Dtcpwrap=disabled -Dvalgrind=disabled -Dwebrtc-aec=disabled \
      -Dc_link_args=-fuse-ld=bfd
   grep -E 'Enable BlueZ 5|native headset|Enable ALSA|Enable udev|Database' /Data/Build/pulseaudio-configure.log | head -n 12 || true
   s2run /Data/Build/pulseaudio-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/pulseaudio-install.log env DESTDIR=$WORK/dest ninja -C build install
   mv $WORK/dest/usr $P
   # its configuration (default.pa, system.pa, daemon.conf, client.conf; the X11 autostart entry) becomes the
   # Defaults; the image puts them into /Programs/PulseAudio/Settings (spin/build-iso.sh)
   [ -f $WORK/dest/System/Settings/pulse/default.pa ] || { find $WORK/dest -maxdepth 3; exit 1; }
   mkdir -p $P/Resources/Defaults
   mv $WORK/dest/System/Settings $P/Resources/Defaults/Settings
   left=$(cd $WORK/dest && find . -mindepth 1 -not -path './System' -not -path './Data*' | head -n 5)
   [ -z "$left" ] || { echo "pulseaudio installed outside /usr and /System/Settings: $left"; exit 1; }
   mkdir -p $P/doc && install -m 644 LICENSE LGPL GPL $P/doc/
   stage2_resources PulseAudio $V "Sound server (with Bluetooth A2DP/HSP/HFP and ALSA UCM support)" "LGPL-2.1-or-later" \
      https://www.freedesktop.org/wiki/Software/PulseAudio/ https://www.freedesktop.org/software/pulseaudio/releases/pulseaudio-$V.tar.xz \
      Glibc ALSA-Lib DBus GLib LibSndfile SpeexDSP ORC Eudev Bluez SBC GDBM LibCap LibX11 LibXCB
   echo "built in stage 2 (0.11.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/PulseAudio/Current
   SymlinkProgram PulseAudio $V | tail -n 1
   M=$P/lib/pulseaudio/modules
   for m in module-alsa-card module-udev-detect module-bluez5-device module-bluez5-discover module-bluetooth-discover \
            module-bluetooth-policy module-switch-on-port-available module-x11-publish module-default-device-restore
   do [ -f $M/$m.so ] || { echo "missing $m.so"; ls $M | head -n 80; exit 1; }
   done
   ! ldd $P/bin/pulseaudio $P/bin/pactl $P/lib/libpulse.so.0 $M/module-alsa-card.so $M/module-bluez5-device.so $M/libbluez5-util.so |
      grep -q 'not found' || { ldd $M/module-bluez5-device.so $M/libbluez5-util.so; exit 1; }
   ldd $M/libbluez5-util.so | grep -q 'libsbc.so.1' || { echo "Bluetooth modules without libsbc"; exit 1; }
   $P/bin/pulseaudio --version | grep -q "pulseaudio $V" || { $P/bin/pulseaudio --version; exit 1; }
   grep -q 'module-bluetooth-discover' $P/Resources/Defaults/Settings/pulse/default.pa || { echo "default.pa without Bluetooth"; exit 1; }
   ;;
unbound)
   # 0.12.0 (docs/network-plan.md): Unbound, the local resolver for Private DNS (DNS over TLS to the
   # provider the administrator picks; gobo-net writes its configuration at run time). OpenSSL 3.5 and
   # Expat from stage 2; its own small event loop (no libevent: the stock one links OpenSSL 1.1).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.26.2 P=/Programs/Unbound/1.26.2
   old=$(ls -d /Programs/Unbound/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack unbound-$V.tar.gz unbound-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/unbound-configure.log ./configure --prefix=/usr --libdir=/usr/lib --sysconfdir=/System/Settings \
      --localstatedir=/Data/Variable --with-ssl=/System/Index --with-libexpat=/System/Index --without-libevent \
      --disable-static --disable-flto --with-pidfile=/Data/Variable/run/gobo-net/unbound.pid --with-username=nobody \
      --with-rootkey-file=/Data/Variable/lib/gobo-net/root.key CFLAGS="-O2"
   s2run /Data/Build/unbound-build.log make -j$(nproc)
   s2run /Data/Build/unbound-install.log make install DESTDIR=$WORK/dest
   mkdir -p /Programs/Unbound
   mv $WORK/dest/usr $P
   left=$(cd $WORK/dest && find . -mindepth 1 -not -path './Data*' -not -path './System*' | head -n 5)
   [ -z "$left" ] || { echo "unbound installed outside /usr: $left"; exit 1; }
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   rm -rf $P/include $P/lib/pkgconfig $P/lib/*.la
   stage2_resources Unbound $V "Validating, caching DNS resolver (Private DNS: DNS over TLS)" "BSD-3-Clause" \
      https://nlnetlabs.nl/projects/unbound/ https://nlnetlabs.nl/downloads/unbound/unbound-$V.tar.gz Glibc OpenSSL Expat
   echo "built in stage 2 (0.12.0); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Unbound/Current
   SymlinkProgram Unbound $V | tail -n 1
   unbound -V | head -n 1 | grep -q "$V" || { unbound -V; exit 1; }
   unbound -V | grep -q 'OpenSSL 3' || { unbound -V; exit 1; }
   ! ldd $P/sbin/unbound | grep -q 'not found' || { ldd $P/sbin/unbound; exit 1; }
   ! ldd $P/sbin/unbound | grep -q 'libssl.so.1.1' || { ldd $P/sbin/unbound; exit 1; }
   t=$(mktemp -d)
   cat > $t/u.conf <<'UCONF'
server:
   interface: 127.0.0.1
   port: 53
   username: ""
   chroot: ""
   directory: "/tmp"
   pidfile: "/tmp/unbound-check.pid"
   tls-system-cert: no
   tls-cert-bundle: "/System/Settings/ssl/certs/ca-certificates.crt"
forward-zone:
   name: "."
   forward-tls-upstream: yes
   forward-addr: 9.9.9.9@853#dns.quad9.net
UCONF
   unbound-checkconf $t/u.conf || exit 1
   rm -rf $t
   ;;
hostapd-lab)
   # 0.12.0 LAB ONLY, never in the image (not in build-iso's lists): hostapd with its own EAP server, so
   # the test VM can offer a WPA2-Enterprise "eduroam" (PEAP/MSCHAPv2) on a virtual radio
   # (mac80211_hwsim). Output: /Data/Lab-Out (tools/pipeline copies it to vm/serve/lab-bin.tgz).
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=2.12
   # facts for 0.12.0's network scripts (read once, printed into the build log)
   echo "PROBE dhcpcd: $(command -v dhcpcd) / $(dhcpcd --version 2>&1 | head -n 1)"
   echo "PROBE dhcpcd hooks: $(strings "$(readlink -f "$(command -v dhcpcd)")" | grep -E 'hooks|run-hooks|\.conf$' | head -n 6 | tr '\n' ' ')"
   echo "PROBE DHCPCD tree:"; find /Programs/DHCPCD -maxdepth 4 2> /dev/null | head -n 30
   echo "PROBE resolv.conf: $(ls -la /etc/resolv.conf 2>&1) -> $(readlink -f /etc/resolv.conf)"
   echo "PROBE ossl-modules: $(ls /Programs/OpenSSL/Current/lib*/ossl-modules 2>&1 | tr '\n' ' ')"
   echo "PROBE md4: $(printf x | openssl dgst -md4 -provider legacy -provider default 2>&1 | head -n 1)"
   echo "PROBE iwgetid/iw/iwlist: $(command -v iwgetid) $(command -v iw) $(command -v iwlist)"
   echo "PROBE awesome: $(awesome -v 2>&1 | head -n 1)"
   echo "PROBE firefox: $(ls -d /Programs/Firefox/*/ 2>&1 | tr '\n' ' ')"
   unpack hostapd-$V.tar.gz hostapd-$V
   cd hostapd
   cat > .config <<'HAPCFG'
CONFIG_DRIVER_HOSTAP=n
CONFIG_DRIVER_NL80211=y
CONFIG_LIBNL32=y
CONFIG_IAPP=n
CONFIG_RSN_PREAUTH=y
CONFIG_EAP=y
CONFIG_EAP_MD5=y
CONFIG_EAP_TLS=y
CONFIG_EAP_MSCHAPV2=y
CONFIG_EAP_PEAP=y
CONFIG_EAP_GTC=y
CONFIG_EAP_TTLS=y
CONFIG_PKCS12=y
CONFIG_TLS=openssl
CONFIG_IPV6=y
CONFIG_CTRL_IFACE=y
CFLAGS += -I/System/Index/include/libnl3
LDFLAGS += -fuse-ld=bfd
HAPCFG
   s2run /Data/Build/hostapd-lab-build.log make -j$(nproc)
   rm -rf /Data/Lab-Out && mkdir -p /Data/Lab-Out
   install -m 755 hostapd hostapd_cli /Data/Lab-Out/
   install -m 644 ../COPYING /Data/Lab-Out/hostapd-COPYING
   echo "hostapd $V (lab only, built $(date -u +%Y-%m-%d))" > /Data/Lab-Out/README
   /Data/Lab-Out/hostapd -v 2>&1 | grep -q "v$V" || { /Data/Lab-Out/hostapd -v; exit 1; }
   ! ldd /Data/Lab-Out/hostapd | grep -q 'not found' || { ldd /Data/Lab-Out/hostapd; exit 1; }
   ;;
seatd)
   # 0.13.1 stage 1 (docs/android-plan.md): seatd + libseat, so Cage can take the screen and input of its
   # own virtual terminal without logind and without running as root. Built-in backend on (seatd inside
   # the compositor's process if no daemon runs), logind off (GoboLinux has none). One patch (/dev link).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.9.3 P=/Programs/Seatd/0.9.3
   old=$(ls -d /Programs/Seatd/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack seatd-$V.tar.gz seatd-$V
   # GoboLinux: /dev is a link, seatd's realpath() check refused /System/Kernel/Devices/dri/card0 (and every
   # input device): give canonical paths their /dev name again (spin/patches/seatd-0.9.3-gobo-dev-link.patch)
   patch -p1 < $SPIN/patches/seatd-0.9.3-gobo-dev-link.patch
   rm -rf $P $WORK/dest
   s2run /Data/Build/seatd-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dlibseat-logind=disabled -Dlibseat-seatd=enabled -Dlibseat-builtin=enabled -Dserver=enabled \
      -Dexamples=disabled -Dman-pages=disabled -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/seatd-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/seatd-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/Seatd
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources Seatd $V "Seat management daemon and library (libseat): screen and input for Wayland compositors without logind" \
      "MIT" https://sr.ht/~kennylevinsen/seatd/ https://git.sr.ht/~kennylevinsen/seatd/archive/$V.tar.gz Glibc
   echo "built in stage 2 (0.13.1 stage 1); not in the image yet (Android test kit only)" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Seatd/Current
   SymlinkProgram Seatd $V | tail -n 1
   [ -x $P/bin/seatd ] && [ -e $P/lib/libseat.so.1 ] && [ -f $P/lib/pkgconfig/libseat.pc ] || { find $P -maxdepth 3; exit 1; }
   ! ldd $P/bin/seatd $P/lib/libseat.so.1 | grep -q 'not found' || { ldd $P/bin/seatd $P/lib/libseat.so.1; exit 1; }
   $P/bin/seatd -v 2>&1 | grep -q "$V" || { $P/bin/seatd -v; exit 1; }
   ;;
cage)
   # 0.13.1 stage 1 (docs/android-plan.md): Cage 0.3.1 (one-app full-screen Wayland compositor) on wlroots
   # 0.20.2, with a PRIVATE copy of everything newer than the system has: libevdev 1.13.7 (the system's
   # 1.9.0 is too old for libinput), libinput 1.32.0, libxkbcommon 1.13.2 (Awesome keeps 0.10.0),
   # libdisplay-info 0.3.0. All of them live in /Programs/Cage/0.3.1/lib/private and are found through an
   # $ORIGIN-relative RPATH, so the folder can be moved (the Android test kit) and NOTHING of it is linked
   # into /System/Index (no SymlinkProgram: X, Awesome and every other program load what they loaded
   # before). Build-time only, in $WORK: bison 3.8.2 (the system's 3.5 is too old for libxkbcommon),
   # wayland-protocols 1.50, hwdata 0.413 (pnp.ids). Plus the stage-1 test client gobo-cage-hello
   # (spin/android/gobo-cage-hello.c).
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.3.1 P=/Programs/Cage/0.3.1 T=$WORK/tools
   L=$P/lib/private
   rm -rf $P $T
   mkdir -p $L $T
   # $ORIGIN: bin/ -> ../lib/private, lib/private -> itself, libexec/libinput -> ../../lib/private
   export LDFLAGS='-fuse-ld=bfd -Wl,-rpath,$ORIGIN:$ORIGIN/../lib/private:$ORIGIN/../../lib/private -Wl,--enable-new-dtags'
   LDFLAGS="$LDFLAGS -Wl,-rpath-link,$L"
   export PKG_CONFIG_PATH="$L/pkgconfig:$T/share/pkgconfig:/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   export PATH=$T/bin:$PATH
   msetup() { local n=$1; shift; s2run /Data/Build/cage-$n-configure.log meson setup build --prefix=$P --libdir=lib/private \
                 --buildtype=release "$@"
              s2run /Data/Build/cage-$n-build.log ninja -C build -j$(nproc)
              s2run /Data/Build/cage-$n-install.log ninja -C build install; }
   # build-time tools
   unpack bison-3.8.2.tar.xz bison-3.8.2
   s2run /Data/Build/cage-bison-configure.log ./configure --prefix=$T --disable-nls
   s2run /Data/Build/cage-bison-build.log make -j$(nproc)
   s2run /Data/Build/cage-bison-install.log make install
   bison --version | head -n 1 | grep -q '3\.8\.2' || { bison --version; exit 1; }
   unpack wayland-protocols-1.50.tar.xz wayland-protocols-1.50
   s2run /Data/Build/cage-wp-configure.log meson setup build --prefix=$T --buildtype=release -Dtests=false
   s2run /Data/Build/cage-wp-install.log ninja -C build install
   unpack hwdata-0.413.tar.gz hwdata-0.413
   s2run /Data/Build/cage-hwdata-configure.log ./configure --prefix=$T --datadir=$T/share
   s2run /Data/Build/cage-hwdata-install.log make install
   [ "$(pkg-config --modversion wayland-protocols)" = 1.50 ] && [ -f "$(pkg-config --variable=pkgdatadir hwdata)/pnp.ids" ] ||
      { echo "wayland-protocols/hwdata not found by pkg-config"; exit 1; }
   # the private libraries
   unpack libevdev-1.13.7.tar.xz libevdev-1.13.7
   msetup libevdev -Dtests=disabled -Dtools=disabled -Ddocumentation=disabled
   XKBROOT=$(pkg-config --variable=xkb_base xkeyboard-config)
   [ -f "$XKBROOT/rules/evdev" ] || { echo "no XKB data at '$XKBROOT'"; exit 1; }
   XLOCALE=/System/Index/share/X11/locale
   [ -d $XLOCALE ] || { echo "no X locale folder $XLOCALE"; exit 1; }
   echo "libxkbcommon: XKB root $XKBROOT, X locale root $XLOCALE"
   unpack libxkbcommon-1.13.2.tar.gz libxkbcommon-xkbcommon-1.13.2
   msetup xkbcommon -Denable-x11=false -Denable-xkbregistry=false -Denable-tools=false -Denable-docs=false \
      -Denable-wayland=false -Denable-bash-completion=false -Dxkb-config-root=$XKBROOT -Dx-locale-root=$XLOCALE
   unpack libinput-1.32.0.tar.gz libinput-1.32.0
   msetup libinput -Dlibwacom=false -Dlua-plugins=disabled -Ddebug-gui=false -Dtests=false -Dinstall-tests=false \
      -Ddocumentation=false -Dzshcompletiondir=no -Dudev-dir=$L/udev -Dmtdev=true
   unpack libdisplay-info-0.3.0.tar.xz libdisplay-info-0.3.0
   msetup libdisplay-info
   for m in libevdev:1.13.7 xkbcommon:1.13.2 libinput:1.32.0 libdisplay-info:0.3.0
   do
      [ "$(pkg-config --modversion ${m%%:*})" = "${m#*:}" ] || { echo "pkg-config ${m%%:*}: $(pkg-config --modversion ${m%%:*})"; exit 1; }
   done
   # wayland-protocols' pkg-config file is data only (no Cflags): its enum headers sit in $T/include
   export CFLAGS="-I$T/include"
   unpack wlroots-0.20.2.tar.gz wlroots-0.20.2
   msetup wlroots -Dxwayland=disabled -Dxcb-errors=disabled -Dexamples=false -Drenderers=gles2 \
      -Dbackends=drm,libinput,x11 -Dallocators=gbm -Dsession=enabled -Dcolor-management=disabled -Dlibliftoff=disabled
   grep -E 'drm-backend|libinput-backend|x11-backend|xwayland|gles2-renderer|vulkan-renderer|session|libliftoff' \
      /Data/Build/cage-wlroots-configure.log | head -n 20 || true
   # 0.13.1 stage 2: + the X11 backend (Cage as a window inside the X desktop: the two-monitor mode,
   # android-plan.md 12.1 a), on the system's libxcb 1.13.1 pieces (dri3, present, render, renderutil, shm,
   # xfixes, xinput); still no Xwayland, Vulkan or libliftoff
   grep -E 'x11-backend' /Data/Build/cage-wlroots-configure.log | grep -q -i -E 'true|yes' ||
      { echo "wlroots: no X11 backend"; grep -i -B 2 -A 8 'x11' /Data/Build/cage-wlroots-configure.log | head -n 40; exit 1; }
   unpack cage-$V.tar.gz cage-$V
   # 0.13.1 stage 2 hotfix: on screen 8 Cage uses ONE monitor (GOBO_CAGE_OUTPUT: the named one, else the
   # built-in panel, else the first connected; the others stay dark) instead of stretching Android over all
   # of them (spin/patches/cage-0.3.1-gobo-one-output.patch; android-plan.md 12.6)
   patch -p1 < $SPIN/patches/cage-0.3.1-gobo-one-output.patch
   s2run /Data/Build/cage-configure.log meson setup build --prefix=$P --libdir=lib/private --buildtype=release -Dman-pages=disabled
   s2run /Data/Build/cage-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/cage-install.log ninja -C build install
   # the stage-1 test client
   mkdir -p $WORK/hello && cd $WORK/hello
   WP=$(pkg-config --variable=pkgdatadir wayland-protocols)
   wayland-scanner client-header $WP/stable/xdg-shell/xdg-shell.xml xdg-shell-client-protocol.h
   wayland-scanner private-code $WP/stable/xdg-shell/xdg-shell.xml xdg-shell-protocol.c
   gcc -O2 -Wall -Werror -std=gnu11 -I. -o $P/bin/gobo-cage-hello $SPIN/android/gobo-cage-hello.c xdg-shell-protocol.c \
      $(pkg-config --cflags --libs wayland-client xkbcommon freetype2) $LDFLAGS
   # build-only parts out of the program folder
   rm -rf $P/include $L/pkgconfig $P/share/pkgconfig $P/share/aclocal $P/share/man $P/share/doc $P/share/zsh $L/*.a
   mkdir -p $P/doc
   install -m 644 $WORK/cage-$V/LICENSE $P/doc/LICENSE.cage
   install -m 644 $WORK/wlroots-0.20.2/LICENSE $P/doc/LICENSE.wlroots
   install -m 644 $WORK/libinput-1.32.0/COPYING $P/doc/COPYING.libinput
   install -m 644 $WORK/libevdev-1.13.7/COPYING $P/doc/COPYING.libevdev
   install -m 644 $WORK/libxkbcommon-xkbcommon-1.13.2/LICENSE $P/doc/LICENSE.libxkbcommon
   install -m 644 $WORK/libdisplay-info-0.3.0/LICENSE $P/doc/LICENSE.libdisplay-info
   stage2_resources Cage $V "Kiosk Wayland compositor (one full-screen app) with its own private wlroots, libinput, libxkbcommon" \
      "MIT" https://github.com/cage-kiosk/cage https://github.com/cage-kiosk/cage/releases/download/v$V/cage-$V.tar.gz \
      Glibc Mesa LibDRM Pixman Wayland Eudev MtDev Seatd FreeType
   echo "built in stage 2 (0.13.1 stage 1, X11 backend added in stage 2); private libraries in lib/private, NOT linked into /System/Index; Android test kit only" \
      > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Cage/Current
   # proofs: everything resolves, the new libraries come from lib/private, nothing reached /System/Index
   for f in $P/bin/cage $P/bin/gobo-cage-hello $L/libwlroots-0.20.so $L/libinput.so.10 $L/libxkbcommon.so.0
   do
      [ -e $f ] || { ls -la $P/bin $L; exit 1; }
      ! ldd $f | grep -q 'not found' || { ldd $f; exit 1; }
      readelf -d $f | grep -q 'R.*PATH.*\$ORIGIN' || { echo "$f: no \$ORIGIN RPATH"; readelf -d $f | grep -i path; exit 1; }
   done
   for lib in libwlroots-0.20 libinput.so libxkbcommon.so libevdev.so libdisplay-info.so libseat.so
   do
      got=$(ldd $P/bin/cage | awk -v l=$lib 'index($1, l) == 1 { print $3 }')
      [ -z "$got" ] || got=$(readlink -f "$got")
      case "$lib:$got" in
         libseat.so:/*) ;;
         *:$L/*) ;;
         *) echo "cage loads $lib from '$got'"; ldd $P/bin/cage; exit 1 ;;
      esac
   done
   ! find /System/Index -xdev -lname '/Programs/Cage/*' | grep -q . || { echo "Cage links in /System/Index"; exit 1; }
   ldd /System/Index/bin/awesome 2> /dev/null | grep xkbcommon || true
   $P/bin/cage -v 2>&1 | grep -q "$V" || { $P/bin/cage -v; exit 1; }
   grep -q 'gobo: using output' $P/bin/cage || { echo "cage: the one-output patch is missing"; exit 1; }
   du -sh $P
   ;;
lxc)
   # 0.13.1 stage 2 (docs/android-plan.md): LXC 7.0.0, the container runtime Waydroid drives (lxc-start,
   # -stop, -info, -attach, -freeze). Minimal: no templates, examples, docs, PAM, apparmor, SELinux, OpenSSL,
   # D-Bus/systemd scopes, init scripts. libcap 2.27 (017) is used. Seccomp (Waydroid's container profile:
   # no clock setting, module loading, keyrings, swap from Android) through libseccomp 2.6.2, built here as a
   # static library only (017 has no libseccomp; nothing new to install).
   # /Programs/LXC/7.0.0, NOT SymlinkProgram'd: liblxc stays out of /System/Index/lib; the tools find it
   # through an $ORIGIN RPATH (bin/ and libexec/lxc/ -> lib/), so the folder can move (the Android test kit).
   # Waydroid passes its own lxcpath (-P) and config; rootfs.mount is set in Waydroid's config by GoboRefined.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=7.0.0 P=/Programs/LXC/7.0.0
   export LDFLAGS='-fuse-ld=bfd -Wl,-rpath,$ORIGIN/../lib:$ORIGIN/../../lib:$ORIGIN -Wl,--enable-new-dtags'
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   SC=$WORK/seccomp
   rm -rf "${SC:?}"
   unpack libseccomp-2.6.2.tar.gz libseccomp-2.6.2
   s2run /Data/Build/lxc-seccomp-configure.log ./configure --prefix=$SC --disable-shared --enable-static --with-pic       --disable-python
   s2run /Data/Build/lxc-seccomp-build.log make -j$(nproc)
   s2run /Data/Build/lxc-seccomp-install.log make install
   export PKG_CONFIG_PATH="$SC/lib/pkgconfig:$PKG_CONFIG_PATH"
   [ "$(pkg-config --modversion libseccomp)" = 2.6.2 ] || { echo "libseccomp not found by pkg-config"; exit 1; }
   unpack lxc-$V.tar.gz lxc-$V
   # GoboLinux: /sys, /dev and /proc are links; LXC opens /sys/fs/cgroup, /dev/pts, /proc/<pid> without following links
   # (spin/patches/lxc-7.0.0-gobo-paths.patch: the real /System/Kernel/... path, links allowed for /dev/pts)
   patch -p1 < $SPIN/patches/lxc-7.0.0-gobo-paths.patch
   rm -rf "${P:?}"
   s2run /Data/Build/lxc-configure.log meson setup build --prefix=$P --libdir=lib --libexecdir=libexec \
      --sysconfdir=/System/Settings --localstatedir=/Data/Variable --buildtype=release \
      -Dexamples=false -Dman=false -Dapi-docs=false -Dpam-cgroup=false -Dtools=true -Dtools-multicall=false \
      -Dcommands=true -Dcapabilities=true -Dseccomp=true -Dapparmor=false -Dselinux=false -Dopenssl=false \
      -Ddbus=false -Dtests=false -Dinit-script=[] -Dspecfile=false -Dinstall-init-files=false \
      -Dinstall-state-dirs=false -Dio-uring-event-loop=false -Dcoverity-build=false
   # (no -Dc_link_args: it would replace LDFLAGS, and with it the $ORIGIN RPATH)
   grep -E 'seccomp|apparmor|selinux|libcap|capabilities|openssl|dbus' /Data/Build/lxc-configure.log | head -n 20 || true
   grep -E '^ *seccomp *: *true' /Data/Build/lxc-configure.log > /dev/null || { echo "LXC without seccomp"; exit 1; }
   s2run /Data/Build/lxc-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/lxc-install.log ninja -C build install
   # what Waydroid does not need
   for d in include lib/pkgconfig share/doc share/man share/lxc/templates share/lxc/selinux share/bash-completion \
            etc lib/systemd
   do rm -rf "${P:?}/$d"
   done
   rm -f "${P:?}"/lib/*.a
   mkdir -p $P/doc $P/lib/lxc/rootfs
   for f in LICENSE.LGPL2.1 COPYING LICENSE.GPL2; do [ -f $f ] && install -m 644 $f $P/doc/; done
   install -m 644 $WORK/libseccomp-2.6.2/LICENSE $P/doc/LICENSE.libseccomp
   stage2_resources LXC $V "Linux Containers: the container runtime used by Waydroid (minimal build)" \
      "LGPL-2.1-or-later" https://linuxcontainers.org/lxc/ https://linuxcontainers.org/downloads/lxc/lxc-$V.tar.gz Glibc LibCap
   echo "built in stage 2 (0.13.1 stage 2); NOT linked into /System/Index; Android test kit only" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/LXC/Current
   for f in $P/bin/lxc-start $P/bin/lxc-attach $P/bin/lxc-info $P/bin/lxc-stop $P/bin/lxc-freeze $P/lib/liblxc.so.1
   do
      [ -e $f ] || { ls -la $P/bin $P/lib; exit 1; }
      ! ldd $f | grep -q 'not found' || { ldd $f; exit 1; }
   done
   got=$(readlink -f "$(ldd $P/bin/lxc-start | awk '$1 ~ /^liblxc/ { print $3 }')")
   case "$got" in $P/lib/*) ;; *) echo "lxc-start loads liblxc from '$got'"; exit 1 ;; esac
   ! find /System/Index -xdev -lname '/Programs/LXC/*' | grep -q . || { echo "LXC links in /System/Index"; exit 1; }
   ! ldd $P/lib/liblxc.so.1 | grep -q libseccomp || { echo "liblxc wants a shared libseccomp"; exit 1; }
   $P/bin/lxc-start --version
   ls $P/bin $P/libexec/lxc 2> /dev/null | tr '\n' ' '; echo
   du -sh $P
   ;;
waydroid)
   # 0.13.1 stage 2 (docs/android-plan.md): Waydroid 1.6.3 (Android in an LXC container) with everything it
   # needs that the system lacks, ALL inside /Programs/Waydroid/1.6.3 so the system Python and every program
   # see nothing new (no SymlinkProgram, nothing in /System/Index):
   #   lib/private  libglibutil 1.0.83 + libgbinder 1.1.56 (C, $ORIGIN RPATH)
   #   lib/python   gbinder-python 1.3.1 (made with Cython 3.3.1, build time only), dbus-python 1.5.1,
   #                PyGObject 3.58.1 (against GLib 2.88's own girepository-2.0)
   #   lib/waydroid Waydroid's Python code; bin/waydroid sets PYTHONPATH and runs it with the system Python 3.13
   # Two patches: waydroid-net.sh leaves the firewall rules to gobo-firewall's GOBO_ANDROID chain when
   # GOBO_ANDROID_FIREWALL is set (spin/patches/waydroid-1.6.3-gobo-firewall.patch); LXC config and
   # Wayland socket path fixes for GoboLinux (spin/patches/waydroid-1.6.3-gobo-lxc.patch).
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.6.3 P=/Programs/Waydroid/1.6.3 T=$WORK/tools D=$WORK/dest
   L=$P/lib/private PYD=$P/lib/python
   PY=/Programs/Python/3.13.18/bin/python3.13
   [ -x $PY ] || { echo "no Python 3.13 ($PY)"; exit 1; }
   need cython-3.3.1-py3-none-any.whl
   rm -rf "${P:?}" "${T:?}" "${D:?}"
   mkdir -p $L $PYD $T $D
   export PKG_CONFIG_PATH="$D/usr/lib/pkgconfig:/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   # the C libraries (plain Makefiles; the .pc files are pointed at $D for the builds after them)
   unpack libglibutil-1.0.83.tar.gz libglibutil-1.0.83
   s2run /Data/Build/waydroid-glibutil-build.log make -j$(nproc) LDFLAGS='-fuse-ld=bfd' KEEP_SYMBOLS=0 release pkgconfig
   s2run /Data/Build/waydroid-glibutil-install.log make DESTDIR=$D LIBDIR=usr/lib install-dev
   sed -i "s|^libdir=.*|libdir=$D/usr/lib|; s|^includedir=.*|includedir=$D/usr/include|" $D/usr/lib/pkgconfig/libglibutil.pc
   unpack libgbinder-1.1.56.tar.gz libgbinder-1.1.56
   s2run /Data/Build/waydroid-gbinder-build.log make -j$(nproc) LDFLAGS="-fuse-ld=bfd -L$D/usr/lib "'-Wl,-rpath,\$$ORIGIN -Wl,--enable-new-dtags' KEEP_SYMBOLS=0 release pkgconfig
   # ('\$$ORIGIN': make makes it \$ORIGIN, the shell of the recipe $ORIGIN)
   readelf -d $(ls build/release/libgbinder.so.* 2> /dev/null | head -n 1) 2> /dev/null | grep -q 'R.*PATH.*\$ORIGIN' ||
      { echo "libgbinder: no \$ORIGIN RPATH"; ls -R build 2> /dev/null | head; exit 1; }
   s2run /Data/Build/waydroid-gbinder-install.log make DESTDIR=$D LIBDIR=usr/lib install-dev
   sed -i "s|^libdir=.*|libdir=$D/usr/lib|; s|^includedir=.*|includedir=$D/usr/include|" $D/usr/lib/pkgconfig/libgbinder.pc
   cp -a $D/usr/lib/libglibutil.so.* $D/usr/lib/libgbinder.so.* $L/
   # gbinder-python: Cython (pure-Python wheel, build time only) writes the C file, gcc builds the module
   mkdir -p $T/cython && unzip -q $SRC/cython-3.3.1-py3-none-any.whl -d $T/cython
   unpack gbinder-python-1.3.1.tar.gz gbinder-python-1.3.1
   s2run /Data/Build/waydroid-cython.log env PYTHONPATH=$T/cython $PY -c 'import sys; from Cython.Compiler.Main import main; sys.argv = ["cython", "-3", "gbinder.pyx", "-o", "gbinder.c"]; main(command_line=1)'
   EXT=$($PY -c 'import sysconfig; print(sysconfig.get_config_var("EXT_SUFFIX"))')
   PYINC=$($PY -c 'import sysconfig; print(sysconfig.get_paths()["include"])')
   s2run /Data/Build/waydroid-gbinder-python.log gcc -O2 -fPIC -shared -o $PYD/gbinder$EXT gbinder.c -I$PYINC \
      $(pkg-config --cflags libgbinder glib-2.0) -L$D/usr/lib -lgbinder -lglibutil $(pkg-config --libs glib-2.0 gobject-2.0) \
      -fuse-ld=bfd '-Wl,-rpath,$ORIGIN/../private' -Wl,--enable-new-dtags
   # dbus-python and PyGObject (meson), into lib/python
   unpack dbus-python-1.5.1.tar.gz dbus_python-1.5.1
   s2run /Data/Build/waydroid-dbus-python-configure.log meson setup build --prefix=$P --libdir=lib/private --buildtype=release \
      -Dpython=$PY -Ddoc=disabled -Dtests=disabled -Dinstalled_tests=false -Dpython.purelibdir=$PYD \
      -Dpython.platlibdir=$PYD -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/waydroid-dbus-python-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/waydroid-dbus-python-install.log ninja -C build install
   unpack pygobject-3.58.1.tar.gz pygobject-3.58.1
   s2run /Data/Build/waydroid-pygobject-configure.log meson setup build --prefix=$P --libdir=lib/private --buildtype=release \
      -Dpython=$PY -Dpycairo=disabled -Dtests=false -Dpython.purelibdir=$PYD -Dpython.platlibdir=$PYD \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/waydroid-pygobject-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/waydroid-pygobject-install.log ninja -C build install
   # Waydroid itself
   unpack waydroid-$V.tar.gz waydroid-$V
   patch -p1 < $SPIN/patches/waydroid-1.6.3-gobo-firewall.patch
   # LXC on GoboLinux: no AppArmor key in the container config (our LXC has no AppArmor and refuses it);
   # the Wayland socket's path inside the container is not resolved on the host (/run is a link here)
   patch -p1 < $SPIN/patches/waydroid-1.6.3-gobo-lxc.patch
   # 0.13.1 stage 4b (same patch): the Wayland socket's folder bound into the container (Android can move
   # between screen 8 and a window), devices a+rw instead of 777, no post-stop hook
   grep -q '"container_wayland_runtime_dir"' tools/config/__init__.py && grep -q 'mode="a+rw"' tools/actions/container_manager.py &&
      ! grep -q '^lxc.hook.post-stop' data/configs/config_base || { echo "waydroid: the 4b part of waydroid-1.6.3-gobo-lxc.patch is missing"; exit 1; }
   mkdir -p $P/lib/waydroid $P/bin $P/share/dbus-1/system.d
   cp -a data tools waydroid.py $P/lib/waydroid/
   rm -f $P/lib/waydroid/data/*.desktop $P/lib/waydroid/data/*.menu $P/lib/waydroid/data/*.directory \
      $P/lib/waydroid/data/*.metainfo.xml
   rm -rf "${P:?}/lib/waydroid/data/configs/apparmor_profiles"
   cp dbus/id.waydro.Container.conf $P/share/dbus-1/system.d/
   printf '%s\n' '#!/bin/sh' \
      '# GoboRefined: Waydroid with its own Python modules (gbinder, dbus, gi) from this program folder only' \
      'here=$(dirname "$(readlink -f "$0")")' \
      'PYTHONPATH="$here/../lib/python${PYTHONPATH:+:$PYTHONPATH}"' \
      'export PYTHONPATH' \
      'exec /System/Index/bin/python3 "$here/../lib/waydroid/waydroid.py" "$@"' > $P/bin/waydroid
   chmod 755 $P/bin/waydroid
   # build-only parts out of the program folder
   for d in include lib/private/pkgconfig share/pkgconfig
   do rm -rf "${P:?}/$d"
   done
   find $PYD -name '__pycache__' -prune -exec rm -rf {} +
   mkdir -p $P/doc
   install -m 644 LICENSE $P/doc/LICENSE.waydroid
   install -m 644 $WORK/libglibutil-1.0.83/LICENSE $P/doc/LICENSE.libglibutil
   install -m 644 $WORK/libgbinder-1.1.56/LICENSE $P/doc/LICENSE.libgbinder
   install -m 644 $WORK/gbinder-python-1.3.1/LICENSE $P/doc/LICENSE.gbinder-python
   install -m 644 $WORK/dbus_python-1.5.1/COPYING $P/doc/COPYING.dbus-python
   install -m 644 $WORK/pygobject-3.58.1/COPYING $P/doc/COPYING.pygobject
   stage2_resources Waydroid $V "Android in a container (LXC), with its own gbinder, dbus-python and PyGObject" \
      "GPL-3.0-or-later" https://waydro.id https://github.com/waydroid/waydroid/archive/refs/tags/$V.tar.gz \
      Glibc Python GLib DBus LXC LibFFI
   echo "built in stage 2 (0.13.1 stage 2); own Python modules in lib/python, NOT linked into /System/Index; Android test kit only" \
      > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Waydroid/Current
   # proofs: the modules load with the system Python (only through PYTHONPATH), the C parts resolve
   for f in $L/libgbinder.so.1 $(find $PYD -name '*.so')
   do ! ldd $f | grep -q 'not found' || { echo "$f:"; ldd $f; exit 1; }
   done
   PYTHONPATH=$PYD $PY -c 'import gbinder, dbus, dbus.mainloop.glib, gi
gi.require_version("GLib", "2.0")
from gi.repository import GLib
print("gbinder", gbinder.__file__, "| dbus", dbus.__version__, "| gi", gi.__version__, gi.__file__)
print("GLib", GLib.MAJOR_VERSION, GLib.MINOR_VERSION, "| unix_signal_add:", hasattr(GLib, "unix_signal_add"))
l = GLib.MainLoop(); GLib.timeout_add(10, l.quit); l.run(); print("GLib main loop ran")'
   $P/bin/waydroid --version 2>&1 | head -n 3 || true
   $PY -c 'import gi' 2> /dev/null && { echo "the system Python sees gi (it must not)"; exit 1; }
   ! find /System/Index -xdev -lname '/Programs/Waydroid/*' | grep -q . || { echo "Waydroid links in /System/Index"; exit 1; }
   find $P -name '__pycache__' -prune -exec rm -rf {} +   # (written by the checks above)
   du -sh $P $PYD $L
   ;;
########## stage 2: 0.13.3 packages ##########################################################
# Liberation fonts, Intel's VA-API driver (iHD), Polkit with Elogind (session tracking only) and an
# authentication agent. All go into the image (EXTRA2 in spin/build-iso.sh); its wiring (polkit user, setuid
# bits, BootUp/Shutdown lines, LXDM's PAM line, the agent in xinitrc) is in build-iso.sh/gobo-make-system.
liberation-fonts)
   # Liberation 2.1.5 (TTF): metric-compatible with Arial, Times New Roman and Courier New. Fontconfig's
   # 30-metric-aliases.conf (on in 017.01) maps those names to them; fc-cache runs in the image step.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=2.1.5 P=/Programs/Liberation-Fonts/2.1.5
   unpack liberation-fonts-ttf-$V.tar.gz liberation-fonts-ttf-$V
   rm -rf $P && mkdir -p $P/share/fonts/Liberation $P/doc
   install -m 644 Liberation*.ttf $P/share/fonts/Liberation/
   install -m 644 LICENSE $P/doc/
   [ "$(ls $P/share/fonts/Liberation/*.ttf | wc -l)" = 12 ] || { ls $P/share/fonts/Liberation; exit 1; }
   stage2_resources Liberation-Fonts $V "Liberation Sans, Serif and Mono (metric-compatible with Arial, Times New Roman, Courier New)" \
      "OFL-1.1" https://github.com/liberationfonts/liberation-fonts \
      https://github.com/liberationfonts/liberation-fonts/files/7261482/liberation-fonts-ttf-$V.tar.gz
   echo "built in stage 2 (0.13.3); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Liberation-Fonts/Current
   SymlinkProgram Liberation-Fonts $V | tail -n 1
   fc-cache -f > /dev/null 2>&1 || true
   fc-match Arial | grep -q '^LiberationSans-Regular.ttf' || { fc-match Arial; exit 1; }
   du -sh $P
   ;;
gmmlib)
   # Intel's Graphics Memory Management library 22.10.2, the one intel-media-driver 26.3.5 is released with.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=22.10.2 P=/Programs/GmmLib/22.10.2
   unpack intel-gmmlib-$V.tar.gz gmmlib-intel-gmmlib-$V
   rm -rf $P
   s2run /Data/Build/gmmlib-configure.log cmake -S . -B build -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=$P \
      -DCMAKE_INSTALL_LIBDIR=lib -DBUILD_TYPE=Release -DRUN_TEST_SUITE=OFF -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=bfd
   s2run /Data/Build/gmmlib-build.log cmake --build build -j$(nproc)
   s2run /Data/Build/gmmlib-install.log cmake --install build
   strip --strip-unneeded $P/lib/libigdgmm.so.*.*.*   # (its Release build keeps debug information: 5 MB)
   mkdir -p $P/doc && install -m 644 LICENSE.md $P/doc/
   stage2_resources GmmLib $V "Intel Graphics Memory Management library (for the iHD VA-API driver)" "MIT" \
      https://github.com/intel/gmmlib https://github.com/intel/gmmlib/archive/refs/tags/intel-gmmlib-$V.tar.gz Glibc
   echo "built in stage 2 (0.13.3); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/GmmLib/Current
   SymlinkProgram GmmLib $V | tail -n 1
   [ -e $P/lib/libigdgmm.so.12 ] && pkg-config --exists igdgmm || { find $P -maxdepth 3; exit 1; }
   du -sh $P
   ;;
intel-media-driver)
   # Intel's VA-API driver iHD 26.3.5 (Broadwell and newer: Tiger Lake's Iris Xe ...), built against the system's
   # LibVA 2.24.1 (the version upstream names for this release) and GmmLib. libva looks for drivers in /usr/lib/dri
   # (the LibVA step's --with-drivers-path): the driver's index link lands there. Default kernels (free and the
   # prebuilt non-free ones upstream ships, as Arch/Fedora's full builds). Mesa's VA drivers are not touched.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=26.3.5 P=/Programs/Intel-Media-Driver/26.3.5
   [ "$(readlink /Programs/GmmLib/Current)" = 22.10.2 ] || { echo "GmmLib is not built (step gmmlib)"; exit 1; }
   [ "$(pkg-config --modversion libva)" = 1.24.0 ] || { echo "libva is not VA-API 1.24 (LibVA 2.24.1)"; exit 1; }
   unpack intel-media-$V.tar.gz media-driver-intel-media-$V
   rm -rf $P
   s2run /Data/Build/intel-media-driver-configure.log cmake -S . -B $WORK/imd-build -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_INSTALL_PREFIX=$P -DCMAKE_INSTALL_LIBDIR=lib -DLIBVA_DRIVERS_PATH=$P/lib/dri -DINSTALL_DRIVER_SYSCONF=OFF \
      -DMEDIA_BUILD_FATAL_WARNINGS=OFF -DCMAKE_SHARED_LINKER_FLAGS=-fuse-ld=bfd -DCMAKE_MODULE_LINKER_FLAGS=-fuse-ld=bfd
   s2run /Data/Build/intel-media-driver-build.log cmake --build $WORK/imd-build -j$(nproc)
   s2run /Data/Build/intel-media-driver-install.log cmake --install $WORK/imd-build
   rm -rf $WORK/imd-build
   # (without LIBVA_DRIVERS_PATH it installs straight into libva's folder /usr/lib/dri; and it keeps its symbols: 594 MB)
   [ -f $P/lib/dri/iHD_drv_video.so ] && [ ! -e /System/Index/lib/dri/iHD_drv_video.so ] || { ls -l $P/lib/dri /System/Index/lib/dri/iHD*; exit 1; }
   strip --strip-unneeded $P/lib/dri/iHD_drv_video.so $P/lib/libigfxcmrt.so.*.*.*
   mkdir -p $P/doc && install -m 644 LICENSE.md $P/doc/
   stage2_resources Intel-Media-Driver $V "Intel VA-API driver iHD (video decoding/encoding on Intel graphics, Broadwell and newer)" \
      "MIT AND BSD-3-Clause" https://github.com/intel/media-driver \
      https://github.com/intel/media-driver/archive/refs/tags/intel-media-$V.tar.gz Glibc "LibVA >= 2.24.1" GmmLib
   echo "built in stage 2 (0.13.3); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Intel-Media-Driver/Current
   SymlinkProgram Intel-Media-Driver $V | tail -n 1
   [ "$(readlink -f /usr/lib/dri/iHD_drv_video.so)" = $P/lib/dri/iHD_drv_video.so ] || { ls -l /usr/lib/dri/ $P/lib/dri; exit 1; }
   ! ldd -r $P/lib/dri/iHD_drv_video.so 2>&1 | grep -E 'not found|undefined symbol' || exit 1
   grep -a -q '__vaDriverInit_1_24\|__vaDriverInit_1_2' $P/lib/dri/iHD_drv_video.so || { echo "no VA driver entry point"; exit 1; }
   du -sh $P
   ;;
duktape)
   # Duktape 2.7.0, the small JavaScript engine Polkit's rules run in (instead of SpiderMonkey). Library only.
   . $SPIN/stage2-lib.sh
   stage2_check
   V=2.7.0 P=/Programs/Duktape/2.7.0
   unpack duktape-$V.tar.xz duktape-$V
   rm -rf $P
   make -f Makefile.sharedlibrary INSTALL_PREFIX=$P LIBDIR=/lib CFLAGS="-O2 -D_FORTIFY_SOURCE=2" LDFLAGS="-fuse-ld=bfd -lm" \
      libduktape.so.207.20700 duktape.pc > /Data/Build/duktape-build.log 2>&1 || { tail -n 30 /Data/Build/duktape-build.log; exit 1; }
   mkdir -p $P/lib/pkgconfig $P/include $P/doc
   install -m 755 libduktape.so.207.20700 $P/lib/
   ln -s libduktape.so.207.20700 $P/lib/libduktape.so.207
   ln -s libduktape.so.207.20700 $P/lib/libduktape.so
   install -m 644 duktape.pc $P/lib/pkgconfig/
   install -m 644 src/duktape.h src/duk_config.h $P/include/
   install -m 644 LICENSE.txt $P/doc/
   stage2_resources Duktape $V "Embeddable JavaScript engine (runs Polkit's rules)" "MIT" https://duktape.org/ \
      https://github.com/svaarala/duktape/releases/download/v$V/duktape-$V.tar.xz Glibc
   echo "built in stage 2 (0.13.3); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Duktape/Current
   SymlinkProgram Duktape $V | tail -n 1
   [ "$(pkg-config --modversion duktape)" = $V ] || { pkg-config --modversion duktape; exit 1; }
   du -sh $P
   ;;
elogind)
   # Elogind 255.27 (systemd-logind on its own), here ONLY for session tracking (Polkit asks it whether a
   # program runs in the active local session). Its power handling is off in its settings (logind.conf: every
   # Handle*= ignore, no idle action; sleep.conf: no suspend/hibernate through it): gobo-sleep, acpid and
   # gobo-power-button keep doing that. No Polkit (its D-Bus methods need root), no ACLs, no utmp; its udev
   # rules are left out (no device ACLs, it does not watch the power button or the lid). Started by BootUp
   # (gobo-make-system). Jinja2 (+ MarkupSafe) only for its build, from the work folder.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=255.27 P=/Programs/Elogind/255.27
   need jinja2-3.1.6-py3-none-any.whl markupsafe-3.0.4.tar.gz
   rm -rf $WORK/pyj && mkdir -p $WORK/pyj
   unzip -q -o $SRC/jinja2-3.1.6-py3-none-any.whl -d $WORK/pyj
   tar xzf $SRC/markupsafe-3.0.4.tar.gz -C $WORK && cp -r $WORK/markupsafe-3.0.4/src/markupsafe $WORK/pyj/
   export PYTHONPATH=$WORK/pyj
   python3 -c 'import jinja2; print("jinja2", jinja2.__version__)'
   export LDFLAGS="-fuse-ld=bfd"
   unpack elogind-$V.tar.gz elogind-$V
   rm -rf $P $WORK/dest
   # elogind's own copy of linux/if.h names x25_hdlc_proto (Linux 5.10+), the build root has Linux-Headers 5.4.15:
   # add that one type (the kernel's definition) in front of the system's linux/hdlc/ioctl.h when it lacks it
   KC=$WORK/kcompat
   rm -rf $KC && mkdir -p $KC/linux/hdlc
   if ! grep -q x25_hdlc_proto /System/Index/include/linux/hdlc/ioctl.h
   then printf '%s
' '#include_next <linux/hdlc/ioctl.h>' '#ifndef GOBO_X25_HDLC_PROTO' '#define GOBO_X25_HDLC_PROTO'            'typedef struct { unsigned short dce; unsigned int modulo; unsigned int window; unsigned int t1; unsigned int t2; unsigned int n2; } x25_hdlc_proto;'            '#endif' > $KC/linux/hdlc/ioctl.h
   fi
   s2run /Data/Build/elogind-configure.log meson setup build -Dc_args=-I$KC --prefix=/usr --libdir=lib --libexecdir=lib/elogind \
      --sysconfdir=/etc --localstatedir=/Data/Variable --buildtype=release -Dmode=release \
      -Dpamlibdir=/usr/lib/security -Dpamconfdir=/etc/pam.d -Dudevrulesdir=/usr/lib/udev/rules.d \
      -Ddbuspolicydir=/usr/share/dbus-1/system.d -Ddbussystemservicedir=/usr/share/dbus-1/system-services \
      -Dcgroup-controller=elogind -Ddefault-kill-user-processes=false -Dpolkit=disabled -Dacl=disabled \
      -Dutmp=false -Dselinux=disabled -Dsmack=false -Daudit=disabled -Dxenctrl=disabled -Dpam=enabled -Ddbus=disabled \
      -Dman=disabled -Dhtml=disabled -Dtranslations=false -Dtests=false -Dinstall-tests=false -Defi=false \
      -Dhalt-path=/System/Index/sbin/halt -Dpoweroff-path=/System/Index/sbin/poweroff \
      -Dreboot-path=/System/Index/sbin/reboot -Dnologin-path=/System/Index/bin/nologin \
      -Dbashcompletiondir=no -Dzshcompletiondir=no -Dc_link_args=-fuse-ld=bfd
   grep -q 'pam' /Data/Build/elogind-configure.log || true
   s2run /Data/Build/elogind-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/elogind-install.log env DESTDIR=$WORK/dest ninja -C build install
   unset PYTHONPATH
   mkdir -p /Programs/Elogind
   mv $WORK/dest/usr $P
   rm -rf "${P:?}/lib/udev" "${P:?}/share/factory"   # no device ACLs, no power-button/lid tags (see above)
   # its settings: /etc/elogind (logind.conf, sleep.conf) -> the program's Settings, power handling off
   rm -rf /Programs/Elogind/Settings && mkdir -p /Programs/Elogind/Settings
   cp -a $WORK/dest/etc/elogind /Programs/Elogind/Settings/
   rm -rf /Programs/Elogind/Settings/elogind/*.d
   printf '%s\n' '# GoboRefined: elogind only tracks sessions (for Polkit). The power and sleep keys, the lid and the power' \
      '# button are handled by acpid -> gobo-power-button / gobo-sleep, as before elogind; nothing here acts on them.' \
      '[Login]' 'KillUserProcesses=no' 'RemoveIPC=no' 'HandlePowerKey=ignore' 'HandlePowerKeyLongPress=ignore' \
      'HandleRebootKey=ignore' 'HandleRebootKeyLongPress=ignore' 'HandleSuspendKey=ignore' 'HandleSuspendKeyLongPress=ignore' \
      'HandleHibernateKey=ignore' 'HandleHibernateKeyLongPress=ignore' 'HandleLidSwitch=ignore' 'HandleLidSwitchExternalPower=ignore' \
      'HandleLidSwitchDocked=ignore' 'PowerKeyIgnoreInhibited=no' 'SuspendKeyIgnoreInhibited=no' 'HibernateKeyIgnoreInhibited=no' \
      'LidSwitchIgnoreInhibited=no' 'IdleAction=ignore' > /Programs/Elogind/Settings/elogind/logind.conf
   printf '%s\n' '# GoboRefined: sleep goes through gobo-sleep (acpid, the power menu), never through elogind.' \
      '[Sleep]' 'AllowSuspend=no' 'AllowHibernation=no' 'AllowSuspendThenHibernate=no' 'AllowHybridSleep=no' \
      'AllowPowerOffInterrupts=no' 'BroadcastPowerOffInterrupts=no' 'AllowSuspendInterrupts=no' 'BroadcastSuspendInterrupts=no' \
      > /Programs/Elogind/Settings/elogind/sleep.conf
   rm -rf $WORK/dest
   mkdir -p $P/doc && install -m 644 LICENSE.LGPL2.1 $P/doc/ && { install -m 644 LICENSE.GPL2 $P/doc/ 2>/dev/null || true; }
   stage2_resources Elogind $V "Elogind: login and session tracking (systemd-logind without systemd); here for Polkit only" \
      "LGPL-2.1-or-later" https://github.com/elogind/elogind https://github.com/elogind/elogind/archive/refs/tags/v$V.tar.gz \
      Glibc LibCap Util-Linux Linux-PAM DBus
   echo "built in stage 2 (0.13.3); in the image" > $P/Resources/GoboRefinedStage
   mkdir -p $P/Resources/Defaults && rm -rf $P/Resources/Defaults/Settings && cp -a /Programs/Elogind/Settings $P/Resources/Defaults/Settings
   ln -sfn $V /Programs/Elogind/Current
   SymlinkProgram Elogind $V | tail -n 1
   for f in $P/lib/elogind/elogind $P/bin/loginctl $P/lib/libelogind.so.0 $P/lib/security/pam_elogind.so
   do [ -e $f ] || { echo "missing $f"; find $P -maxdepth 3 | head -n 80; exit 1; }
      ! ldd $f | grep -q 'not found' || { ldd $f; exit 1; }
   done
   [ -e /System/Index/lib/security/pam_elogind.so ] && [ -e /System/Settings/elogind/logind.conf ] || { ls -l /System/Index/lib/security/pam_elogind.so /System/Settings/elogind; exit 1; }
   pkg-config --exists libelogind || exit 1
   $P/bin/loginctl --version | head -n 1
   du -sh $P
   ;;
polkit)
   # Polkit 128: lets programs ask for administrator rights through a password window (pkexec: GParted, AnyDesk
   # ...). Sessions from Elogind (step elogind), rules in Duktape (step duktape), PAM like the login screen.
   # Administrators = the group "sys" (the group sudo uses here). Daemon user "polkit" (uid/gid 31: 017.01's own
   # "polkitd" line has no uid; build-iso.sh adds the user). pkexec and polkit-agent-helper-1 are setuid root as
   # polkit ships them: stage2_resources' chown clears the bits, build-iso.sh sets them again in the image.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=128 P=/Programs/Polkit/128
   pkg-config --exists libelogind duktape || { echo "Elogind and Duktape are not built (steps elogind, duktape)"; exit 1; }
   export LDFLAGS="-fuse-ld=bfd"
   unpack polkit-$V.tar.gz polkit-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/polkit-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib \
      --sysconfdir=/etc --localstatedir=/Data/Variable --buildtype=release \
      -Dsession_tracking=elogind -Dauthfw=pam -Dos_type=lfs -Dprivileged_group=sys -Dpolkitd_user=polkit \
      -Dpolkitd_uid=31 -Dpam_module_dir=/usr/lib/security -Dpam_prefix=/etc/pam.d \
      -Dsystemdsystemunitdir=/usr/lib/systemd/system -Dintrospection=false -Dman=false -Dgtk_doc=false \
      -Dexamples=false -Dtests=false -Dgettext=false -Dc_link_args=-fuse-ld=bfd
   grep -q 'Session tracking: *elogind' /Data/Build/polkit-configure.log || { grep -i -A1 'session' /Data/Build/polkit-configure.log; tail -n 40 /Data/Build/polkit-configure.log; exit 1; }
   s2run /Data/Build/polkit-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/polkit-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/Polkit
   mv $WORK/dest/usr $P
   rm -rf "${P:?}/lib/systemd" "${P:?}/lib/sysusers.d" "${P:?}/lib/tmpfiles.d"   # no systemd here
   rm -rf /Programs/Polkit/Settings && mkdir -p /Programs/Polkit/Settings
   cp -a $WORK/dest/etc/polkit-1 $WORK/dest/etc/pam.d /Programs/Polkit/Settings/
   mkdir -p /Programs/Polkit/Settings/polkit-1/rules.d
   chmod 750 /Programs/Polkit/Settings/polkit-1/rules.d
   rm -rf $WORK/dest
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Polkit $V "Polkit: lets programs ask for administrator rights (pkexec, password window)" "LGPL-2.0-or-later" \
      https://github.com/polkit-org/polkit https://github.com/polkit-org/polkit/archive/refs/tags/$V.tar.gz \
      Glibc GLib Expat Duktape Elogind Linux-PAM DBus
   echo "built in stage 2 (0.13.3); in the image (build-iso.sh: user polkit, setuid pkexec + helper, rules.d group)" > $P/Resources/GoboRefinedStage
   mkdir -p $P/Resources/Defaults && rm -rf $P/Resources/Defaults/Settings && cp -a /Programs/Polkit/Settings $P/Resources/Defaults/Settings
   ln -sfn $V /Programs/Polkit/Current
   SymlinkProgram Polkit $V | tail -n 1
   grep -q 'unix-group:sys' $P/share/polkit-1/rules.d/50-default.rules || { cat $P/share/polkit-1/rules.d/50-default.rules; exit 1; }
   for f in $P/bin/pkexec $P/bin/pkaction $P/lib/polkit-1/polkitd $P/lib/polkit-1/polkit-agent-helper-1 $P/lib/libpolkit-agent-1.so.0
   do [ -e $f ] || { echo "missing $f"; find $P -maxdepth 3 | head -n 80; exit 1; }
      ! ldd $f | grep -q 'not found' || { ldd $f; exit 1; }
   done
   ldd $P/lib/polkit-1/polkitd | grep -q libelogind && ldd $P/lib/polkit-1/polkitd | grep -q libduktape || { ldd $P/lib/polkit-1/polkitd; exit 1; }
   grep -q 'polkit-1/polkitd' $P/share/dbus-1/system-services/org.freedesktop.PolicyKit1.service || exit 1
   cat /Programs/Polkit/Settings/pam.d/polkit-1
   du -sh $P
   ;;
polkit-gnome)
   # polkit-gnome 0.105: Polkit's password window (authentication agent), GTK 3, started with the desktop
   # (look/gobo11/xinitrc). Smaller than LXSession (lxpolkit comes with the whole session manager).
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.105 P=/Programs/Polkit-Gnome/0.105
   pkg-config --exists polkit-agent-1 || { echo "Polkit is not built (step polkit)"; exit 1; }
   unpack polkit-gnome-$V.tar.xz polkit-gnome-$V
   rm -rf $P
   s2run /Data/Build/polkit-gnome-configure.log ./configure --prefix=$P --libexecdir=$P/lib/polkit-gnome \
      --sysconfdir=/Programs/Polkit-Gnome/Settings --disable-static --disable-introspection \
      CFLAGS="$CF" LDFLAGS="-fuse-ld=bfd"
   s2run /Data/Build/polkit-gnome-build.log make -j$(nproc)
   s2run /Data/Build/polkit-gnome-install.log make install
   rm -rf /Programs/Polkit-Gnome/Settings   # only an autostart entry for GNOME/XFCE/Unity (the desktop starts it itself)
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Polkit-Gnome $V "Polkit authentication agent (the password window programs ask for administrator rights with)" \
      "LGPL-2.0-or-later" https://gitlab.gnome.org/Archive/policykit-gnome \
      https://download.gnome.org/sources/polkit-gnome/$V/polkit-gnome-$V.tar.xz Glibc GTK+ Polkit
   echo "built in stage 2 (0.13.3); in the image; started by look/gobo11/xinitrc" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/Polkit-Gnome/Current
   SymlinkProgram Polkit-Gnome $V | tail -n 1
   A=$P/lib/polkit-gnome/polkit-gnome-authentication-agent-1
   [ -x $A ] && [ -e /System/Index/lib/polkit-gnome/polkit-gnome-authentication-agent-1 ] || { find $P; exit 1; }
   ! ldd $A | grep -q 'not found' || { ldd $A; exit 1; }
   du -sh $P
   ;;
libevdev2)
   # 0.13.8: system-wide libevdev 1.13.7 (replaces stock 1.9.0; required by system libinput 1.32.0).
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.13.7 P=/Programs/LibEvdev/1.13.7
   old=$(ls -d /Programs/LibEvdev/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libevdev-$V.tar.xz libevdev-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/libevdev2-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dtests=disabled -Dtools=disabled -Ddocumentation=disabled -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/libevdev2-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/libevdev2-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/LibEvdev
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibEvdev $V "Wrapper library for evdev input devices" "MIT" https://www.freedesktop.org/wiki/Software/libevdev/ \
      https://www.freedesktop.org/software/libevdev/libevdev-$V.tar.xz Glibc
   echo "built in stage 2 (0.13.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibEvdev/Current
   SymlinkProgram LibEvdev $V | tail -n 1
   [ -e $P/lib/libevdev.so.2 ] && [ "$(pkg-config --modversion libevdev)" = "$V" ] || { ls -la $P/lib; exit 1; }
   du -sh $P
   ;;
libinput)
   # 0.13.8: system-wide libinput 1.32.0 (for xf86-input-libinput; Cage keeps its own private copy untouched).
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.32.0 P=/Programs/LibInput/1.32.0
   old=$(ls -d /Programs/LibInput/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack libinput-$V.tar.gz libinput-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/libinput-configure.log meson setup build --prefix=/usr --libdir=lib --libexecdir=lib --buildtype=release \
      -Dlibwacom=false -Dlua-plugins=disabled -Ddebug-gui=false -Dtests=false -Dinstall-tests=false \
      -Ddocumentation=false -Dzshcompletiondir=no -Dudev-dir=/usr/lib/udev -Dmtdev=true \
      -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/libinput-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/libinput-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/LibInput
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources LibInput $V "Modern input device library for mice, touchpads, and keyboards" "MIT" \
      https://wayland.freedesktop.org/libinput/doc/latest/ \
      https://gitlab.freedesktop.org/libinput/libinput/-/archive/$V/libinput-$V.tar.gz Glibc LibEvdev Mtdev Eudev
   echo "built in stage 2 (0.13.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LibInput/Current
   SymlinkProgram LibInput $V | tail -n 1
   [ -e $P/lib/libinput.so.10 ] && [ "$(pkg-config --modversion libinput)" = "$V" ] || { ls -la $P/lib; exit 1; }
   ! ldd $P/lib/libinput.so.10 | grep -q 'not found' || { ldd $P/lib/libinput.so.10; exit 1; }
   du -sh $P
   ;;
xf86-input-libinput)
   # 0.13.8: X.Org libinput driver (replaces legacy synaptics/evdev for modern 1:1 touchpad & mouse input).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.5.0 P=/Programs/XF86-Input-LibInput/1.5.0
   old=$(ls -d /Programs/XF86-Input-LibInput/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack xf86-input-libinput-$V.tar.xz xf86-input-libinput-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/xlibinput-configure.log ./configure --prefix=/usr --libdir=/usr/lib \
      --with-sdkdir=/usr/include/xorg --with-xorg-module-dir=/usr/lib/xorg/modules \
      --with-xorg-conf-dir=/usr/share/X11/xorg.conf.d
   s2run /Data/Build/xlibinput-build.log make -j$(nproc)
   s2run /Data/Build/xlibinput-install.log make install DESTDIR=$WORK/dest
   mkdir -p /Programs/XF86-Input-LibInput
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources XF86-Input-LibInput $V "X.Org libinput input driver (mice, touchpads, keyboards)" "MIT" https://www.x.org/ \
      https://xorg.freedesktop.org/archive/individual/driver/xf86-input-libinput-$V.tar.xz Xorg-Server LibInput
   echo "built in stage 2 (0.13.8); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/XF86-Input-LibInput/Current
   SymlinkProgram XF86-Input-LibInput $V | tail -n 1
   [ -e $P/lib/xorg/modules/input/libinput_drv.so ] && [ -e $P/share/X11/xorg.conf.d/40-libinput.conf ] || { ls -la $P/lib/xorg/modules/input; exit 1; }
   ldd $P/lib/xorg/modules/input/libinput_drv.so | grep -q 'libinput\.so\.10' || { ldd $P/lib/xorg/modules/input/libinput_drv.so; exit 1; }
   du -sh $P
   ;;
wayland-protocols)
   # 0.14.01: build-time XML protocol definitions for GTK 3 Wayland backend, gtk-layer-shell, swaybg, and labwc.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.50 P=/Programs/Wayland-Protocols/1.50
   old=$(ls -d /Programs/Wayland-Protocols/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack wayland-protocols-$V.tar.xz wayland-protocols-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/wp-configure.log meson setup build --prefix=/usr --buildtype=release -Dtests=false
   s2run /Data/Build/wp-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/Wayland-Protocols
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources Wayland-Protocols $V "Wayland protocol XML specifications (build-time)" "MIT" \
      https://wayland.freedesktop.org/ https://gitlab.freedesktop.org/wayland/wayland-protocols/-/releases/$V/downloads/wayland-protocols-$V.tar.xz
   echo "built in stage 2 (0.14.01); build root only" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Wayland-Protocols/Current
   SymlinkProgram Wayland-Protocols $V | tail -n 1
   [ "$(pkg-config --modversion wayland-protocols)" = "$V" ] || { pkg-config --modversion wayland-protocols; exit 1; }
   ;;
gtk3-wayland)
   # 0.14.01: rebuild Stage-2 GTK+ 3.24.52 with BOTH X11 and Wayland backends enabled so Chrome, Firefox,
   # Settings, PCManFM, and gobo-wayland-bar run natively on Wayland while X11 stays 100% identical.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=3.24.52 P=/Programs/GTK+/3.24.52
   unpack gtk-$V.tar.bz2 gtk-$V
   rm -rf $WORK/dest
   s2run /Data/Build/gtk3-wl-configure.log meson setup build --prefix=/usr --libdir=lib --sysconfdir=/System/Settings --buildtype=release \
      -Dx11_backend=true -Dwayland_backend=true -Dbroadway_backend=false -Dintrospection=false \
      -Ddemos=false -Dexamples=false -Dtests=false -Dinstalled_tests=false -Dgtk_doc=false -Dman=false \
      -Dcolord=no -Dtracker3=false -Dcloudproviders=false -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/gtk3-wl-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gtk3-wl-install.log env DESTDIR=$WORK/dest ninja -C build install
   rm -rf $P
   mv $WORK/dest/usr $P
   rm -f $P/share/glib-2.0/schemas/gschemas.compiled
   mkdir -p $P/doc && install -m 644 COPYING $P/doc/
   stage2_resources GTK+ $V "Multi-platform toolkit for creating graphical user interfaces (GTK 3, X11 + Wayland)" "LGPL-2.0-or-later" \
      https://www.gtk.org/ https://gitlab.gnome.org/GNOME/gtk/-/archive/$V/gtk-$V.tar.bz2 Glibc GLib ATK GDK-Pixbuf Pango Cairo LibEpoxy Wayland
   printf 'export GTK_PATH=$goboLibraries/gtk-3.0\n' > $P/Resources/Environment
   echo "built in stage 2 (0.14.01, X11 + Wayland); in the image" > $P/Resources/GoboRefinedStage
   ln -sfn $V /Programs/GTK+/Current
   SymlinkProgram GTK+ $V | tail -n 1
   ldd $P/lib/libgdk-3.so.0 | grep -q 'libX11\.so\.6' && ldd $P/lib/libgdk-3.so.0 | grep -q 'libwayland-client\.so\.0' || { ldd $P/lib/libgdk-3.so.0; exit 1; }
   ! ldd $P/lib/libgdk-3.so.0 | grep -q 'not found' || { ldd $P/lib/libgdk-3.so.0; exit 1; }
   ;;
gtk-layer-shell)
   # 0.14.01: Wayland Layer Shell library for GTK 3 (powers gobo-wayland-bar).
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.10.1 P=/Programs/GTK-Layer-Shell/0.10.1
   old=$(ls -d /Programs/GTK-Layer-Shell/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack gtk-layer-shell-$V.tar.gz gtk-layer-shell-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/gls-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dexamples=false -Ddocs=false -Dtests=false -Dintrospection=false -Dvapi=false -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/gls-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/gls-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/GTK-Layer-Shell
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 LICENSE_MIT.txt $P/doc/ 2>/dev/null || true
   stage2_resources GTK-Layer-Shell $V "Wayland wlr-layer-shell library for GTK 3 panels" "LGPL-3.0-or-later" \
      https://github.com/wmww/gtk-layer-shell https://github.com/wmww/gtk-layer-shell/archive/refs/tags/v$V.tar.gz GTK+ Wayland
   echo "built in stage 2 (0.14.01); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/GTK-Layer-Shell/Current
   SymlinkProgram GTK-Layer-Shell $V | tail -n 1
   [ -e $P/lib/libgtk-layer-shell.so.0 ] && pkg-config --exists gtk-layer-shell-0 || { ls -la $P/lib; exit 1; }
   ! ldd $P/lib/libgtk-layer-shell.so.0 | grep -q 'not found' || { ldd $P/lib/libgtk-layer-shell.so.0; exit 1; }
   ;;
swaybg)
   # 0.14.01: lightweight Wayland wallpaper daemon for the optional Wayland Preview session.
   . $SPIN/stage2-lib.sh
   stage2_check
   export LDFLAGS="-fuse-ld=bfd"
   export PKG_CONFIG_PATH="/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=1.2.2 P=/Programs/Swaybg/1.2.2
   old=$(ls -d /Programs/Swaybg/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   unpack swaybg-$V.tar.gz swaybg-$V
   rm -rf $P $WORK/dest
   s2run /Data/Build/swaybg-configure.log meson setup build --prefix=/usr --libdir=lib --buildtype=release \
      -Dgdk-pixbuf=enabled -Dman-pages=disabled -Dc_link_args=-fuse-ld=bfd
   s2run /Data/Build/swaybg-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/swaybg-install.log env DESTDIR=$WORK/dest ninja -C build install
   mkdir -p /Programs/Swaybg
   mv $WORK/dest/usr $P
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources Swaybg $V "Wallpaper tool for Wayland compositors" "MIT" \
      https://github.com/swaywm/swaybg https://github.com/swaywm/swaybg/archive/refs/tags/v$V.tar.gz Wayland Cairo GDK-Pixbuf
   echo "built in stage 2 (0.14.01); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/Swaybg/Current
   SymlinkProgram Swaybg $V | tail -n 1
   [ -x $P/bin/swaybg ] && ! ldd $P/bin/swaybg | grep -q 'not found' || { ldd $P/bin/swaybg; exit 1; }
   ;;
labwc)
   # 0.14.01: lightweight wlroots-0.20 stacking Wayland compositor for the optional Wayland Preview session.
   # Keeps private copies of wlroots-0.20, libxkbcommon 1.13.2, libdisplay-info 0.3.0, and libseat in
   # $P/lib/private ($ORIGIN rpath) so X11/Awesome keeps stock libxkbcommon 0.10.0 untouched.
   . $SPIN/stage2-lib.sh
   stage2_check
   s2run() { local log=$1; shift; "$@" > "$log" 2>&1 || { grep -m 10 -B 2 -A 4 -E 'error|Error|ERROR' "$log" | head -n 60; tail -n 30 "$log"; exit 1; }; }
   V=0.20.0 P=/Programs/LabWC/0.20.0 L=$P/lib/private T=$WORK/tools
   old=$(ls -d /Programs/LabWC/[0-9]*/ 2> /dev/null | grep -v "/$V/" || true)
   rm -rf $P $T && mkdir -p $P/bin $L $T
   # Build-time tools: bison 3.8.2 (for libxkbcommon 1.13) and hwdata 0.413 (for libdisplay-info)
   unpack bison-3.8.2.tar.xz bison-3.8.2
   s2run /Data/Build/labwc-bison-configure.log ./configure --prefix=$T --disable-nls LDFLAGS="-fuse-ld=bfd"
   s2run /Data/Build/labwc-bison-build.log make -j$(nproc)
   s2run /Data/Build/labwc-bison-install.log make install
   export PATH="$T/bin:$PATH"
   unpack hwdata-0.413.tar.gz hwdata-0.413
   s2run /Data/Build/labwc-hwdata-configure.log ./configure --prefix=$T --datadir=$T/share
   s2run /Data/Build/labwc-hwdata-install.log make install
   export PKG_CONFIG_PATH="$L/pkgconfig:$T/share/pkgconfig:/System/Index/lib/pkgconfig:/System/Index/share/pkgconfig"
   mpriv() {
      local name=$1; shift
      s2run /Data/Build/labwc-$name-configure.log meson setup build --prefix=$P --libdir=lib/private \
         --includedir=$T/include --buildtype=release -Dc_link_args="-fuse-ld=bfd -Wl,-rpath,\$ORIGIN -L$L" "$@"
      s2run /Data/Build/labwc-$name-build.log ninja -C build -j$(nproc)
      s2run /Data/Build/labwc-$name-install.log ninja -C build install
   }
   # Private seatd/libseat, libxkbcommon, libdisplay-info, wlroots-0.20
   unpack seatd-0.9.3.tar.gz seatd-0.9.3
   mpriv libseat -Dlibseat-seatd=enabled -Dlibseat-builtin=enabled -Dlibseat-logind=disabled -Dserver=disabled -Dexamples=disabled -Dman-pages=disabled
   XKBROOT=$(pkg-config --variable=xkb_base xkeyboard-config)
   XLOCALE=/System/Index/share/X11/locale
   unpack libxkbcommon-1.13.2.tar.gz libxkbcommon-xkbcommon-1.13.2
   mpriv xkbcommon -Denable-x11=false -Denable-xkbregistry=false -Denable-tools=false -Denable-docs=false \
      -Denable-wayland=false -Denable-bash-completion=false -Dxkb-config-root=$XKBROOT -Dx-locale-root=$XLOCALE
   unpack libdisplay-info-0.3.0.tar.xz libdisplay-info-0.3.0
   mpriv libdisplay-info
   unpack wlroots-0.20.2.tar.gz wlroots-0.20.2
   mpriv wlroots -Dxwayland=disabled -Dxcb-errors=disabled -Dexamples=false -Drenderers=gles2 \
      -Dbackends=drm,libinput -Dallocators=gbm -Dsession=enabled -Dcolor-management=disabled -Dlibliftoff=disabled
   # Now build labwc itself (rpath $ORIGIN/../lib/private)
   unpack labwc-$V.tar.gz labwc-$V
   s2run /Data/Build/labwc-configure.log meson setup build --prefix=$P --libdir=lib --buildtype=release \
      -Dman-pages=disabled -Dxwayland=disabled -Dsvg=disabled -Dicon=disabled -Dlabnag=disabled \
      -Dnls=disabled -Dsystemd-session=disabled \
      -Dc_args="-I$T/include" -Dc_link_args="-fuse-ld=bfd -Wl,-rpath,\$ORIGIN/../lib/private -L$L"
   s2run /Data/Build/labwc-build.log ninja -C build -j$(nproc)
   s2run /Data/Build/labwc-install.log ninja -C build install
   # Build gobo-wayland-bar (GTK 3 + gtk-layer-shell bottom taskbar for Wayland Preview)
   s2run /Data/Build/gobo-wayland-bar.log gcc -O2 -Wall -o $P/bin/gobo-wayland-bar $SPIN/wayland/gobo-wayland-bar.c \
      $(pkg-config --cflags --libs gtk+-3.0 gtk-layer-shell-0) -Wl,-fuse-ld=bfd
   rm -rf $L/pkgconfig $T
   mkdir -p $P/doc && install -m 644 LICENSE $P/doc/
   stage2_resources LabWC $V "Lightweight wlroots stacking Wayland window manager (Wayland Preview)" "GPL-2.0-only" \
      https://labwc.github.io/ https://github.com/labwc/labwc/archive/refs/tags/$V.tar.gz Glibc Wayland LibInput Cairo Pango LibXML2 GLib Mesa GTK+ GTK-Layer-Shell
   echo "built in stage 2 (0.14.01); in the image" > $P/Resources/GoboRefinedStage
   for d in $old; do stage2_unlink $d; done
   ln -sfn $V /Programs/LabWC/Current
   SymlinkProgram LabWC $V | tail -n 1
   [ -x $P/bin/labwc ] && [ -x $P/bin/gobo-wayland-bar ] && ! ldd $P/bin/labwc | grep -q 'not found' && ! ldd $P/bin/gobo-wayland-bar | grep -q 'not found' || { ldd $P/bin/labwc $P/bin/gobo-wayland-bar; exit 1; }
   du -sh $P
   ;;
*) echo "unknown step: $1"; exit 1 ;;
esac
echo "STEP-DONE $1"
