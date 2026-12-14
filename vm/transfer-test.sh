#!/usr/bin/env bash
# Lab test (0.11.4): File Transfers & AppImage Wayland Compatibility —
#   1. Wayland client shared libraries (libwayland-client/cursor/egl/server) on X11 desktop
#   2. Wi-Fi File Drop (gobo-drop-server streaming upload/download/range/collision/traversal,
#      firewall port 8090 open/close via sudo -n, gobo-drop GUI + PCManFM sidebar symbol)
#   3. GVfs FTP (ftp://) inside lab's D-Bus session:
#      a) Anonymous FTP mount, list, read, upload, unmount
#      b) Username + password authenticated FTP:
#         - anonymous rejected
#         - wrong password rejected
#         - right username + password via GIO MountOperation (same flow as PCManFM dialog)
#           mounts, lists, reads, uploads, and unmounts cleanly!
set -euo pipefail
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
S() { "$here/ssh.sh" "$1" < /dev/null; }
pass=0 fail=0
ok() { if echo "$2" | grep -q -- "$3"; then echo "PASS $1"; pass=$((pass+1)); else echo "FAIL $1: got [$2], want /$3/"; fail=$((fail+1)); fi; }
no() { if echo "$2" | grep -q -- "$3"; then echo "FAIL $1: got [$2], must not match /$3/"; fail=$((fail+1)); else echo "PASS $1"; pass=$((pass+1)); fi; }

echo "== 1. Wayland client libraries (AppImage compatibility on X11)"
wl_out=$(S 'python3 -c "
import ctypes
for lib in (\"libwayland-client.so.0\", \"libwayland-cursor.so.0\", \"libwayland-egl.so.1\", \"libwayland-server.so.0\"):
    ctypes.CDLL(lib)
    print(\"LOADED\", lib)
" 2>&1')
ok "libwayland-client.so.0 loads via dlopen" "$wl_out" "LOADED libwayland-client.so.0"
ok "libwayland-cursor.so.0 loads via dlopen (LocalSend fix)" "$wl_out" "LOADED libwayland-cursor.so.0"
ok "libwayland-egl.so.1 loads via dlopen" "$wl_out" "LOADED libwayland-egl.so.1"
ok "libwayland-server.so.0 loads via dlopen" "$wl_out" "LOADED libwayland-server.so.0"
x11_out=$(S 'pid=$(pgrep -u lab -x awesome | head -n 1); tr "\0" "\n" < /proc/$pid/environ | grep -E "^(DISPLAY|WAYLAND_DISPLAY)=" || true')
ok "desktop session stays on X11 (DISPLAY=:0)" "$x11_out" "^DISPLAY=:0"
no "no WAYLAND_DISPLAY set (stays 100% X11)" "$x11_out" "^WAYLAND_DISPLAY="

echo "== 2. Wi-Fi File Drop (gobo-drop-server, firewall hook, PCManFM left-pane shortcut)"
bin_out=$(S '
test -x /System/Index/bin/gobo-drop && echo "DROP_BIN=ok"
test -x /System/Index/bin/gobo-drop-server && echo "SERVER_BIN=ok"
test -f /System/Index/share/applications/gobo-drop.desktop && echo "DESKTOP=ok"
luac -p /Programs/GoboSpin/Current/share/gobo-settings/gobo-drop.lua && echo "LUA_OK=ok"
strings /Programs/LibFM/1.2.5/lib/libfm-gtk3.so.4 | grep -q "Wi-Fi File Drop" && echo "SIDEBAR_LBL=ok"
strings /Programs/LibFM/1.2.5/lib/libfm-gtk3.so.4 | grep -q "gobo-drop://" && echo "SIDEBAR_URI=ok"
')
ok "gobo-drop launcher installed" "$bin_out" "DROP_BIN=ok"
ok "gobo-drop-server installed" "$bin_out" "SERVER_BIN=ok"
ok "gobo-drop.desktop installed" "$bin_out" "DESKTOP=ok"
ok "gobo-drop.lua compiles cleanly" "$bin_out" "LUA_OK=ok"
ok "LibFM has Wi-Fi File Drop left-pane label" "$bin_out" "SIDEBAR_LBL=ok"
ok "LibFM has gobo-drop:// sidebar click hook" "$bin_out" "SIDEBAR_URI=ok"

drop_out=$(S '
set -u
TMP=$(mktemp -d /Data/Variable/tmp/drop-test.XXXXXX)
chown lab:users "$TMP"
cleanup() {
   [ -n "${SPID:-}" ] && kill "$SPID" 2>/dev/null || true
   rm -rf "$TMP"
   /System/Index/bin/gobo-settings-helper drop-port close >/dev/null 2>&1 || true
}
trap cleanup EXIT

su lab -c "/System/Index/bin/gobo-drop-server --dir $TMP --port 18090 --bind 127.0.0.1" > "$TMP.log" 2>&1 &
SPID=$!
for _ in $(seq 1 30); do
   grep -q "\"ready\"" "$TMP.log" && break
   sleep 0.2
done
grep -q "\"ready\"" "$TMP.log" && echo "SERVER_READY=ok"

python3 - "$TMP" <<'\''PY'\''
import hashlib, json, os, sys, urllib.error, urllib.request

shared = sys.argv[1]
base = "http://127.0.0.1:18090"

# 1. Offline HTML UI check
html = urllib.request.urlopen(base + "/").read().decode("utf-8")
assert "Wi-Fi File Drop" in html
assert "http://" not in html and "https://" not in html, "external link found in offline UI"
print("HTML_OFFLINE=ok")

# 2. Streaming PUT upload (2 MB binary payload)
payload = os.urandom(2 * 1024 * 1024)
want_sha = hashlib.sha256(payload).hexdigest()
req = urllib.request.Request(base + "/upload?name=update-test.bin", data=payload, method="PUT")
req.add_header("Content-Length", str(len(payload)))
resp = json.loads(urllib.request.urlopen(req).read().decode("utf-8"))
assert resp["ok"] and resp["saved_as"] == "update-test.bin"
got_sha = hashlib.sha256(open(os.path.join(shared, "update-test.bin"), "rb").read()).hexdigest()
assert got_sha == want_sha
print("PUT_UPLOAD=ok")

# 3. Duplicate filename collision avoidance (never overwrites)
req2 = urllib.request.Request(base + "/upload?name=update-test.bin", data=b"second", method="PUT")
req2.add_header("Content-Length", "6")
resp2 = json.loads(urllib.request.urlopen(req2).read().decode("utf-8"))
assert resp2["saved_as"] == "update-test (2).bin"
assert open(os.path.join(shared, "update-test (2).bin"), "rb").read() == b"second"
print("COLLISION_SAFE=ok")

# 4. Path traversal upload sanitized into shared folder only
req3 = urllib.request.Request(base + "/upload?name=../../etc/evil.txt", data=b"safe", method="PUT")
req3.add_header("Content-Length", "4")
resp3 = json.loads(urllib.request.urlopen(req3).read().decode("utf-8"))
assert resp3["saved_as"] == "evil.txt"
assert os.path.isfile(os.path.join(shared, "evil.txt"))
print("TRAVERSAL_UPLOAD_SAFE=ok")

# 5. File listing API
files = json.loads(urllib.request.urlopen(base + "/api/files").read().decode("utf-8"))["files"]
names = {f["name"] for f in files}
assert {"update-test.bin", "update-test (2).bin", "evil.txt"} <= names
print("API_LIST=ok")

# 6. Full download + Range download + download traversal refusal
dl = urllib.request.urlopen(base + "/download/update-test.bin").read()
assert hashlib.sha256(dl).hexdigest() == want_sha
rreq = urllib.request.Request(base + "/download/update-test.bin", headers={"Range": "bytes=0-99"})
rresp = urllib.request.urlopen(rreq)
assert rresp.status == 206 and rresp.read() == payload[:100]
try:
    urllib.request.urlopen(base + "/download/..%2f..%2fetc%2fpasswd")
    assert False, "traversal should fail"
except urllib.error.HTTPError as e:
    assert e.code in (403, 404)
print("DOWNLOAD_AND_RANGE=ok")
PY

# 7. Firewall open/close via sudo -n as lab
su lab -c "sudo -n /System/Index/bin/gobo-settings-helper drop-port open" && echo "FW_OPEN_CMD=ok"
iptables -S GOBO_OPEN | grep -q -- "--dport 8090 -j ACCEPT" && echo "FW_RULE_OPEN=ok"
su lab -c "sudo -n /System/Index/bin/gobo-settings-helper drop-port close" && echo "FW_CLOSE_CMD=ok"
if iptables -S GOBO_OPEN | grep -q -- "--dport 8090"; then echo "FW_RULE_CLOSED=FAIL"; else echo "FW_RULE_CLOSED=ok"; fi
')
ok "gobo-drop-server starts and signals ready" "$drop_out" "SERVER_READY=ok"
ok "web UI is 100% offline (no external CDN URLs)" "$drop_out" "HTML_OFFLINE=ok"
ok "streaming 2 MB PUT upload matches SHA-256" "$drop_out" "PUT_UPLOAD=ok"
ok "duplicate upload creates (2) copy instead of overwriting" "$drop_out" "COLLISION_SAFE=ok"
ok "path-traversal upload sanitized inside shared folder" "$drop_out" "TRAVERSAL_UPLOAD_SAFE=ok"
ok "/api/files lists uploaded files" "$drop_out" "API_LIST=ok"
ok "download, HTTP Range 206, and traversal block work" "$drop_out" "DOWNLOAD_AND_RANGE=ok"
ok "lab can open port 8090 via sudo -n drop-port open" "$drop_out" "FW_OPEN_CMD=ok"
ok "iptables GOBO_OPEN accepts TCP 8090 when open" "$drop_out" "FW_RULE_OPEN=ok"
ok "lab can close port 8090 via sudo -n drop-port close" "$drop_out" "FW_CLOSE_CMD=ok"
ok "iptables GOBO_OPEN removes TCP 8090 when closed" "$drop_out" "FW_RULE_CLOSED=ok"

echo "== 3. GVfs FTP (ftp://) — Anonymous AND Username+Password Authenticated"
ftp_out=$(S '
set -u
TMP=$(mktemp -d /Data/Variable/tmp/ftp-test.XXXXXX)
mkdir -p "$TMP/anon" "$TMP/auth"
printf "hello-from-anonymous-ftp\n" > "$TMP/anon/hello.txt"
printf "secret-phone-payload-42\n" > "$TMP/auth/secret.txt"
printf "upload-from-gobo-anon\n" > "$TMP/up_anon.txt"
printf "upload-from-gobo-auth\n" > "$TMP/up_auth.txt"
chown -R lab:users "$TMP"

cat > "$TMP/mini-ftp.py" <<'\''PY'\''
import os, socket, sys, threading

port = int(sys.argv[1])
root = os.path.realpath(sys.argv[2])
req_user = sys.argv[3] if len(sys.argv) > 3 else ""
req_pass = sys.argv[4] if len(sys.argv) > 4 else ""

def resolve(cwd, arg):
    if arg.startswith("/"):
        rel = arg.lstrip("/")
    else:
        rel = os.path.join(cwd.lstrip("/"), arg)
    norm = os.path.normpath("/" + rel)
    full = os.path.realpath(os.path.join(root, norm.lstrip("/")))
    if not (full == root or full.startswith(root + os.sep)):
        return None, norm
    return full, norm

def handle(conn):
    conn.settimeout(30)
    f = conn.makefile("rwb", buffering=0)
    def send(msg):
        f.write((msg + "\r\n").encode("utf-8"))

    send("220 MiniFTP Ready")
    user = ""
    authed = False
    cwd = "/"
    pasv_sock = None
    try:
        while True:
            raw = f.readline()
            if not raw:
                break
            line = raw.decode("utf-8", "replace").strip()
            if not line:
                continue
            parts = line.split(" ", 1)
            cmd = parts[0].upper()
            arg = parts[1] if len(parts) > 1 else ""

            if cmd == "USER":
                user = arg
                if not req_user:
                    authed = True
                    send("230 Anonymous login ok")
                elif user == req_user:
                    send("331 Password required")
                else:
                    # Still ask for PASS per RFC 959 so client sends password before 530
                    send("331 Password required")
            elif cmd == "PASS":
                if not req_user:
                    authed = True
                    send("230 Login ok")
                elif user == req_user and arg == req_pass:
                    authed = True
                    send("230 User logged in")
                else:
                    authed = False
                    send("530 Login incorrect")
            elif cmd == "QUIT":
                send("221 Bye")
                break
            elif cmd == "SYST":
                send("215 UNIX Type: L8")
            elif cmd == "FEAT":
                send("211-Features:\r\n UTF8\r\n SIZE\r\n PASV\r\n EPSV\r\n211 End")
            elif cmd == "OPTS":
                send("200 OK")
            elif cmd == "NOOP":
                send("200 OK")
            elif not authed:
                send("530 Please login with USER and PASS")
            elif cmd == "TYPE":
                send("200 Type set")
            elif cmd == "PWD":
                send(f"257 \"{cwd}\" is current directory")
            elif cmd == "CWD":
                full, norm = resolve(cwd, arg or "/")
                if full and os.path.isdir(full):
                    cwd = norm
                    send("250 Directory changed")
                else:
                    send("550 Failed to change directory")
            elif cmd == "SIZE":
                full, _ = resolve(cwd, arg)
                if full and os.path.isfile(full):
                    send(f"213 {os.path.getsize(full)}")
                else:
                    send("550 Not a regular file")
            elif cmd in ("PASV", "EPSV"):
                if pasv_sock:
                    pasv_sock.close()
                pasv_sock = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
                pasv_sock.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                pasv_sock.bind(("127.0.0.1", 0))
                pasv_sock.listen(1)
                p = pasv_sock.getsockname()[1]
                if cmd == "EPSV":
                    send(f"229 Entering Extended Passive Mode (|||{p}|)")
                else:
                    send(f"227 Entering Passive Mode (127,0,0,1,{p >> 8},{p & 255})")
            elif cmd == "LIST":
                if not pasv_sock:
                    send("425 Use PASV first"); continue
                target = arg
                if target.startswith("-"):
                    parts2 = target.split(" ", 1)
                    target = parts2[1] if len(parts2) > 1 else ""
                full, _ = resolve(cwd, target) if target else resolve(cwd, ".")
                if not full or not os.path.exists(full):
                    send("550 Not found"); continue
                send("150 Opening data connection")
                dconn, _ = pasv_sock.accept()
                lines = []
                if os.path.isdir(full):
                    for nm in sorted(os.listdir(full)):
                        fp = os.path.join(full, nm)
                        st = os.stat(fp)
                        perm = "drwxr-xr-x" if os.path.isdir(fp) else "-rw-r--r--"
                        lines.append(f"{perm} 1 ftp ftp {st.st_size:12d} Jan 01 00:00 {nm}")
                else:
                    st = os.stat(full)
                    lines.append(f"-rw-r--r-- 1 ftp ftp {st.st_size:12d} Jan 01 00:00 {os.path.basename(full)}")
                dconn.sendall(("\r\n".join(lines) + ("\r\n" if lines else "")).encode("utf-8"))
                dconn.close()
                pasv_sock.close(); pasv_sock = None
                send("226 Transfer complete")
            elif cmd == "RETR":
                if not pasv_sock:
                    send("425 Use PASV first"); continue
                full, _ = resolve(cwd, arg)
                if not full or not os.path.isfile(full):
                    send("550 File not found"); continue
                send("150 Opening binary data connection")
                dconn, _ = pasv_sock.accept()
                with open(full, "rb") as fp:
                    while True:
                        chunk = fp.read(65536)
                        if not chunk: break
                        dconn.sendall(chunk)
                dconn.close()
                pasv_sock.close(); pasv_sock = None
                send("226 Transfer complete")
            elif cmd == "STOR":
                if not pasv_sock:
                    send("425 Use PASV first"); continue
                full, _ = resolve(cwd, arg)
                if not full:
                    send("550 Invalid path"); continue
                send("150 Ok to send data")
                dconn, _ = pasv_sock.accept()
                with open(full, "wb") as fp:
                    while True:
                        chunk = dconn.recv(65536)
                        if not chunk: break
                        fp.write(chunk)
                dconn.close()
                pasv_sock.close(); pasv_sock = None
                send("226 Transfer complete")
            else:
                send(f"502 Command {cmd} not implemented")
    except Exception:
        pass
    finally:
        if pasv_sock:
            pasv_sock.close()
        conn.close()

srv = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
srv.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
srv.bind(("127.0.0.1", port))
srv.listen(16)
print(f"READY {port}", flush=True)
while True:
    c, _ = srv.accept()
    threading.Thread(target=handle, args=(c,), daemon=True).start()
PY

# Lua GIO MountOperation helper (same GLib/GIO mount path PCManFM GtkMountOperation uses!)
cat > "$TMP/gio-ftp-mount.lua" <<'\''LUA'\''
local lgi = require("lgi")
local Gio = lgi.require("Gio", "2.0")
local GLib = lgi.require("GLib", "2.0")

local uri, user, pass = arg[1], arg[2], arg[3]
local loop = GLib.MainLoop()
local f = Gio.File.new_for_uri(uri)
local op = Gio.MountOperation()
local asked = 0

op.on_ask_password = function(self, msg, default_user, default_domain, flags)
   asked = asked + 1
   if asked > 1 then
      -- Server rejected credentials on first try; abort instead of looping forever
      self:reply("ABORTED")
      return
   end
   if user and user ~= "" then
      self:set_anonymous(false)
      self:set_username(user)
      self:set_password(pass or "")
      self:reply("HANDLED")
   else
      self:set_anonymous(true)
      self:reply("HANDLED")
   end
end

local exit_code = 1
f:mount_enclosing_volume("NONE", op, nil, function(obj, res)
   local ok, err = obj:mount_enclosing_volume_finish(res)
   if ok then
      print("MOUNT_OK asked=" .. tostring(asked))
      exit_code = 0
   else
      print("MOUNT_ERR asked=" .. tostring(asked) .. " err=" .. tostring(err))
      exit_code = 1
   end
   loop:quit()
end)

GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 15, function()
   print("MOUNT_TIMEOUT")
   loop:quit()
   return false
end)

loop:run()
os.exit(exit_code)
LUA
chown lab:users "$TMP/gio-ftp-mount.lua"

python3 "$TMP/mini-ftp.py" 21210 "$TMP/anon" > "$TMP/anon.log" 2>&1 &
PID1=$!
python3 "$TMP/mini-ftp.py" 21211 "$TMP/auth" phoneuser secret42 > "$TMP/auth.log" 2>&1 &
PID2=$!
cleanup() {
   kill "$PID1" "$PID2" 2>/dev/null || true
   rm -rf "$TMP"
}
trap cleanup EXIT

for _ in $(seq 1 25); do
   grep -q "READY 21210" "$TMP/anon.log" && grep -q "READY 21211" "$TMP/auth.log" && break
   sleep 0.2
done

# Pull lab desktop session DBUS_SESSION_BUS_ADDRESS
pid=$(pgrep -u lab -x awesome | head -n 1)
dbus_addr=$(tr "\0" "\n" < /proc/$pid/environ | sed -n "s/^DBUS_SESSION_BUS_ADDRESS=//p")
[ -n "$dbus_addr" ] && echo "DBUS_SESSION=ok"

run_lab() {
   su lab -c ". /System/Environment/Cache >/dev/null 2>&1; DBUS_SESSION_BUS_ADDRESS=\"$dbus_addr\" $1"
}

# --- Case A: Anonymous FTP ---
run_lab "gio mount -a ftp://127.0.0.1:21210/" && echo "ANON_MOUNT=ok"
run_lab "gio list ftp://127.0.0.1:21210/" | grep -qx "hello.txt" && echo "ANON_LIST=ok"
[ "$(run_lab "gio cat ftp://127.0.0.1:21210/hello.txt")" = "hello-from-anonymous-ftp" ] && echo "ANON_READ=ok"
run_lab "gio copy $TMP/up_anon.txt ftp://127.0.0.1:21210/uploaded.txt" &&
   [ "$(cat "$TMP/anon/uploaded.txt")" = "upload-from-gobo-anon" ] && echo "ANON_WRITE=ok"
run_lab "gio mount -u ftp://127.0.0.1:21210/" && echo "ANON_UMOUNT=ok"

# --- Case B: Username + Password Authenticated FTP ---
# B1: Anonymous attempt must be refused
if run_lab "gio mount -a ftp://127.0.0.1:21211/" >/dev/null 2>&1; then
   echo "AUTH_REJECT_ANON=FAIL"
else
   echo "AUTH_REJECT_ANON=ok"
fi

# B2: Wrong password via GIO MountOperation must be refused
bad_res=$(run_lab "lua $TMP/gio-ftp-mount.lua ftp://127.0.0.1:21211/ phoneuser wrongpass" 2>&1 || true)
echo "BAD_RES=$bad_res"
echo "$bad_res" | grep -q "MOUNT_ERR" && echo "AUTH_REJECT_BADPW=ok"

# B3: Correct username + password via GIO MountOperation (no user in URL, same flow as PCManFM dialog!)
good_res=$(run_lab "lua $TMP/gio-ftp-mount.lua ftp://127.0.0.1:21211/ phoneuser secret42" 2>&1 || true)
echo "GOOD_RES=$good_res"
echo "$good_res" | grep -q "MOUNT_OK asked=1" && echo "AUTH_MOUNT=ok"
run_lab "gio list ftp://127.0.0.1:21211/" | grep -qx "secret.txt" && echo "AUTH_LIST=ok"
[ "$(run_lab "gio cat ftp://127.0.0.1:21211/secret.txt")" = "secret-phone-payload-42" ] && echo "AUTH_READ=ok"
run_lab "gio copy $TMP/up_auth.txt ftp://127.0.0.1:21211/from-gobo.txt" &&
   [ "$(cat "$TMP/auth/from-gobo.txt")" = "upload-from-gobo-auth" ] && echo "AUTH_WRITE=ok"
run_lab "gio mount -u ftp://127.0.0.1:21211/" && echo "AUTH_UMOUNT=ok"

# B4: Also test user-in-URL form (ftp://phoneuser@127.0.0.1:21211/)
user_res=$(run_lab "lua $TMP/gio-ftp-mount.lua ftp://phoneuser@127.0.0.1:21211/ phoneuser secret42" 2>&1 || true)
echo "USER_URL_RES=$user_res"
echo "$user_res" | grep -q "MOUNT_OK asked=1" &&
   run_lab "gio list ftp://phoneuser@127.0.0.1:21211/" | grep -qx "secret.txt" &&
   run_lab "gio mount -u ftp://phoneuser@127.0.0.1:21211/" && echo "AUTH_USER_URL=ok"
')

ok "lab desktop has active D-Bus session bus" "$ftp_out" "DBUS_SESSION=ok"
ok "GVfs anonymous FTP mount succeeds" "$ftp_out" "ANON_MOUNT=ok"
ok "GVfs anonymous FTP lists files" "$ftp_out" "ANON_LIST=ok"
ok "GVfs anonymous FTP reads file contents" "$ftp_out" "ANON_READ=ok"
ok "GVfs anonymous FTP uploads file" "$ftp_out" "ANON_WRITE=ok"
ok "GVfs anonymous FTP unmounts cleanly" "$ftp_out" "ANON_UMOUNT=ok"
ok "GVfs password-protected FTP rejects anonymous login" "$ftp_out" "AUTH_REJECT_ANON=ok"
ok "GVfs password-protected FTP rejects wrong password" "$ftp_out" "AUTH_REJECT_BADPW=ok"
ok "GVfs password-protected FTP mounts via MountOperation ask-password" "$ftp_out" "AUTH_MOUNT=ok"
ok "GVfs password-protected FTP lists files" "$ftp_out" "AUTH_LIST=ok"
ok "GVfs password-protected FTP reads protected file" "$ftp_out" "AUTH_READ=ok"
ok "GVfs password-protected FTP uploads file" "$ftp_out" "AUTH_WRITE=ok"
ok "GVfs password-protected FTP unmounts cleanly" "$ftp_out" "AUTH_UMOUNT=ok"
ok "GVfs user-in-URL ftp://user@host:port/ mounts, lists, and unmounts" "$ftp_out" "AUTH_USER_URL=ok"

echo
echo "passed $pass, failed $fail"
[ "$fail" -eq 0 ]
