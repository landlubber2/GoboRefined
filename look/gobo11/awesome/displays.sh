#!/bin/sh
# Extend the desktop across all connected displays, left to right, each at its
# preferred resolution. Runs at login; also in the menu as "Detect Displays" (--auto).
# At login, a layout saved with the "Displays..." window (LxRandr writes it to
# ~/.config/autostart/lxrandr-autostart.desktop) is used instead, if there is one.
saved="${XDG_CONFIG_HOME:-$HOME/.config}/autostart/lxrandr-autostart.desktop"
# 0.13.1: the monitor mode chosen in the Desktops window (Win+Shift+Tab): "copy", "extension" or
# "eco NAME" (only monitor NAME on). --hotplug keeps to it.
modefile="${XDG_CONFIG_HOME:-$HOME/.config}/goborefined/monitor-mode"
GEO='[0-9]+x[0-9]+[+]-?[0-9]+[+]-?[0-9]+'
connected() { echo "$1" | awk '$2 == "connected" { print $1 }'; }
lit() { echo "$1" | awk -v g="^$GEO\$" '$2 == "connected" { for (i = 3; i <= NF; i++) if ($i ~ g) { print $1; break } }'; }
unlit() { echo "$1" | awk -v g="^$GEO\$" '$2 == "connected" { l = 0; for (i = 3; i <= NF; i++) if ($i ~ g) l = 1; if (!l) print $1 }'; }
has() { echo "$1" | grep -qx -- "$2"; }
# modes_of QUERY NAME: the resolutions (WxH) monitor NAME offers
modes_of() { echo "$1" | awk -v n="$2" '/^[^ ]/ { cur = $1; next } cur == n && $1 ~ /^[0-9]+x[0-9]+$/ { print $1 }'; }

# 0.13.1: --mode copy|extension|eco NAME (the Desktops window's Modes): set the monitors and remember the mode.
#   copy       every monitor shows the same picture: the largest resolution all of them offer, at 0,0
#   extension  each monitor its own picture, left to right from the primary one, each at its preferred resolution
#   eco NAME   only NAME is on (preferred resolution, primary); the others are off
if [ "$1" = "--mode" ]
then
   q=$(xrandr --query) || exit 1
   all=$(connected "$q")
   base=$(echo "$q" | awk -v g="^$GEO\$" '$2 == "connected" && $3 == "primary" && $4 ~ g { print $1; exit }')
   [ -n "$base" ] || base=$(lit "$q" | head -n 1)
   [ -n "$base" ] || base=$(echo "$all" | head -n 1)
   [ -n "$base" ] || exit 1
   case "$2" in
      copy)
         best= ba=0
         for m in $(modes_of "$q" "$base")
         do
            ok=1
            for o in $all; do [ "$o" = "$base" ] || modes_of "$q" "$o" | grep -qx "$m" || ok=; done
            w=${m%x*} h=${m#*x}
            [ -n "$ok" ] && [ $((w * h)) -gt "$ba" ] && { best=$m; ba=$((w * h)); }
         done
         if [ -n "$best" ]; then set -- --output "$base" --mode "$best" --pos 0x0 --primary
         else set -- --output "$base" --auto --pos 0x0 --primary
         fi
         for o in $all
         do
            [ "$o" = "$base" ] && continue
            if [ -n "$best" ]; then set -- "$@" --output "$o" --mode "$best" --same-as "$base"
            else set -- "$@" --output "$o" --auto --same-as "$base"
            fi
         done
         mode=copy ;;
      extension)
         set -- --output "$base" --auto --pos 0x0 --primary
         prev=$base
         for o in $all
         do
            [ "$o" = "$base" ] && continue
            set -- "$@" --output "$o" --auto --right-of "$prev"
            prev=$o
         done
         mode=extension ;;
      eco)
         has "$all" "$3" || { echo "displays.sh: monitor '$3' is not connected" >&2; exit 2; }
         on=$3
         set -- --output "$on" --auto --pos 0x0 --primary
         for o in $all; do [ "$o" = "$on" ] || set -- "$@" --output "$o" --off; done
         mode="eco $on" ;;
      *) echo "usage: displays.sh --mode copy|extension|eco NAME" >&2; exit 2 ;;
   esac
   xrandr "$@" || exit 1
   mkdir -p "$(dirname "$modefile")" && echo "$mode" > "$modefile"
   exit 0
fi

# 0.13.1: --hotplug (Awesome runs it when a monitor is plugged in or out): only what changed.
# A monitor that is gone but still holds an area is turned off. A connected monitor without a picture:
#   extension (and no mode chosen): turned on at its preferred resolution, right of the monitors that are on
#   copy: turned on showing the same picture
#   eco NAME: stays off (the user switched it off), unless it is NAME coming back (then NAME is on again
#   and the others off)
# Monitors that are on stay as they are (a layout made with "Displays..." is kept). Safety: if no monitor
# would be on (the one on was unplugged), the first connected one is turned on.
if [ "$1" = "--hotplug" ]
then
   q=$(xrandr --query) || exit 1
   mode=$(head -n 1 "$modefile" 2> /dev/null)
   gone=$(echo "$q" | awk -v g="^$GEO\$" '$2 == "disconnected" { for (i = 3; i <= NF; i++) if ($i ~ g) { print $1; break } }')
   for out in $gone
   do xrandr --output "$out" --off
   done
   on=$(lit "$q") new=$(unlit "$q")
   case "$mode" in
      "eco "*)
         keep=${mode#eco }
         if has "$new" "$keep"
         then
            set -- --output "$keep" --auto --primary
            for o in $on; do set -- "$@" --output "$o" --off; done
            xrandr "$@"; exit 0
         fi
         if [ -z "$on" ]
         then first=$(echo "$new" | head -n 1); [ -n "$first" ] && xrandr --output "$first" --auto --primary
         fi
         exit 0 ;;
      copy)
         base=$(echo "$on" | head -n 1)
         for out in $new
         do
            if [ -n "$base" ]; then xrandr --output "$out" --auto --same-as "$base"
            else xrandr --output "$out" --auto --primary; base=$out
            fi
         done
         exit 0 ;;
   esac
   for out in $new
   do
      # the monitor that is on and reaches furthest right
      right=$(xrandr --query | awk -v g="^$GEO\$" '$2 == "connected" { for (i = 3; i <= NF; i++) if ($i ~ g) { split($i, a, /[x+]/); if (n == "" || a[1] + a[3] > m) { m = a[1] + a[3]; n = $1 } } } END { print n }')
      if [ -n "$right" ]
      then xrandr --output "$out" --auto --right-of "$right"
      else xrandr --output "$out" --auto --primary
      fi
   done
   # no primary monitor left (it was the one unplugged): the first that is on
   if ! xrandr --query | awk -v g="^$GEO\$" '$2 == "connected" && $3 == "primary" && $4 ~ g { f = 1 } END { exit !f }'
   then
      first=$(xrandr --query | awk -v g="^$GEO\$" '$2 == "connected" { for (i = 3; i <= NF; i++) if ($i ~ g) { print $1; exit } }')
      [ -n "$first" ] && xrandr --output "$first" --primary
   fi
   exit 0
fi
if [ "$1" != "--auto" ] && [ -f "$saved" ]
then
   cmd=$(sed -n 's/^Exec=//p' "$saved" | head -n 1)
   if [ -n "$cmd" ] && eval "$cmd"
   then exit 0
   fi
fi
prev=""
for out in $(xrandr --query | awk '$2 == "connected" { print $1 }')
do
   if [ -z "$prev" ]
   then xrandr --output "$out" --auto --primary
   else xrandr --output "$out" --auto --right-of "$prev"
   fi
   prev="$out"
done
for out in $(xrandr --query | awk '$2 == "disconnected" { print $1 }')
do xrandr --output "$out" --off
done
