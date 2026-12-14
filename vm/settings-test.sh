#!/usr/bin/env bash
# Lab test (0.8.2) of the Settings app's root helper (gobo-settings-helper), called the way the
# app calls it: as the desktop user lab, through "sudo -A" with an askpass program. The lab
# password goes into the VM through a pipe into a root-only file (never printed); the test
# user's password is made up here and kept in the VM's /tmp only.
#   vm/settings-test.sh        (needs SSH into the VM; vm/serve/settings-dev-install.sh run)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1"; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
# 0.13.3: "no" was used by the 0.13.2 network checks but never defined (those four checks did not run)
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

sed -n 's/^USER_PASSWORD=//p' "$here/serve/lab-answers.env" | sed -e "s/^['\"]//" -e "s/['\"]\$//" | tr -d '\r\n' |
   S 'd=$(mktemp -d /tmp/settest.XXXXXX); chown lab $d; chmod 700 $d; cat > $d/pw; chown lab $d/pw; chmod 600 $d/pw
      printf "#!/bin/sh\ncat $d/pw\n" > $d/askpass; chown lab $d/askpass; chmod 700 $d/askpass
      head -c 12 /dev/urandom | od -An -tx1 | tr -d " \n" > $d/testpw; chmod 644 $d/testpw; echo $d > /tmp/settest.dir'
D=$(S 'cat /tmp/settest.dir')
# H args...   : helper as lab (stdin from the rest of the line's here-string is not used)
H() { S "cd /tmp; su lab -c 'SUDO_ASKPASS=$D/askpass sudo -A /System/Index/bin/gobo-settings-helper $*' 2>&1"; }
HIN() { local input="$1"; shift; S "cd /tmp; ( $input ) | su lab -c 'SUDO_ASKPASS=$D/askpass sudo -A /System/Index/bin/gobo-settings-helper $*' 2>&1"; }

if [ "${1:-}" = remove ]; then
   ok "remove tester with home" "$(H remove-user tester delete-home; S 'grep -c ^tester: /System/Settings/passwd; ls -d /Users/tester 2>&1')" "No such file"
   S "rm -rf $D /tmp/settest.dir"
   echo "passed $pass, failed $fail"; exit
fi
ok "refused: bad login" "$(HIN "printf 'X\nabc\n'" add-user Bad.Name standard)" "not a valid login"
ok "refused: remove yourself" "$(H remove-user lab keep-home)" "your own account"
ok "refused: remove root" "$(H remove-user root keep-home)" "system account"
ok "refused: remove a system account" "$(H remove-user bin keep-home)" "system account\|no such user"
ok "refused: demote yourself" "$(H set-admin lab no)" "your own administrator"
ok "refused: unknown sub-command" "$(H frobnicate)" "unknown sub-command"
ok "refused: update file not .update" "$(H update-install /etc/passwd)" "ends in .update"

ok "add a standard user" "$(HIN "printf 'Test Person\n'; cat $D/testpw; echo" add-user tester standard)" "added tester"
ok "tester exists, uid >= 1000" "$(S 'getent passwd tester || grep ^tester: /System/Settings/passwd')" "tester:x:10[0-9][0-9]:100:Test Person"
ok "tester is not in sys" "$(S 'id -Gn tester')" "users"
grep_sys=$(S 'id -Gn tester | tr " " "\n" | grep -x sys || echo none'); ok "tester not administrator" "$grep_sys" "none"
ok "tester home on the data partition with the look" "$(S 'ls /System/Data/Users/tester/.config/awesome/rc.lua && stat -c %U /Users/tester/.config/awesome/rc.lua')" "tester"
ok "tester keyboard line = system layout" "$(S 'grep ^setxkbmap /Users/tester/.xinitrc')" "system_layout"
ok "password hash stored, not in the log" "$(S "grep -c '^tester:\\\$6\\\$' /System/Settings/shadow; grep -c -f $D/testpw /Data/Variable/log/gobo-settings.log")" "^1"
ok "sudo refused for tester" "$(S "cat $D/testpw | su tester -c 'sudo -S -p \"\" true' 2>&1")" "not allowed\|not in the sudoers"
ok "tester may change own password (with their password)" "$(S "cat $D/testpw > $D/testpw-askpass-src; printf '#!/bin/sh\ncat $D/testpw\n' > $D/ta; chmod 755 $D/ta; chmod 755 $D; echo newpass123 | su tester -c 'SUDO_ASKPASS=$D/ta sudo -A /System/Index/bin/gobo-settings-helper own-password' 2>&1; echo rc=\$?")" "rc=0"
S "printf newpass123 > $D/testpw"
ok "tester may NOT add users" "$(S "printf 'a\nb\n' | su tester -c 'SUDO_ASKPASS=$D/ta sudo -A /System/Index/bin/gobo-settings-helper add-user x1 standard' 2>&1")" "not allowed"
ok "make administrator" "$(H set-admin tester yes; S 'id -Gn tester')" "sys"
ok "make standard again" "$(H set-admin tester no; S 'id -Gn tester')" "users"
ok "autologin tester" "$(H autologin tester; H autologin-status)" "^tester$"
ok "autologin off" "$(H autologin off; H autologin-status)" "^off$"
ok "ssh status off by default" "$(H ssh-status)" "^off"
ok "report: kernel messages and slots" "$(H report | grep -c -E '^=== (Last kernel|gobo-update --status)')" "^2$"
ok "update-status" "$(H update-status)" "GoboRefined system versions"   # 0.10: versions A/B (was "slot A")
# 0.8.2 part 2: Bluetooth and hotspot sub-commands (the VM has neither Bluetooth nor Wi-Fi)
ok "refused: bluetooth-boot bad word" "$(H bluetooth-boot maybe)" "say on or off"
ok "bluetooth-boot off -> flag" "$(H bluetooth-boot off; S 'ls /Data/Variable/lib/gobo-settings/')" "bluetooth-off-at-boot"
ok "bluetooth-boot on -> no flag" "$(H bluetooth-boot on; S 'ls /Data/Variable/lib/gobo-settings/ | grep -c bluetooth-off')" "^0$"
ok "bluetooth-service start" "$(H bluetooth-service start; S 'pgrep -x bluetoothd > /dev/null && echo running')" "running"
ok "refused: boot-bluetooth by a user" "$(H boot-bluetooth)" "boot scripts"
ok "refused: boot-bluetooth-name by a user" "$(H boot-bluetooth-name)" "boot scripts"
ok "refused: hotspot password too short" "$(HIN "printf 'Lab Hotspot\nshort\n'" hotspot-set)" "8 to 63"
ok "hotspot-set stores name, key root-only" "$(HIN "printf 'Lab Hotspot\n'; cat $D/testpw; echo" hotspot-set; S 'stat -c %a /Data/Variable/lib/gobo-settings/hotspot.conf; cat /Data/Variable/lib/gobo-settings/hotspot.name')" "600"
ok "hotspot password not in the log or the store" "$(S "grep -c -f $D/testpw /Data/Variable/log/gobo-settings.log /Data/Variable/lib/gobo-settings/hotspot.conf | tr '\n' ' '")" "log:0 .*conf:0"
ok "hotspot on without Wi-Fi: clear refusal" "$(H hotspot on)" "no Wi-Fi adapter found"
ok "hotspot on without Wi-Fi: nothing left running" "$(S 'ls /Data/Variable/run/gobo-hotspot 2>&1; pgrep -c dnsmasq')" "No such file"
ok "refused: standard user may not change the hotspot" "$(S "printf 'a\nbbbbbbbb\n' | su tester -c 'SUDO_ASKPASS=$D/ta sudo -A /System/Index/bin/gobo-settings-helper hotspot-set' 2>&1")" "not allowed"
# 0.8.4: removing a user also removes the user's own group, so the login can be used again
ok "temporary user gets its own group" "$(HIN "printf 'Temp Person\n'; cat $D/testpw; echo" add-user tmpuser standard; S 'grep -c ^tmpuser: /System/Settings/group')" "^1$"
ok "remove user removes its own group" "$(H remove-user tmpuser delete-home; S 'grep -c ^tmpuser: /System/Settings/group; tail -n 1 /Data/Variable/log/gobo-settings.log')" "group removed: tmpuser"
ok "same login can be added again" "$(HIN "printf 'Temp Person\n'; cat $D/testpw; echo" add-user tmpuser standard)" "added tmpuser"
ok "the group is kept while someone else is in it" "$(S 'gpasswd -a tester tmpuser > /dev/null'; H remove-user tmpuser delete-home; S 'grep -c ^tmpuser: /System/Settings/group; groupdel tmpuser')" "^1$"
# 0.13.2: Settings > Network layout (built as lab on the lab desktop by vm/settings-net-page.lua):
# saved networks with Mark as trusted / Use as untrusted next to Forget, a trusted network that is
# no longer saved still listed, a plain "Advanced:" heading and one collapsed expander per section
S "cat > $D/netpage.lua; chmod 644 $D/netpage.lua" < "$here/settings-net-page.lua"
S "mkdir -p $D/home/.cache/GoboNet/wifi; printf 'network={\n\tssid=\"Lab Trust\"\n\tpsk=00\n}\n' > $D/home/.cache/GoboNet/wifi/LabTrust-1; chown -R lab $D/home"
H net-trust trust wifi:476f6e65204e6574 > /dev/null   # "Gone Net": trusted, not saved
NP() { S "d=\$(tr '\0' '\n' < /proc/\$(pgrep -u lab -x awesome | head -1)/environ | sed -n 's/^DISPLAY=//p'); cd /tmp; su lab -c \"DISPLAY=\$d XAUTHORITY=/Users/lab/.Xauthority HOME=$D/home lua $D/netpage.lua $D/askpass $*\" 2>&1 | grep -v GIRepository | tr '\n' '~'"; }
out=$(NP)
ok "network page: saved network row with state, Mark as trusted and Forget" "$out" "~L:Lab Trust~L:Public~B:Mark as trusted|Safe home network. Use for a more seamless experience.|true~B:Forget|"
ok "network page: trusted network no longer saved is listed and can be untrusted" "$out" "~L:Wi-Fi Gone Net   (not saved)~L:Trusted~B:Use as untrusted|For public and office networks.|true~"
no "network page: no Trusted networks section any more" "$out" "H:Trusted networks"
no "network page: Advanced is not an expander" "$out" "E:Advanced"
ok "network page: plain heading Advanced: after the networks" "$out" "B:Forget|.*~H:Advanced:~E:Adapters"
ok "network page: four collapsed expanders in order" "$out" "~E:Adapters (info)|false~.*~E:Firewall|false~.*~E:Private DNS|false~.*~E:Wi-Fi with username and password (eduroam)|false~"
ok "network page: open ports are under Firewall" "$out" "~E:Firewall|false~>.*>H:Open ports~.*~E:Private DNS"
out=$(NP click wifi:4c6162205472757374)
ok "Mark as trusted from the list: firewall state" "$(S 'cat /Data/Variable/lib/gobo-settings/trusted-networks')" "^wifi:4c6162205472757374"
ok "Mark as trusted from the list: row becomes Use as untrusted" "${out#*== after}" "~L:Lab Trust~L:Trusted~B:Use as untrusted|For public and office networks.|true~B:Forget|"
out=$(NP click wifi:476f6e65204e6574)
no "Use as untrusted on a not-saved network: firewall state" "$(S 'cat /Data/Variable/lib/gobo-settings/trusted-networks')" "wifi:476f6e65204e6574"
no "Use as untrusted on a not-saved network: row gone" "${out#*== after}" "Gone Net"
H net-trust untrust wifi:4c6162205472757374 > /dev/null
S "rm -rf $D/home $D/netpage.lua"
# 0.13.3: Settings > Software = 3 tiles; Installed apps > Install... holds every way to install (built as lab by
# vm/settings-software-page.lua: main.lua without its main loop, on the page Installed apps)
S "cat > $D/swpage.lua; chmod 644 $D/swpage.lua" < "$here/settings-software-page.lua"
SW=$(S "h=\$(mktemp -d /tmp/swh.XXXXXX); chown lab \$h; d=\$(tr '\0' '\n' < /proc/\$(pgrep -u lab -x awesome | head -1)/environ | sed -n 's/^DISPLAY=//p'); cd /tmp; su lab -c \"DISPLAY=\$d XAUTHORITY=/Users/lab/.Xauthority HOME=\$h lua $D/swpage.lua\" 2>&1 | grep -v GIRepository | tr '\n' '~'; rm -rf \$h")
ok "software: three tiles Updates, Installed apps, Android" "$SW" "~TILES:Software:Updates|Installed apps|Android~"
no "software: no tile Rolling apps or Install from file" "$SW" "TILES:Software:[^~]*\(Rolling apps\|Install from file\)"
ok "software: Install... button usable" "$SW" "~BUTTON:Install…|true~"
ok "software: Install... menu entries in order" "$SW" "~ENTRY:Program from an archive (.tar, .tar.gz, .zip)…|true|.*~ENTRY:AppImage…|true|.*~ENTRY:GoboLinux package from a folder or FTP…|true|.*~ENTRY:Android app (.apk / .xapk)…|[a-z]*|.*~ENTRY:From F-Droid|[a-z]*|.*~ENTRY:-~ENTRY:Rolling apps…|true|"
ok "software: archive and AppImage tips: password rule, owner's words verbatim" "$SW" "ENTRY:Program from an archive.*no password if installed for current user only (~/Applications).nto install globally an administrator's password is required.*ENTRY:AppImage…|true|.*no password if installed for current user only (~/Applications).nto install globally an administrator's password is required"
ok "software: package tip: for everyone, password" "$SW" "ENTRY:GoboLinux package[^|]*|true|[^|]*installed for everyone (/Programs):..this needs an administrator's password"
ok "software: Rolling apps tip, owner's words verbatim" "$SW" "ENTRY:Rolling apps…|true|lane for app with ability to self update separately from system updates..n(recommended for browsers and other apps that need current security patches)~"
ok "customization: tiles Appearance, Hotkeys, Start menu (no Trash)" "$SW" "~TILES:Customization:Appearance|Hotkeys|Start menu~"
ok "customization: Start menu tile has the explanation as its hover text" "$SW" "~TIP:Customization:Choose which apps the start menu shows and in which category.*through system updates.~"
ok "customization: Start menu tile opens the start menu editor directly" "$SW" "~SPAWN:gobo-menu-editor~"
ok "customization: no Start menu page in between" "$SW" "~STARTMENU-PAGE:false|Installed apps - Settings~"
if S 'test -f /Data/Variable/lib/waydroid/images/SHA256SUMS'; then
   ok "software: Android installed, not running: Android entries greyed, start it first" "$SW" "ENTRY:Android app (.apk / .xapk)…|false|Start Android first[^~]*~ENTRY:From F-Droid|false|Start Android first"
else
   ok "software: Android not installed: Android entries greyed, install it first" "$SW" "ENTRY:Android app (.apk / .xapk)…|false|Install Android first: Settings → Software → Android~ENTRY:From F-Droid|false|Install Android first"
fi
ok "software: Rolling apps entry opens the Rolling apps page under Software" "$SW" "~OPEN:Rolling apps - Settings|Software  ›  Rolling apps"
S "rm -f $D/swpage.lua"
echo "(tester kept for the login test; remove with: vm/settings-test.sh remove)"
echo "passed $pass, failed $fail"
