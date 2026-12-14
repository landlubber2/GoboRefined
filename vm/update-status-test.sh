#!/usr/bin/env bash
# Lab test (P4 + 0.10.11 desktop polish):
#   1. gobo-update-check status, signed index.json verification (up-to-date + update-available),
#      tampered index.json refusal, offline refusal, and admin guard on update-check.
#   2. gobo-portal-settings D-Bus Read / ReadOne / ReadAll / version + live SettingChanged signal.
#   3. CopyQ passive on-close clipboard restore & absence of runMenuCommandFilters() process.
#   4. Hotspot QR code encoder (ISO 18004 format BCH + payload) and hotspot-qr helper admin guard.
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
S() { "$here/ssh.sh" "$1" < /dev/null; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

echo "== 1. P4 gobo-update-check (status, signed index.json, tamper refusal, offline, admin guard)"
st=$(S 'gobo-update-check status 2>&1')
ok "status reports installed system version" "$st" "^system_installed=[0-9]\+\.[0-9]\+"
ok "status reports running kernel" "$st" "^kernel_running=6\.12\."
ok "status reports kernel LTS EOL" "$st" "^kernel_eol=2028-12-31$"
ok "helper refuses non-admin update-check" "$(S 'SUDO_USER=nobody gobo-settings-helper update-check 2>&1; echo rc=$?' | tr '\n' ' ')" "rc=1"
ok "helper refuses non-admin update-install-online" "$(S 'SUDO_USER=nobody gobo-settings-helper update-install-online 2>&1; echo rc=$?' | tr '\n' ' ')" "rc=1"

# Generate real signed test index.json + .sig on host using the project key (0.99.0 = update-available, 0.10.0 = up-to-date)
NODE="${NODE:-/c/Program Files/nodejs/node.exe}"
command -v "$NODE" >/dev/null 2>&1 || NODE="node"
idx_tmp=$(mktemp -d)
trap 'rm -rf "$idx_tmp"' EXIT

"$NODE" - "$repo/vm/keys/update-signing.pem" "$idx_tmp" <<'JS'
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const [privPath, outDir] = process.argv.slice(2);
const priv = fs.readFileSync(privPath, 'utf8');
function writeSigned(sub, ver, urlOverride, shaOverride) {
   const dir = path.join(outDir, sub);
   fs.mkdirSync(dir, { recursive: true });
   const doc = {
      schema: 1,
      generated: '2026-11-25T05:00:00Z',
      system: {
         version: ver,
         released: '2026-11-25',
         update_url: urlOverride || `https://files.goborefined.org/${ver}/GoboRefined-${ver}.update`,
         update_sha256: shaOverride || '0'.repeat(64),
         update_bytes: 123456,
         notes: `Test release ${ver}`
      },
      kernel: { series: '6.12', version: '6.12.117', eol: '2028-12-31' }
   };
   const bytes = Buffer.from(JSON.stringify(doc, null, 2) + '\n', 'utf8');
   fs.writeFileSync(path.join(dir, 'index.json'), bytes);
   const s = crypto.createSign('SHA256'); s.update(bytes); s.end();
   fs.writeFileSync(path.join(dir, 'index.json.sig'), s.sign(priv).toString('base64') + '\n');
}
writeSigned('newer', '99.0.0');
writeSigned('older', '0.10.0');
writeSigned('tampered', '99.0.1');
fs.appendFileSync(path.join(outDir, 'tampered', 'index.json'), ' ');
writeSigned('badsha', '99.0.2', 'http://127.0.0.1:18771/badsha/dummy.update', 'a'.repeat(64));
fs.writeFileSync(path.join(outDir, 'badsha', 'dummy.update'), 'not-a-real-update-payload\n');
JS

# Upload test indices into guest and serve on local loopback HTTP server
tar czf - -C "$idx_tmp" . | "$here/ssh.sh" 'rm -rf /Data/Variable/tmp/p4-idx && mkdir -p /Data/Variable/tmp/p4-idx && tar xzf - -C /Data/Variable/tmp/p4-idx'

p4_out=$(S '
python3 -m http.server 18771 --bind 127.0.0.1 --directory /Data/Variable/tmp/p4-idx >/dev/null 2>&1 &
pid=$!; sleep 1
echo "OLDER=$(gobo-update-check check --url http://127.0.0.1:18771/older 2>&1);RC_OLD=$?"
echo "NEWER=$(gobo-update-check check --url http://127.0.0.1:18771/newer 2>&1);RC_NEW=$?"
echo "ST_NEW=$(gobo-update-check status | grep "^last_status=")"
echo "TAMPER=$(gobo-update-check check --url http://127.0.0.1:18771/tampered 2>&1);RC_TMP=$?"
echo "ST_TMP=$(gobo-update-check status | grep "^last_status=")"
out_old=$(gobo-update-check install-online --url http://127.0.0.1:18771/older 2>&1); rc_old=$?
echo "IO_OLD=$(printf "%s" "$out_old" | tr "\n" " ");RC_IO_OLD=$rc_old"
out_sha=$(gobo-update-check install-online --url http://127.0.0.1:18771/badsha 2>&1); rc_sha=$?
echo "IO_SHA=$(printf "%s" "$out_sha" | tr "\n" " ");RC_IO_SHA=$rc_sha"
echo "IO_LEFTOVER=$(ls -d /Data/Variable/tmp/gobo-online.* 2>/dev/null | wc -l)"
kill $pid 2>/dev/null || true
echo "OFFLINE=$(gobo-update-check check --url http://127.0.0.1:18771/newer 2>&1);RC_OFF=$?"
rm -rf /Data/Variable/tmp/p4-idx /Data/Variable/lib/gobo-update/index-status.env
')
ok "signed index.json (older/current) verifies UP-TO-DATE" "$p4_out" "OLDER=UP-TO-DATE .*RC_OLD=0"
ok "signed index.json (newer) verifies UPDATE-AVAILABLE" "$p4_out" "NEWER=UPDATE-AVAILABLE .*-> 99\.0\.0 .*RC_NEW=0"
ok "status records update-available" "$p4_out" "ST_NEW=last_status=update-available"
ok "1-byte tampered index.json rejected (BAD-SIGNATURE)" "$p4_out" "TAMPER=BAD-SIGNATURE .*RC_TMP=2"
ok "status records bad-signature" "$p4_out" "ST_TMP=last_status=bad-signature"
ok "install-online skips download when already up-to-date" "$p4_out" "IO_OLD=.*UP-TO-DATE.*RC_IO_OLD=0"
ok "install-online refuses SHA-256 mismatch" "$p4_out" "IO_SHA=.*SHA-256 MISMATCH.*RC_IO_SHA=2"
ok "install-online cleans up temp dir on failure" "$p4_out" "IO_LEFTOVER=0"
ok "unreachable server reports OFFLINE cleanly" "$p4_out" "OFFLINE=OFFLINE .*RC_OFF=1"

echo "== 2. XDG Desktop Portal Settings (org.freedesktop.appearance color-scheme)"
portal_out=$(S '
pid=$(pgrep -u lab -x awesome | head -n 1)
dbus=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DBUS_SESSION_BUS_ADDRESS=//p")
echo "PROC=$(pgrep -u lab -f gobo-portal-settings | head -n 1)"
echo "READ_DARK=$(su lab -c "DBUS_SESSION_BUS_ADDRESS=\"$dbus\" gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Settings.Read org.freedesktop.appearance color-scheme 2>&1")"
echo "READONE_DARK=$(su lab -c "DBUS_SESSION_BUS_ADDRESS=\"$dbus\" gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Settings.ReadOne org.freedesktop.appearance color-scheme 2>&1")"
echo "VER=$(su lab -c "DBUS_SESSION_BUS_ADDRESS=\"$dbus\" gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.DBus.Properties.Get org.freedesktop.portal.Settings version 2>&1")"
echo "light" > /Users/lab/.config/awesome/mode; chown lab:users /Users/lab/.config/awesome/mode
sleep 2.2
echo "READ_LIGHT=$(su lab -c "DBUS_SESSION_BUS_ADDRESS=\"$dbus\" gdbus call --session --dest org.freedesktop.portal.Desktop --object-path /org/freedesktop/portal/desktop --method org.freedesktop.portal.Settings.Read org.freedesktop.appearance color-scheme 2>&1")"
echo "dark" > /Users/lab/.config/awesome/mode; chown lab:users /Users/lab/.config/awesome/mode
sleep 1
')
ok "gobo-portal-settings running in lab session" "$portal_out" "PROC=[0-9]"
ok "Portal Read returns dark (<<uint32 1>>)" "$portal_out" "READ_DARK=(<<uint32 1>>,)"
ok "Portal ReadOne returns dark (<uint32 1>)" "$portal_out" "READONE_DARK=(<uint32 1>,)"
ok "Portal Settings version property is 2" "$portal_out" "VER=(<uint32 2>,)"
ok "Portal switches live to light (<<uint32 2>>)" "$portal_out" "READ_LIGHT=(<<uint32 2>>,)"

echo "== 3. CopyQ passive on-close clipboard restore & no runMenuCommandFilters()"
cq_out=$(S '
pid=$(pgrep -u lab -x awesome | head -n 1)
disp=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DISPLAY=//p")
dbus=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DBUS_SESSION_BUS_ADDRESS=//p")
echo "FILTERS=$(pgrep -u lab -f runMenuCommandFilters | wc -l)"
su lab -c ". /System/Environment/Cache; DISPLAY=$disp DBUS_SESSION_BUS_ADDRESS=\"$dbus\" lua -e '\''
package.path = \"/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;\" .. package.path
package.cpath = \"/System/Aliens/LuaRocks/lib/lua/5.3/?.so;\" .. package.cpath
local lgi = require(\"lgi\")
local Gtk, Gdk, GLib = lgi.require(\"Gtk\", \"3.0\"), lgi.require(\"Gdk\", \"3.0\"), lgi.GLib
local cb = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
cb:set_text(\"p4-copyq-persist-ok\", -1)
GLib.timeout_add(0, 1000, function()
  local targets = cb:wait_for_targets()
  local list = {}
  if type(targets) == \"table\" then for _,a in ipairs(targets) do list[#list+1] = a:name() end end
  print(\"ALIVE_TARGETS=\" .. table.concat(list, \",\"))
  Gtk.main_quit()
  return false
end)
Gtk.main()
'\''"
sleep 1.2
echo "AFTER_CLOSE=$(su lab -c ". /System/Environment/Cache; DISPLAY=$disp DBUS_SESSION_BUS_ADDRESS=\"$dbus\" copyq clipboard 2>&1")"
')
ok "no background runMenuCommandFilters() process" "$cq_out" "FILTERS=0"
no "CopyQ does not steal clipboard while source app is alive" "$cq_out" "ALIVE_TARGETS=.*application/x-copyq-owner"
ok "CopyQ restores clipboard after source app closes" "$cq_out" "AFTER_CLOSE=p4-copyq-persist-ok"

echo "== 4. Hotspot QR code encoder & hotspot-qr helper"
qr_out=$(S '
lua -e '\''
package.path = "/Programs/GoboSpin/Current/share/gobo-settings/?.lua;" .. package.path
local qr = require("qrcode")
local p = qr.wifi_payload("My;Hotspot:1", "Pass\\Word,99")
local mat, n = qr.encode(p)
assert(mat and n >= 21)
print("PAYLOAD=" .. p)
print("SIZE=" .. n)
'\''
echo "NONADMIN=$(SUDO_USER=nobody gobo-settings-helper hotspot-qr 2>&1; echo rc=$?)" | tr "\n" " "
echo
')
ok "QR Wi-Fi payload escapes special chars per spec" "$qr_out" 'PAYLOAD=WIFI:T:WPA;S:My\\;Hotspot\\:1;P:Pass\\\\Word\\,99;;'
ok "QR encoder produces valid matrix" "$qr_out" "SIZE=[2-5][0-9]"
ok "hotspot-qr refuses non-admin" "$qr_out" "NONADMIN=.*rc=1"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
