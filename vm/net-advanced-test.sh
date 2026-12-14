#!/usr/bin/env bash
# Lab test (0.12.0, docs/network-plan.md): advanced network settings.
#   0. files: gobo-net, gobo-net-enterprise, gobo-portal-signin, Unbound, the dhcpcd hook, BootUp line
#   1. trusted networks: an opened port is closed on a Public network (the default for every network)
#      and open on a trusted one; Settings lists the saved networks
#   2. sign-in page ("captive portal"): a fake portal on 127.0.0.1 redirects until "signed in"
#   3. Private DNS: Quad9 over TLS (VirtualBox NAT reaches the internet): look-ups leave on port 853,
#      none on port 53; an unreachable provider gives "unreachable" and no plain-DNS fallback; off again
#   4. eduroam-style Wi-Fi: two virtual radios (mac80211_hwsim), lab-only hostapd with its own EAP server
#      (vm/serve/lab-bin.tgz from the hostapd-lab build step) offering PEAP/MSCHAPv2; the network file
#      gobo-net-enterprise writes connects with the right password, and is refused with a wrong
#      password and with a server certificate for another domain
# Everything is undone at the end (the test VM is restored from its snapshot anyway).
set -uo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1" < /dev/null; }
SI() { "$here/ssh.sh" "$1"; }   # with stdin
L() { "$here/lua.sh" "$1" | sed 's/^ *string //'; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }
HELPER=/System/Index/bin/gobo-settings-helper

echo "== 0. files"
out=$(S '
for f in gobo-net gobo-net-enterprise gobo-portal-signin; do test -x /System/Index/bin/$f && echo "BIN_$f=ok"; done
unbound -V 2>&1 | head -n 1
find /Programs/DHCPCD/ -name 90-gobo-net | grep -q . && echo "HOOK=ok"
grep -q "gobo-net boot" /Programs/BootScripts/Settings/BootScripts/BootUp && echo "BOOTUP=ok"
luac -p /Programs/GoboSpin/Current/share/gobo11/awesome/spin/network.lua 2>&1 && echo "LUA_NET=ok"
luac -p /Programs/GoboSpin/Current/share/gobo11/awesome/spin/gobonet_menu.lua 2>&1 && echo "LUA_MENU=ok"
luac -p /Programs/GoboSpin/Current/share/gobo-settings/pages/network.lua 2>&1 && echo "LUA_PAGE=ok"
id nobody > /dev/null && echo "NOBODY=ok"
')
ok "gobo-net installed" "$out" "BIN_gobo-net=ok"
ok "gobo-net-enterprise installed" "$out" "BIN_gobo-net-enterprise=ok"
ok "gobo-portal-signin installed" "$out" "BIN_gobo-portal-signin=ok"
ok "Unbound 1.26.2" "$out" "Version 1.26.2"
ok "dhcpcd hook 90-gobo-net in place" "$out" "HOOK=ok"
ok "BootUp runs gobo-net boot" "$out" "BOOTUP=ok"
ok "taskbar network.lua compiles" "$out" "LUA_NET=ok"
ok "taskbar gobonet_menu.lua compiles" "$out" "LUA_MENU=ok"
ok "Settings network page compiles" "$out" "LUA_PAGE=ok"
ok "taskbar knows the sign-in watcher" "$(L 'return type(require("spin.network").portal_watch)')" "function"

echo "== 1. trusted networks (wired NAT network; every network is Public until trusted)"
ok "updated system: no network is trusted yet" "$(S 'wc -l < /Data/Variable/lib/gobo-settings/trusted-networks 2>/dev/null || echo 0')" "^0$"
no "no global switch any more" "$(S 'gobo-firewall strict on 2>&1; gobo-firewall networks')" "strict"
S "$HELPER firewall-port open tcp 45678 > /dev/null" > /dev/null
out=$(S 'gobo-firewall networks')
ok "the wired network has an ID (router MAC)" "$out" "^current wired:[0-9a-f:]\{17\}$"
id=$(echo "$out" | sed -n 's/^current //p' | head -n 1)
ok "Public network (the default): opened port closed" "$(S 'iptables -S GOBO_OPEN | grep -c "dport 45678"')" "^0$"
ok "state file says public" "$(S 'cat /Data/Variable/run/gobo-firewall.network')" "mode public"
S "$HELPER net-trust trust $id" > /dev/null
ok "trusted: opened port open" "$(S 'iptables -S GOBO_OPEN | grep -c "dport 45678"')" "^1$"
ok "state file says trusted" "$(S 'cat /Data/Variable/run/gobo-firewall.network')" "mode trusted"
ok "trusted list holds the network" "$(S 'cat /Data/Variable/lib/gobo-settings/trusted-networks')" "^$id$"
S "$HELPER net-trust untrust $id" > /dev/null
ok "made Public again: port closed" "$(S 'iptables -S GOBO_OPEN | grep -c "dport 45678"')" "^0$"
no "a bad ID is refused" "$(S "$HELPER net-trust trust 'wifi:zz;reboot' 2>&1; echo rc=\$?")" "rc=0"
S "$HELPER firewall-port close tcp 45678 > /dev/null" > /dev/null
# Settings > Network lists the saved networks from GoboNet's files (a PSK one and an enterprise one)
out=$(SI 'bash -s' <<'EOF2'
d=$(mktemp -d); mkdir -p "$d/.cache/GoboNet/wifi"
printf 'network={
	ssid="Home Net"
	#psk="x"
	psk=00
}
' > "$d/.cache/GoboNet/wifi/HomeNet-1"
printf 'network={
   ssid=656475726f616d
   scan_ssid=1
}
' > "$d/.cache/GoboNet/wifi/eduroam-2"
: > "$d/.cache/GoboNet/wifi/.connecting.pid"
GOBO_T_HOME="$d" lua -e '
local P = dofile("/Programs/GoboSpin/Current/share/gobo-settings/pages/network.lua")
local C = { HOME = os.getenv("GOBO_T_HOME") }
function C.q(s) return "'"'"'" .. s .. "'"'"'" end
function C.pread(c) local f = io.popen(c) local s = f:read("*a") f:close() return s end
function C.read(p) local f = io.open(p) if not f then return nil end local s = f:read("*a") f:close() return s end
print("SAVED=" .. table.concat(P.saved_networks(C), "|"))' 2>&1
rm -rf "$d"
EOF2
)
ok "Settings lists saved networks (PSK and enterprise)" "$out" "^SAVED=eduroam|Home Net$"

echo "== 2. sign-in page (fake portal on 127.0.0.1:18080)"
SI 'cat > /tmp/portal.py' <<'PY'
import http.server, os
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/success.txt" and os.path.exists("/tmp/portal-ok"):
            b = b"success\n"; self.send_response(200); self.send_header("Content-Length", str(len(b))); self.end_headers(); self.wfile.write(b)
        elif self.path == "/success.txt":
            self.send_response(302); self.send_header("Location", "http://127.0.0.1:18080/login?from=gobo"); self.end_headers()
        else:
            b = b"<html><body>Click here for free Wi-Fi</body></html>"; self.send_response(200); self.end_headers(); self.wfile.write(b)
    def log_message(self, *a): pass
http.server.HTTPServer(("127.0.0.1", 18080), H).serve_forever()
PY
S 'rm -f /tmp/portal-ok; (setsid python3 /tmp/portal.py > /dev/null 2>&1 &); sleep 1
   echo http://127.0.0.1:18080/success.txt > /Data/Variable/lib/gobo-net/check-url
   (setsid gobo-net check < /dev/null > /dev/null 2>&1 &); sleep 4' > /dev/null
out=$(S 'cat /Data/Variable/run/gobo-net/state')
ok "portal detected (portal=signin)" "$out" "^portal=signin$"
ok "sign-in address taken from the redirect" "$out" "^signin_url=http://127.0.0.1:18080/login?from=gobo$"
ok "taskbar shows the sign-in hint" "$(L 'return require("spin.network").portal_watch()')" "Sign-in needed"
S 'touch /tmp/portal-ok; sleep 18' > /dev/null
ok "after the sign-in: portal=online (rechecked by itself)" "$(S 'cat /Data/Variable/run/gobo-net/state')" "^portal=online$"
no "taskbar hint gone" "$(L 'return require("spin.network").portal_watch()')" "Sign-in needed"
S 'rm -f /Data/Variable/lib/gobo-net/check-url /tmp/portal-ok; pkill -f /tmp/portal.py; gobo-net check' > /dev/null
ok "real check (detectportal.firefox.com through NAT): online" "$(S 'cat /Data/Variable/run/gobo-net/state')" "^portal=online$"

echo "== 3. Private DNS (Quad9, DNS over TLS)"
out=$(S "$HELPER net-dns quad9 2>&1")
ok "switched on and working (dns=on)" "$out" "dns=on"
ok "resolv.conf points to Unbound" "$(S 'cat /etc/resolv.conf')" "^nameserver 127.0.0.1$"
ok "Unbound runs as nobody" "$(S 'ps -o user= -C unbound')" "nobody"
cnt=$(S 'iptables -I OUTPUT 1 -p udp --dport 53 ! -d 127.0.0.0/8 -m comment --comment gobotest53 -j ACCEPT
   iptables -I OUTPUT 1 -p tcp --dport 853 -m comment --comment gobotest853 -j ACCEPT
   for n in example.org wikipedia.org gobolinux.org kernel.org; do getent hosts $n > /dev/null && echo "R_$n"; done
   iptables -L OUTPUT -v -n -x | awk "/gobotest53/ { print \"P53=\" \$1 } /gobotest853/ { print \"P853=\" \$1 }"
   iptables -D OUTPUT -p udp --dport 53 ! -d 127.0.0.0/8 -m comment --comment gobotest53 -j ACCEPT
   iptables -D OUTPUT -p tcp --dport 853 -m comment --comment gobotest853 -j ACCEPT')
ok "names resolve through Private DNS" "$cnt" "R_wikipedia.org"
ok "no plain DNS left the computer (port 53: 0 packets)" "$cnt" "^P53=0$"
no "encrypted DNS went out on port 853" "$cnt" "^P853=0$"
out=$(S "$HELPER net-dns custom nonexistent-provider.invalid 2>&1; sleep 1; cat /Data/Variable/run/gobo-net/state; getent hosts example.net > /dev/null && echo RESOLVED || echo NOT_RESOLVED; head -n 1 /etc/resolv.conf")
ok "unreachable provider: dns=unreachable" "$out" "dns=unreachable"
ok "no fallback to plain DNS" "$out" "NOT_RESOLVED"
ok "resolv.conf still Private DNS" "$out" "gobo-net: Private DNS"
out=$(S "$HELPER net-dns off 2>&1; head -n 1 /etc/resolv.conf; pgrep -x unbound > /dev/null && echo UNBOUND_UP || echo UNBOUND_DOWN; getent hosts example.org > /dev/null && echo RESOLVED")
ok "off: dns=off" "$out" "dns=off"
no "off: resolv.conf is the network's again" "$out" "gobo-net: Private DNS"
ok "off: Unbound stopped" "$out" "UNBOUND_DOWN"
ok "off: names resolve (network DNS)" "$out" "RESOLVED"

echo "== 4. eduroam-style Wi-Fi (hwsim + lab hostapd, PEAP/MSCHAPv2)"
if [ -f "$here/serve/lab-bin.tgz" ]
then
   SI 'rm -rf /tmp/labbin && mkdir -p /tmp/labbin && tar -xzf - -C /tmp/labbin' < "$here/serve/lab-bin.tgz"
   out=$(S 'set -e
   cd /tmp/labbin
   modprobe mac80211_hwsim radios=2 2>&1; sleep 2
   radios=$(for d in /sys/class/net/*; do [ -e $d/phy80211 ] && echo ${d##*/}; done | sort)
   AP=$(echo "$radios" | tail -n 1); CL=$(echo "$radios" | head -n 1)
   echo "RADIOS=$AP,$CL"
   echo "$AP" > ap.if; echo "$CL" > cl.if
   # a lab CA, the RADIUS server certificate for radius.lab.test, and one for evil.example
   openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=Gobo Lab CA" -keyout ca.key -out ca.pem 2>/dev/null
   for n in radius.lab.test evil.example; do
      openssl req -newkey rsa:2048 -nodes -subj "/CN=$n" -keyout $n.key -out $n.csr 2>/dev/null
      printf "subjectAltName=DNS:%s\nextendedKeyUsage=serverAuth\n" $n > $n.ext
      openssl x509 -req -in $n.csr -CA ca.pem -CAkey ca.key -CAcreateserial -days 2 -extfile $n.ext -out $n.pem 2>/dev/null
   done
   cp /System/Settings/ssl/certs/ca-certificates.crt ca-bundle.orig
   cat ca.pem >> /System/Settings/ssl/certs/ca-certificates.crt
   printf "* PEAP\n\"labuser\" MSCHAPV2 \"Lab-pass 123\" [2]\n" > eap_users
   echo HOSTAPD_PREP=ok')
   ok "two virtual radios" "$out" "RADIOS=wlan"
   ok "lab certificates and EAP users ready" "$out" "HOSTAPD_PREP=ok"
   start_ap() {   # start_ap CERTNAME
      S "cd /tmp/labbin; pkill -F hostapd.pid 2>/dev/null; sleep 0.5
         printf 'interface=%s\ndriver=nl80211\nssid=eduroam-lab\nhw_mode=g\nchannel=6\nieee8021x=1\nwpa=2\nwpa_key_mgmt=WPA-EAP\nrsn_pairwise=CCMP\neap_server=1\neap_user_file=/tmp/labbin/eap_users\nca_cert=/tmp/labbin/ca.pem\nserver_cert=/tmp/labbin/$1.pem\nprivate_key=/tmp/labbin/$1.key\n' \$(cat ap.if) > hostapd.conf
         ./hostapd -B -P /tmp/labbin/hostapd.pid hostapd.conf > hostapd.log 2>&1; sleep 2; grep -q AP-ENABLED hostapd.log && echo AP_UP"
   }
   # root's and lab's login shells are zsh (a "*" that matches nothing aborts the line there): the
   # guest side runs in bash, the user part through "su lab -s /bin/bash"
   try_client() {   # try_client USER PASS DOMAIN METHOD: write the file as user lab, connect with it
      "$here/ssh.sh" 'bash -s' <<EOF
cd /tmp/labbin
shopt -s nullglob
pkill -F wpa.pid 2>/dev/null; sleep 0.5
rm -f /Users/lab/.cache/GoboNet/wifi/eduroamlab-*
printf '%s\n' '$1' '$2' '$3' '$4' | su lab -s /bin/bash -c 'HOME=/Users/lab /System/Index/bin/gobo-net-enterprise --stdin --write-only eduroam-lab' > write.log 2>&1
echo "WRITE_RC=\$?"
set -- /Users/lab/.cache/GoboNet/wifi/eduroamlab-*
f=\${1:-}; echo "FILE=\$f"
[ -n "\$f" ] || { cat write.log; exit 0; }
stat -c 'MODE=%a' "\$f"; stat -c 'DIRMODE=%a' /Users/lab/.cache/GoboNet/wifi
grep -c 'Lab-pass' "\$f" | sed 's/^/PLAINPW=/'; grep -q 'password=hash:' "\$f" && echo HASHED
rm -rf ctrl; wpa_supplicant -B -D nl80211 -i \$(cat cl.if) -c "\$f" -C /tmp/labbin/ctrl -P /tmp/labbin/wpa.pid > wpa.log 2>&1
for i in \$(seq 1 45); do wpa_cli -p ctrl -i \$(cat cl.if) status 2>/dev/null | grep -q '^wpa_state=COMPLETED' && break; sleep 1; done
wpa_cli -p ctrl -i \$(cat cl.if) status 2>/dev/null | grep -E '^(wpa_state|EAP state|selectedMethod)='
grep -m 3 -E 'CTRL-EVENT-EAP-(FAILURE|TLS-CERT-ERROR)|certificate|domain' wpa.log | sed 's/^/WPALOG: /'
pkill -F wpa.pid 2>/dev/null; true
EOF
   }
   ok "access point eduroam-lab up (server radius.lab.test)" "$(start_ap radius.lab.test)" "AP_UP"
   out=$(try_client labuser 'Lab-pass 123' lab.test peap)
   echo "$out" | sed 's/^/   | /'
   ok "form wrote the network (exit 0)" "$out" "WRITE_RC=0"
   ok "network file written in GoboNet's folder" "$out" "FILE=/Users/lab/.cache/GoboNet/wifi/eduroamlab-"
   ok "file mode 600" "$out" "MODE=600"
   ok "folder mode 700" "$out" "DIRMODE=700"
   ok "password not stored in clear" "$out" "PLAINPW=0"
   ok "only the NT hash stored (OpenSSL MD4 works)" "$out" "HASHED"
   ok "right password: connected (COMPLETED)" "$out" "wpa_state=COMPLETED"
   ok "right password: EAP success with PEAP" "$out" "EAP state=SUCCESS"
   out=$(try_client labuser wrong-password lab.test peap)
   ok "wrong password: the file was written (the test is real)" "$out" "FILE=/Users/lab/"
   no "wrong password: not connected" "$out" "wpa_state=COMPLETED"
   ok "access point now shows a certificate for evil.example" "$(start_ap evil.example)" "AP_UP"
   out=$(try_client labuser 'Lab-pass 123' lab.test peap)
   echo "$out" | sed 's/^/   | /'
   ok "other domain: the file was written (the test is real)" "$out" "FILE=/Users/lab/"
   no "certificate for another domain: refused even with the right password" "$out" "wpa_state=COMPLETED"
   out=$("$here/ssh.sh" 'bash -s' <<'EOF'
printf '%s\n' u p '' peap | su lab -s /bin/bash -c 'HOME=/Users/lab /System/Index/bin/gobo-net-enterprise --stdin --write-only x-lab' 2>&1; echo "rc=$?"
EOF
)
   ok "form refuses an empty domain" "$out" "The domain is needed"
   no "form refuses an empty domain (exit code)" "$out" "rc=0"
   "$here/ssh.sh" 'bash -s' > /dev/null 2>&1 <<'EOF'
cd /tmp/labbin; pkill -F hostapd.pid; pkill -F wpa.pid; cp ca-bundle.orig /System/Settings/ssl/certs/ca-certificates.crt
rm -f /Users/lab/.cache/GoboNet/wifi/eduroamlab-*; sleep 1; rmmod mac80211_hwsim; true
EOF
   no "cleanup: lab CA removed from the system certificates" "$(S 'grep -c "" /System/Settings/ssl/certs/ca-certificates.crt; cmp -s /tmp/labbin/ca-bundle.orig /System/Settings/ssl/certs/ca-certificates.crt || echo DIFF')" "DIFF"
else
   echo "FAIL eduroam test: vm/serve/lab-bin.tgz missing (run a build with the hostapd-lab step)"; fail=$((fail+1))
fi

echo "passed $pass, failed $fail"
[ $fail = 0 ]
