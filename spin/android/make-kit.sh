#!/bin/bash
# spin/android/make-kit.sh <Programs folder> <out.tgz>
#        spin/android/make-kit.sh --from-kit <old kit-2.tgz> <out.tgz> [<Programs folder>]
#              (new scripts, same programs; with <Programs folder>: its Cage replaces the old kit's Cage, LXC and
#              Waydroid stay as they were: kit 2.1 = kit 2's LXC and Waydroid + the one-monitor Cage;
#              kit 3 = kit 2.1's programs + the stage-3 scripts: --from-kit android-kit-stage2.1.tgz out.tgz)
# Makes the owner's Android test kit, stage 2 (one folder "android-kit", unpacked as /Data/Lab/android-kit)
# from the programs the stage-2 steps built (spin/build-programs.sh: seatd, cage, lxc, waydroid; the
# <Programs folder> holds Cage/0.3.1 Seatd/0.9.3 LXC/7.0.0 Waydroid/1.6.3) and the scripts in this folder.
# Run as root on a Linux system (the files in the archive belong to root). The Android image is NOT in
# the kit (the kit downloads it at its first start, or takes it from a folder: kit start --images DIR).
#
# The kit's copy of Waydroid is pointed at the kit's folder (Waydroid itself has these paths fixed):
#   /var/lib/waydroid       -> /Data/Lab/android-kit/var/waydroid   (work folder: config, rootfs, LXC config)
#   preinstalled images     -> /Data/Lab/android-kit/images         (only there; nothing downloaded by Waydroid)
#   /var/lib/misc (leases)  -> /Data/Lab/android-kit/var/misc
#   /run/waydroid-lxc       -> /run/gobo-android/waydroid-lxc       (the helper clears it: /run is on disk)
#   lxc.rootfs.mount        =  /Data/Lab/android-kit/var/rootfs-mount (LXC needs an empty folder for it)
set -eu
usage() { echo "usage: make-kit.sh <Programs folder> <out.tgz> | make-kit.sh --from-kit <old kit.tgz> <out.tgz> | make-kit.sh --system <Programs folder> <folder>" >&2; exit 2; }
HERE=$(cd "$(dirname "$0")" && pwd)
SPIN=$(dirname "$HERE")
KP=/Data/Lab/android-kit
# 0.13.1 stage 4b: --system <Programs folder> <folder> makes the same tree as the system copy (build-iso.sh puts it
# in /Programs/GoboSpin/<v>/share/gobo-android): Android's data and images on the data partition
# (/Data/Variable/lib/waydroid: they survive A/B updates and rollbacks), no kit-only files
SYSTEM=
if [ "${1:-}" = --system ]; then [ $# -eq 3 ] || usage; SYSTEM=$3; shift; set -- "$1" /dev/null
   case "$SYSTEM" in /*/share/gobo-android) ;; *) echo "--system: the folder must end in /share/gobo-android" >&2; exit 2 ;; esac
fi
if [ -n "$SYSTEM" ]; then KVAR=/Data/Variable/lib/waydroid/var KIMG=/Data/Variable/lib/waydroid/images
else KVAR=$KP/var KIMG=$KP/images
fi
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
k=$t/android-kit
# copy_cage <Programs folder>: Cage (with its private libraries and seatd), as in kit 1
copy_cage() {
   local C=$1/Cage/0.3.1 S=$1/Seatd/0.9.3
   [ -x "$C/bin/cage" ] && [ -x "$S/bin/seatd" ] || { echo "$1 does not hold Cage and Seatd" >&2; exit 1; }
   rm -rf "$k/cage"
   mkdir -p "$k/bin" "$k/cage/bin" "$k/cage/lib/private" "$k/cage/share" "$k/cage/doc"
   cp -a "$C/bin/cage" "$C/bin/gobo-cage-hello" "$S/bin/seatd" "$k/cage/bin/"
   cp -a "$C/libexec" "$k/cage/"
   cp -a "$C"/lib/private/*.so* "$S"/lib/libseat.so* "$k/cage/lib/private/"
   cp -a "$C/share/libinput" "$k/cage/share/"
   cp -a "$C"/doc/* "$k/cage/doc/"
   cp "$S/doc/LICENSE" "$k/cage/doc/LICENSE.seatd"
   find "$k/cage" -type f \( -perm -u+x -o -name '*.so*' \) -exec strip --strip-unneeded {} + 2> /dev/null || true
}
if [ "${1:-}" = --from-kit ]
then
   [ $# -eq 3 ] || [ $# -eq 4 ] || usage
   OUT=$3
   mkdir -p "$t/old" && tar xzf "$2" -C "$t/old"
   [ -x "$t/old/android-kit/waydroid/lib/waydroid/waydroid.py" ] || { echo "not a stage-2 kit: $2" >&2; exit 1; }
   mkdir -p "$k/bin"
   for d in cage lxc waydroid; do mv "$t/old/android-kit/$d" "$k/$d"; done
   [ $# -eq 4 ] && copy_cage "$4"
else
   [ $# -eq 2 ] || usage
   PR=$1 OUT=$2
   X=$PR/LXC/7.0.0 W=$PR/Waydroid/1.6.3
   [ -x "$X/bin/lxc-start" ] && [ -f "$W/lib/waydroid/waydroid.py" ] ||
      { echo "$PR does not hold Cage, Seatd, LXC and Waydroid" >&2; exit 1; }
   copy_cage "$PR"
   # LXC: the tools Waydroid runs, the library, its helpers
   mkdir -p "$k/lxc/bin" "$k/lxc/lib" "$k/lxc/doc"
   for b in lxc-start lxc-stop lxc-info lxc-attach lxc-freeze lxc-unfreeze lxc-wait lxc-ls lxc-checkconfig
   do cp -a "$X/bin/$b" "$k/lxc/bin/"
   done
   cp -a "$X"/lib/liblxc.so* "$k/lxc/lib/"
   cp -a "$X/libexec" "$k/lxc/"
   cp -a "$X"/doc/* "$k/lxc/doc/"
   # Waydroid with its Python modules and gbinder
   mkdir -p "$k/waydroid/lib"
   cp -a "$W/lib/waydroid" "$W/lib/python" "$W/lib/private" "$k/waydroid/lib/"
   cp -a "$W/doc" "$k/waydroid/"
   find "$k/cage" "$k/lxc" "$k/waydroid/lib/private" "$k/waydroid/lib/python" -type f \( -perm -u+x -o -name '*.so*' \) \
      -exec strip --strip-unneeded {} + 2> /dev/null || true
fi
# Waydroid's fixed paths -> the kit's folder (see the top of this file)
wd=$k/waydroid/lib/waydroid
find "$k/waydroid" -name __pycache__ -prune -exec rm -rf {} +
sed -i -e "s|\"work\": \"/var/lib/waydroid\"|\"work\": \"$KVAR/waydroid\"|" \
       -e "s|\"/etc/waydroid-extra/images\",|\"$KIMG\",|" -e "/\"\/usr\/share\/waydroid-extra\/images\",/d" \
       -e "s|\"/usr/share/waydroid-extra/channels.cfg\"|\"$KP/etc/waydroid-channels.cfg\"|" "$wd/tools/config/__init__.py"
sed -i "s|/var/lib/waydroid|$KVAR/waydroid|g" "$wd"/data/configs/config_* "$wd/data/scripts/waydroid-net.sh"
grep -q "^lxc.rootfs.mount" "$wd/data/configs/config_base" ||
   sed -i "s|^lxc.rootfs.path = .*|&\nlxc.rootfs.mount = $KVAR/rootfs-mount|" "$wd/data/configs/config_base"
# kit 2.1: Waydroid's "lxc.hook.post-stop = /dev/null" makes LXC run /dev/null as a script at every stop
# ("Script exited with status 126", "Failed to run lxc.hook.post-stop"): /dev/null is not a program. The line
# only meant "no hook"; without it LXC runs no hook at all.
sed -i '/^lxc.hook.post-stop = \/dev\/null$/d' "$wd/data/configs/config_base"
! grep -q '^lxc.hook.post-stop' "$wd/data/configs/config_base" || { echo "config_base still has a post-stop hook" >&2; exit 1; }
# LXC's own warnings and errors go to /run/gobo-android/lxc.log ("kit log" shows them)
grep -q "^lxc.log.file" "$wd/data/configs/config_base" ||
   printf '\n# GoboRefined test kit: LXC warnings and errors\nlxc.log.file = /run/gobo-android/lxc.log\nlxc.log.level = WARN\n' >> "$wd/data/configs/config_base"
sed -i -e "s|^varrun=\"/run/waydroid-lxc\"|varrun=\"/run/gobo-android/waydroid-lxc\"|" \
       -e "s|^varlib=\"/var/lib\"|varlib=\"$KVAR\"|" "$wd/data/scripts/waydroid-net.sh"
sed -i "s|/var/lib/misc/dnsmasq.waydroid0.leases|$KVAR/misc/dnsmasq.waydroid0.leases|" "$wd/tools/helpers/net.py"
# every fixed path changed?
grep -q "\"work\": \"$KVAR/waydroid\"" "$wd/tools/config/__init__.py" && grep -q "\"$KIMG\"" "$wd/tools/config/__init__.py" &&
   grep -q "^lxc.rootfs.mount = $KVAR/rootfs-mount" "$wd/data/configs/config_base" &&
   grep -q "^varrun=\"/run/gobo-android/waydroid-lxc\"" "$wd/data/scripts/waydroid-net.sh" &&
   grep -q "^varlib=\"$KVAR\"" "$wd/data/scripts/waydroid-net.sh" || { echo "Waydroid's paths were not all changed" >&2; exit 1; }
! grep -rn '/var/lib/waydroid\|/var/lib/misc\|waydroid-extra/images' "$wd/tools" "$wd/data" | grep -v -e bugreport -e arguments.py ||
   { echo "Waydroid still has a fixed /var/lib path" >&2; exit 1; }
# the kit's D-Bus system bus (only Waydroid's container service lives on it; policy as Waydroid's own)
mkdir -p "$k/etc"
cat > "$k/etc/dbus-android.conf" << 'BUSCONF'
<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN"
 "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<!-- GoboRefined Android test kit: a D-Bus system bus of its own for Waydroid's container service
     (id.waydro.Container), so the system's D-Bus configuration is not changed. Started and stopped by
     bin/gobo-android-helper; the policy is Waydroid's (dbus/id.waydro.Container.conf). -->
<busconfig>
  <type>system</type>
  <user>messagebus</user>
  <listen>unix:path=/run/gobo-android/system_bus_socket</listen>
  <auth>EXTERNAL</auth>
  <policy context="default">
    <allow user="*"/>
    <deny own="*"/>
    <deny send_type="method_call"/>
    <allow send_type="signal"/>
    <allow send_requested_reply="true" send_type="method_return"/>
    <allow send_requested_reply="true" send_type="error"/>
    <allow receive_type="signal"/>
    <allow receive_type="method_call"/>
    <allow receive_requested_reply="true" receive_type="method_return"/>
    <allow receive_requested_reply="true" receive_type="error"/>
    <allow send_destination="org.freedesktop.DBus"/>
    <allow send_destination="id.waydro.Container"/>
    <allow receive_sender="id.waydro.Container"/>
  </policy>
  <policy user="root">
    <allow own="id.waydro.Container"/>
  </policy>
</busconfig>
BUSCONF
# the firewall (the kit's copy of gobo-firewall: same file as the system's, plus "android on|off")
install -m 755 "$SPIN/ab/gobo-firewall" "$k/bin/gobo-firewall"
for f in gobo-android-gpu gobo-cage-helper gobo-cage-run gobo-cage-test seatd-task gobo-android-helper gobo-android \
         gobo-android-ui gobo-android-images gobo-android-report gobo-android-fdroid gobo-apk-verify gobo-android-camera gobo-android-keep \
         gobo-android-keys gobo-android-note gobo-android-share gobo-apk-info
do install -m 755 "$HERE/$f" "$k/bin/$f"
done
if [ -n "$SYSTEM" ]
then
   echo "GoboRefined Android (system copy, 0.13.1), made $(date -u '+%F')" > "$k/VERSION"
   printf '%s\n' "# GoboRefined 0.13.1: where Android's data and images live (read by the scripts in bin/)" \
      "VAR=$KVAR" "IMAGES=$KIMG" > "$k/etc/layout"
   install -m 755 "$HERE/kit" "$k/kit"   # the lab's and the report's way in (root only; not on PATH)
   chown -R 0:0 "$k"
   chmod -R go-w "$k"
   ( cd "$k" && find . -type f ! -name SHA256SUMS | LC_ALL=C sort | xargs sha256sum > SHA256SUMS )
   rm -rf "${SYSTEM:?}"
   mkdir -p "$(dirname "$SYSTEM")"
   cp -a "$k" "$SYSTEM"
   echo "system copy: $SYSTEM ($(du -sh "$SYSTEM" | cut -f1)), $(wc -l < "$k/SHA256SUMS") files"
   exit 0
fi
echo "GoboRefined Android test kit 3 (0.13.1 stage 3: F-Droid, apps, camera), made $(date -u '+%F')" > "$k/VERSION"
install -m 755 "$HERE/kit" "$k/kit"
install -m 644 "$HERE/kit-README.txt" "$k/README.txt"
mkdir -p "$k/var/rootfs-mount" "$k/var/misc" "$k/images"
chown -R 0:0 "$k"
chmod -R go-w "$k"
chmod 755 "$k/var" "$k/images"
( cd "$k" && find . -type f ! -name SHA256SUMS | LC_ALL=C sort | xargs sha256sum > SHA256SUMS )
tar --owner=0 --group=0 --numeric-owner -C "$t" -czf "$OUT" android-kit
echo "kit: $OUT ($(du -h "$OUT" | cut -f1)), $(wc -l < "$k/SHA256SUMS") files"
