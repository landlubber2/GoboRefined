#!/bin/bash
# vm/android-fixtures/make-fixture.sh <spec.gpu> <empty folder>: builds a fake /sys/class/drm + /dev/dri
# tree from a .gpu spec (lines "gpu ...", "bypath ...", "expect ..."; see thinkpad.gpu) for
# GOBO_ANDROID_SYSROOT=<folder> gobo-android-gpu. Prints the spec's "expect" line.
set -eu
spec=$1 root=$2
[ -f "$spec" ] && [ -d "$root" ] && [ -z "$(ls -A "$root")" ] || { echo "usage: make-fixture.sh <spec> <empty folder>" >&2; exit 2; }
mkdir -p "$root/sys/class/drm" "$root/sys/bus/pci/drivers" "$root/dev/dri/by-path"
while read -r kind a b c d e f
do
   case "$kind" in
   gpu)   # pci driver card render boot_vga connectors
      dev=$root/sys/devices/pci0000:00/$a
      mkdir -p "$dev/drm/$c" "$dev/drm/$d" "$root/sys/bus/pci/drivers/$b"
      ln -s ../../../bus/pci/drivers/$b "$dev/driver"
      ln -s ../../../bus/pci "$dev/subsystem"
      [ "$e" = - ] || echo "$e" > "$dev/boot_vga"
      ln -s ../../../$a "$dev/drm/$c/device"
      ln -s ../../../$a "$dev/drm/$d/device"
      ln -s ../../devices/pci0000:00/$a/drm/$c "$root/sys/class/drm/$c"
      ln -s ../../devices/pci0000:00/$a/drm/$d "$root/sys/class/drm/$d"
      if [ "$f" != - ]
      then
         for con in ${f//,/ }
         do
            mkdir -p "$dev/drm/$c/$c-${con%%:*}"
            echo "${con#*:}" > "$dev/drm/$c/$c-${con%%:*}/status"
            ln -s ../../devices/pci0000:00/$a/drm/$c/$c-${con%%:*} "$root/sys/class/drm/$c-${con%%:*}"
         done
      fi
      : > "$root/dev/dri/$c"; : > "$root/dev/dri/$d" ;;
   bypath) ln -s ../$b "$root/dev/dri/by-path/$a" ;;
   expect) echo "$a $b $c $d $e $f" ;;
   ''|\#*) ;;
   *) echo "make-fixture.sh: bad line: $kind" >&2; exit 2 ;;
   esac
done < "$spec"
