#!/usr/bin/env bash
# Lab test (0.11.2): Rolling Apps Standard (gobo-lane) —
#   1. Built-in lanes list (firefox-esr installed, google-chrome opt-in / not installed)
#   2. Real live Google Chrome APT repo OpenPGP verification (gobo-lane check google-chrome)
#   3. Full custom apt-deb lifecycle via local signed test repo (add, install, update, undo,
#      tamper refusal, broken-health auto-rollback, remove, unplug)
#   4. Firefox ESR remove + reconcile-stays-removed + reinstall round-trip
#   5. gobo-settings-helper admin guards
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1" < /dev/null; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

echo "== 1. Built-in lanes & zero-bloat defaults"
lst=$(S 'gobo-lane list')
ok "list includes firefox-esr (installed)" "$lst" "^firefox-esr	Firefox ESR	.*	builtin	153\."
ok "list includes google-chrome (not installed by default)" "$lst" "^google-chrome	Google Chrome	.*	builtin	none	"
no "/Programs/Google-Chrome does not exist by default" "$(S 'ls -d /Programs/Google-Chrome 2>&1')" "^/Programs/Google-Chrome$"

echo "== 2. Live Google Chrome official APT OpenPGP verification"
chk_gc=$(S 'gobo-lane check google-chrome 2>&1; echo "RC=$?"')
ok "live Google Release.gpg verifies against pinned Google primary key" "$chk_gc" "VERIFIED-OK primary=EB4C1BFD4F042F6DDDCCEC917721F63BD38B4796"
ok "live Google Chrome check reports AVAILABLE version" "$chk_gc" "AVAILABLE [0-9][0-9]*\."
ok "live Google Chrome check exits 0" "$chk_gc" "RC=0"

echo "== 3. Custom pluggable apt-deb lane end-to-end lifecycle (local signed repo)"
synth_out=$(S '
set -u
TMP=$(mktemp -d /Data/Variable/tmp/lane-synth.XXXXXX)
cleanup() {
   [ -n "${PID:-}" ] && kill "$PID" 2>/dev/null || true
   rm -rf "$TMP"
   # Clean up any leftover test lane
   gobo-lane remove test-app >/dev/null 2>&1 || true
   gobo-lane unplug test-app >/dev/null 2>&1 || true
}
trap cleanup EXIT

# Build real ephemeral RFC 4880 v4 RSA primary key + signing helper + real .deb packages in Python
python3 - "$TMP" <<'\''PY'\''
import base64, hashlib, os, struct, subprocess, sys, tarfile, time

tmp = sys.argv[1]
repo = os.path.join(tmp, "repo")
lane_dir = os.path.join(tmp, "test-app-lane")
os.makedirs(lane_dir, exist_ok=True)

# 1. Generate 2048-bit RSA keypair via openssl
priv_pem = os.path.join(tmp, "priv.pem")
subprocess.check_call(["openssl", "genrsa", "-out", priv_pem, "2048"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
txt = subprocess.check_output(["openssl", "rsa", "-in", priv_pem, "-text", "-noout"], text=True)

def extract_hex(label):
    lines = txt.splitlines()
    cap = False
    out = []
    for ln in lines:
        if ln.startswith(label):
            cap = True
            rest = ln.split(":", 1)[1].strip()
            if rest and "(" in rest:
                return int(rest.split()[0])
            continue
        if cap:
            if ln.startswith(" ") or ln.startswith("\t"):
                out.append(ln.strip())
            else:
                break
    return bytes.fromhex("".join(out).replace(":", "").lstrip("00") or "00")

n_bytes = extract_hex("modulus:")
if n_bytes[0] == 0:
    n_bytes = n_bytes.lstrip(b"\x00")
e_int = extract_hex("publicExponent:")
e_bytes = e_int.to_bytes((e_int.bit_length() + 7) // 8, "big")

def mpi(b):
    b = b.lstrip(b"\x00") or b"\x00"
    bits = (len(b) - 1) * 8 + b[0].bit_length()
    return struct.pack(">H", bits) + b

def old_pkt(tag, body):
    if len(body) < 256:
        return bytes([0x80 | (tag << 2) | 0, len(body)]) + body
    return bytes([0x80 | (tag << 2) | 1]) + struct.pack(">H", len(body)) + body

def armor(kind, raw):
    b64 = base64.encodebytes(raw).decode("ascii")
    return f"-----BEGIN PGP {kind}-----\n\n{b64}-----END PGP {kind}-----\n"

created = int(time.time()) - 60
pub_body = b"\x04" + struct.pack(">I", created) + b"\x01" + mpi(n_bytes) + mpi(e_bytes)
fp_bytes = hashlib.sha1(b"\x99" + struct.pack(">H", len(pub_body)) + pub_body).digest()
fp_hex = fp_bytes.hex().upper()

key_pkt = old_pkt(6, pub_body) + old_pkt(13, b"GoboRefined Test Key <test@local>")
with open(os.path.join(lane_dir, "signing-key.asc"), "w") as f:
    f.write(armor("PUBLIC KEY BLOCK", key_pkt))

def sign_detached(data_path, sig_path):
    data = open(data_path, "rb").read()
    # Hashed subpackets: creation time (2) + issuer fp (33)
    sub_time = bytes([5, 2]) + struct.pack(">I", int(time.time()))
    sub_fp = bytes([22, 33, 4]) + fp_bytes
    hsubs = sub_time + sub_fp
    hdr = b"\x04\x00\x01\x08" + struct.pack(">H", len(hsubs)) + hsubs
    h = hashlib.sha256()
    h.update(data)
    h.update(hdr)
    h.update(b"\x04\xff" + struct.pack(">I", len(hdr)))
    digest = h.digest()
    dig_p = os.path.join(tmp, "dig.bin")
    sig_bin = os.path.join(tmp, "sig.bin")
    open(dig_p, "wb").write(digest)
    subprocess.check_call([
        "openssl", "pkeyutl", "-sign", "-inkey", priv_pem,
        "-pkeyopt", "digest:sha256", "-in", dig_p, "-out", sig_bin
    ])
    raw_sig = open(sig_bin, "rb").read()
    sig_body = hdr + struct.pack(">H", 0) + digest[:2] + mpi(raw_sig)
    open(sig_path, "w").write(armor("SIGNATURE", old_pkt(2, sig_body)))

def make_deb(out_deb, ver, script_body):
    d = os.path.join(tmp, f"deb-{ver}")
    os.makedirs(d, exist_ok=True)
    open(os.path.join(d, "debian-binary"), "w").write("2.0\n")
    with tarfile.open(os.path.join(d, "control.tar.gz"), "w:gz") as tf:
        info = tarfile.TarInfo("control")
        c = f"Package: test-app\nVersion: {ver}\nArchitecture: amd64\n".encode()
        info.size = len(c)
        tf.addfile(info, __import__("io").BytesIO(c))
    with tarfile.open(os.path.join(d, "data.tar.xz"), "w:xz") as tf:
        b = script_body.encode()
        ti = tarfile.TarInfo("opt/test-app/test-app")
        ti.size = len(b); ti.mode = 0o755
        tf.addfile(ti, __import__("io").BytesIO(b))
        desk = b"[Desktop Entry]\nType=Application\nName=Test App\nExec=/usr/bin/test-app %U\nIcon=test-app\nCategories=Utility;\n"
        ti2 = tarfile.TarInfo("usr/share/applications/test-app.desktop")
        ti2.size = len(desk); ti2.mode = 0o644
        tf.addfile(ti2, __import__("io").BytesIO(desk))
    subprocess.check_call(["ar", "rcs", out_deb, "debian-binary", "control.tar.gz", "data.tar.xz"], cwd=d)

def make_repo(sub, ver, script_body, tamper_release=False):
    r = os.path.join(repo, sub)
    pool = os.path.join(r, "pool/main/t/test-app")
    dist = os.path.join(r, "dists/stable")
    pkgdir = os.path.join(dist, "main/binary-amd64")
    os.makedirs(pool, exist_ok=True)
    os.makedirs(pkgdir, exist_ok=True)
    deb_rel = f"pool/main/t/test-app/test-app_{ver}_amd64.deb"
    deb_path = os.path.join(r, deb_rel)
    make_deb(deb_path, ver, script_body)
    deb_bytes = open(deb_path, "rb").read()
    deb_sha = hashlib.sha256(deb_bytes).hexdigest()
    pkgs_txt = (
        f"Package: test-app\nVersion: {ver}\nArchitecture: amd64\n"
        f"Filename: {deb_rel}\nSize: {len(deb_bytes)}\nSHA256: {deb_sha}\n\n"
    ).encode()
    pkgs_path = os.path.join(pkgdir, "Packages")
    open(pkgs_path, "wb").write(pkgs_txt)
    pkgs_sha = hashlib.sha256(pkgs_txt).hexdigest()
    rel_txt = (
        f"Origin: Test\nSuite: stable\nCodename: stable\nArchitectures: amd64\nComponents: main\n"
        f"SHA256:\n {pkgs_sha} {len(pkgs_txt)} main/binary-amd64/Packages\n"
    ).encode()
    rel_path = os.path.join(dist, "Release")
    open(rel_path, "wb").write(rel_txt)
    sign_detached(rel_path, os.path.join(dist, "Release.gpg"))
    if tamper_release:
        open(rel_path, "ab").write(b" ")

make_repo("v1", "1.0.0-1", "#!/bin/sh\necho test-app 1.0.0-1\n")
make_repo("v2", "2.0.0-1", "#!/bin/sh\necho test-app 2.0.0-1\n")
make_repo("v3bad", "3.0.0-1", "#!/bin/sh\nexit 1\n")
make_repo("tamper", "9.0.0-1", "#!/bin/sh\necho evil\n", tamper_release=True)

open(os.path.join(lane_dir, "lane.conf"), "w").write(f"""id=test-app
name=Test App
summary=Synthetic signed APT test lane
category=Testing
type=apt-deb
builtin=no
removable=yes
program=Test-App
repo_url=http://127.0.0.1:18773/v1
dist=stable
component=main
package=test-app
arch=amd64
primary_fp={fp_hex}
bin_name=test-app
bin_rel=opt/test-app/test-app
desktop_rel=usr/share/applications/test-app.desktop
icon_name=test-app
health_args=--version
""")
PY

python3 -m http.server 18773 --bind 127.0.0.1 --directory "$TMP/repo" >/dev/null 2>&1 &
PID=$!; sleep 1

echo "ADD=$(gobo-lane add "$TMP/test-app-lane" 2>&1)"
echo "INST=$(gobo-lane install test-app 2>&1 | tail -n 1)"
echo "VER1=$(test-app --version 2>&1)"
echo "DESK=$(grep -m1 "^Exec=" /System/Index/share/applications/test-app.desktop 2>&1)"
echo "UPD=$(gobo-lane update test-app --repo-url http://127.0.0.1:18773/v2 2>&1 | tail -n 1)"
echo "VER2=$(test-app --version 2>&1)"
echo "UNDO=$(gobo-lane undo test-app 2>&1 | tail -n 1)"
echo "VER_UNDO=$(test-app --version 2>&1)"
echo "TAMPER=$(gobo-lane check test-app --repo-url http://127.0.0.1:18773/tamper 2>&1);T_RC=$?"
echo "BADHC=$(gobo-lane update test-app --repo-url http://127.0.0.1:18773/v3bad 2>&1 | tail -n 1);B_RC=$?"
echo "VER_AFTER_BAD=$(test-app --version 2>&1)"
echo "REM=$(gobo-lane remove test-app 2>&1 | tail -n 1)"
echo "GONE=$(test -e /System/Index/bin/test-app && echo STILL_THERE || echo GONE)"
echo "UNPLUG=$(gobo-lane unplug test-app 2>&1)"
echo "UNPLUG_GONE=$(test -e /System/Settings/gobo-lanes/test-app && echo STILL_THERE || echo GONE)"
')
ok "custom lane plugs in cleanly (gobo-lane add)" "$synth_out" "ADD=ADDED-LANE test-app"
ok "custom apt-deb installs after OpenPGP + SHA256 verify" "$synth_out" "INST=INSTALLED-OK Test App 1\.0\.0-1"
ok "installed binary executes cleanly (1.0.0-1)" "$synth_out" "VER1=test-app 1\.0\.0-1"
ok ".desktop Exec rewritten to /System/Index/bin/test-app" "$synth_out" "DESK=Exec=/System/Index/bin/test-app %U"
ok "update upgrades 1.0.0-1 -> 2.0.0-1" "$synth_out" "UPD=UPDATED-OK Test App 1\.0\.0-1 -> 2\.0\.0-1"
ok "updated binary reports 2.0.0-1" "$synth_out" "VER2=test-app 2\.0\.0-1"
ok "undo switches back to 1.0.0-1" "$synth_out" "UNDO=UNDONE Test App 2\.0\.0-1 -> 1\.0\.0-1"
ok "binary after undo reports 1.0.0-1" "$synth_out" "VER_UNDO=test-app 1\.0\.0-1"
ok "1-byte tampered Release rejected (BAD-SIGNATURE)" "$synth_out" "TAMPER=BAD-SIGNATURE"
ok "broken health-check update rolled back automatically" "$synth_out" "failed startup health check and was rolled back"
ok "binary remains working 1.0.0-1 after auto-rollback" "$synth_out" "VER_AFTER_BAD=test-app 1\.0\.0-1"
ok "remove cleanly deletes installed app" "$synth_out" "REM=REMOVED Test App"
ok "binary symlink gone after remove" "$synth_out" "GONE=GONE"
ok "unplug cleanly removes custom lane definition" "$synth_out" "UNPLUG=UNPLUGGED-LANE test-app"
ok "custom lane folder gone after unplug" "$synth_out" "UNPLUG_GONE=GONE"

echo "== 4. Firefox ESR remove + reconcile-stays-removed + reinstall"
ff_out=$(S '
set -e
echo "REM=$(gobo-lane remove firefox-esr 2>&1 | tail -n 1)"
echo "ST_REM=$(gobo-lane status firefox-esr | grep "^installed=")"
echo "BIN_GONE=$(test -e /System/Index/bin/firefox && echo STILL_THERE || echo GONE)"
gobo-lane reconcile >/dev/null 2>&1
echo "ST_AFTER_REC=$(gobo-lane status firefox-esr | grep "^installed=")"
# Reactivate local slot ESR without hitting network if already up to date
echo "REINST=$(gobo-lane install firefox-esr 2>&1 | tail -n 1)"
echo "BIN_BACK=$(firefox --version 2>&1)"
')
ok "Firefox ESR removes cleanly via gobo-lane" "$ff_out" "REM=REMOVED Firefox ESR"
ok "status reports installed=none while removed" "$ff_out" "ST_REM=installed=none"
ok "/System/Index/bin/firefox unlinked while removed" "$ff_out" "BIN_GONE=GONE"
ok "reconcile keeps Firefox removed across A/B updates" "$ff_out" "ST_AFTER_REC=installed=none"
ok "Firefox ESR reinstalls cleanly" "$ff_out" "BIN_BACK=Mozilla Firefox 153\."

echo "== 5. Helper admin guards"
ok "helper refuses non-admin lane-install" "$(S 'SUDO_USER=nobody gobo-settings-helper lane-install google-chrome 2>&1; echo rc=$?' | tr '\n' ' ')" "rc=1"
ok "helper refuses non-admin lane-remove" "$(S 'SUDO_USER=nobody gobo-settings-helper lane-remove firefox-esr 2>&1; echo rc=$?' | tr '\n' ' ')" "rc=1"
ok "helper refuses non-admin lane-unplug" "$(S 'SUDO_USER=nobody gobo-settings-helper lane-unplug google-chrome 2>&1; echo rc=$?' | tr '\n' ' ')" "rc=1"

echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
