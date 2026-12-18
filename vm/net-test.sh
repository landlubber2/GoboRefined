#!/usr/bin/env bash
# Lab test (0.8.1) for the network menu's interface re-detection (spin/gobonet_menu.lua).
# The VM has no Wi-Fi, so the test points the module at a fake /sys/class/net tree and a stub
# gobonet_backend (logs its arguments, prints a fake scan), then plugs a "Wi-Fi adapter" in
# and out and checks what the menu would show and which backend commands ran.
#   vm/net-test.sh        (needs SSH into the VM and the lab desktop running)
# Proves the desktop side only; the real driver/scan is for the real PC.
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1"; }
L() { "$here/lua.sh" "$1" | sed 's/^ *string //'; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

S 'set -e; d=$(mktemp -d /tmp/nettest.XXXXXX); chmod 755 $d; mkdir -p $d/net/eth0 $d/bin
   echo 1 > $d/net/eth0/type; echo 0 > $d/net/eth0/carrier; echo "INTERFACE=eth0" > $d/net/eth0/uevent
   cat > $d/bin/gobonet_backend <<EOF
#!/bin/sh
echo "\$*" >> $d/log
[ "\$1" = full-scan ] && sleep \$(cat $d/scan-seconds 2>/dev/null || echo 0)
[ "\$1" = quick-scan ] && [ -e $d/noscan ] && exit 0
case "\$1" in quick-scan|full-scan) [ -d $d/net/"\$2" ] && printf "Cell 01 - Address: AA:BB:CC:DD:EE:01\n ESSID:\"LabNet\"\n Quality=60/70\nCell 02 - Address: AA:BB:CC:DD:EE:02\n ESSID:\"Neighbour\"\n Quality=20/70\n" ;; esac
exit 0
EOF
   chmod 755 $d/bin/gobonet_backend; touch $d/log; chmod 666 $d/log; echo $d > /tmp/nettest.dir; chmod 644 /tmp/nettest.dir'
D=$(S 'cat /tmp/nettest.dir')
names='local t = {} for _, e in ipairs(W:entries(true)) do table.insert(t, e[1] .. (e[2] and "*" or "")) end return table.concat(t, "|")'

L "M = require(\"spin.gobonet_menu\") M.sysnet = \"$D/net\" M.backend = \"$D/bin/gobonet_backend\" W = M.new() return 1" > /dev/null
sleep 2
e=$(L "$names"); ok "no adapter: wired entry says no cable, not clickable" "$e" "Wired network (eth0): no cable |"
ok "no adapter: says no Wi-Fi adapter" "$e" "No Wi-Fi adapter found"
no "no adapter: no scan ran" "$(S "cat $D/log")" "scan"

S "mkdir $D/net/wlan0 && echo 'DEVTYPE=wlan' > $D/net/wlan0/uevent && echo 1 > $D/net/wlan0/type"
ok "plug in: change detected" "$(L 'return tostring(W:hotplug_check())')" "true"
sleep 2
log=$(S "cat $D/log")
ok "plug in: interface brought up" "$log" "interface-up wlan0"
ok "plug in: background full scan" "$log" "full-scan wlan0"
e=$(L "$names"); ok "plug in: networks listed" "$e" "LabNet\*"
ok "plug in: Rescan offered" "$e" "Rescan\*"
ok "no change: nothing to do" "$(L 'return tostring(W:hotplug_check())')" "false"

S ": > $D/log"
L 'for _, e in ipairs(W:entries(true)) do if e[1]:match("Rescan") then e[2]() end end return 1' > /dev/null
sleep 2
ok "Rescan: full scan on wlan0" "$(S "cat $D/log")" "full-scan wlan0"

S "rm -rf $D/net/wlan0"
ok "unplug: change detected" "$(L 'return tostring(W:hotplug_check())')" "true"
e=$(L "$names"); ok "unplug: no adapter again" "$e" "No Wi-Fi adapter found"

S ": > $D/log; mkdir $D/net/wlan1 && touch $D/net/wlan1/phy80211 && echo 1 > $D/net/wlan1/type"
ok "plug in again (new name): change detected" "$(L 'return tostring(W:hotplug_check())')" "true"
sleep 2
log=$(S "cat $D/log"); ok "plug in again: wlan1 brought up" "$log" "interface-up wlan1"
e=$(L "$names"); ok "plug in again: networks listed" "$e" "LabNet"
ok "plug in again: scanned wlan1" "$(S "cat $D/log")" "quick-scan wlan1"

S "echo 1 > $D/net/eth0/carrier"
e=$(L "$names"); ok "cable in: wired entry clickable" "$e" "Wired network (eth0) \*"

# the real menu, opened through the taskbar icon's fake click, shows and closes
ok "menu opens" "$(L 'W:emit_signal("button::press", 0, 0, 1, {}, {}) return tostring(W:menu() and W:menu().wibox.visible)')" "true"
L 'require("spin.popups").panic() return 1' > /dev/null

# 0.8.2: no menu opens by itself; a click sheet never outlives its menu (real-PC click loss)
P='local p = require("spin.popups")'
vis='return tostring(W:menu() ~= nil and W:menu().wibox.visible)'
S 'cat > /tmp/input-test.lua; chmod 644 /tmp/input-test.lua' < "$here/input-test.lua"
L 'dofile("/tmp/input-test.lua") if not T.find("nettestwin") then require("awful").spawn("urxvt -name nettestwin -geometry 60x10+300+200") end return 1' > /dev/null
S "echo 2 > $D/scan-seconds"
sleep 3
S "rm -rf $D/net/wlan1"; L 'return tostring(W:hotplug_check())' > /dev/null
S "mkdir $D/net/wlan2 && echo 'DEVTYPE=wlan' > $D/net/wlan2/uevent && echo 1 > $D/net/wlan2/type"
ok "adapter appears: change detected" "$(L 'return tostring(W:hotplug_check())')" "true"
sleep 4
ok "adapter appears: background scan ran" "$(S "cat $D/log")" "full-scan wlan2"
ok "adapter appears: no menu opened by itself" "$(L "$vis")" "false"
ok "adapter appears: no click sheet left" "$(L "$P return tostring(p.visible_backdrops())")" "^\"0\"$"
L 'client.focus = nil return 1' > /dev/null
L 'return T.click_client("nettestwin")' > /dev/null; sleep 1
ok "adapter appears: a click on a window reaches it" "$(L 'return tostring(client.focus and client.focus.instance)')" "nettestwin"

S "touch $D/noscan"
L 'W:emit_signal("button::press", 0, 0, 1, {}, {}) return 1' > /dev/null
ok "Scanning...: menu open" "$(L "$vis")" "true"
L "$P p.panic() return 1" > /dev/null
sleep 4
ok "Scanning..., menu closed before the scan ended: stays closed" "$(L "$vis")" "false"
L 'W:emit_signal("button::press", 0, 0, 1, {}, {}) return 1' > /dev/null
before=$(L 'return tostring(M.auto_popups)' | tr -d '"')
sleep 4
ok "Scanning..., menu kept open: refreshed" "$(L 'return tostring(M.auto_popups)')" "^\"$((before + 1))\"$"
ok "Scanning..., menu kept open: still open" "$(L "$vis")" "true"
L "$P p.panic() return 1" > /dev/null
S "rm -f $D/noscan"
L 'for _, e in ipairs(W:entries(true)) do if e[1]:match("Rescan") then e[2]() end end return 1' > /dev/null
sleep 4
ok "Rescan clicked: menu back with the results" "$(L "$vis")" "true"
L "$P p.panic() return 1" > /dev/null
L 'for _, e in ipairs(W:entries(true)) do if e[1]:match("Rescan") then e[2]() end end return 1' > /dev/null
S "rm -rf $D/net/wlan2"; L 'return tostring(W:hotplug_check())' > /dev/null
sleep 4
ok "Rescan, adapter unplugged during the scan: no menu" "$(L "$vis")" "false"
L "$P p.menu_backdrop.show_on() return 1" > /dev/null
sleep 2
ok "watchdog: a sheet without a menu is hidden" "$(L "$P return tostring(p.visible_backdrops())")" "^\"0\"$"
L "$P p.menu_backdrop.show_on() client.focus = nil return 1" > /dev/null
L 'return T.click_client("nettestwin")' > /dev/null; sleep 1
ok "stale sheet: the click focuses the window under it" "$(L 'return tostring(client.focus and client.focus.instance)')" "nettestwin"
ok "stale sheet: gone after that click" "$(L "$P return tostring(p.visible_backdrops())")" "^\"0\"$"
L 'local c = T.find("nettestwin") if c then c:kill() end return 1' > /dev/null

L 'M.sysnet = "/sys/class/net" M.backend = "gobonet_backend" W = nil return 1' > /dev/null
S "rm -rf $D /tmp/nettest.dir"
# 0.13.2: Settings > Network's new layout (trust next to each network, Advanced: with one expander
# per section); the taskbar's notes point there, not to the old "Network > Advanced"
NETLUA=/Programs/GoboSpin/Current/share/gobo11/awesome/spin/network.lua
ok "Public-network note: mark as trusted next to its name" "$(S "grep -c 'Settings > Network (next to its name)' $NETLUA")" "^1$"
ok "Private DNS note: Settings > Network > Private DNS" "$(S "grep -c 'Settings > Network > Private DNS' $NETLUA")" "^1$"
ok "no note names the old Network > Advanced" "$(S "grep -c 'Network > Advanced' $NETLUA")" "^0$"

# 0.13.11: trusted-network LAN WebRTC rules (mDNS UDP 5353 + ephemeral UDP 32768:65535) and START:END port ranges
cur_net=$(S "gobo-firewall networks | sed -n 's/^current //p' | head -n 1" | tr -d '\r')
if [ -n "$cur_net" ]; then
   was_trusted=$(S "gobo-firewall networks | grep -qxF 'trusted $cur_net' && echo 1 || echo 0" | tr -d '\r')
   S "gobo-firewall untrust '$cur_net' >/dev/null 2>&1 || true"
   ok "0.13.11 public mode: no mDNS 5353 in GOBO_OPEN" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 5353'")" "^0$"
   ok "0.13.11 public mode: no ephemeral UDP 32768:65535 in GOBO_OPEN" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 32768:65535'")" "^0$"
   S "gobo-firewall trust '$cur_net' >/dev/null"
   ok "0.13.11 trusted mode: LAN-scoped mDNS 5353 in GOBO_OPEN (3 RFC1918 subnets)" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 5353'")" "^3$"
   ok "0.13.11 trusted mode: LAN-scoped UDP 32768:65535 in GOBO_OPEN (3 RFC1918 subnets)" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 32768:65535'")" "^3$"
   S "gobo-firewall open udp 40000:40010 >/dev/null"
   ok "0.13.11 port range open: udp 40000:40010 listed" "$(S "gobo-firewall ports | grep -cx 'udp 40000:40010'")" "^1$"
   ok "0.13.11 port range open: udp 40000:40010 in GOBO_OPEN" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 40000:40010'")" "^1$"
   S "gobo-firewall close udp 40000:40010 >/dev/null"
   ok "0.13.11 port range close: udp 40000:40010 removed" "$(S "iptables -S GOBO_OPEN | grep -c -- '--dport 40000:40010'")" "^0$"
   S "gobo-firewall untrust '$cur_net' >/dev/null"
   ok "0.13.11 untrust removes LAN WebRTC rules" "$(S "iptables -S GOBO_OPEN | grep -cE -- '--dport (5353|32768:65535)'")" "^0$"
   [ "$was_trusted" = 1 ] && S "gobo-firewall trust '$cur_net' >/dev/null"
fi
echo "passed $pass, failed $fail"
