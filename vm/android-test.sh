#!/usr/bin/env bash
# Android test (docs/android-plan.md), from the owner's test kit: stage 1 (Cage alone on screen 8) and,
# with a stage-2 kit, stage 2 (Android in Waydroid's container on screen 8 and as a window).
#   vm/android-test.sh [kit.tgz]      (default dist/android-kit-stage3.tgz; a stage-1 kit runs part 1 only)
#   ANDROID_MIRROR=<host folder with the two image zips + .sha256> (default work/android-mirror)
#   KIT_UPGRADE=1: unpack the kit OVER the one in /Data/Lab/android-kit (the owner's upgrade path: kit stop,
#                  tar over it) and check that its images/ and var/ (Android's data) are kept
#   ANDROID_SYSTEM=1 (0.13.1 stage 4b): test the system copy (/Programs/GoboSpin/Current/share/gobo-android, data in
#                  /Data/Variable/lib/waydroid) instead of a kit: no unpacking; the kit's own commands are the same
#                  (its "kit" script is in the system copy, root only); stage 4b's checks run at the end (section 32), stage 4c's after them (section 33)
#   Kit 3 (stage 3) needs the host's work/fdroid-dl/ (the F-Droid and Editor APKs from f-droid.org) and internet
#   in the VM; sections 20-31 (see the comment before section 20).

# Needs: the VM running a GoboRefined test system with root SSH (vm/ssh.sh) and the user "lab" logged
# into the desktop (tools/pipeline test --keep-running does that; /tmp/lab-desktop.sh must be there).
# What it checks:
#   0. the kit unpacks cleanly into /Data/Lab/android-kit (sha256 of every file), ldd of awesome/Xorg noted
#   1. gobo-android-gpu against the fixtures in vm/android-fixtures (ThinkPad, PC, Dell, VM, no boot_vga)
#      and on the VM itself (vmwgfx -> software rendering)
#   2. kit start: seatd runs, Cage runs as lab on VT 8 with the test client, VT 8 is active
#   3. input on VT 8: VirtualBox's keyboard (PS/2, the real path), then hot-plugged uinput keyboard and
#      mouse (libinput sees new devices: the gobo-udev-dev.so preload)
#   4. chvt 8/7 ten times: after each, X answers (Awesome and xprop), Cage and the client are alive,
#      and on VT 8 a key still reaches the client
#   5. Ctrl+Alt+F7 inside Cage goes back to the desktop, Ctrl+Alt+F8 on the desktop comes back
#   6. kit stop: no Cage, no client, no kit seatd, VT 8 free, back on VT 7; again start + stop
#   7. ldd of awesome and Xorg identical to before; nothing of Cage in /System/Index
# Stage 2 (sections 8-16): see the comment before section 8.
# Screenshots of VT 8 (VirtualBox screenshotpng) go to vm/scratch/android-test/.
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(cd "$here/.." && pwd)"
VB="${VBOXMANAGE:-/c/Program Files/Oracle/VirtualBox/VBoxManage.exe}"
VM="${VM:-GoboLinux-017.01}"
KITTGZ="${1:-$repo/dist/android-kit-stage3.tgz}"
MIRROR="${ANDROID_MIRROR:-$repo/work/android-mirror}"
OUT="$repo/vm/scratch/android-test"
export MSYS_NO_PATHCONV=1
S() { "$here/ssh.sh" "$1"; }
L() { "$here/lua.sh" "$1"; }
K=/Data/Lab/android-kit
SYSTEM=${ANDROID_SYSTEM:-0}
[ "$SYSTEM" = 1 ] && K=$(S 'readlink -f /Programs/GoboSpin/Current/share/gobo-android' | tr -d '\r')
KV=$KV KI=$KI MNT=android-kit UNPACK="tar xzf /Data/Variable/tmp/android-kit.tgz -C /Data/Lab && "
[ "$SYSTEM" = 1 ] && KV=/Data/Variable/lib/waydroid/var KI=/Data/Variable/lib/waydroid/images MNT=lib/waydroid UNPACK=
KPAT="[${K:0:1}]${K:1}/"   # for pgrep -f (the brackets keep pgrep from finding its own command line)
pass=0 fail=0 failed=
ok()  { pass=$((pass + 1)); echo "ok    $1"; }
bad() { fail=$((fail + 1)); failed="$failed $2"; echo "FAIL  $1"; }
check() { local name=$1; shift; if "$@"; then ok "$name"; else bad "$name" "${name%% *}"; fi; }
mkdir -p "$OUT"

# PS/2 set-1 scancodes
key() { "$VB" controlvm "$VM" keyboardputscancode "$@" > /dev/null; }
tap() { key "$1" "$(printf '%02x' $((0x$1 | 0x80)))"; }      # one plain key
ctrl_alt_f() {   # ctrl_alt_f 7|8
   local f; case $1 in 7) f=41 ;; 8) f=42 ;; esac
   key 1d 38 $f $(printf '%02x' $((0x$f | 0x80))) b8 9d
}
active() { S 'cat /sys/class/tty/tty0/active' | tr -d '\r'; }
clog() { S "cat /run/gobo-cage-test/user/cage.log 2>/dev/null"; }
nkeys() { clog | grep -c "^key $1 "; }
x_answers() {
   L 'return 1+1' 2> /dev/null | grep -q 2 || return 1
   S 'pid=$(pgrep -u lab -x awesome | head -n 1); disp=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DISPLAY=//p")
      su lab -c "DISPLAY=$disp xprop -root _NET_SUPPORTING_WM_CHECK" | grep -q "window id"'
}
cage_alive() { S "GOBO_CAGE_USER=lab $KC status" | grep -q '^cage=running'; }
client_alive() { S "pgrep -u lab -f $K/cage/bin/gobo-cage-hello > /dev/null"; }

if [ "$SYSTEM" = 1 ]
then
echo "== 0. the system copy ($K)"
check "the system copy is there (layout: data on /Data/Variable/lib/waydroid), the kit script inside" S "grep -qx 'VAR=/Data/Variable/lib/waydroid/var' $K/etc/layout && test -x $K/kit && grep -q 'system copy' $K/VERSION"
S "$K/kit stop > /dev/null 2>&1"
else
echo "== 0. unpack the kit ($(basename "$KITTGZ")${KIT_UPGRADE:+, over the kit that is there})"
[ -f "$KITTGZ" ] || { echo "no kit: $KITTGZ"; echo "passed 0, failed 1"; exit 1; }
fi
if [ "$SYSTEM" = 1 ]
then :
elif [ "${KIT_UPGRADE:-0}" = 1 ]
then
   # the owner's upgrade path (README 1a): kit stop, unpack over it; images/ and var/ must stay
   KEEP_CMD="cd $K && cat images/SHA256SUMS && sha256sum var/waydroid/waydroid.cfg && find var -xdev | wc -l && du -s --apparent-size var/user | cut -f1"
   S "$KEEP_CMD" | tr -d '\r' > "$OUT/upgrade-before.txt"
   check "upgrade: kit 2 is there (images, Android's data)" bash -c "[ \$(wc -l < '$OUT/upgrade-before.txt') -ge 5 ] && grep -q system.img '$OUT/upgrade-before.txt'"
   S "$K/kit stop > /dev/null 2>&1; rm -f /Data/Variable/tmp/android-kit.tgz"
   S 'cat > /Data/Variable/tmp/android-kit.tgz' < "$KITTGZ"
   check "kit unpacks over the kit that was there" S "tar xzf /Data/Variable/tmp/android-kit.tgz -C /Data/Lab && test -x $K/kit && grep -qE 'kit (2.1|3)' $K/VERSION"
   S "$KEEP_CMD" | tr -d '\r' > "$OUT/upgrade-after.txt"
   check "upgrade: images/ and var/ (Android's data) kept" cmp -s "$OUT/upgrade-before.txt" "$OUT/upgrade-after.txt"
else
S "$K/kit stop > /dev/null 2>&1; rm -rf --one-file-system $K; mkdir -p /Data/Lab; rm -f /Data/Variable/tmp/android-kit.tgz"
S 'cat > /Data/Variable/tmp/android-kit.tgz' < "$KITTGZ"
check "kit unpacks" S "tar xzf /Data/Variable/tmp/android-kit.tgz -C /Data/Lab && test -x $K/kit"
fi
# stage-2 kits keep stage 1's test behind "kit cage-test"
if S "grep -q cage-test $K/kit"; then KC="$K/kit cage-test"; STAGE2=1; else KC="$K/kit"; STAGE2=0; fi
check "kit files match SHA256SUMS" S "cd $K && sha256sum -c --quiet SHA256SUMS"
# (var/user/<name> is the user's own Android data folder, made by the first start: it is kept on an upgrade)
# (kit 2 left var/waydroid/waydroid.log 0666 after a stop, Waydroid's own doing; kit 2.1 puts it back to 0644 at stop: section 14)
check "kit files belong to root" S "test -z \"\$(find $K \( -path $KV/user -o -path $KV/waydroid/waydroid.log \) -prune -o \( ! -user root -o -perm -o+w \) ! -type l -print | head -n 1)\""
LDD_CMD='for b in /System/Index/bin/awesome "$(readlink -f /System/Index/bin/Xorg)"; do echo "## $b"; ldd "$b" | sed "s/ (0x[0-9a-f]*)//"; done'
S "$LDD_CMD" > "$OUT/ldd-before.txt"
check "ldd before recorded" test -s "$OUT/ldd-before.txt"
S "ldd $K/cage/bin/cage $K/cage/bin/gobo-cage-hello" > "$OUT/ldd-cage.txt"
check "Cage and the client resolve every library" bash -c "! grep -q 'not found' '$OUT/ldd-cage.txt'"
check "the new libraries come from the kit's lib/private" bash -c "! grep -E 'libwlroots|libinput|libxkbcommon|libseat|libevdev|libdisplay-info' '$OUT/ldd-cage.txt' | grep -vq '$K/cage/\(bin/\.\./\)\?lib/private/'"

echo "== 1. GPU detection"
S 'rm -rf /tmp/android-fixtures && mkdir -p /tmp/android-fixtures'
tar -C "$repo/vm/android-fixtures" -cf - . | S 'tar xf - -C /tmp/android-fixtures'
for spec in "$repo"/vm/android-fixtures/*.gpu
do
   n=$(basename "$spec" .gpu)
   res=$(S "d=\$(mktemp -d); exp=\$(bash /tmp/android-fixtures/make-fixture.sh /tmp/android-fixtures/$n.gpu \$d);
           got=\$(GOBO_ANDROID_SYSROOT=\$d $K/bin/gobo-android-gpu | tr '\n' ' ' | sed 's/ \$//'); rm -rf \$d
           [ \"\$got\" = \"\$exp\" ] && echo same || echo \"expected: \$exp / got: \$got\"" | tr -d '\r')
   check "gpu fixture $n" test "$res" = same
   [ "$res" = same ] || echo "      $res"
done
gpu=$(S "$K/kit gpu" | tr -d '\r')
echo "$gpu" | sed 's/^/      VM: /'
check "gpu on the VM: vmwgfx -> sw" bash -c "echo '$gpu' | grep -qx 'driver=vmwgfx' && echo '$gpu' | grep -qx 'mode=sw' && echo '$gpu' | grep -q '^card=/dev/dri/card[0-9]'"

echo "== 2. start"
S 'chvt 7'; sleep 1
start=$(S "GOBO_CAGE_USER=lab $KC start 2>&1" | tr -d '\r'); echo "$start" | sed 's/^/      /'
sleep 3
check "seatd runs (kit)" S "GOBO_CAGE_USER=lab $KC status | grep -qx seatd=kit && test -S /run/seatd.sock"
check "Cage runs as lab" S "p=\$(cat /run/gobo-cage-test/user/cage.pid); [ \"\$(stat -c %U /proc/\$p)\" = lab ] && [ \"\$(readlink /proc/\$p/exe)\" = $K/cage/bin/cage ]"
check "test client runs" client_alive
check "VT 8 is active" test "$(active)" = tty8
check "client got a full-screen window" S 'grep -q ^configured /run/gobo-cage-test/user/cage.log'
check "software renderer (pixman) on the VM" S "grep -q 'renderer pixman' /run/gobo-cage-test/user/cage.log"
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt8-start.png")" > /dev/null 2>&1
check "screenshot of VT 8" test -s "$OUT/vt8-start.png"

echo "== 3. input on VT 8"
tap 1e; tap 30; tap 2e; sleep 1    # a b c
check "VirtualBox keyboard reaches the client (a b c)" test "$(nkeys a)$(nkeys b)$(nkeys c)" = 111
if S 'grep -q "keyboard pl$" /run/gobo-cage-test/user/cage.log'
then   # the desktop's layout is Polish: AltGr+a must give a-ogonek on VT 8 too
   key e0 38 1e 9e e0 b8; sleep 0.5
   check "Polish layout taken over: AltGr+a gives aogonek" S "grep -q '^key aogonek utf8=ą' /run/gobo-cage-test/user/cage.log"
else
   echo "      (desktop layout is not pl: Polish check skipped)"
fi
UINPUT_PY=$(cat <<'PY'
import os, fcntl, struct, time, sys
UI_SET_EVBIT, UI_SET_KEYBIT, UI_SET_RELBIT, UI_DEV_CREATE, UI_DEV_DESTROY = 0x40045564, 0x40045565, 0x40045566, 0x5501, 0x5502
kind = sys.argv[1]
fd = os.open("/dev/uinput", os.O_WRONLY | os.O_NONBLOCK)
fcntl.ioctl(fd, UI_SET_EVBIT, 1)                     # EV_KEY
if kind == "kbd":
    for k in range(1, 128): fcntl.ioctl(fd, UI_SET_KEYBIT, k)
    name = b"gobo-lab uinput keyboard"
else:
    fcntl.ioctl(fd, UI_SET_EVBIT, 2)                 # EV_REL
    fcntl.ioctl(fd, UI_SET_RELBIT, 0); fcntl.ioctl(fd, UI_SET_RELBIT, 1)
    for b in (0x110, 0x111, 0x112): fcntl.ioctl(fd, UI_SET_KEYBIT, b)
    fcntl.ioctl(fd, UI_SET_RELBIT, 8)                # REL_WHEEL
    name = b"gobo-lab uinput mouse"
os.write(fd, struct.pack("80sHHHHi", name, 3, 0x1234, 0x5678, 1, 0) + b"\0" * (4 * 64 * 4))
fcntl.ioctl(fd, UI_DEV_CREATE)
time.sleep(2.5)                                      # the compositor adds the device (hot-plug)
def ev(t, c, v): os.write(fd, struct.pack("llHHi", 0, 0, t, c, v))
def syn(): ev(0, 0, 0)
if kind == "kbd":
    for code in (16, 17):                            # q w
        ev(1, code, 1); syn(); ev(1, code, 0); syn(); time.sleep(0.1)
else:
    for i in range(10): ev(2, 0, 5); ev(2, 1, 3); syn(); time.sleep(0.02)
    ev(1, 0x110, 1); syn(); ev(1, 0x110, 0); syn(); time.sleep(0.1)
    ev(2, 8, -1); syn(); time.sleep(0.1)
time.sleep(1)
fcntl.ioctl(fd, UI_DEV_DESTROY)
os.close(fd)
PY
)
printf '%s\n' "$UINPUT_PY" | S 'cat > /tmp/gobo-uinput.py'
S 'modprobe uinput 2>/dev/null; python3 /tmp/gobo-uinput.py kbd'
sleep 1
check "hot-plugged keyboard is added by Cage" S "grep -q 'gobo-lab uinput keyboard' /run/gobo-cage-test/user/cage.log"
check "hot-plugged keyboard reaches the client (q w)" test "$(nkeys q)$(nkeys w)" = 11
S 'python3 /tmp/gobo-uinput.py mouse'
sleep 1
check "hot-plugged mouse: click reaches the client" S "grep -q '^button 272' /run/gobo-cage-test/user/cage.log"
check "hot-plugged mouse: scroll reaches the client" S "grep -q '^scroll axis=0' /run/gobo-cage-test/user/cage.log"
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt8-input.png")" > /dev/null 2>&1

echo "== 4. chvt 7/8 ten times"
loopfail=0
for i in $(seq 1 10)
do
   S 'chvt 7'; sleep 1
   [ "$(active)" = tty7 ] || { echo "      round $i: not on VT 7"; loopfail=1; }
   x_answers || { echo "      round $i: X does not answer"; loopfail=1; }
   cage_alive || { echo "      round $i: Cage died (on VT 7)"; loopfail=1; }
   S 'chvt 8'; sleep 1
   [ "$(active)" = tty8 ] || { echo "      round $i: not on VT 8"; loopfail=1; }
   cage_alive && client_alive || { echo "      round $i: Cage or client died (on VT 8)"; loopfail=1; }
   before=$(nkeys x); tap 2d; sleep 0.5
   [ "$(nkeys x)" = $((before + 1)) ] || { echo "      round $i: key x did not reach the client after the switch"; loopfail=1; }
done
check "10 rounds chvt 7/8 (X answers, Cage alive, keys reach the client)" test $loopfail = 0
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt8-after-switching.png")" > /dev/null 2>&1

echo "== 5. Ctrl+Alt+F7 / Ctrl+Alt+F8"
ctrl_alt_f 7; sleep 1.5
check "Ctrl+Alt+F7 in Cage -> desktop (VT 7)" test "$(active)" = tty7
check "X answers after Ctrl+Alt+F7" x_answers
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt7-desktop.png")" > /dev/null 2>&1
ctrl_alt_f 8; sleep 1.5
check "Ctrl+Alt+F8 on the desktop -> Cage (VT 8)" test "$(active)" = tty8
check "Cage alive after the key switches" cage_alive

echo "== 6. stop"
stop=$(S "GOBO_CAGE_USER=lab $KC stop 2>&1" | tr -d '\r'); echo "$stop" | sed 's/^/      /'
sleep 1
check "back on VT 7" test "$(active)" = tty7
check "no Cage, no client, no kit seatd left" S "! pgrep -f '${KPAT}cage/bin/' > /dev/null && GOBO_CAGE_USER=lab $KC status | grep -qx seatd=no"
check "VT 8 is free (no process holds tty8)" S "! ls -l /proc/[0-9]*/fd 2>/dev/null | grep -qE '/tty8\$'"
check "X answers after stop" x_answers
start2=$(S "GOBO_CAGE_USER=lab $KC start 2>&1" | tr -d '\r'); sleep 3
check "second start works" bash -c "[ \"\$(\"$here/ssh.sh\" 'cat /sys/class/tty/tty0/active' | tr -d '\r')\" = tty8 ]"
check "Cage alive after second start" cage_alive
S "GOBO_CAGE_USER=lab $KC stop" > /dev/null 2>&1; sleep 1
check "second stop clean" S "! pgrep -f '${KPAT}cage/bin/' > /dev/null && [ \"\$(cat /sys/class/tty/tty0/active)\" = tty7 ]"

echo "== 7. the desktop's programs are untouched"
S "$LDD_CMD" > "$OUT/ldd-after.txt"
check "ldd of awesome and Xorg identical before/after" cmp -s "$OUT/ldd-before.txt" "$OUT/ldd-after.txt"
check "nothing of Cage/wlroots/libinput/seatd in /System/Index" S "! ls /System/Index/lib /System/Index/bin | grep -qE 'wlroots|^libinput|^libseat|^seatd\$|^cage\$|libdisplay-info|libxkbcommon.so.1'"
check "X answers at the end" x_answers
if [ "$STAGE2" = 1 ]; then
# Stage 2: Android (Waydroid) from the kit.
#   8. the image from the host's mirror (kit images import: sha256 of each zip against its .sha256), check
#   9. port scan BEFORE: from an "outside" host = a network namespace on a veth link to the VM (the VM is
#      behind VirtualBox NAT, so the host itself reaches only the forwarded SSH port): every TCP port of the
#      VM's address, UDP 53/67, and Android's address 192.168.240.x routed through the VM
#  10. kit start (software rendering): binderfs, GOBO_ANDROID, container RUNNING, Cage on VT 8, Android boots
#      (sys.boot_completed) to the launcher; screenshot of VT 8
#  11. Android's network: address on eth0 (waydroid0's net), ping and a DNS lookup to the internet
#  12. port scan WHILE Android runs = BEFORE; nothing of Waydroid listens outside waydroid0
#  13. F7/F8 ten times: X answers, Cage + Android's session + the container alive after each
#  14. kit stop: chain, container, Cage, binderfs, dnsmasq, waydroid0 gone, IP forwarding and device modes
#      back, VT 7; port scan AFTER = BEFORE; start again works, stop again clean
#  15. window mode (kit start --window): Cage as a window on the desktop with Android inside; stop clean
#  16. ldd of awesome/Xorg unchanged, system Python still has no gi; numbers (disk, RAM, idle CPU)
# Kit 2.1 (hotfix, docs/briefs/0.13.1-stage2-hotfix-kit21.md):
#  10/14 + Cage on VT 8 uses ONE output (cage.log "gobo: using output"); lxc.log readable (0644); no
#        "post-stop" hook error in waydroid.log at stop
#  17. start options: parsing (gpu/sw, --output, --window, --gralloc, --no-modifiers, --no-camera) and wrong
#      monitor names refused at once (nothing started) with the list of monitors
#  18. the flicker switches end to end: start sw --no-camera --no-modifiers (cameras out of the container,
#      Cage without modifiers, options recorded); while VT 7 is in front Android cannot reach the screen
#      (the CRTC shows X's framebuffer, nobody holds /dev/fb0); kit report; gpu --gralloc/--no-modifiers
#      properties (container service only)
#  19. Cage's log rotation (gobo-cage-run with a stand-in Cage that writes 3 MB)
# Two monitors: not testable in this lab (VirtualBox headless + vmwgfx never reports Virtual-2 connected,
# with setvideomodehint or setscreenlayout). Checked once by hand: kit start --output Virtual-2 while Virtual-2 is
# disconnected -> "gobo: using output Virtual-1 (wanted: Virtual-2)" (HANDOFF 2026-12-01 kit 2.1).
AH="$K/kit"
# a command inside Android: nsenter into the container's init (independent of lxc-attach, which "kit shell"
# uses and section 11 checks once)
ashell() {
   S "p=\$(LD_LIBRARY_PATH=$K/lxc/lib $K/lxc/bin/lxc-info -P $KV/waydroid/lxc -n waydroid -pH 2>/dev/null)
      [ -n \"\$p\" ] && timeout 30 nsenter -t \$p -a -- /system/bin/sh -c 'PATH=/system/bin:/system/xbin; $1' 2>/dev/null" | tr -d '\r'
}
has_focus_launcher() { ashell 'dumpsys window' | grep -q 'mCurrentFocus=.*[Ll]auncher'; }
pulse_in_container() { ashell 'ls -l /run/xdg/pulse/native' | grep -q '^s'; }
booted() { [ "$(ashell 'getprop sys.boot_completed')" = 1 ]; }
wait_boot() {   # wait_boot <seconds>
   local i
   for i in $(seq 1 $(($1 / 5))); do booted && return 0; sleep 5; done
   return 1
}
android_alive() {
   S "$K/kit status" | grep -q '^container=RUNNING' &&
   S "pgrep -u lab -f '$K/waydroid/lib/waydroid/waydroid.py' > /dev/null"
}
SCAN_PY=$(cat <<'PY'
import socket, sys, selectors, errno
host, extra = sys.argv[1], sys.argv[2:]
def tcp_scan(h, ports, timeout=0.4, batch=500):
    open_ = []
    ports = list(ports)
    for i in range(0, len(ports), batch):
        sel = selectors.DefaultSelector(); socks = {}
        for p in ports[i:i + batch]:
            s = socket.socket(); s.setblocking(False)
            r = s.connect_ex((h, p))
            if r in (0, errno.EINPROGRESS):
                sel.register(s, selectors.EVENT_WRITE, p); socks[s] = p
            else:
                s.close()
        import time; end = time.time() + timeout
        while socks and time.time() < end:
            for key, _ in sel.select(max(0, end - time.time())):
                s = key.fileobj
                if s.getsockopt(socket.SOL_SOCKET, socket.SO_ERROR) == 0:
                    open_.append(key.data)
                sel.unregister(s); s.close(); del socks[s]
        for s in list(socks): sel.unregister(s); s.close()
    return sorted(open_)
def udp_probe(h, port, payload):
    s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM); s.settimeout(1.5)
    try:
        s.sendto(payload, (h, port)); s.recvfrom(512); return "answer"
    except socket.timeout: return "none"
    except OSError as e: return "refused" if e.errno == errno.ECONNREFUSED else "error"
dns = b"\x12\x34\x01\x00\x00\x01\x00\x00\x00\x00\x00\x00\x07example\x03com\x00\x00\x01\x00\x01"
print("tcp-open", host, ",".join(map(str, tcp_scan(host, range(1, 65536)))) or "none")
print("udp53", host, udp_probe(host, 53, dns))
print("udp67", host, udp_probe(host, 67, b"\x01" + b"\x00" * 239))
for a in extra:
    print("tcp-open", a, ",".join(map(str, tcp_scan(a, [22, 53, 80, 443, 5037, 5555, 8080] + list(range(1, 1025))))) or "none")
PY
)
printf '%s\n' "$SCAN_PY" | S 'cat > /tmp/gobo-scan.py'
scan() {   # scan <label>: from the namespace "gobo-outside" (10.99.0.2) to the VM (10.99.0.1)
   S 'ip netns list | grep -q gobo-outside || {
         ip netns add gobo-outside && ip link add gobo-vout type veth peer name gobo-vin &&
         ip link set gobo-vin netns gobo-outside && ip addr add 10.99.0.1/24 dev gobo-vout && ip link set gobo-vout up &&
         ip netns exec gobo-outside ip addr add 10.99.0.2/24 dev gobo-vin && ip netns exec gobo-outside ip link set gobo-vin up &&
         ip netns exec gobo-outside ip link set lo up &&
         ip netns exec gobo-outside ip route add 192.168.240.0/24 via 10.99.0.1; }'
   S "ip netns exec gobo-outside python3 /tmp/gobo-scan.py 10.99.0.1 \$(ip -4 -o addr show 2>/dev/null | awk '\$4 ~ /^192\\.168\\.240\\./ { sub(\"/.*\", \"\", \$4); print \$4 }' | head -n 1) 192.168.240.112" |
      tr -d '\r' | grep -v '^tcp-open 192.168.240.1 ' > "$OUT/scan-$1.txt"
   sed "s/^/      $1: /" "$OUT/scan-$1.txt"
}
scan_down() { S 'ip netns del gobo-outside 2>/dev/null; ip link del gobo-vout 2>/dev/null; true'; }
listen_out() {  # sockets of the kit's processes listening on non-loopback, non-waydroid0 addresses
   S "ss -Hlntup 2>/dev/null | grep -E 'dnsmasq|python3|lxc' | awk '{print \$5}' | grep -v -E '^(127\\.|192\\.168\\.240\\.1:|\\[::1\\])|%waydroid0:' || true" | tr -d '\r'
}

echo "== 8. the Android image (from the host's mirror, as the owner's --images path)"
if ! S 'test -f /Data/Variable/tmp/android-mirror/lineage-20.0-20260927-VANILLA-waydroid_x86_64-system.zip'
then
   S 'mkdir -p /Data/Variable/tmp/android-mirror'
   for f in "$MIRROR"/*.zip "$MIRROR"/*.zip.sha256; do S "cat > '/Data/Variable/tmp/android-mirror/$(basename "$f")'" < "$f"; done
fi
check "kit images import (sha256 of both zips checked)" S "$K/kit images import /Data/Variable/tmp/android-mirror > /dev/null 2>&1"
check "kit images check" S "$K/kit images check | grep -q '^images: ok'"
S "cat $KI/SOURCE $KI/SHA256SUMS" | sed 's/^/      /'

echo "== 9. port scan before Android"
scan before
check "scan before: done" test -s "$OUT/scan-before.txt"
S 'cat /proc/sys/net/ipv4/ip_forward' | tr -d '\r' > "$OUT/ipfwd-before.txt"
S 'stat -L -c "%a %n" /dev/dri/renderD* /dev/fb* 2>/dev/null' | tr -d '\r' > "$OUT/devmodes-before.txt"
S 'iptables -S; for t in nat mangle; do iptables -t $t -S 2>/dev/null | grep -v "^-P [A-Z]* ACCEPT$"; done' | tr -d '\r' > "$OUT/iptables-before.txt"

echo "== 10. start Android (software rendering) on VT 8"
S 'chvt 7'; sleep 1
wl0=$(S "wc -l < $KV/waydroid/waydroid.log 2>/dev/null || echo 0" | tr -d '\r')
t0=$(date +%s)
start=$(S "GOBO_CAGE_USER=lab $K/kit start 2>&1" | tr -d '\r' | grep -v GIRepository-CRITICAL); echo "$start" | sed 's/^/      /'
st=$(S "$K/kit status" | tr -d '\r')
check "binderfs mounted" bash -c "echo '$st' | grep -qx binderfs=mounted"
check "GOBO_ANDROID loaded" S 'iptables -L GOBO_ANDROID -n > /dev/null && iptables -L GOBO_ANDROID_FWD -n > /dev/null && iptables -t nat -L GOBO_ANDROID -n > /dev/null'
check "Cage runs as lab on VT 8 with Android's client" S "grep -q 'client android' /run/gobo-cage-test/user/cage.log && [ \"\$(cat /sys/class/tty/tty0/active)\" = tty8 ]"
check "VT 8 uses one monitor: Cage's one-output patch chose Virtual-1 (wanted: auto)" S "grep -q 'gobo: using output Virtual-1 (wanted: auto)' /run/gobo-cage-test/user/cage.log && grep -q 'output auto' /run/gobo-cage-test/user/cage.log"
check "software rendering: Cage pixman, Android gralloc default + swiftshader" S "grep -q 'renderer pixman' /run/gobo-cage-test/user/cage.log && grep -q '^ro.hardware.gralloc=default' $KV/waydroid/waydroid_base.prop && grep -q '^ro.hardware.egl=swiftshader' $KV/waydroid/waydroid_base.prop"
for i in $(seq 1 24); do S "$K/kit status" | grep -q '^container=RUNNING' && break; sleep 5; done
check "container RUNNING" S "$K/kit status | grep -qx container=RUNNING"
check "lxc.log readable (0644) for kit log / kit report" S "[ \"\$(stat -c %a /run/gobo-android/lxc.log)\" = 644 ]"
check "Android boots (sys.boot_completed=1, within 8 min)" wait_boot 480
boot_s=$(( $(date +%s) - t0 ))
echo "      boot to sys.boot_completed: ${boot_s} s"
for i in $(seq 1 24); do ashell 'dumpsys window' | grep -q 'mCurrentFocus=.*[Ll]auncher' && break; sleep 5; done
check "the launcher (home screen) has the focus" has_focus_launcher
sleep 5
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt8-android-home.png")" > /dev/null 2>&1
check "screenshot of VT 8 (Android home screen)" test "$(stat -c %s "$OUT/vt8-android-home.png" 2> /dev/null || echo 0)" -gt 20000
ashell 'dumpsys window' | grep -m 1 'mCurrentFocus' | sed 's/^ */      focus: /'

echo "== 11. Android's network"
aip=$(ashell 'ip -4 -o addr show eth0' | awk '{print $4}' | head -n 1)
echo "      Android eth0: $aip"
check "Android has an address on waydroid0's net (192.168.240.x)" bash -c "echo '$aip' | grep -q '^192\\.168\\.240\\.'"
r=$(ashell 'ping -c 2 -W 3 1.1.1.1'); echo "$r" | tail -n 2 | sed 's/^/      /'
check "Android reaches the internet (ping 1.1.1.1 through waydroid0 and the VM's NAT)" bash -c "echo '$r' | grep -q ' [12] received'"
r=$(ashell 'ping -c 1 -W 5 f-droid.org'); echo "$r" | head -n 2 | sed 's/^/      /'
check "DNS from Android (f-droid.org resolves through Waydroid's dnsmasq and answers)" bash -c "echo '$r' | grep -q 'bytes from'"
check "kit shell (lxc-attach) runs a command in Android" bash -c "\"$here/ssh.sh\" 'timeout 30 $K/kit shell getprop sys.boot_completed 2>/dev/null' | tr -d '\r' | grep -qx 1"
check "the user's PulseAudio socket is in the container (Android's sound path)" pulse_in_container

echo "== 12. port scan while Android runs"
scan during
check "scan while Android runs = before (VM's TCP ports, UDP 53/67, Android's address routed through the VM)" cmp -s "$OUT/scan-before.txt" "$OUT/scan-during.txt"
lo=$(listen_out); echo "      listening outside waydroid0: ${lo:-nothing}"
check "nothing of Waydroid listens outside 127.0.0.1/waydroid0" test -z "$lo"

echo "== 13. F7/F8 ten times with Android running"
loopfail=0
for i in $(seq 1 10)
do
   S 'chvt 7'; sleep 1
   [ "$(active)" = tty7 ] || { echo "      round $i: not on VT 7"; loopfail=1; }
   x_answers || { echo "      round $i: X does not answer"; loopfail=1; }
   S 'chvt 8'; sleep 1
   [ "$(active)" = tty8 ] || { echo "      round $i: not on VT 8"; loopfail=1; }
   cage_alive && android_alive || { echo "      round $i: Cage or Android died"; loopfail=1; }
done
check "10 rounds F7/F8: X answers, Cage + Android alive" test $loopfail = 0
check "Android still booted after the switches" booted
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt8-android-after-switching.png")" > /dev/null 2>&1

echo "== measurements (Android idle on the launcher)"
S "du -sh $KI $KV/waydroid $KV/user $K/lxc $K/waydroid $K/cage 2>/dev/null; du -sh --apparent-size $KV/user/lab/waydroid/data 2>/dev/null" | tr -d '\r' | sed 's/^/      disk: /'
S 'cg=/sys/fs/cgroup/lxc.payload.waydroid; [ -d $cg ] || cg=$(ls -d /sys/fs/cgroup/lxc.payload* 2>/dev/null | head -n 1)
   echo "container memory.current: $(( $(cat $cg/memory.current 2>/dev/null || echo 0) / 1048576 )) MiB (anon $(( $(sed -n "s/^anon //p" $cg/memory.stat) / 1048576 )) MiB, file cache $(( $(sed -n "s/^file //p" $cg/memory.stat) / 1048576 )) MiB, peak $(( $(cat $cg/memory.peak 2>/dev/null || echo 0) / 1048576 )) MiB)"
   u1=$(sed -n "s/^usage_usec //p" $cg/cpu.stat); t1=$(date +%s%N); sleep 30
   u2=$(sed -n "s/^usage_usec //p" $cg/cpu.stat); t2=$(date +%s%N)
   echo "container idle CPU over 30 s: $(( (u2 - u1) * 1000 / ((t2 - t1) / 1000) / 10 )).$(( ((u2 - u1) * 1000 / ((t2 - t1) / 1000)) % 10 )) % of one CPU"
   echo "session + service (python, host side) RSS: $(ps -C python3 -o rss= | awk "{s+=\$1} END {print int(s/1024)}") MiB"
   free -m | sed -n 2p | awk "{print \"VM memory used: \" \$3 \" MiB of \" \$2}"' | tr -d '\r' | sed 's/^/      /' | tee "$OUT/measure.txt"

echo "== 14. stop"
stop=$(S "GOBO_CAGE_USER=lab $K/kit stop 2>&1" | tr -d '\r' | grep -v GIRepository-CRITICAL); echo "$stop" | sed 's/^/      /'
sleep 1
st=$(S "$K/kit status" | tr -d '\r')
check "back on VT 7" test "$(active)" = tty7
check "container stopped, service and kit bus gone" bash -c "echo '$st' | grep -qx container=STOPPED && echo '$st' | grep -qx service=no && echo '$st' | grep -qx bus=no"
check "GOBO_ANDROID chains gone (filter, nat, mangle)" S '! iptables-save | grep -q GOBO_ANDROID'
check "binderfs unmounted, /dev/anbox-* links gone" S '! mountpoint -q /dev/binderfs && ! ls -d /dev/anbox-binder /dev/anbox-vndbinder /dev/anbox-hwbinder > /dev/null 2>&1'
check "no Cage, Waydroid, dnsmasq of the kit, waydroid0 gone" S "! pgrep -f '$KPAT' > /dev/null && ! pgrep -f '[d]nsmasq.*waydroid0' > /dev/null && [ ! -e /sys/class/net/waydroid0 ]"
check "rootfs and images unmounted" S "! grep -q '$MNT' /proc/mounts"
check "IP forwarding as before" test "$(S 'cat /proc/sys/net/ipv4/ip_forward' | tr -d '\r')" = "$(cat "$OUT/ipfwd-before.txt")"
check "device modes as before (render node, framebuffer)" test "$(S 'stat -L -c "%a %n" /dev/dri/renderD* /dev/fb* 2>/dev/null' | tr -d '\r')" = "$(cat "$OUT/devmodes-before.txt")"
S 'iptables -S; for t in nat mangle; do iptables -t $t -S 2>/dev/null | grep -v "^-P [A-Z]* ACCEPT$"; done' | tr -d '\r' > "$OUT/iptables-after.txt"
check "iptables rules identical to before (nat/mangle: no rules; their empty tables stay loaded)" cmp -s "$OUT/iptables-before.txt" "$OUT/iptables-after.txt"
check "no 'post-stop' hook error (status 126) in waydroid.log at this stop" S "tail -n +\$(( ${wl0:-0} + 1 )) $KV/waydroid/waydroid.log | grep -c . > /dev/null && ! tail -n +\$(( ${wl0:-0} + 1 )) $KV/waydroid/waydroid.log | grep -qE 'post-stop|status 126'"
check "waydroid.log back to 0644 (root's) after stop" S "[ \"\$(stat -c %a $KV/waydroid/waydroid.log)\" = 644 ]"
check "VT 8 shows the note 'Android is not running'" S 'test -c /dev/tty8 && ! ls -l /proc/[0-9]*/fd 2>/dev/null | grep -qE "/tty8$"'
scan after
check "scan after stop = before" cmp -s "$OUT/scan-before.txt" "$OUT/scan-after.txt"
check "X answers after stop" x_answers
t0=$(date +%s)
S "GOBO_CAGE_USER=lab $K/kit start > /dev/null 2>&1"
check "second start: Android boots again" wait_boot 300
echo "      second boot: $(( $(date +%s) - t0 )) s"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
check "second stop clean" S "! pgrep -f '$KPAT' > /dev/null && ! iptables-save | grep -q GOBO_ANDROID && ! grep -q '$MNT' /proc/mounts && [ \"\$(cat /sys/class/tty/tty0/active)\" = tty7 ]"

echo "== 15. window mode (Cage as a window on the desktop)"
win=$(S "GOBO_CAGE_USER=lab $K/kit start --window 40,40,900,600 2>&1" | tr -d '\r' | grep -v GIRepository-CRITICAL); echo "$win" | sed 's/^/      /'
check "Cage started as a window" bash -c "echo '$win' | grep -q 'started as a window'"
wid=$(echo "$win" | sed -n 's/.*started as a window on .*(pid [0-9]*, window \([0-9]*\),.*/\1/p' | head -n 1)
win_geom() { L "for _, c in ipairs(client.get()) do if c.window == ${wid:-0} then local g = c:geometry(); return g.x .. \",\" .. g.y .. \",\" .. g.width .. \",\" .. g.height .. \",\" .. c.border_width end end return \"none\""; }
echo "      window $wid: $(win_geom | tail -n 1)"
check "the window is placed (900x600 at 40,40, no border, no title bar)" bash -c "echo '$(win_geom)' | grep -q '40,40,900,600,0'"
check "still on VT 7 (the desktop)" test "$(active)" = tty7
check "Android boots inside the window" wait_boot 300
sleep 8
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/vt7-android-window.png")" > /dev/null 2>&1
check "screenshot of the desktop with Android's window" test "$(stat -c %s "$OUT/vt7-android-window.png" 2> /dev/null || echo 0)" -gt 20000
check "X answers with the window open" x_answers
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
check "window mode stop clean (no window, nothing left)" bash -c "echo '$(win_geom)' | grep -q none && ! \"$here/ssh.sh\" \"pgrep -f '$KPAT' > /dev/null\""
scan_down

echo "== 17. start options and monitor names (kit 2.1)"
pstart() { S "$K/bin/gobo-android parse-start $1 2>&1" < /dev/null | tr -d '\r'; }
popt_ok=0
while IFS='|' read -r args want
do
   got=$(pstart "$args")
   if [ "$got" = "$want" ]; then echo "      ok: $args"; else echo "      WRONG: '$args' -> '$got' (want '$want')"; popt_ok=1; fi
done <<'TABLE'
|force= where= output= images= gralloc= nomod= nocamera= camera=
gpu --gralloc minigbm_gbm_mesa|force=gpu where= output= images= gralloc=minigbm_gbm_mesa nomod= nocamera= camera=
gpu --no-modifiers --no-camera|force=gpu where= output= images= gralloc= nomod=1 nocamera=1 camera=
--no-camera|force= where= output= images= gralloc= nomod= nocamera=1 camera=
--camera|force= where= output= images= gralloc= nomod= nocamera= camera=1
--output eDP-1|force= where= output=eDP-1 images= gralloc= nomod= nocamera= camera=
sw --window DP-3|force=sw where=DP-3 output= images= gralloc= nomod= nocamera= camera=
--window 0,0,1280,800 gpu --gralloc gbm|force=gpu where=0,0,1280,800 output= images= gralloc=gbm nomod= nocamera= camera=
TABLE
for bad_args in "sw --gralloc minigbm_gbm_mesa" "--gralloc foo" "--output DP-3 --window DP-3" "--window 1,2" "--output 'a;b'" "gpu sw" "--no-such-option" "--camera --no-camera"
do
   r=$(pstart "$bad_args")
   if echo "$r" | grep -q '^gobo-android: '; then echo "      refused: $bad_args ($r)"; else echo "      NOT refused: $bad_args -> $r"; popt_ok=1; fi
done
check "start options parsed (8 good, 8 refused with a message)" test $popt_ok = 0
outs=$(S "$K/kit outputs" | tr -d '\r'); echo "$outs" | sed 's/^/      /'
check "kit outputs lists the card's connectors (Virtual-1 connected)" bash -c "echo '$outs' | grep -qx 'Virtual-1 connected'"
# refused_fast <text> <text>: $r has both, the refusal took <= 10 s ($t0..$t1) and nothing was started
refused_fast() { printf '%s\n' "$r" | grep -qF -- "$1" && printf '%s\n' "$r" | grep -qF -- "$2" && [ $((t1 - t0)) -le 10 ] && S "$K/kit status" | tr -d '\r' | grep -qx binderfs=no; }
t0=$(date +%s); r=$(S "GOBO_CAGE_USER=lab $K/kit start --output HDMI-9 2>&1" | tr -d '\r'); t1=$(date +%s)
echo "$r" | sed 's/^/      /'
check "start --output HDMI-9 (no such connector): refused at once with the connector list, nothing started" refused_fast "no monitor connector 'HDMI-9'" "Virtual-1 connected"
t0=$(date +%s); r=$(S "GOBO_CAGE_USER=lab $K/kit start --window DP-9 2>&1" | tr -d '\r'); t1=$(date +%s)
echo "$r" | sed 's/^/      /'
check "start --window DP-9 (unknown to X): refused at once with the connected monitors, nothing started" refused_fast "monitor 'DP-9' is unknown" "Virtual-1"
t0=$(date +%s); r=$(S "GOBO_CAGE_USER=lab $K/kit start --window Virtual-2 2>&1" | tr -d '\r'); t1=$(date +%s); echo "$r" | sed 's/^/      /'
check "start --window Virtual-2 (disconnected): refused, says disconnected" refused_fast "monitor 'Virtual-2' is disconnected" "Virtual-1"

echo "== 18. flicker switches end to end, VT 7 in front, kit report (kit 2.1)"
S 'test -e /dev/video9 || mknod -m 660 /dev/video9 c 1 3'   # a stand-in camera (= /dev/null) for --no-camera
S "GOBO_CAGE_USER=lab $K/kit start sw --no-camera --no-modifiers 2>&1" | tr -d '\r' | grep -v GIRepository-CRITICAL | sed 's/^/      /'
check "--no-camera: no /dev/video* in the container's device list" S "test -s $KV/waydroid/lxc/waydroid/config_nodes && ! grep -q /dev/video $KV/waydroid/lxc/waydroid/config_nodes && grep -q /dev/dri $KV/waydroid/lxc/waydroid/config_nodes"
check "--no-modifiers: Cage runs with WLR_DRM_NO_MODIFIERS=1 and INTEL_DEBUG=noccs (wlroots: modifiers disabled)" S "grep -q 'no-modifiers 1, INTEL_DEBUG noccs' /run/gobo-cage-test/user/cage.log && grep -q 'WLR_DRM_NO_MODIFIERS set, disabling modifiers' /run/gobo-cage-test/user/cage.log"
check "the options of this start are recorded" S "grep -q 'args: sw --no-camera --no-modifiers;.*no-modifiers no-camera screen=8 output=auto' /run/gobo-android/start-options"
check "Android boots with --no-camera --no-modifiers" wait_boot 300
S 'chvt 7'; sleep 3
# while VT 7 is in front: the screen shows X's framebuffer (drm debugfs), and nothing holds the framebuffer device
dbg=$(S 'f=$(ls /sys/kernel/debug/dri/*/state 2>/dev/null | head -n 1); [ -n "$f" ] || { echo nodebugfs; exit 0; }
         d=$(dirname $f); for i in 1 2 3; do awk "/^plane\\[/{p=\$0} /fb=/{print p, \$0}" $f | head -n 1; sleep 2; done
         id=$(awk "/fb=[1-9]/{sub(/.*fb=/,\"\"); print; exit}" $f); grep -A 3 "^framebuffer\\[$id\\]" $d/framebuffer 2>/dev/null | grep "allocated by"' | tr -d '\r')
echo "$dbg" | sed 's/^/      /'
if echo "$dbg" | grep -q nodebugfs; then echo "      (no DRM debugfs in this kernel: the framebuffer owner cannot be read; the fd check below still runs)"
else check "VT 7 in front with Android running: the screen shows Xorg's framebuffer, not Cage's" bash -c "echo '$dbg' | grep -q 'allocated by = Xorg'"
fi
fb=$(S 'ls -l /proc/[0-9]*/fd 2>/dev/null | grep -E "/dev/fb[0-9]" | head -n 3' | tr -d '\r')
check "VT 7 in front: no process (Android included) holds /dev/fb* open" test -z "$fb"
rep_out=$(S "GOBO_CAGE_USER=lab $K/kit report 2>&1" | tr -d '\r'); echo "      $rep_out"
rf=$(echo "$rep_out" | sed -n 's/^report: \(\/[^ ]*\) .*/\1/p')
check "kit report: one file in lab's Documents (0.13.2: not the Desktop), owned by lab" S "[ -f '$rf' ] && [ \"\$(stat -c %U '$rf')\" = lab ] && case '$rf' in /Users/lab/Documents/android-kit-report-*.txt) true ;; *) false ;; esac"
check "kit report: every section there (status, gpu, options, cage/container/waydroid/lxc/seatd logs, dmesg, xrandr)" S "for h in 'kit status' 'kit gpu' 'monitor connectors' 'options of the last start' 'cage.log (last' 'container.log' 'waydroid.log' 'lxc.log' 'seatd.log' 'dmesg |' 'xrandr'; do grep -q \"^===== \$h\" '$rf' || { echo missing \$h; exit 1; }; done; grep -q 'Virtual-1 connected' '$rf' && grep -q 'gobo: using output' '$rf' && ! sed -n '/^===== lxc.log/,/^===== seatd/p' '$rf' | grep -q 'cannot open'"
check "kit report: no secrets (no key or password lines)" S "! grep -qiE 'PRIVATE KEY|password|passwd' '$rf'"
S "rm -f '$rf'"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
S 'rm -f /dev/video9'
check "stop after the switches clean" S "! pgrep -f '$KPAT' > /dev/null && ! iptables-save | grep -q GOBO_ANDROID && ! grep -q '$MNT' /proc/mounts"
# gpu mode's properties (container service only: no Cage, no Android session)
r=$(S "$K/bin/gobo-android-helper binderfs mount > /dev/null && $K/bin/gobo-android-helper container start gpu /dev/dri/renderD128 gralloc=minigbm_gbm_mesa nomod 2>&1; grep -E '^(ro.hardware.gralloc|debug.mesa.intel.debug)=' $KV/waydroid/waydroid_base.prop; $K/bin/gobo-android-helper container stop > /dev/null 2>&1; $K/bin/gobo-android-helper binderfs unmount > /dev/null 2>&1" | tr -d '\r' | grep -v GIRepository)
echo "$r" | sed 's/^/      /'
check "gpu --gralloc minigbm_gbm_mesa --no-modifiers: Android's properties set" bash -c "echo '$r' | grep -qx 'ro.hardware.gralloc=minigbm_gbm_mesa' && echo '$r' | grep -qx 'debug.mesa.intel.debug=noccs'"
r=$(S "$K/bin/gobo-android-helper binderfs mount > /dev/null && $K/bin/gobo-android-helper container start gpu /dev/dri/renderD128 2>&1; grep -E '^(ro.hardware.gralloc|debug.mesa.intel.debug)=' $KV/waydroid/waydroid_base.prop; $K/bin/gobo-android-helper container stop > /dev/null 2>&1; $K/bin/gobo-android-helper binderfs unmount > /dev/null 2>&1" | tr -d '\r' | grep -v GIRepository)
check "plain gpu start again: Waydroid's default gralloc (gbm), no noccs property left" bash -c "echo '$r' | grep -qx 'ro.hardware.gralloc=gbm' && ! echo '$r' | grep -q debug.mesa"
nothing_left() { S "for i in 1 2 3 4 5 6 7 8 9 10; do pgrep -f '$KPAT' > /dev/null || break; sleep 1; done; pgrep -af '$KPAT' | head -n 3; ! pgrep -f '$KPAT' > /dev/null && ! mountpoint -q /dev/binderfs" && S "$K/kit status" | tr -d '\r' | grep -qx service=no; }
check "nothing left after the gpu property checks" nothing_left

echo "== 19. Cage's log rotation (kit 2.1)"
S 'd=/Data/Variable/tmp/gobo-rot; rm -rf $d; mkdir -p $d/cage/bin $d/run; cat > $d/cage/bin/cage; chmod 755 $d/cage/bin/cage' <<'FAKE'
#!/bin/sh
# stand-in Cage for the log rotation test: 30000 lines of about 100 bytes (3 MB) on stderr
awk 'BEGIN { x = sprintf("%88s", ""); gsub(/ /, "x", x); for (i = 0; i < 30000; i++) printf("line %06d %s\n", i, x) > "/dev/stderr" }'
FAKE
r=$(S "d=/Data/Variable/tmp/gobo-rot; GOBO_CAGE_DIR=\$d/run WLR_RENDERER=pixman timeout 60 sh $K/bin/gobo-cage-run \$d/cage x11 hello; sleep 1
       echo \"log=\$(stat -c %s \$d/run/cage.log) old=\$(stat -c %s \$d/run/cage.log.1 2>/dev/null || echo 0) last=\$(tail -n 1 \$d/run/cage.log | cut -c1-11 | tr ' ' _) fifo=\$(ls \$d/run | grep -c fifo)\"; rm -rf \$d" | tr -d '\r')
echo "      $r"
rlog=$(echo "$r" | sed -n 's/.*log=\([0-9]*\) .*/\1/p'); rold=$(echo "$r" | sed -n 's/.*old=\([0-9]*\) .*/\1/p')
check "Cage's log: at 1 MB it moves to cage.log.1 and cage.log starts again (3 MB written: both about 1 MB at most, the last line kept)" \
   bash -c "[ '${rlog:-0}' -gt 0 ] && [ '${rlog:-0}' -le 1048700 ] && [ '${rold:-0}' -ge 1048576 ] && [ '${rold:-0}' -le 1048700 ] && echo '$r' | grep -q 'last=line_029999 fifo=0'"

if S "test -x $K/bin/gobo-android-fdroid"
then
# Kit 3 (stage 3, docs/briefs/0.13.1-stage3-fdroid.md): F-Droid, apps, Settings > Installed apps, camera,
# notifications. The F-Droid downloads come from f-droid.org (internet in the VM); the two test apps:
# org.billthefarmer.notes (Notes, 242 kB) through F-Droid, org.billthefarmer.editor (Editor, 262 kB) from a local
# .apk (work/fdroid-dl/, downloaded once on the host from f-droid.org).
#  20. APK check: gobo-apk-verify on the real F-Droid APK (certificate = F-Droid's), one changed byte, a
#      changed signing block, another app's certificate: refused
#  21. offline first start: no F-Droid kept, f-droid.org unreachable -> clear error, nothing kept or installed,
#      Android starts anyway; stop
#  22. first start online: downloaded, checked, kept; installed as soon as Android is ready; F-Droid may install
#  23. F-Droid opens and refreshes its index (its database fills)
#  24. an app from F-Droid (kit apps install <package> -> F-Droid's page -> Install -> Android's confirm)
#  25. an app from a local .apk (kit apps install FILE, read as the user); apps list shows both; a file the
#      user cannot read, a non-APK and a system app's uninstall are refused
#  26. Settings > Installed apps (the repository's installed.lua in the VM's Settings, as lab): Android rows
#      with the pill, Install .apk..., Uninstall through the page (confirm -> sudo -A kit apps uninstall);
#      screenshot; after stop: rows greyed + the note; screenshot
#  27. kept F-Droid file damaged + offline: refused, nothing installed; online again: fetched anew, installed
#  28. upgrade survival: kit 3 unpacked over itself + stop/start: F-Droid and the test app still there
#  29. camera: the decision rule on fixtures (ThinkPad-like, busy, YUYV-only, none) and on a real kernel node
#      (vivid: a YUYV-only capture node + a metadata node -> none, with the reasons); --no-camera and --camera
#  30. notifications: noted only (Waydroid's bridge; see the comment there)
#  31. window mode on a monitor name (--window Virtual-1, kit 2.2's helper): placed on that screen's work area
FDAPK="$repo/work/fdroid-dl/org.fdroid.fdroid_2000053.apk"
EDAPK="$repo/work/fdroid-dl/org.billthefarmer.editor_198.apk"
PIN=43238d512c1e5eb2d6569f4a3afbf5523418b82e0a3ed1552770abb9a9c9ccab
atap() { ashell "input tap $1 $2" > /dev/null; }
afocus() { ashell 'dumpsys window' | grep -m 1 mCurrentFocus; }
shot() { "$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$OUT/$1")" > /dev/null 2>&1; }
user_apps() { ashell 'cmd package list packages -3' | sed -n 's/^package://p' | sort | tr '\n' ' '; }
offline() { S 'iptables -I OUTPUT 1 -p tcp -m multiport --dports 80,443 -m comment --comment gobo-lab-offline -j REJECT && ip6tables -I OUTPUT 1 -p tcp -m multiport --dports 80,443 -m comment --comment gobo-lab-offline -j REJECT 2>/dev/null; true'; }
online() { S 'while iptables -D OUTPUT -p tcp -m multiport --dports 80,443 -m comment --comment gobo-lab-offline -j REJECT 2>/dev/null; do :; done; while ip6tables -D OUTPUT -p tcp -m multiport --dports 80,443 -m comment --comment gobo-lab-offline -j REJECT 2>/dev/null; do :; done; true'; }

echo "== 20. the APK check (gobo-apk-verify)"
S 'mkdir -p /Data/Variable/tmp/s3t && rm -f /Data/Variable/tmp/s3t/*'
S 'cat > /Data/Variable/tmp/s3t/fdroid.apk' < "$FDAPK"
S 'cat > /Data/Variable/tmp/s3t/editor.apk' < "$EDAPK"
S 'cd /Data/Variable/tmp/s3t && python3 - <<PY
d = bytearray(open("fdroid.apk", "rb").read())
a = bytearray(d); a[5000] ^= 1; open("byte.apk", "wb").write(a)
import struct
e = d.rfind(b"PK\x05\x06"); cd = struct.unpack("<I", d[e + 16:e + 20])[0]; st = cd - struct.unpack("<Q", d[cd - 24:cd - 16])[0] - 8
b = bytearray(d); b[st + 400] ^= 1; open("sigblock.apk", "wb").write(b)
PY'
V="python3 -I $K/bin/gobo-apk-verify"
r=$(S "$V /Data/Variable/tmp/s3t/fdroid.apk $PIN 2>&1" | tr -d '\r'); echo "      $r"
check "F-Droid 2.0.3: signature verified, certificate = F-Droid's ($PIN)" bash -c "echo '$r' | grep -q 'verified (schemes v2,v3), certificate sha256 $PIN'"
r=$(S "$V /Data/Variable/tmp/s3t/byte.apk $PIN 2>&1; echo rc=\$?" | tr -d '\r'); echo "      $r" | head -n 1
check "one byte changed in the APK: refused" bash -c "printf '%s\n' \"\$1\" | grep -q 'REFUSED: v2: the file.s contents do not match' && printf '%s\n' \"\$1\" | grep -q rc=1" _ "$r"
r=$(S "$V /Data/Variable/tmp/s3t/sigblock.apk $PIN 2>&1; echo rc=\$?" | tr -d '\r'); echo "      $r" | head -n 1
check "one byte changed in the signing block: refused" bash -c "echo '$r' | grep -q REFUSED && echo '$r' | grep -q rc=1"
r=$(S "$V /Data/Variable/tmp/s3t/editor.apk $PIN 2>&1; echo rc=\$?" | tr -d '\r'); echo "      $r" | head -n 1
check "another app's certificate (a genuine, signed APK): refused as F-Droid" bash -c "echo '$r' | grep -q 'REFUSED: signed by certificate' && echo '$r' | grep -q rc=1"

echo "== 21. offline first start: clear error, nothing installed, Android starts without F-Droid"
S "$K/kit stop > /dev/null 2>&1; rm -rf $KV/fdroid"
offline
r=$(S "GOBO_CAGE_USER=lab $K/kit start 2>&1" | tr -d '\r' | grep -v GIRepository); echo "$r" | grep -iE 'f-droid|fdroid' | sed 's/^/      /'
online
check "offline: the clear error (cannot reach f-droid.org, NOT installed, how to do it later)" bash -c "printf '%s\n' \"\$1\" | grep -q 'cannot reach f-droid.org (offline?). F-Droid is NOT installed' && printf '%s\n' \"\$1\" | grep -q 'kit fdroid install'" _ "$r"
check "offline: Android started anyway (Cage on VT 8, container service)" bash -c "\"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -q '^service=running'"
check "offline: nothing kept (no F-Droid file), status says not installed" S "! ls $KV/fdroid/*.apk > /dev/null 2>&1 && $K/kit status | grep -qx 'fdroid=not installed yet'"
wait_boot 300 > /dev/null
ua=$(user_apps); echo "      apps already in Android (from before this start): ${ua:-none}"
# (iso-0.12.0-android21's Android data already holds F-Droid 2.0.3 from before stage 3: the check is that this
# start installed nothing, i.e. no install job ran)
check "offline: nothing installed into Android (no F-Droid install job ran, no install log)" S "[ ! -e /run/gobo-android/fdroid.state ] && [ ! -e /run/gobo-android/fdroid.log ] && ! ls /run/gobo-android/apk.* > /dev/null 2>&1"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1

echo "== 22. first start online: F-Droid downloaded, checked, kept, installed when Android is ready"
t0=$(date +%s)
r=$(S "GOBO_CAGE_USER=lab $K/kit start 2>&1" | tr -d '\r' | grep -v GIRepository); echo "$r" | grep -iE 'f-droid|fdroid|checked' | tr '\r' '\n' | grep -v '#' | sed 's/^/      /'
check "download checked: signature and F-Droid's certificate" bash -c "printf '%s\n' \"\$1\" | grep -q 'checked: verified (schemes v2,v3), certificate sha256 $PIN'" _ "$r"
check "kept in var/fdroid (root's, sha256 as pinned)" S "cd $KV/fdroid && [ \"\$(stat -c %U org.fdroid.fdroid_2000053.apk)\" = root ] && sha256sum org.fdroid.fdroid_2000053.apk | grep -q ^dac55a0d17b1edf7e7286b48cfbd70c7c52fbb32a00af062c68830a437c47959 && $K/kit fdroid check | grep -q '^fdroid: ok'"
for i in $(seq 1 60); do S "$K/kit status" | tr -d '\r' | grep -q '^fdroid=installed' && break; sleep 5; done
st=$(S "$K/kit status" | tr -d '\r' | grep '^fdroid='); echo "      $st (after $(( $(date +%s) - t0 )) s)"
check "F-Droid installed by itself once Android was ready (kit status)" bash -c "echo '$st' | grep -q '^fdroid=installed'"
check "F-Droid is in Android (package org.fdroid.fdroid, version 2.0.3)" bash -c "\"$here/ssh.sh\" 'SUDO_USER=lab $K/kit apps list 2>/dev/null' | tr -d '\r' | grep -qE '^org.fdroid.fdroid +F-Droid +2.0.3'"
ap=$(ashell 'appops get org.fdroid.fdroid REQUEST_INSTALL_PACKAGES'); echo "      $ap"
check "F-Droid may install apps (Android's 'install unknown apps' for F-Droid)" bash -c "echo '$ap' | grep -q 'REQUEST_INSTALL_PACKAGES: allow'"

echo "== 23. F-Droid opens and refreshes its index"
act=$(ashell 'cmd package resolve-activity --brief -c android.intent.category.LAUNCHER org.fdroid.fdroid' | tail -n 1)
ashell "am start -W -n $act" > /dev/null
for i in $(seq 1 12); do afocus | grep -q -e 'org.fdroid.fdroid' -e GrantPermissions && break; sleep 2; done
afocus | grep -q GrantPermissions && { echo "      Android asks about F-Droid's notifications: Allow"; atap 640 407; }
for i in $(seq 1 10); do fo=$(afocus); echo "$fo" | grep -q org.fdroid.fdroid && break; sleep 3; done; echo "     $fo"
check "F-Droid opens (its window has the focus)" bash -c "echo '$fo' | grep -q org.fdroid.fdroid"
# the index is fetched and then written into F-Droid's database: done when the database stops growing
idx=0 prev=-1 same=0
for i in $(seq 1 60)
do
   idx=$(ashell 'du -k /data/data/org.fdroid.fdroid/databases 2>/dev/null' | awk '{print $1}' | tail -n 1)
   if [ "${idx:-0}" -gt 2000 ] && [ "${idx:-0}" = "$prev" ]; then same=$((same + 1)); else same=0; fi
   [ $same -ge 3 ] && break
   prev=${idx:-0}; sleep 10
done
echo "      F-Droid's database: ${idx:-0} kB"
sleep 3; shot vt8-fdroid-index.png
check "F-Droid refreshed its index from f-droid.org (database > 2 MB)" test "${idx:-0}" -gt 2000

echo "== 24. an app from F-Droid (Notes) through kit apps install <package>"
r=$(S "SUDO_USER=lab $K/kit apps install org.billthefarmer.notes 2>&1" | tr -d '\r' | grep -v GIRepository); echo "      $r"
check "kit apps install <package>: F-Droid shows the app on screen 8" bash -c "echo '$r' | grep -q 'F-Droid shows org.billthefarmer.notes on screen 8' && [ \"\$(\"$here/ssh.sh\" 'cat /sys/class/tty/tty0/active' | tr -d '\r')\" = tty8 ]"
sleep 8; shot vt8-fdroid-notes.png
for try in 1 2 3
do
   atap 888 439                       # F-Droid's Install button (1280x800, app page on the right)
   for i in $(seq 1 15); do afocus | grep -q PackageInstallerActivity && break 2; sleep 2; done
   echo "      (try $try: no install dialog yet; F-Droid's page again)"
   ashell 'am start -a android.intent.action.VIEW -d https://f-droid.org/packages/org.billthefarmer.notes/ -p org.fdroid.fdroid' > /dev/null; sleep 10
done
shot vt8-fdroid-confirm.png
check "Android asks before installing (its confirm dialog, no detour through settings)" bash -c "echo '$(afocus)' | grep -q PackageInstallerActivity"
atap 923 447                          # the dialog's Install
for i in $(seq 1 30); do echo "$(user_apps)" | grep -q org.billthefarmer.notes && break; sleep 2; done
check "Notes installed from F-Droid" bash -c "echo '$(user_apps)' | grep -q org.billthefarmer.notes"

echo "== 25. an app from a local .apk (Editor); apps list; refusals"
# (4c: an earlier run leaves Editor installed (section 26 installs it again); remove it so this install is a new one)
S "SUDO_USER=lab $K/kit apps uninstall org.billthefarmer.editor > /dev/null 2>&1"
S "mkdir -p /Users/lab/Downloads && cp /Data/Variable/tmp/s3t/editor.apk /Users/lab/Downloads/gobo-test-editor.apk && chown lab /Users/lab/Downloads/gobo-test-editor.apk && cp /Data/Variable/tmp/s3t/editor.apk /Data/Variable/tmp/s3t/root-only.apk && chmod 600 /Data/Variable/tmp/s3t/root-only.apk"
r=$(S "cd /Users/lab/Downloads && SUDO_USER=lab $K/kit apps install gobo-test-editor.apk 2>&1" | tr -d '\r' | grep -v GIRepository); echo "      $r"
check "kit apps install FILE.apk: installed (Editor 1.98)" bash -c "echo '$r' | grep -q 'installed: org.billthefarmer.editor (Editor 1.98)'"
check "the kit's root-owned copy is gone afterwards" S '! ls /run/gobo-android/apk.* > /dev/null 2>&1'
al=$(S "SUDO_USER=lab $K/kit apps list 2>&1" | tr -d '\r' | grep -v GIRepository); echo "$al" | sed 's/^/      /'
check "apps list: F-Droid, Notes (from F-Droid) and Editor (from the .apk) with names and versions" bash -c "printf '%s\n' \"\$1\" | grep -qE '^org.billthefarmer.notes +Notes +1\.42' && printf '%s\n' \"\$1\" | grep -qE '^org.billthefarmer.editor +Editor +1\.98' && printf '%s\n' \"\$1\" | grep -qE '^org.fdroid.fdroid +F-Droid'" _ "$al"
r=$(S "SUDO_USER=lab $K/kit apps install /Data/Variable/tmp/s3t/root-only.apk 2>&1; echo rc=\$?" | tr -d '\r'); echo "$r" | tail -n 2 | sed 's/^/      /'
check "a file the user cannot read is not installed (read as the user, not as root)" bash -c "echo '$r' | grep -q 'could not read' && echo '$r' | grep -q rc=1"
r=$(S "SUDO_USER=lab $K/kit apps install /etc/passwd 2>&1; SUDO_USER=lab $K/kit apps uninstall com.android.settings 2>&1; SUDO_USER=lab $K/kit apps uninstall 'a;b' 2>&1; $K/bin/gobo-android-helper apps install /Users/lab/Downloads/gobo-test-editor.apk 2>&1" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "refused: not an .apk, a system app, a bad package name, the helper with a path that is not the kit's copy" bash -c "printf '%s\n' \"\$1\" | grep -q 'not an .apk file' && printf '%s\n' \"\$1\" | grep -q 'com.android.settings is not an app you installed' && printf '%s\n' \"\$1\" | grep -q 'not a package name' && printf '%s\n' \"\$1\" | grep -q 'takes only the kit.s own copy'" _ "$r"

echo "== 26. Settings > Installed apps with the Android apps (repository page, as lab)"
# the repository's page in the VM's Settings (lab only; the snapshot keeps the old one), the test driver, and a
# lab-only sudo rule for the page's command (no password is typed or stored: NOPASSWD for "kit apps" only)
S "d=/Programs/GoboSpin/Current/share/gobo-settings/pages; [ -f /Data/Variable/tmp/s3t/installed.lua.orig ] || cp \$d/installed.lua /Data/Variable/tmp/s3t/installed.lua.orig; cat > \$d/installed.lua" < "$repo/spin/settings/pages/installed.lua"
tr -d '\r' < "$here/serve/installed-android-test.lua" | S 'cat > /tmp/installed-android-test.lua && chmod 644 /tmp/installed-android-test.lua'
S "cp -n /System/Settings/sudoers /Data/Variable/tmp/s3t/sudoers.orig; grep -q 'LAB-TEST stage3' /System/Settings/sudoers || echo 'lab ALL=(root) NOPASSWD: $K/kit apps *   # LAB-TEST stage3' >> /System/Settings/sudoers; visudo -c > /dev/null"
PAGE() { S "pid=\$(pgrep -u lab -x awesome | head -n 1); disp=\$(tr '\\0' '\\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p'); cd /tmp; su lab -c \"DISPLAY=\$disp lua /tmp/installed-android-test.lua /bin/false $*\" 2>&1" | tr -d '\r' | grep -v GIRepository; }
r=$(PAGE rows); echo "$r" | sed 's/^/      /'
check "page: Android rows with the 'Android' pill (F-Droid, Notes, Editor), Uninstall usable, not greyed" bash -c "printf '%s\n' \"\$1\" | grep -qx 'row Notes  1.42|Android|true|normal' && printf '%s\n' \"\$1\" | grep -qx 'row Editor  1.98|Android|true|normal' && printf '%s\n' \"\$1\" | grep -q '^row F-Droid  2.0.3|Android|true|normal'" _ "$r"
check "page: 'Install .apk...' usable while Android runs, no 'not running' note" bash -c "printf '%s\n' \"\$1\" | grep -qx 'apk-button true' && printf '%s\n' \"\$1\" | grep -qx 'note '" _ "$r"
S "chvt 7; pkill -u lab -f gobo-settings; pid=\$(pgrep -u lab -x awesome | head -n 1); disp=\$(tr '\\0' '\\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p'); su lab -c \"DISPLAY=\$disp setsid gobo-settings installed > /dev/null 2>&1 &\""
sleep 8; shot settings-installed-android.png
check "screenshot: Settings > Installed apps with the Android rows" test "$(stat -c %s "$OUT/settings-installed-android.png" 2> /dev/null || echo 0)" -gt 20000
r=$(PAGE uninstall Notes); echo "$r" | sed 's/^/      /'
check "page Uninstall (Notes): confirm asked, removed from Android, row gone" bash -c "printf '%s\n' \"\$1\" | grep -q '^CONFIRM Uninstall Notes from Android?' && ! printf '%s\n' \"\$1\" | grep -q '^row Notes' && ! echo '$(user_apps)' | grep -q org.billthefarmer.notes" _ "$r"
S "SUDO_USER=lab $K/kit apps uninstall org.billthefarmer.editor > /dev/null 2>&1"
r=$(PAGE install /Users/lab/Downloads/gobo-test-editor.apk); echo "$r" | sed 's/^/      /'
check "page 'Install .apk...': Editor installed, its row there" bash -c "printf '%s\n' \"\$1\" | grep -q '^MESSAGE installed: org.billthefarmer.editor' && printf '%s\n' \"\$1\" | grep -qx 'row Editor  1.98|Android|true|normal'" _ "$r"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
check "the app list was kept at stop (var/android-apps.tsv: F-Droid, Editor)" S "awk -F'\t' '\$1 == \"org.fdroid.fdroid\" && \$3 == \"2.0.3\" { f = 1 } \$1 == \"org.billthefarmer.editor\" && \$3 == \"1.98\" { e = 1 } END { exit !(f && e) }' $KV/android-apps.tsv"
r=$(PAGE rows); echo "$r" | sed 's/^/      /'
check "page with Android stopped: the last known rows, greyed, Uninstall off, Install... on (0.13.3: its Android entries are greyed instead), the note" bash -c "printf '%s\n' \"\$1\" | grep -qx 'row Editor  1.98|Android|false|greyed' && printf '%s\n' \"\$1\" | grep -qx 'apk-button true' && printf '%s\n' \"\$1\" | grep -q '^note Android is not running'" _ "$r"
S "pkill -u lab -f gobo-settings; pid=\$(pgrep -u lab -x awesome | head -n 1); disp=\$(tr '\\0' '\\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p'); su lab -c \"DISPLAY=\$disp setsid gobo-settings installed > /dev/null 2>&1 &\""
sleep 8; shot settings-installed-android-stopped.png; S "pkill -u lab -f gobo-settings"
r=$(S 'pid=$(pgrep -u lab -x awesome | head -n 1); disp=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DISPLAY=//p"); su lab -c "DISPLAY=$disp lua /tmp/pages-render.lua" 2>&1' | tr -d '\r')
check "settings-pages render with the new page: every page ok (installed included)" bash -c "printf '%s\n' \"\$1\" | grep -qE '^installed +ok\$' && ! printf '%s\n' \"\$1\" | grep -q FAIL" _ "$r"
# put back the lab-only rule and the VM's own page
S "cp /Data/Variable/tmp/s3t/sudoers.orig /System/Settings/sudoers && visudo -c > /dev/null; cp /Data/Variable/tmp/s3t/installed.lua.orig /Programs/GoboSpin/Current/share/gobo-settings/pages/installed.lua"
check "lab-only sudo rule removed again" S "! grep -q 'LAB-TEST stage3' /System/Settings/sudoers"

echo "== 27. the kept F-Droid file damaged, offline: refused, nothing installed; online: fetched again"
S "GOBO_CAGE_USER=lab $K/kit start > /dev/null 2>&1"; wait_boot 300 > /dev/null
S "SUDO_USER=lab $K/kit apps uninstall org.fdroid.fdroid > /dev/null 2>&1; f=$KV/fdroid/org.fdroid.fdroid_2000053.apk; printf 'X' | dd of=\$f bs=1 seek=5000 conv=notrunc 2>/dev/null"
offline
r=$(S "SUDO_USER=lab $K/kit fdroid check 2>&1; SUDO_USER=lab $K/kit fdroid install 2>&1; echo rc=\$?" | tr -d '\r' | grep -v GIRepository); online
echo "$r" | sed 's/^/      /'
check "damaged kept file: the check fails, offline: no new copy, F-Droid NOT installed" bash -c "printf '%s\n' \"\$1\" | grep -q 'the kept copy fails the check' && printf '%s\n' \"\$1\" | grep -q 'NOT installed' && printf '%s\n' \"\$1\" | grep -q rc=1 && ! echo '$(user_apps)' | grep -q org.fdroid.fdroid" _ "$r"
r=$(S "SUDO_USER=lab $K/kit fdroid install 2>&1" | tr -d '\r' | grep -v GIRepository | tail -n 3); echo "$r" | sed 's/^/      /'
check "online again: downloaded anew, checked, installed" bash -c "printf '%s\n' \"\$1\" | grep -q '^fdroid: installed' && echo '$(user_apps)' | grep -q org.fdroid.fdroid && \"$here/ssh.sh\" '$K/kit fdroid check' | grep -q '^fdroid: ok'" _ "$r"

echo "== 28. upgrade survival: kit 3 unpacked over itself, stop/start: F-Droid and Editor still there"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1; ${UNPACK}cd $K && sha256sum -c --quiet SHA256SUMS"
S "GOBO_CAGE_USER=lab $K/kit start > /dev/null 2>&1"; wait_boot 300 > /dev/null
ua=$(user_apps); echo "      after: $ua"
check "after unpacking over it + stop/start: F-Droid and Editor are there, F-Droid not reinstalled (kept marker)" bash -c "echo '$ua' | grep -q org.fdroid.fdroid && echo '$ua' | grep -q org.billthefarmer.editor && \"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -q '^fdroid=installed once'"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1

echo "== 29. camera: the decision rule (fixtures, a real kernel node), --no-camera, --camera"
S 'rm -rf /tmp/android-fixtures; mkdir -p /tmp/android-fixtures'
for f in "$repo"/vm/android-fixtures/camera-*.json; do tr -d '\r' < "$f" | S "cat > /tmp/android-fixtures/$(basename "$f")"; done
CAM="python3 -I $K/bin/gobo-android-camera"
r=$(S "$CAM fixture /tmp/android-fixtures/camera-thinkpad.json" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "ThinkPad-like (MJPEG+YUYV capture, IR GREY, two metadata nodes): only video0 is passed" bash -c "printf '%s\n' \"\$1\" | grep -q '^use /dev/video0' && printf '%s\n' \"\$1\" | grep -q '^skip /dev/video1: .*a metadata node' && printf '%s\n' \"\$1\" | grep -q '^skip /dev/video2: .*offers GREY, not MJPEG' && printf '%s\n' \"\$1\" | grep -q '^camera: /dev/video0 '" _ "$r"
r=$(S "$CAM fixture /tmp/android-fixtures/camera-busy.json; $CAM fixture /tmp/android-fixtures/camera-yuyv-only.json; $CAM fixture /tmp/android-fixtures/camera-none.json" | tr -d '\r'); echo "$r" | grep '^camera:' | sed 's/^/      /'
check "busy camera, YUYV-only camera, no camera: none, each with its reason" bash -c "printf '%s\n' \"\$1\" | grep -q '^camera: none (video0: USB Camera (uvcvideo): in use by another program (busy)' && printf '%s\n' \"\$1\" | grep -q '^camera: none (video0: Old USB Camera (uvcvideo): offers YUYV, not MJPEG' && printf '%s\n' \"\$1\" | grep -q '^camera: none (no /dev/video\* device)'" _ "$r"
S 'modprobe vivid n_devs=1 node_types=0x20001 > /dev/null 2>&1; sleep 1; ls /dev/video*' | tr -d '\r' | sed 's/^/      vivid: /'
r=$(S "$CAM pick" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "a real kernel node (vivid: YUYV capture + metadata node): none, with the reasons" bash -c "printf '%s\n' \"\$1\" | grep -q 'offers YUYV, .* not MJPEG' && printf '%s\n' \"\$1\" | grep -q 'a metadata node' && printf '%s\n' \"\$1\" | grep -q '^camera: none'" _ "$r"
S "GOBO_CAGE_USER=lab $K/kit start > /dev/null 2>&1"
r=$(S "$K/kit status | grep ^camera=; grep -c '/dev/video' $KV/waydroid/lxc/waydroid/config_nodes" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "kit start: no camera (stage 4b: off unless --camera), kit status says so, no /dev/video* passed into Android" bash -c "printf '%s\n' \"\$1\" | grep -q '^camera=none (off' && printf '%s\n' \"\$1\" | tail -n 1 | grep -qx 0" _ "$r"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1; GOBO_CAGE_USER=lab $K/kit start --camera > /dev/null 2>&1"
r=$(S "$K/kit status | grep ^camera=; grep -c '/dev/video' $KV/waydroid/lxc/waydroid/config_nodes" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "--camera: every video node passed (as kit 2.1), status says so" bash -c "printf '%s\n' \"\$1\" | grep -q '^camera=/dev/video0 /dev/video1 (--camera' && printf '%s\n' \"\$1\" | tail -n 1 | grep -qx 2" _ "$r"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1; GOBO_CAGE_USER=lab $K/kit start --no-camera > /dev/null 2>&1"
r=$(S "$K/kit status | grep ^camera=; grep -c '/dev/video' $KV/waydroid/lxc/waydroid/config_nodes" | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "--no-camera: none, status says so" bash -c "printf '%s\n' \"\$1\" | grep -q '^camera=none (off' && printf '%s\n' \"\$1\" | tail -n 1 | grep -qx 0" _ "$r"
r=$(S "GOBO_CAGE_USER=lab $K/kit report 2>&1" | tr -d '\r'); rf=$(echo "$r" | sed -n 's/^report: \(\/[^ ]*\) .*/\1/p')
check "kit report has the webcams (formats) and the camera choice" S "grep -q '^===== webcams' '$rf' && grep -q '^/dev/video0: vivid' '$rf' && grep -q '^===== Android.s camera log' '$rf' && grep -q '^===== F-Droid' '$rf'"
S "rm -f '$rf'; GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1; rmmod vivid 2>/dev/null; true"

echo "== 30. notifications (noted, not a check)"
# Kit 3 tried Waydroid's session on the desktop's own bus (Awesome has org.freedesktop.Notifications): the bridge
# then connects on both sides, but in full-UI mode Android forwards no notification (VM, 2026-12-01), so the kit
# keeps its own session bus as before. Printed for the record only.
S "tail -n 200 $KV/waydroid/waydroid.log | grep -m 1 'Skipping notification manager'" | tr -d '\r' | sed 's/^/      /'

echo "== 31. window mode on a monitor name (kit 2.2's gobo-cage-helper)"
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
win=$(S "GOBO_CAGE_USER=lab $K/kit start --window Virtual-1 2>&1" | tr -d '\r' | grep -v GIRepository); echo "$win" | grep -iE 'window|monitor' | sed 's/^/      /'
wid=$(echo "$win" | sed -n 's/.*started as a window on .*(pid [0-9]*, window \([0-9]*\),.*/\1/p' | head -n 1)
wa=$(L 'local w = screen.primary.workarea; return w.x .. "," .. w.y .. "," .. w.width .. "," .. w.height' 2>&1 | sed -n 's/.*"\(.*\)".*/\1/p')
echo "      window $wid: $(win_geom | tail -n 1), work area $wa"
check "--window Virtual-1: Android's window fills that monitor's work area, borderless" bash -c "echo '$(win_geom)' | grep -q '$wa,0'"
check "Android boots inside the window" wait_boot 300
sleep 5; shot vt7-android-window-output.png
S "GOBO_CAGE_USER=lab $K/kit stop > /dev/null 2>&1"; sleep 1
check "stop after the stage-3 checks clean" S "! pgrep -f '$KPAT' > /dev/null && ! iptables-save | grep -q -e GOBO_ANDROID -e gobo-lab-offline && ! grep -q '$MNT' /proc/mounts"
S "rm -rf /Data/Variable/tmp/s3t /Users/lab/Downloads/gobo-test-editor.apk /tmp/installed-android-test.lua"
fi

if [ "$SYSTEM" = 1 ]
then
echo "== 32. stage 4b: Android in the system (commands, sudo, move between screens, leftovers, Desktops window, sound)"
# the user command and the root wrapper (sudo without a password for these; "remove" needs the password)
LAB() { S "pid=\$(pgrep -u lab -x awesome | head -n 1); disp=\$(tr '\\0' '\\n' < /proc/\$pid/environ | sed -n 's/^DISPLAY=//p'); su lab -c \"DISPLAY=\$disp $1\" 2>&1" | tr -d '\r' | grep -v GIRepository; }
S "$K/kit stop > /dev/null 2>&1"
r=$(LAB "gobo-android status; echo rc=\$?"); echo "$r" | grep -E '^(service|place)=|rc=' | sed 's/^/      /'
check "gobo-android status as lab (no password): service=no, place=off" bash -c "printf '%s\n' \"\$1\" | grep -qx service=no && printf '%s\n' \"\$1\" | grep -qx place=off && printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
r=$(LAB "gobo-android move 'a;b'; gobo-android start --images /etc; gobo-android apps install /etc/passwd; gobo-android apps uninstall 'x y'; sudo -n /System/Index/bin/gobo-android-helper remove; echo end")
echo "$r" | sed 's/^/      /'
check "refused by gobo-android-helper: bad monitor name, --images, a non-.apk path, a bad package; remove needs the password" bash -c "printf '%s\n' \"\$1\" | grep -q 'usage: move' && printf '%s\n' \"\$1\" | grep -q 'start \[gpu|sw\] \[--window MONITOR\]' && printf '%s\n' \"\$1\" | grep -q 'not an .apk or .xapk file' && printf '%s\n' \"\$1\" | grep -q 'not a package name' && printf '%s\n' \"\$1\" | grep -qi 'password is required'" _ "$r"
check "sudoers: the Android lines are there and valid" S "grep -q 'gobo-android-helper start' /System/Settings/sudoers && visudo -c > /dev/null"
# start as the user, on screen 8
S 'chvt 7'
r=$(LAB "gobo-android start sw; echo rc=\$?"); echo "$r" | tail -n 4 | sed 's/^/      /'
check "gobo-android start (as lab): Android starts on screen 8" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "Android boots (system copy)" wait_boot 300
check "status: place=screen8" bash -c "\"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx place=screen8"
check "data on the data partition (/Data/Variable/lib/waydroid), nothing new under /Data/Lab" S "test -d /Data/Variable/lib/waydroid/var/waydroid/rootfs && test -f /Data/Variable/lib/waydroid/images/SHA256SUMS && [ \"\$(stat -c %U:%a /Data/Variable/lib/waydroid/var)\" = root:755 ]"
r=$(S 'stat -L -c "%a %n" /dev/dri/renderD* /dev/binderfs/anbox-binder 2>/dev/null' | tr -d '\r'); echo "$r" | sed 's/^/      /'
check "device modes while Android runs: read+write for all, no execute bit (not 777)" bash -c "! printf '%s\n' \"\$1\" | grep -q '^7' && printf '%s\n' \"\$1\" | grep -q '^666 /dev/dri/renderD'" _ "$r"
check "camera off: no /dev/video* in the container's device list" S "! grep -q /dev/video $KV/waydroid/lxc/waydroid/config_nodes"
check "the Wayland socket's folder is bound (not the file)" S "grep -q 'xdg-wl' $KV/waydroid/lxc/waydroid/config_session && grep -q 'waydroid.xdg_runtime_dir=/run/xdg-wl' $KV/waydroid/waydroid.prop"
svc=$(S "cat /run/gobo-android/container.pid" | tr -d '\r')
# move: screen 8 -> window on the monitor -> none -> switch (screen 8)
S 'chvt 7'; sleep 1
t0=$(date +%s)
r=$(LAB "gobo-android move Virtual-1; echo rc=\$?"); echo "$r" | tail -n 3 | sed 's/^/      /'
check "move Virtual-1: Android's window on the monitor (still on the desktop, VT 7)" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "the container service did not restart (same pid)" test "$(S 'cat /run/gobo-android/container.pid' | tr -d '\r')" = "$svc"
wait_ui() {   # Android's UI back: boot_completed and SurfaceFlinger + launcher running
   local i
   for i in $(seq 1 60)
   do S "$K/kit shell sh -c 'pidof surfaceflinger > /dev/null && ! pidof bootanimation > /dev/null && [ \"\$(getprop sys.boot_completed)\" = 1 ]'" > /dev/null 2>&1 && return 0
      sleep 3
   done
   return 1
}
check "Android's UI comes back in the window (composer + SurfaceFlinger restarted)" wait_ui
echo "      UI back after the move: $(( $(date +%s) - t0 )) s"
sleep 6
check "the window is there, named Waydroid, sticky on its monitor" bash -c "\"$here/lua.sh\" 'for _, c in ipairs(client.get()) do if c.name == \"Waydroid\" then return tostring(c.sticky) .. \" \" .. c.screen.index end end return \"none\"' | grep -q 'true 1'"
check "status: place=window Virtual-1" bash -c "\"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx 'place=window Virtual-1'"
shot vt7-android-moved-window.png
r=$(LAB "gobo-android move none; echo rc=\$?")
check "move none: no window, no Cage, Android still running (same service)" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0 && \"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx cage=no && [ \"\$(\"$here/ssh.sh\" 'cat /run/gobo-android/container.pid' | tr -d '\r')\" = '$svc' ]" _ "$r"
r=$(LAB "gobo-android switch; echo rc=\$?")
check "switch (not shown): Cage on screen 8 again, VT 8 in front" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0 && [ \"\$(\"$here/ssh.sh\" 'cat /sys/class/tty/tty0/active' | tr -d '\r')\" = tty8 ]" _ "$r"
check "Android's UI comes back on screen 8" wait_ui
sleep 5; shot vt8-android-after-moves.png
check "the container service still the first one" test "$(S 'cat /run/gobo-android/container.pid' | tr -d '\r')" = "$svc"
S 'chvt 7'
# sound: Android follows the desktop's default output (an external monitor's DisplayPort audio becoming the default)
play() { S "$K/kit shell sh -c 'am force-stop org.lineageos.eleven; sleep 1; am start -a android.intent.action.VIEW -d file:///product/media/audio/ringtones/Andromeda.ogg -t audio/ogg' > /dev/null 2>&1"; sleep 6; }
play
si0=$(LAB "pactl list short sink-inputs" | head -n 1); echo "      Android's stream: $si0"
check "sound: Android's stream reaches PulseAudio" bash -c "[ -n '$si0' ]"
LAB "pactl load-module module-null-sink sink_name=gobo_lab_monitor_audio > /dev/null; pactl set-default-sink gobo_lab_monitor_audio" > /dev/null
sleep 2
si1=$(LAB "pactl list sink-inputs | grep -E '^Sink Input|Sink:'"); dsink=$(LAB "pactl list short sinks | grep gobo_lab_monitor_audio | cut -f1")
echo "      after the new default output (index $dsink): $(echo "$si1" | tr '\n' ' ')"
play
si2=$(LAB "pactl list short sink-inputs | cut -f2 | sort -u | tr '\n' ' '")
echo "      a new Android sound plays on sink(s): $si2"
check "sound: a new default output (as a monitor's DisplayPort audio) gets Android's new sound" bash -c "echo ' $si2' | grep -q ' $dsink '"
LAB "pactl set-default-sink 0; pactl unload-module module-null-sink" > /dev/null
# leftovers: the log writer and the session go with stop; stale /run state after a crash
LAB "gobo-android stop" > /dev/null; sleep 2
check "stop: no log writer (awk) of Cage's log left, no Waydroid session left" S "! pgrep -f '[c]age.log' > /dev/null && ! pgrep -f '[s]how-full-ui' > /dev/null"
check "device modes as before after stop" test "$(S 'stat -L -c "%a %n" /dev/dri/renderD* /dev/fb* 2>/dev/null' | tr -d '\r')" = "$(cat "$OUT/devmodes-before.txt")"
S "mkdir -p /run/gobo-android && echo 999999 > /run/gobo-android/container.pid && echo 999998 > /run/gobo-android/dbus.pid && touch /run/gobo-android/system_bus_socket /run/gobo-android/apk.STALE"
r=$(LAB "gobo-android start sw; echo rc=\$?")
check "stale /run state (as after a crash: dead pid files, a bus socket file, an APK copy): start works" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... and Android boots" wait_boot 300
check "  ... the stale APK copy is gone" S "! test -e /run/gobo-android/apk.STALE"
# the Desktops window with the Android tile (Awesome, spin/desktops.lua + spin/android.lua)
S "chvt 7"; L 'require("spin.android").refresh(); return 1' > /dev/null; sleep 3
L 'local d = require("spin.desktops"); d.show(); return 1' > /dev/null; sleep 2
r=$(L 'local d = require("spin.desktops"); local a = require("spin.android"); local p = d.lab_places(); return tostring(d.idx_android()) .. " " .. tostring(p.tiles[d.idx_android() or 0] ~= nil) .. " " .. a.state .. " " .. tostring(a.place)' | sed -n 's/.*"\(.*\)".*/\1/p')
echo "      window: $r"
check "Desktops window: the Android tile after the desktops (Android on screen 8)" bash -c "echo '$r' | grep -q '^[0-9]* true on screen8'"
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$repo/vm/scratch/stage4/4b/desktops-android-1-monitor.png")" > /dev/null 2>&1
L 'require("spin.desktops").choice(true); return 1' > /dev/null; sleep 1
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$repo/vm/scratch/stage4/4b/desktops-plus-choice-android-running.png")" > /dev/null 2>&1
L 'local d = require("spin.desktops"); d.hide(); d.show(); local cur = d.index_of(screen.primary.selected_tag) or 1; for k = 1, (d.idx_android() - cur) do root.fake_input("key_press", "Right"); root.fake_input("key_release", "Right") end; return 1' > /dev/null; sleep 1
L 'root.fake_input("key_press", "Delete"); root.fake_input("key_release", "Delete"); return 1' > /dev/null; sleep 1
"$VB" controlvm "$VM" screenshotpng "$(cygpath -w "$repo/vm/scratch/stage4/4b/desktops-android-stop-asks.png")" > /dev/null 2>&1
r=$(L 'return require("spin.android").state' | sed -n 's/.*"\(.*\)".*/\1/p')
check "the Android tile's x / Delete asks first (one press: still running)" test "$r" = on
L 'require("spin.desktops").hide(); return 1' > /dev/null
# a drop of the Android tile onto a monitor (one monitor: screen 8); the gobo-android call is recorded
r=$(L 'local a = require("spin.android"); local real = a.run; local got = {}; a.run = function(args, done) table.insert(got, table.concat(args, " ")) end; a.place = "window Virtual-1"; a.drop_on({ name = "Virtual-1", lit = true }); a.run = real; a.moving = nil; return table.concat(got, "|")' | sed -n 's/.*"\(.*\)".*/\1/p')
check "drop of the Android tile with one monitor: Android to screen 8 (move screen8)" test "$r" = "move screen8"
LAB "gobo-android stop" > /dev/null; sleep 2
check "stop after the stage-4b checks clean" S "! pgrep -f '$KPAT' > /dev/null && ! iptables-save | grep -q GOBO_ANDROID && ! grep -q '$MNT' /proc/mounts && [ \"\$(cat /sys/class/tty/tty0/active)\" = tty7 ]"
echo "== 33. stage 4c: the way back from screen 8, lock on wake, Safe FPS, power button and session end"
# keys sent the way a keyboard does (PS/2 set 1): Win+Shift+Tab = e0 5b, 2a, 0f / 8f, aa, e0 db
win_shift_tab() { key e0 5b 2a 0f 8f aa e0 db; }
LUA() { L "$1" | sed -n 's/^ *string "\(.*\)"$/\1/p;s/^ *double \(.*\)$/\1/p'; }
# a command line as lab with lab's DISPLAY (passed on stdin: every command of a line gets the DISPLAY)
X2() { printf '%s\n' "$1" | "$here/ssh.sh" 'cat > /tmp/s4c.sh; chmod 644 /tmp/s4c.sh; d=$(tr "\0" "\n" < /proc/$(pgrep -u lab -x awesome | head -1)/environ | sed -n "s/^DISPLAY=//p"); su lab -c "DISPLAY=$d sh /tmp/s4c.sh" 2>&1' | tr -d '\r' | grep -v GIRepository; }
S "$K/kit stop > /dev/null 2>&1; chvt 7"
check "the two new pieces are in the system copy, root's, not writable by others" S "for f in gobo-android-keys gobo-android-note; do [ \"\$(stat -c %U:%a $K/bin/\$f)\" = root:755 ] || exit 1; done"
r=$(S "/System/Index/bin/python3 -I $K/bin/gobo-android-keys 'a b' 2>&1; echo rc=\$?; /System/Index/bin/python3 -I $K/bin/gobo-android-keys root 2>&1; echo rc=\$?; su lab -c '/System/Index/bin/python3 -I $K/bin/gobo-android-keys lab' 2>&1; echo rc=\$?" | tr -d '\r')
check "the key watcher refuses a bad name, root, and a start as a user" bash -c "[ \$(printf '%s\n' \"\$1\" | grep -c '^rc=2') = 3 ]" _ "$r"
check "the key watcher has no key logging (no print, logging, syslog; writes only its usage to stderr)" S "! grep -qE 'print[(]|logging|syslog' $K/bin/gobo-android-keys && [ \$(grep -c 'write[(]' $K/bin/gobo-android-keys) = \$(grep -c 'sys.stderr.write[(]' $K/bin/gobo-android-keys) ]"
check "the key watcher never grabs a keyboard (no ioctl at all in its code)" S "! grep -v '^ *#' $K/bin/gobo-android-keys | grep -qiE 'ioctl|EVIOCGRAB'"
# 3.1 first start of the user on screen 8: the one-time note, then a second start without it
S "rm -f /Users/lab/.config/goborefined/android-hint-shown"
(LAB "gobo-android start sw" > /dev/null &)
for i in $(seq 1 60); do [ "$(active)" = tty8 ] && S "pgrep -u lab -f '[g]obo-android-note hint' > /dev/null" && break; sleep 1; done
sleep 1; shot vt8-hint-first-time.png
check "first time on screen 8: the note 'Win+Shift+Tab or Ctrl+Alt+F7 = back to Linux' runs inside Cage" S "pgrep -u lab -f '[g]obo-android-note hint' > /dev/null"
check "Android boots after the note" wait_boot 300
check "the note was remembered in lab's config" S "test -f /Users/lab/.config/goborefined/android-hint-shown && [ \"\$(stat -c %U /Users/lab/.config/goborefined/android-hint-shown)\" = lab ]"
check "the note ended by itself (6 s)" S "! pgrep -f '[g]obo-android-note hint' > /dev/null"
check "the key watcher runs (root) while Android is on screen 8" bash -c "\"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx keys=running && \"$here/ssh.sh\" 'ps -o user= -p \$(cat /run/gobo-android/keys.pid)' | grep -q root"
check "the key watcher has the keyboards open, read only (fds to input/event*, flags O_RDONLY)" S "p=\$(cat /run/gobo-android/keys.pid); ls -l /proc/\$p/fd | grep -q 'input/event' && for fd in \$(ls -l /proc/\$p/fd | awk '/input\/event/ { print \$9 }'); do grep -q '^flags:.*[0-7][0-7]0\$' /proc/\$p/fdinfo/\$fd || exit 1; done"
# Win+Shift+Tab on screen 8
S "chvt 8"; sleep 2
n0=$(S "$K/kit shell dumpsys input 2>/dev/null | grep -c 'KeyEvent, age'" | tr -d '\r')
win_shift_tab; sleep 3
check "Win+Shift+Tab on screen 8: back on VT 7" test "$(active)" = tty7
check "  ... and the Desktops window is open (with the Android tile)" test "$(LUA 'local d = require("spin.desktops"); local p = d.lab_places(); return tostring(p.tiles[1] ~= nil and d.idx_android() ~= nil and p.tiles[d.idx_android()] ~= nil)')" = true
shot desktops-window-from-screen8-keys.png
n1=$(S "$K/kit shell dumpsys input 2>/dev/null | grep 'KeyEvent, age=' | sed 's/.*age=\([0-9]*\)ms.*/\1/' | awk '\$1 < 15000' | wc -l" | tr -d '\r')
echo "      Android's recent key events: before $n0, within 15 s after the keys $n1"
check "  ... the same keys reached Android (its input dispatcher got them: at least 6 key events)" bash -c "[ '${n1:-0}' -ge 6 ]"
L 'require("spin.desktops").hide(); return 1' > /dev/null
S "chvt 7"; sleep 1; win_shift_tab; sleep 2
check "Win+Shift+Tab on the desktop (VT 7) does nothing in the watcher (Awesome's own key: the window toggles)" test "$(active)" = tty7
L 'require("spin.desktops").hide(); return 1' > /dev/null
# 3.2 lock on wake: sleep from screen 8 (gobo-sleep; the VM wakes on the ACPI sleep button)
S "chvt 8"; sleep 1
S '(/System/Index/bin/gobo-sleep > /tmp/s4c-sleep.out 2>&1) > /dev/null 2>&1 < /dev/null &'
# the VM is asleep once SSH stops answering (it answered before); only then the sleep button wakes it (pressed while
# it is still awake, the button is one more sleep request); after waking, the network comes back after a while
for i in $(seq 1 30); do timeout 6 "$here/ssh.sh" true > /dev/null 2>&1 || break; sleep 1; done
sleep 3; "$VB" controlvm "$VM" acpisleepbutton > /dev/null; sleep 8
for i in $(seq 1 40); do S true > /dev/null 2>&1 && break; sleep 3; done
sleep 10   # gobo-sleep's network reconnect right after waking can drop SSH once more (run 5: one check lost to it)
check "sleep from screen 8: the system slept (s2idle) and woke" S "dmesg | grep -q 'PM: suspend exit'"
check "on waking: VT 7 with the Linux lock, not Android" bash -c "[ \"\$(\"$here/ssh.sh\" 'cat /sys/class/tty/tty0/active' | tr -d '\r')\" = tty7 ] && \"$here/ssh.sh\" 'pgrep -u lab -x xsecurelock > /dev/null'"
shot lock-after-wake-from-screen8.png
S "chvt 8"; sleep 1
check "while locked, screen 8 cannot be reached (chvt 8 is undone)" test "$(active)" = tty7
ctrl_alt_f 8; sleep 1
check "while locked, Ctrl+Alt+F8 does not show Android" test "$(active)" = tty7
S "pkill -u lab -x xsecurelock"; sleep 3
check "after the unlock: back to Android on screen 8 automatically" test "$(active)" = tty8
check "  ... the mark is gone" S "! test -e /run/gobo-android/return-after-lock"
# 3.4 power button on screen 8
S "chvt 8"; sleep 1
"$VB" controlvm "$VM" acpipowerbutton > /dev/null; sleep 4
check "power button on screen 8: VT 7 and the power menu (not a shutdown)" bash -c "[ \"\$(\"$here/ssh.sh\" 'cat /sys/class/tty/tty0/active' | tr -d '\r')\" = tty7 ] && \"$here/lua.sh\" 'return tostring(require(\"spin.power\").is_open())' | grep -q true"
shot power-menu-from-screen8.png
L 'require("spin.power").hide(); return 1' > /dev/null
# 3.3 pause Android on screen 8
r=$(X2 "gobo-android pause; echo rc=\$?")
check "gobo-android pause (as lab, no password): frozen" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0 && \"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx container=FROZEN && [ \"\$(\"$here/ssh.sh\" 'cat /sys/fs/cgroup/lxc.payload.waydroid/cgroup.freeze' | tr -d '\r')\" = 1 ]" _ "$r"
check "  ... the 'Android paused' picture runs inside Cage (as lab)" S "pgrep -u lab -f '[g]obo-android-note paused' > /dev/null"
S "chvt 8"; sleep 2; shot android-paused-screen8.png; S "chvt 7"
r=$(X2 "gobo-android apps list > /dev/null; gobo-android status | grep '^container='")
check "an apps command while paused resumes Android first (no hang)" bash -c "printf '%s\n' \"\$1\" | grep -qx container=RUNNING" _ "$r"
X2 "gobo-android pause" > /dev/null
t0=$(date +%s%N); r=$(X2 "gobo-android resume; echo rc=\$?"); t1=$(( ($(date +%s%N) - t0) / 1000000 ))
echo "      resume: $t1 ms (with ssh)"
check "resume: running again, the picture gone, within 3 s" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0 && [ $t1 -lt 3000 ] && ! \"$here/ssh.sh\" 'pgrep -f '[g]obo-android-note' > /dev/null'" _ "$r"
check "  ... Android answers (booted) and the same service" bash -c "\"$here/ssh.sh\" '$K/bin/gobo-android-helper android booted'"
# 3.3 window mode on a second (xrandr-made) monitor: Pause Linux, safety rule, lock; no key watcher
X2 "xrandr --fb 2560x800; xrandr --setmonitor FAKE-2 1280/339x800/212+1280+0 Virtual-2" > /dev/null; sleep 3
r=$(X2 "gobo-android move Virtual-1; echo rc=\$?")
check "move to a window on Virtual-1 (two screens)" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "no key watcher while Android is a window" bash -c "\"$here/ssh.sh\" '$K/kit status' | tr -d '\r' | grep -qx keys=no && ! \"$here/ssh.sh\" 'pgrep -f '[g]obo-android-keys' > /dev/null'"
L 'spin_android.refresh(); return 1' > /dev/null; sleep 3
check "Pause Linux offered (two screens, Android a window)" test "$(LUA 'return tostring(spin_android.can_pause_linux())')" = true
check "Pause Linux: a cover on the other screen, picom stopped" bash -c "[ \"\$(\"$here/lua.sh\" 'spin_android.pause_linux(); return #spin_android.covers()' | sed -n 's/^ *double //p')\" = 1 ] && sleep 2 && ! \"$here/ssh.sh\" 'pgrep -u lab -x picom > /dev/null'"
X2 "gobo-android pause" > /dev/null; sleep 2
X2 "import -window root /tmp/s4c-root.png" > /dev/null; S 'cat /tmp/s4c-root.png' > "$OUT/android-paused-window-and-linux-paused.png"
X2 "gobo-android resume" > /dev/null
X2 "xrandr --delmonitor FAKE-2; xrandr --fb 1280x800" > /dev/null; sleep 4
check "fake unplug (one screen left): Linux switched on again, picom back" bash -c "[ \"\$(\"$here/lua.sh\" 'return tostring(spin_android.linux_paused) .. #spin_android.covers()' | sed -n 's/^ *string \"\(.*\)\"$/\1/p')\" = false0 ] && sleep 1 && \"$here/ssh.sh\" 'pgrep -u lab -x picom > /dev/null'"
X2 "xrandr --fb 2560x800; xrandr --setmonitor FAKE-2 1280/339x800/212+1280+0 Virtual-2" > /dev/null; sleep 3
X2 "gobo-android move Virtual-1" > /dev/null; L 'spin_android.refresh(); return 1' > /dev/null; sleep 3
L 'spin_android.pause_linux(); return 1' > /dev/null; sleep 1
X2 "(sh ~/.config/awesome/lock.sh > /dev/null 2>&1 &); sleep 3" > /dev/null
check "locking switches a paused Linux on again" bash -c "\"$here/lua.sh\" 'return tostring(spin_android.linux_paused)' | grep -q false && \"$here/ssh.sh\" 'pgrep -u lab -x picom > /dev/null'"
key 2a aa; sleep 2
X2 "import -window root /tmp/s4c-root.png" > /dev/null; S 'cat /tmp/s4c-root.png' > "$OUT/locked-two-monitors-android-window.png"
check "locked with two monitors and Android's window: the lock runs over both (picture: locked-two-monitors-android-window.png)" bash -c "\"$here/ssh.sh\" 'pgrep -u lab -x xsecurelock > /dev/null' && [ \"\$(\"$here/lua.sh\" 'return screen.count()' | sed -n 's/^ *double //p')\" = 2 ]"
S "pkill -u lab -x xsecurelock"; sleep 1
X2 "xrandr --delmonitor FAKE-2; xrandr --fb 1280x800" > /dev/null; sleep 4
# 3.4 session end and shutdown paths (the commands; a real log out / reboot / shutdown were done by hand, HANDOFF 4c)
check "Shutdown script has the Android step before the TERM signal" S "grep -B1 'Sending all processes the TERM' /Programs/BootScripts/Settings/BootScripts/Shutdown | grep -q 'gobo-android shutdown'"
check "LXDM PostLogout calls session-end" S "grep -q 'session-end' /Programs/LXDM/Settings/lxdm/PostLogout"
r=$(S "$K/bin/gobo-android session-end other; $K/kit status | grep '^service='" | tr -d '\r')
check "session-end of another user leaves Android running" bash -c "printf '%s\n' \"\$1\" | grep -qx 'service=running pid=[0-9]*' || printf '%s\n' \"\$1\" | grep -q '^service=running'" _ "$r"
X2 "gobo-android move screen8" > /dev/null; sleep 2
r=$(S "$K/bin/gobo-android session-end lab; $K/kit status" | tr -d '\r')
check "session-end lab (PostLogout): Android stopped, no watcher, no Cage" bash -c "printf '%s\n' \"\$1\" | grep -qx service=no && printf '%s\n' \"\$1\" | grep -qx keys=no && printf '%s\n' \"\$1\" | grep -qx cage=no" _ "$r"
check "  ... nothing of Android left (processes, mounts, firewall), back on VT 7" S "! pgrep -f '$KPAT' > /dev/null && ! iptables-save | grep -q GOBO_ANDROID && ! grep -q '$MNT' /proc/mounts && [ \"\$(cat /sys/class/tty/tty0/active)\" = tty7 ] && ! test -e /run/gobo-android/keys.pid && ! test -e /run/gobo-android/place"
check "shutdown with nothing running: quick, exit 0" S "timeout 20 $K/bin/gobo-android shutdown"
# a second start: no note any more
(LAB "gobo-android start sw" > /dev/null &)
for i in $(seq 1 60); do [ "$(active)" = tty8 ] && break; sleep 1; done; sleep 2
check "second start on screen 8: no note" S "! pgrep -f '[g]obo-android-note hint' > /dev/null"
check "  ... Android boots" wait_boot 300
S "$K/bin/gobo-android shutdown > /dev/null 2>&1; chvt 7"
check "shutdown step: stops a running Android" S "$K/kit status | grep -qx service=no && ! pgrep -f '[g]obo-android-keys' > /dev/null"
fi

if [ "$SYSTEM" = 1 ]
then
echo "== 34. 0.13.2: the shared folder ~/Android, an .apk with .obb files, no surprise downloads, the report file"
PY=/System/Index/bin/python3; SH=$K/bin/gobo-android-share; AI=$K/bin/gobo-apk-info
# Android's root shell (lxc-attach): /storage/emulated/0 goes through MediaProvider's FUSE, as for apps
AS() { S "$K/bin/gobo-android shell sh -c \"$1\" 2>&1" | tr -d '\r' | grep -v GIRepository; }
EDPKG=org.billthefarmer.editor
check "the share helper and the APK reader are in the system copy, root's, 755" S "for f in gobo-android-share gobo-apk-info; do [ \"\$(stat -c %U:%a $K/bin/\$f)\" = root:755 ] || exit 1; done"
check "  ... both are valid Python" S "$PY -I -c 'import ast, sys; [ast.parse(open(f).read()) for f in sys.argv[1:]]' $SH $AI"
check "the share helper refuses root, a system account, a bad name, and a start as a user" S "! $PY -I $SH prepare root 2>/dev/null && ! $PY -I $SH prepare bin 2>/dev/null && ! $PY -I $SH prepare 'a;b' 2>/dev/null && ! su lab -c '$PY -I $SH prepare lab' 2>/dev/null"
# 3.2 the APK reader and the .obb name rule (no Android needed)
S "mkdir -p /Data/Variable/tmp/s34 && chmod 755 /Data/Variable/tmp/s34 && cat > /Data/Variable/tmp/s34/editor.apk && chmod 644 /Data/Variable/tmp/s34/editor.apk" < "$EDAPK"
check "the APK reader: package and version of Editor" S "$PY -I $AI info /Data/Variable/tmp/s34/editor.apk | grep -qx package=$EDPKG && $PY -I $AI info /Data/Variable/tmp/s34/editor.apk | grep -qx version_code=198"
check ".obb names: main/patch of the package accepted; another package, a longer name, no version refused" S "$PY -I $AI obb-check $EDPKG main.198.$EDPKG.obb && $PY -I $AI obb-check $EDPKG patch.7.$EDPKG.obb && ! $PY -I $AI obb-check $EDPKG main.1.org.other.obb && ! $PY -I $AI obb-check $EDPKG main.1.$EDPKG.evil.obb && ! $PY -I $AI obb-check $EDPKG main.$EDPKG.obb"
check "the report file goes to ~/Documents, never the Desktop" S "grep -q '/Documents' $K/bin/gobo-android-report && ! grep -v '^ *#' $K/bin/gobo-android-report | grep -q 'Desktop'"
# 3.3 no surprise downloads (the Desktops window and the download state; the Settings page by hand, screenshots)
S "$K/kit stop > /dev/null 2>&1; chvt 7"   # Android off for the checks below
L 'require("spin.desktops").hide() require("spin.android").refresh() return "x"' > /dev/null; sleep 4   # the Lua state follows the stop at the end of section 33
r=$(LUA 'local a = require("spin.android") local d = require("spin.desktops") local keep = a.IMAGES_SUMS a.IMAGES_SUMS = "/nonexistent" d.show() d.start_android() local r = tostring(d.android_missing_shown) .. " " .. a.state a.IMAGES_SUMS = keep d.hide() return r')
echo "      (got: $r)"
check "+ Android desktop without the image: the message (Settings -> Software -> Android), nothing started" bash -c "[ \"\$1\" = 'true off' ]" _ "$r"
check "  ... no download started" S "! test -e /run/gobo-android/download.state && ! pgrep -f '[g]obo-android-images' > /dev/null"
S "setsid sleep 40 < /dev/null > /dev/null 2>&1 & echo \"download 42 pid \$!\" > /run/gobo-android/download.state"
r=$(LUA 'local a = require("spin.android") a.downloading = a.download_state() local d = require("spin.desktops") d.show() local r = tostring(d.android_detail) d.start_android() r = r .. "|" .. a.state d.hide() return r')
check "while Settings downloads: the tile says Downloading Android... 42 %, a click starts nothing" bash -c "printf '%s\n' \"\$1\" | grep -q '^Downloading Android.* 42 %|off\$'" _ "$r"
S "pkill -x -f 'sleep 40'; sleep 1"
r=$(LUA 'local a = require("spin.android") return tostring(a.download_state())')
check "  ... a state file of a process that is gone counts as no download" bash -c "[ \"\$1\" = nil ]" _ "$r"
S "rm -f /run/gobo-android/download.state"
LUA 'local a = require("spin.android") a.downloading = nil return "x"' > /dev/null
check "Settings > Android: the sizes from Waydroid's list (system + vendor = download)" bash -c "\"$here/ssh.sh\" '$K/bin/gobo-android-images sizes' | tr -d '\r' | awk -F= '/^system=/{s=\$2} /^vendor=/{v=\$2} /^download=/{d=\$2} END{exit !(s > 100000000 && v > 10000000 && d == s + v)}'"
# 3.1 the shared folder: start Android, wait for "shown"
S "$K/kit stop > /dev/null 2>&1; chvt 7"
S "rm -f /Users/lab/.config/goborefined/android-bookmark; sed -i '\\|/Users/lab/Android Android|d' /Users/lab/.config/gtk-3.0/bookmarks 2>/dev/null; true"
r=$(LAB "gobo-android start sw; echo rc=\$?"); echo "$r" | grep -i android | tail -n 2 | sed 's/^/      /'
check "start: it says where the shared folder is" bash -c "printf '%s\n' \"\$1\" | grep -q '~/Android' && printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... Android boots" wait_boot 300
share_shown() { local i; for i in $(seq 1 24); do S 'grep -q "^shown" /run/gobo-android/share.state' && return 0; sleep 5; done; return 1; }
check "~/Android is shown inside Android as Linux" share_shown
check "  ... status: share=shown" bash -c "\"$here/ssh.sh\" \"su lab -c 'gobo-android status'\" | tr -d '\r' | grep -q '^share=shown in Android as Linux'"
check "~/Android: lab's; no group, no others; ACL for Android's media_rw (1023) and a default entry for lab" S "[ \"\$(stat -c %U /Users/lab/Android)\" = lab ] && a=\$(getfacl -pn /Users/lab/Android) && echo \"\$a\" | grep -qx 'group::---' && echo \"\$a\" | grep -qx 'other::---' && echo \"\$a\" | grep -qx 'group:1023:rwx' && echo \"\$a\" | grep -qx 'default:user:1000:rwx'"
check "the file manager has a bookmark for it (once)" S "[ \"\$(grep -cx 'file:///Users/lab/Android Android' /Users/lab/.config/gtk-3.0/bookmarks)\" = 1 ]"
check "nothing is mounted on Linux for it" S "! grep -q '/Users/lab/Android' /proc/mounts"
check "  ... the watcher runs (as root)" S "[ \"\$(ps -o user= -p \$(cat /run/gobo-android/share.pid))\" = root ]"
check "another user cannot look into it" S "! su kid -s /bin/sh -c 'ls /Users/lab/Android' > /dev/null 2>&1"
S "su lab -c 'echo from-linux-34 > ~/Android/t34-linux.txt'"; sleep 6
r=$(AS 'cat /storage/emulated/0/Linux/t34-linux.txt')
check "a file written on Linux reads in Android (/storage/emulated/0/Linux)" bash -c "printf '%s\n' \"\$1\" | grep -qx from-linux-34" _ "$r"
AS 'echo from-android-34 > /storage/emulated/0/Linux/t34-android.txt; mkdir /storage/emulated/0/Linux/t34dir' > /dev/null; sleep 6
check "a file written in Android: lab reads, changes and deletes it without sudo" S "su lab -c 'cat ~/Android/t34-android.txt | grep -qx from-android-34 && echo more >> ~/Android/t34-android.txt && touch ~/Android/t34dir/x && rm -r ~/Android/t34-android.txt ~/Android/t34dir'"
S "su lab -c 'rm ~/Android/t34-linux.txt'"; sleep 6
r=$(AS 'echo again > /storage/emulated/0/Linux/t34-linux.txt; echo rc=\$?')
check "deleted on Linux, the same name made again in Android (no stale entry)" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... and Linux sees it" S "su lab -c 'cat ~/Android/t34-linux.txt' | grep -qx again && su lab -c 'rm ~/Android/t34-linux.txt'"
# 3.2 .apk with .obb (Android running); Editor is installed from section 25/32
S "cd /Data/Variable/tmp/s34 && head -c 3145728 /dev/urandom > main.199.$EDPKG.obb && head -c 1024 /dev/urandom > main.1.org.other.obb && head -c 1024 /dev/urandom > patch.199.$EDPKG.obb && chmod 644 *.obb && chmod 600 patch.199.$EDPKG.obb && chmod 755 ."
D34=/Data/Variable/tmp/s34; OBBD="$KV/user/lab/waydroid/data/media/0/Android/obb/$EDPKG"
S "rm -rf $OBBD"
# (rc as \\\$?: LAB puts the line inside double quotes on the VM, where a plain \$? is the previous command's)
r=$(LAB "gobo-android apps install $D34/editor.apk $D34/main.1.org.other.obb; echo rc=\\\$?")
check "a .obb of another app: refused with the reason, nothing installed" bash -c "printf '%s\n' \"\$1\" | grep -q 'does not belong to $EDPKG' && ! printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... no obb folder made" S "! test -e $OBBD"
r=$(LAB "gobo-android apps install $D34/editor.apk $D34/main.199.$EDPKG.obb; echo rc=\\\$?"); echo "$r" | tail -n 2 | sed 's/^/      /'
check "Editor with its .obb: installed, progress shown" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0 && printf '%s\n' \"\$1\" | grep -q '^obb: main.199.$EDPKG.obb 100 %' && printf '%s\n' \"\$1\" | grep -q 'obb: installed main.199'" _ "$r"
check "  ... in Android/obb/<package>, the app's own, group ext_obb_rw (1079), 0660, the same bytes" S "u=\$(stat -c %u $KV/user/lab/waydroid/data/data/$EDPKG) && [ \"\$(stat -c %u:%g:%a $OBBD)\" = \$u:1079:2770 ] && [ \"\$(stat -c %u:%g:%a $OBBD/main.199.$EDPKG.obb)\" = \$u:1079:660 ] && cmp -s $D34/main.199.$EDPKG.obb $OBBD/main.199.$EDPKG.obb"
r=$(LAB "gobo-android apps install $D34/editor.apk $D34/patch.199.$EDPKG.obb; echo rc=\\\$?")
check "a .obb the user cannot read: refused before anything is installed" bash -c "printf '%s\n' \"\$1\" | grep -q 'cannot read' && ! printf '%s\n' \"\$1\" | grep -q '^installed' && ! printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... no patch file, no .part file left; the main .obb kept" S "! ls -A $OBBD | grep -q patch && ! ls -A $OBBD | grep -q '[.]part' && test -f $OBBD/main.199.$EDPKG.obb"
# .xapk (made here: Editor's APK, a manifest.json and a 3 MB .obb under Android/obb/<package>/)
S "cd $D34 && rm -rf $OBBD && /System/Index/bin/python3 -I -c 'import zipfile, json, os; z = zipfile.ZipFile(\"t.xapk\", \"w\"); z.writestr(\"manifest.json\", json.dumps({\"package_name\": \"$EDPKG\"})); z.write(\"editor.apk\", \"$EDPKG.apk\"); z.writestr(\"Android/obb/$EDPKG/main.198.$EDPKG.obb\", os.urandom(3145728)); z.close()' && chmod 644 t.xapk"
r=$(LAB "gobo-android apps install $D34/t.xapk; echo rc=\\\$?"); echo "$r" | tail -n 2 | sed 's/^/      /'
check ".xapk: the app and its .obb installed" bash -c "printf '%s\n' \"\$1\" | grep -qx rc=0" _ "$r"
check "  ... the .obb in Android/obb/<package>, the app's, 0660" S "u=\$(stat -c %u $KV/user/lab/waydroid/data/data/$EDPKG) && [ \"\$(stat -c %u:%g:%a $OBBD/main.198.$EDPKG.obb)\" = \$u:1079:660 ] && [ \$(stat -c %s $OBBD/main.198.$EDPKG.obb) = 3145728 ]"
S "rm -rf $OBBD $D34"
# stop: the mount and the watcher end with Android
S "$K/kit stop > /dev/null 2>&1; chvt 7"
check "after stop: no watcher, nothing of the share mounted, the files stay in ~/Android" S "! pgrep -f '[g]obo-android-share' > /dev/null && ! grep -q 'Android' /proc/mounts && test -d /Users/lab/Android && ! test -e /run/gobo-android/share.state"
fi

echo "== 16. the desktop's programs and Python are untouched"
S "$LDD_CMD" > "$OUT/ldd-after2.txt"
check "ldd of awesome and Xorg identical to before stage 2" cmp -s "$OUT/ldd-before.txt" "$OUT/ldd-after2.txt"
check "the system's python3 still has no gi" bash -c "\"$here/ssh.sh\" \"python3 -c 'import gi' 2>&1\" | grep -q \"No module named 'gi'\""
check "nothing of LXC/Waydroid/gbinder in /System/Index" S "! ls /System/Index/lib /System/Index/bin | grep -qE '^liblxc|^lxc-|^libgbinder|^libglibutil|^waydroid\$'"
fi
S 'rm -f /tmp/gobo-uinput.py /tmp/gobo-scan.py /Data/Variable/tmp/android-kit.tgz; rm -rf /tmp/android-fixtures'
echo "passed $pass, failed $fail${failed:+:$failed}"
[ $fail = 0 ]
