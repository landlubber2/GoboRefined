#!/usr/bin/env bash
# Release Gate Layer B: live desktop, SVG/Papirus icon, D-Bus/GVFS, TLS, archive, and real app launch smoke test.
#   vm/desktop-smoke-test.sh      (needs SSH into the VM and a running 'lab' desktop session)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1" < /dev/null; }
L() { "$here/lua.sh" "$1" < /dev/null; }
pass=0 fail=0
ok() { if echo "$2" | grep -Eq -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -Eq -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

echo "== 1. Plugin paths, caches, and running daemons"
pb_out=$(S 'gdk-pixbuf-query-loaders 2>&1')
ok "gdk-pixbuf LoaderDir is /usr/lib/gdk-pixbuf-2.0/2.10.0/loaders" "$pb_out" "^# LoaderDir = /usr/lib/gdk-pixbuf-2\.0/2\.10\.0/loaders$"
ok "gdk-pixbuf lists libpixbufloader-svg.so" "$pb_out" "libpixbufloader-svg\.so"
ok "loaders.cache contains libpixbufloader-svg.so" "$(S 'grep -c "libpixbufloader-svg\.so" /usr/lib/gdk-pixbuf-2.0/2.10.0/loaders.cache 2>&1')" "^[1-9]"
ok "immodules.cache references /usr/lib/gtk-3.0/3.0.0/immodules" "$(S 'grep -c "/usr/lib/gtk-3\.0/3\.0\.0/immodules" /usr/lib/gtk-3.0/3.0.0/immodules.cache 2>&1')" "^[1-9]"
no "dbus-daemon does not hardcode /Programs/DBus/" "$(S 'strings /System/Index/bin/dbus-daemon 2>&1 | grep "/Programs/DBus/" | head -n 1')" "/Programs/DBus/"
ok "system dbus-daemon is running" "$(S 'pgrep -x dbus-daemon | wc -l')" "^[1-9]"
ok "bluetoothd is running" "$(S 'pgrep -x bluetoothd | wc -l')" "^[1-9]"

echo "== 2. SVG & Papirus icon theme decoding (as lab on :0)"
icon_out=$(S '
pid=$(pgrep -u lab -x awesome | head -n 1)
disp=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DISPLAY=//p")
dbus=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DBUS_SESSION_BUS_ADDRESS=//p")
cat > /tmp/smoke-icons.lua << "LUA"
package.path = "/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;" .. package.path
package.cpath = "/System/Aliens/LuaRocks/lib/lua/5.3/?.so;" .. package.cpath
local lgi = require("lgi")
local Gtk = lgi.require("Gtk", "3.0")
local GdkPixbuf = lgi.require("GdkPixbuf", "2.0")
local theme = Gtk.IconTheme.get_default()
local names = { "folder", "text-x-generic", "system-file-manager", "utilities-terminal", "applications-internet", "preferences-system", "user-trash" }
for _, n in ipairs(names) do
   local info = theme:lookup_icon(n, 48, 0)
   local f = info and info:get_filename() or nil
   local okp, pb = pcall(function() return f and GdkPixbuf.Pixbuf.new_from_file_at_scale(f, 48, 48, true) or nil end)
   local is_papirus_svg = f and f:match("Papirus") and f:match("%.svg$")
   local decoded = okp and pb and pb:get_width() > 0 and pb:get_height() > 0
   print(string.format("ICON %s %s %s", n, (is_papirus_svg and decoded) and "OK" or "BAD", tostring(f)))
end
LUA
su lab -c "DISPLAY=$disp DBUS_SESSION_BUS_ADDRESS=\"$dbus\" lua /tmp/smoke-icons.lua" 2>&1
rm -f /tmp/smoke-icons.lua
')
for ic in folder text-x-generic system-file-manager utilities-terminal applications-internet preferences-system user-trash; do
   ok "Papirus SVG icon '$ic' resolves and decodes" "$icon_out" "^ICON $ic OK "
done

echo "== 3. System & session D-Bus (BlueZ bus registration) and GLib MIME detection (as lab)"
dbus_out=$(S '
pid=$(pgrep -u lab -x awesome | head -n 1)
disp=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DISPLAY=//p")
dbus=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DBUS_SESSION_BUS_ADDRESS=//p")
dbus-send --system --dest=org.freedesktop.DBus --type=method_call --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListNames 2>&1 | grep -q "\"org.bluez\"" && echo BLUEZ_BUS=OK || echo BLUEZ_BUS=FAIL
su lab -c "DISPLAY=$disp DBUS_SESSION_BUS_ADDRESS=\"$dbus\" sh -c '\''
  dbus-send --session --dest=org.freedesktop.DBus --type=method_call --print-reply /org/freedesktop/DBus org.freedesktop.DBus.ListActivatableNames >/dev/null 2>&1 && echo SESS_BUS=OK || echo SESS_BUS=FAIL
  gio info /Users/lab 2>&1 | grep -q \"inode/directory\" && echo MIME=OK || echo MIME=FAIL
'\''"
')
ok "org.bluez registered on system D-Bus" "$dbus_out" "BLUEZ_BUS=OK"
ok "session D-Bus ListActivatableNames works" "$dbus_out" "SESS_BUS=OK"
ok "GLib MIME identifies /Users/lab as inode/directory" "$dbus_out" "MIME=OK"

echo "== 4. TLS, Python runtime, Xorg 21.1, and gobo-archive round-trips"
ok "curl HTTPS against system CA bundle" "$(S 'curl -fsSI --max-time 15 https://www.mozilla.org/ 2>&1 | head -n 1')" "^HTTP/"
ok "python3 ssl and sqlite3 import" "$(S 'python3 -c "import ssl, sqlite3; print(ssl.OPENSSL_VERSION, sqlite3.sqlite_version)" 2>&1')" 'OpenSSL (3\.5\.|1\.1\.1w)'
ok "Xorg.0.log loaded modesetting" "$(S 'grep "LoadModule: \"modesetting\"" /Data/Variable/log/Xorg.0.log 2>&1')" 'LoadModule: "modesetting"'
no "Xorg.0.log has zero ABI mismatch errors" "$(S 'grep -i "ABI major version.*does not match" /Data/Variable/log/Xorg.0.log 2>&1 || true')" 'ABI major version'
arch_out=$(S '
set -e
d=$(mktemp -d /Data/Variable/tmp/smoke-arch.XXXXXX)
trap "rm -rf \"$d\"" EXIT
printf "gobo-smoke-ok\n" > "$d/sample.txt"
cd "$d"
for ext in zip tar.xz; do
  gobo-archive create "$d/out.$ext" sample.txt >/dev/null 2>&1
  gobo-archive is "$d/out.$ext"
  gobo-archive extract "$d/out.$ext" "$d/x-$ext" >/dev/null 2>&1
  grep -qx "gobo-smoke-ok" "$d/x-$ext/sample.txt"
  echo "ARCH_$ext=OK"
done
bsdtar -cjf "$d/out.tar.bz2" sample.txt
gobo-archive is "$d/out.tar.bz2"
gobo-archive extract "$d/out.tar.bz2" "$d/x-tar.bz2" >/dev/null 2>&1
grep -qx "gobo-smoke-ok" "$d/x-tar.bz2/sample.txt"
echo "ARCH_tar.bz2=OK"
')
ok "gobo-archive .zip round-trip" "$arch_out" "ARCH_zip=OK"
ok "gobo-archive .tar.bz2 round-trip" "$arch_out" "ARCH_tar\.bz2=OK"
ok "gobo-archive .tar.xz round-trip" "$arch_out" "ARCH_tar\.xz=OK"

echo "== 5. Real desktop app launches, mapped X11 windows, and clean stderr (as lab)"
ok "copyq daemon running in lab session" "$(S 'pgrep -u lab -x copyq | wc -l')" "^[1-9]"

test_app() {
   local name="$1" cmd="$2" class_pat="$3" wait_s="${4:-8}"
   local apid mapped win alive bad
   S "
pid=\$(pgrep -u lab -x awesome | head -n 1)
disp=\$(tr '\0' '\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p')
dbus=\$(tr '\0' '\n' < /proc/\$pid/environ | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')
rm -f /tmp/smoke-${name}.err /tmp/smoke-${name}.pid
su lab -c \"DISPLAY=\$disp DBUS_SESSION_BUS_ADDRESS='\$dbus' nohup $cmd >/dev/null 2>/tmp/smoke-${name}.err & echo \\\$!\" > /tmp/smoke-${name}.pid
"
   mapped=""
   for _ in $(seq 1 "$wait_s"); do
      win=$(L "local r=\"\"; for _,c in ipairs(client.get()) do local s=((c.class or \"\")..\" \"..(c.name or \"\")):lower(); if s:match(\"$class_pat\") and c.width >= 200 and c.height >= 150 then r=(c.class or c.name or \"win\")..\":\"..c.width..\"x\"..c.height break end end return r" | sed -n 's/^ *string "\(.*\)"/\1/p')
      if [ -n "$win" ]; then mapped="$win"; break; fi
      sleep 1
   done
   sleep 1
   local check_out
   check_out=$(S "
apid=\$(cat /tmp/smoke-${name}.pid 2>/dev/null || true)
alive=no
[ -n \"\$apid\" ] && kill -0 \$apid 2>/dev/null && alive=yes
pgrep -u lab -f \"$class_pat\" >/dev/null 2>&1 && alive=yes
bad=\$(grep -Ei 'Could not load image|Couldn.t recognize the image file format|not present in theme|GDBus\.Error:org\.freedesktop\.DBus\.Error\.ServiceUnknown|undefined symbol|cannot open shared object|Segmentation fault|XPCOMGlueLoad error' /tmp/smoke-${name}.err 2>/dev/null | head -n 3 | tr '\n' ' ')
echo \"ALIVE=\$alive BAD=\${bad:-NONE}\"
")
   L "for _,c in ipairs(client.get()) do local s=((c.class or \"\")..\" \"..(c.name or \"\")):lower(); if s:match(\"$class_pat\") then c:kill() end end return 1" >/dev/null 2>&1 || true
   sleep 1
   S "apid=\$(cat /tmp/smoke-${name}.pid 2>/dev/null || true); [ -n \"\$apid\" ] && kill \$apid 2>/dev/null || true; rm -f /tmp/smoke-${name}.err /tmp/smoke-${name}.pid"
   local full="WIN=${mapped:-NONE} $check_out"
   ok "app '$name' maps a real X11 window (>=200x150)" "$full" "WIN=[^ ]+:[0-9]+x[0-9]+"
   ok "app '$name' stays alive without crashing" "$full" "ALIVE=yes"
   ok "app '$name' has zero fatal loader/icon/DBus stderr errors" "$full" "BAD=NONE$"
}

test_app "pcmanfm"       "pcmanfm /Users/lab" "pcmanfm"  8
test_app "gobo-settings" "gobo-settings"      "settings" 8
test_app "l3afpad"       "l3afpad"            "l3afpad"  8
test_app "firefox"       "firefox about:blank" "firefox" 15

echo "passed $pass, failed $fail"
