#!/usr/bin/env bash
# Release Gate Layer C: capture 4 standardized desktop screenshots for visual inspection & diff scoring.
#   vm/desktop-screenshots.sh <out_dir>
# Captures:
#   01-desktop-taskbar.png  (clean desktop + bottom taskbar)
#   02-start-menu.png       (start menu open showing category & pinned icons)
#   03-pcmanfm.png          (PCManFM open on /Users/lab at deterministic geometry)
#   04-settings.png         (Settings app open at deterministic geometry)
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT="${1:-}"
[ -n "$OUT" ] || { echo "usage: vm/desktop-screenshots.sh <out_dir>" >&2; exit 1; }
mkdir -p "$OUT"
OUT_WIN="$(cygpath -w "$OUT")"
VB="${VBOXMANAGE:-/c/Program Files/Oracle/VirtualBox/VBoxManage.exe}"
VM="${VM:-GoboLinux-017.01}"
S() { "$here/ssh.sh" "$1" < /dev/null; }
L() { "$here/lua.sh" "$1" < /dev/null; }
shot() { "$VB" controlvm "$VM" screenshotpng "${OUT_WIN}\\$1" >/dev/null; }
esc_key() { "$VB" controlvm "$VM" keyboardputscancode 01 81 >/dev/null; }

# Load input-test.lua helpers for deterministic Start button click & cleanup (no < /dev/null override!)
"$here/ssh.sh" 'cat > /tmp/input-test.lua && chmod 644 /tmp/input-test.lua' < "$here/input-test.lua"
L 'return dofile("/tmp/input-test.lua")' >/dev/null
L 'for _, c in ipairs(client.get()) do c:kill() end return 1' >/dev/null || true
L 'local ok, n = pcall(require, "naughty"); if ok and n.destroy_all_notifications then n.destroy_all_notifications() end return 1' >/dev/null || true
esc_key; sleep 1.5

# 1. Clean desktop + bottom taskbar
shot "01-desktop-taskbar.png"

# 2. Start menu open (categories + pinned/frequent apps)
L 'return T.click_pos("start")' >/dev/null || true
sleep 2
shot "02-start-menu.png"
esc_key; sleep 1

# Helper: launch GUI app as lab, place at fixed geometry, screenshot, close cleanly
# IMPORTANT: never put single quotes inside L "..." because vm/lua.sh wraps $1 in single quotes!
capture_app() {
   local png="$1" cmd="$2" pat="$3" x="$4" y="$5" w="$6" h="$7"
   S "
pid=\$(pgrep -u lab -x awesome | head -n 1)
disp=\$(tr '\0' '\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p')
dbus=\$(tr '\0' '\n' < /proc/\$pid/environ | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')
su lab -c \"DISPLAY=\$disp DBUS_SESSION_BUS_ADDRESS='\$dbus' nohup $cmd >/dev/null 2>&1 &\"
" >/dev/null
   for _ in $(seq 1 10); do
      if L "for _,c in ipairs(client.get()) do local s=((c.class or \"\")..\" \"..(c.name or \"\")):lower(); if s:match(\"$pat\") then c.floating=true; c:geometry({x=$x,y=$y,width=$w,height=$h}); client.focus=c; c:raise(); return \"FOUND\" end end return \"\"" | grep -q FOUND; then
         break
      fi
      sleep 1
   done
   sleep 2
   shot "$png"
   L "for _,c in ipairs(client.get()) do local s=((c.class or \"\")..\" \"..(c.name or \"\")):lower(); if s:match(\"$pat\") then c:kill() end end return 1" >/dev/null || true
   sleep 1.5
}

# 3. File manager (PCManFM on /Users/lab)
capture_app "03-pcmanfm.png" "pcmanfm /Users/lab" "pcmanfm" 60 30 900 600

# 4. Settings app
capture_app "04-settings.png" "gobo-settings" "settings" 50 25 920 620

echo "CAPTURED 4 screenshots in $OUT"
