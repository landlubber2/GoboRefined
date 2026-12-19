-- GoboRefined 0.10.8: what kind of program file is this? Shared by gobo-install-app (install-app.lua,
-- the file manager's "Install" action and Settings > Software) — plain Lua, no GTK, so the file
-- manager's menu can ask quickly ("lua app-detect.lua offer FILE" prints true or false).
--
-- Kinds (by content and name, not only by the ending):
--   "appimage"  an ELF program with the AppImage magic ("AI" 1 or 2 at byte 8), or an ELF program
--               named *.AppImage
--   "package"   a GoboLinux package: Name--Version--arch.tar.(bz2|gz|xz|zst) whose first entries
--               are Name/Version/...
--   "archive"   an archive (anything bsdtar reads) holding a ready program: one top folder (or loose
--               files) with an executable file at the top or in bin/; candidates ranked (a file named
--               like the folder first)
--   "files"     an archive that holds no program (photos, documents ...)
--   "windows"   an archive with .exe files and no Linux program
--   "other"     anything else (with a description)
local M = {}

local HERE = (debug.getinfo(1, "S").source:match("^@(.*)/[^/]*$")) or "."
M.ARCHIVE = "/System/Index/bin/gobo-archive"

local function q(s) return "'" .. tostring(s):gsub("'", "'\\''") .. "'" end
M.q = q
local function pread(cmd)
   local p = io.popen(cmd .. " 2>/dev/null", "r")
   if not p then return "" end
   local s = p:read("*a") or ""
   p:close()
   return s
end
M.pread = pread

function M.head(path, n)
   local f = io.open(path, "rb")
   if not f then return nil end
   local s = f:read(n or 64) or ""
   f:close()
   return s
end

local function is_elf(h) return h and h:sub(1, 4) == "\127ELF" end
function M.is_elf_file(path) return is_elf(M.head(path, 4)) end

-- Gobo package file name: Name--Version--arch.tar.ext
function M.package_name(base)
   local n, v, a, ext = base:match("^([%w][%w+_.~-]*)%-%-([%w][%w+_.~-]*)%-%-([%w_]+)%.tar%.(%w+)$")
   if n and (ext == "bz2" or ext == "gz" or ext == "xz" or ext == "zst") then return n, v, a end
end

-- archive endings worth a look by the file manager's menu (content decides afterwards)
function M.archive_name(base)
   local b = base:lower()
   for _, e in ipairs({ "%.tar%.gz$", "%.tgz$", "%.tar%.xz$", "%.txz$", "%.tar%.bz2$", "%.tbz2?$", "%.tar%.zst$",
                        "%.tzst$", "%.tar$", "%.zip$", "%.7z$", "%.rar$" }) do
      if b:match(e) then return true end
   end
   return false
end

-- "mode<TAB>size<TAB>name" lines from gobo-archive list
function M.list(path, max)
   local entries = {}
   local out = pread(q(M.ARCHIVE) .. " list " .. q(path) .. (max and (" " .. max) or ""))
   for line in out:gmatch("[^\n]+") do
      local mode, size, name = line:match("^(%S+)\t(%d*)\t(.+)$")
      if mode then
         name = name:gsub("^%./", ""):gsub("/+$", "")
         if name ~= "" and name ~= "." then
            table.insert(entries, { mode = mode, size = tonumber(size) or 0, name = name })
         end
      end
   end
   return entries
end

-- strip versions, architectures and "linux" from a folder or file name: "Antigravity-x64" -> "Antigravity"
function M.simplify(name)
   local n = name:gsub("%.[Aa][Pp][Pp][Ii][Mm][Aa][Gg][Ee]$", "")
   for _ = 1, 4 do
      n = n:gsub("[-_. ]+[Xx]86[-_]64$", ""):gsub("[-_. ]+[Aa][Mm][Dd]64$", ""):gsub("[-_. ]+[Xx]64$", "")
           :gsub("[-_. ]+[Ll]inux%d*$", ""):gsub("[-_. ]+[Ss]table$", ""):gsub("[-_. ]+v?%d[%w.+~]*$", "")
   end
   return n
end
function M.version_in(name)
   return name:match("[-_ v](%d+%.%d+[%d.]*%d)") or name:match("[-_ v](%d+%.%d+)")
end

local SKIP_EXE = { ["chrome-sandbox"] = true, ["chrome_crashpad_handler"] = true, ["crashpad_handler"] = true,
                   ["xdg-open"] = true, ["update"] = true, ["uninstall"] = true }

-- the executables an archive's listing offers, best first: { {rel=, score=}, ... }, top folder
function M.analyse(entries)
   local tops, top = {}, nil
   for _, e in ipairs(entries) do
      local t = e.name:match("^([^/]+)")
      if t then tops[t] = (tops[t] or 0) + 1 end
   end
   local ntops, only = 0, nil
   for t in pairs(tops) do ntops = ntops + 1; only = t end
   if ntops == 1 then
      for _, e in ipairs(entries) do
         if e.name:find("/", 1, true) or e.mode:sub(1, 1) == "d" then top = only break end
      end
   end
   local want = top and M.simplify(top):lower() or nil
   local cands, has_exe, files = {}, false, 0
   for _, e in ipairs(entries) do
      local rel = e.name
      if top then rel = rel:sub(#top + 2) end
      local kind = e.mode:sub(1, 1)
      if kind == "-" then files = files + 1 end
      if rel:lower():match("%.exe$") then has_exe = true end
      local base = rel:match("([^/]+)$") or rel
      local depth_ok = not rel:find("/", 1, true) or rel:match("^bin/[^/]+$")
      if kind == "-" and e.mode:sub(4, 4) == "x" and rel ~= "" and depth_ok and not SKIP_EXE[base:lower()]
         and not base:match("%.so[%.%d]*$") and not base:match("%.so$") then
         local score = 10
         local low = M.simplify(base):lower()
         if want and low == want then score = 100
         elseif want and want:sub(1, #low) == low and #low >= 3 then score = 80
         elseif want and low:sub(1, #want) == want and #want >= 3 then score = 70 end
         if not rel:find("/", 1, true) then score = score + 5 end
         if base:match("%.sh$") then score = score - 3 end
         table.insert(cands, { rel = rel, score = score, size = e.size })
      end
   end
   table.sort(cands, function(a, b)
      if a.score ~= b.score then return a.score > b.score end
      return a.size > b.size
   end)
   return { top = top, candidates = cands, windows = has_exe, files = files }
end

-- M.detect(path [, max]) -> info table { kind=..., ... }
function M.detect(path, max)
   local base = path:match("([^/]+)$") or path
   local h = M.head(path, 64)
   if not h then return { kind = "missing" } end
   if is_elf(h) then
      local magic = h:sub(9, 11)
      if magic == "AI\2" or magic == "AI\1" or base:lower():match("%.appimage$") then
         return { kind = "appimage", type = magic == "AI\1" and 1 or 2 }
      end
      return { kind = "other", elf = true }
   end
   local pn, pv, pa = M.package_name(base)
   if pn then
      local first = M.list(path, 4)
      if first[1] and (first[1].name == pn or first[1].name:sub(1, #pn + #pv + 2) == pn .. "/" .. pv .. "/"
                       or first[1].name == pn .. "/" .. pv) then
         return { kind = "package", name = pn, version = pv, arch = pa }
      end
   end
   local entries = M.list(path, max)
   if #entries == 0 then return { kind = "other" } end
   local a = M.analyse(entries)
   a.entries = entries
   if #a.candidates > 0 then a.kind = "archive"
   elseif a.windows then a.kind = "windows"
   else a.kind = "files" end
   return a
end

-- what a file is, in words (for "this is not a program file")
function M.describe(path)
   local d = pread("file -b -- " .. q(path)):gsub("%s+$", "")
   if d == "" then return "a file of unknown type" end
   d = d:gsub(",.*$", "")
   if #d > 80 then d = d:sub(1, 80) .. "..." end
   return d
end

-- 0.13.7: Idiot-proof compatibility checks (filename + ELF header + glibc + ldd) -----------
local ELF_MACHINES = {
   [3] = "32-bit x86 (i386)",
   [40] = "32-bit ARM (armv7/armhf)",
   [62] = "x86_64",
   [183] = "ARM64 (aarch64)",
   [243] = "RISC-V (riscv64)",
   [20] = "PowerPC",
   [21] = "PowerPC 64-bit",
   [22] = "IBM s390x",
   [258] = "LoongArch64",
}
local ELF_OSABI = {
   [0] = "Linux / SysV",
   [3] = "Linux",
   [9] = "FreeBSD",
   [12] = "OpenBSD",
   [2] = "NetBSD",
}

local HOST_GLIBC_CACHE = nil
function M.host_glibc()
   if HOST_GLIBC_CACHE then return HOST_GLIBC_CACHE end
   local out = pread("ldd --version | head -n 1")
   local maj, min = out:match("(%d+)%.(%d+)%s*$")
   if maj then HOST_GLIBC_CACHE = { tonumber(maj), tonumber(min), maj .. "." .. min }
   else HOST_GLIBC_CACHE = { 2, 38, "2.38" } end
   return HOST_GLIBC_CACHE
end

local function ver_gt(a1, a2, b1, b2)
   return a1 > b1 or (a1 == b1 and a2 > b2)
end

-- Instant filename & extension check BEFORE unpacking big archives (catches riscv64, aarch64,
-- freebsd, macos, windows, .deb, .rpm, .flatpak, .asc/.sig/.zsync in < 1 ms).
function M.check_filename(path)
   local base = path:match("([^/]+)$") or path
   local low = base:lower()
   local padded = "." .. low:gsub("[^%w]+", ".") .. "."
   local log = {
      "File: " .. base,
      "Path: " .. path,
      "Host: Linux x86_64 (glibc " .. M.host_glibc()[3] .. ")",
   }
   local tip_linux = "\n\nWhat to download instead:\nLook for a file with \"linux\" and \"x86_64\" (or \"amd64\") ending in .AppImage or .tar.gz."

   local function bad(title, body, reason)
      table.insert(log, "Check: FAIL — " .. reason)
      return { ok = false, title = title, message = body, log = table.concat(log, "\n") }
   end

   -- Signature / checksum / delta metadata files
   if low:match("%.asc$") or low:match("%.sig$") or low:match("%.sha256$") or low:match("%.sha512$") then
      return bad("This is a signature or checksum file, not a program.",
         base .. " only verifies another download; it cannot be installed." .. tip_linux,
         "signature/checksum file")
   end
   if low:match("%.zsync$") or low:match("%.oci%-manifest%.json$") then
      return bad("This is an update metadata file, not a program.",
         base .. " is used by automatic updaters and does not contain the program itself." .. tip_linux,
         "metadata file")
   end

   -- Wrong operating system by extension or name token
   if low:match("%.dmg$") or padded:find(".macos.", 1, true) or padded:find(".darwin.", 1, true) or padded:find(".osx.", 1, true) then
      return bad("This download is for macOS, not Linux.",
         base .. " was built for Apple macOS computers and cannot run on GoboRefined." .. tip_linux,
         "macOS build")
   end
   if low:match("%.exe$") or low:match("%.msi$") or padded:find(".windows.", 1, true) or padded:find(".win64.", 1, true) or padded:find(".win32.", 1, true) then
      return bad("This download is for Windows, not Linux.",
         base .. " was built for Microsoft Windows and cannot run natively on GoboRefined." .. tip_linux,
         "Windows build")
   end
   if padded:find(".freebsd.", 1, true) or padded:find(".openbsd.", 1, true) or padded:find(".netbsd.", 1, true) or (low:match("%.pkg$") and not low:match("%.pkg%.tar%.")) then
      return bad("This download is for BSD, not Linux.",
         base .. " was built for FreeBSD/BSD systems and cannot run on GoboRefined." .. tip_linux,
         "BSD build")
   end

   -- Wrong CPU architecture
   local arch_hits = {
      { ".riscv64.", "RISC-V (riscv64)" }, { ".riscv.", "RISC-V" },
      { ".aarch64.", "ARM64 (aarch64)" },  { ".arm64.", "ARM64 (arm64)" },
      { ".armv7.", "32-bit ARM (armv7)" }, { ".armv7l.", "32-bit ARM (armv7l)" }, { ".armhf.", "32-bit ARM (armhf)" },
      { ".ppc64le.", "PowerPC (ppc64le)" }, { ".ppc64.", "PowerPC (ppc64)" },
      { ".s390x.", "IBM s390x" }, { ".loongarch64.", "LoongArch64" },
      { ".i386.", "32-bit x86 (i386)" }, { ".i686.", "32-bit x86 (i686)" },
   }
   for _, a in ipairs(arch_hits) do
      if padded:find(a[1], 1, true) then
         return bad("Wrong processor type (" .. a[2] .. ").",
            base .. " was built for " .. a[2] .. " processors, but this computer is x86_64 (64-bit Intel/AMD)." .. tip_linux,
            "architecture mismatch: " .. a[2] .. " (host is x86_64)")
      end
   end

   -- Other Linux distro package formats
   if low:match("%.deb$") then
      return bad("This is a Debian/Ubuntu (.deb) package.",
         base .. " cannot be installed directly with one click on GoboRefined.\n\n"
         .. "What to do instead:\n"
         .. "• First check if the developer offers an x86_64 .AppImage or .tar.gz.\n"
         .. "• If only .deb exists, a CLI agent (or Rolling apps lane) can unpack its data.tar.* payload for you (glibc 2.38 compatible).",
         "Debian .deb package")
   end
   if low:match("%.rpm$") then
      return bad("This is a Fedora/openSUSE (.rpm) package.",
         base .. " is packaged for RPM-based Linux distributions." .. tip_linux,
         "RPM package")
   end
   if low:match("%.flatpak$") or low:match("%.flatpakref$") then
      return bad("Flatpak packages are not supported.",
         "GoboRefined does not include Flatpak." .. tip_linux,
         "Flatpak package")
   end
   if low:match("%.pkg%.tar%.%w+$") then
      return bad("This is an Arch Linux package (.pkg.tar.*).",
         base .. " is packaged for Arch Linux (pacman)." .. tip_linux,
         "Arch Linux package")
   end
   if low:match("%.snap$") then
      return bad("Snap packages are not supported.",
         "GoboRefined does not include Snap." .. tip_linux,
         "Snap package")
   end

   table.insert(log, "Filename check: OK")
   return { ok = true, log = table.concat(log, "\n") }
end

-- Binary ELF check (reads 64-byte ELF header + readelf glibc symbols + optional ldd missing libs)
function M.check_elf(path, opts)
   opts = opts or {}
   local base = path:match("([^/]+)$") or path
   local host = M.host_glibc()
   local log = {
      "Binary: " .. base,
      "Host: Linux x86_64 (glibc " .. host[3] .. ")",
   }
   local tip_linux = "\n\nWhat to download instead:\nLook for a Linux x86_64 (64-bit Intel/AMD) .AppImage or .tar.gz built for glibc " .. host[3] .. " or older."

   local function bad(title, body, reason)
      table.insert(log, "Result: INCOMPATIBLE — " .. reason)
      return { ok = false, title = title, message = body, log = table.concat(log, "\n") }
   end

   local h = M.head(path, 64)
   if not h or #h < 20 then
      table.insert(log, "Header: unreadable or too short")
      return { ok = true, log = table.concat(log, "\n") }
   end
   if h:sub(1, 2) == "#!" then
      table.insert(log, "Format: shell/script (" .. (h:match("^#![^\r\n]+") or "#!") .. ")")
      return { ok = true, log = table.concat(log, "\n") }
   end
   if h:sub(1, 2) == "MZ" then
      return bad("This is a Windows executable (.exe).",
         base .. " is a Microsoft Windows binary (PE/MZ) and cannot run natively on GoboRefined." .. tip_linux,
         "Windows PE binary")
   end
   local m4 = h:sub(1, 4)
   if m4 == "\207\250\237\254" or m4 == "\206\250\237\254" or m4 == "\202\254\186\190" then
      return bad("This is a macOS executable.",
         base .. " is an Apple macOS (Mach-O) binary and cannot run on GoboRefined." .. tip_linux,
         "macOS Mach-O binary")
   end
   if not is_elf(h) then
      table.insert(log, "Format: non-ELF (" .. M.describe(path) .. ")")
      return { ok = true, log = table.concat(log, "\n") }
   end

   local ei_class = h:byte(5)    -- 1 = 32-bit, 2 = 64-bit
   local ei_data  = h:byte(6)    -- 1 = little-endian, 2 = big-endian
   local ei_osabi = h:byte(8)
   local e_machine
   if ei_data == 1 then
      e_machine = h:byte(19) + h:byte(20) * 256
   else
      e_machine = h:byte(19) * 256 + h:byte(20)
   end
   local arch_name = ELF_MACHINES[e_machine] or ("unknown ELF machine " .. tostring(e_machine))
   local osabi_name = ELF_OSABI[ei_osabi] or ("OSABI " .. tostring(ei_osabi))
   table.insert(log, string.format("ELF header: %s-bit, %s, %s, %s",
      ei_class == 2 and "64" or "32", ei_data == 1 and "little-endian" or "big-endian", osabi_name, arch_name))

   if ei_osabi == 9 or ei_osabi == 12 or ei_osabi == 2 then
      return bad("This program was built for " .. osabi_name .. ", not Linux.",
         base .. " is a " .. osabi_name .. " binary and cannot run on GoboRefined." .. tip_linux,
         "ELF OSABI is " .. osabi_name)
   end
   if ei_class ~= 2 or ei_data ~= 1 or e_machine ~= 62 then
      return bad("Wrong processor type (" .. arch_name .. ").",
         base .. " was built for " .. arch_name .. ", but this computer is 64-bit x86_64." .. tip_linux,
         "ELF machine is " .. arch_name .. " (need x86_64)")
   end

   -- Check highest required GLIBC version via readelf -V
   local vout = pread("readelf -V -- " .. q(path))
   local max_maj, max_min = 0, 0
   for maj, min in vout:gmatch("GLIBC_(%d+)%.(%d+)") do
      maj, min = tonumber(maj), tonumber(min)
      if ver_gt(maj, min, max_maj, max_min) then max_maj, max_min = maj, min end
   end
   if max_maj > 0 then
      table.insert(log, string.format("Required glibc: %d.%d (host has %s)", max_maj, max_min, host[3]))
      if ver_gt(max_maj, max_min, host[1], host[2]) then
         return bad("This program requires a newer system library (glibc " .. max_maj .. "." .. max_min .. ").",
            base .. " needs glibc " .. max_maj .. "." .. max_min .. ", while GoboRefined has glibc " .. host[3] .. ".\n\n"
            .. "What to do instead:\n"
            .. "• Try a slightly older release of the app (built for Ubuntu 22.04 / Debian 12).\n"
            .. "• Check if an Android version is available in F-Droid, or ask a CLI agent to compile it.",
            string.format("requires GLIBC_%d.%d > host %s", max_maj, max_min, host[3]))
      end
   end

   -- For unpacked non-AppImage binaries, check ldd for missing shared libraries
   if not opts.is_appimage then
      local ldd_out = pread("ldd -- " .. q(path))
      local missing = {}
      for line in ldd_out:gmatch("[^\n]+") do
         local lib = line:match("^%s*(%S+)%s*=>%s*not found")
         if lib then table.insert(missing, lib) end
      end
      if #missing > 0 then
         table.insert(log, "Missing shared libraries (ldd):\n  " .. table.concat(missing, "\n  "))
         return bad("Missing system libraries (" .. #missing .. ").",
            base .. " needs shared libraries that are not installed on GoboRefined:\n  "
            .. table.concat(missing, ", ") .. "\n\n"
            .. "Try an .AppImage build (which bundles its own libraries), or copy the log and ask a CLI agent / open a GitHub issue.",
            "missing libs: " .. table.concat(missing, ", "))
      elseif ldd_out ~= "" then
         table.insert(log, "Shared libraries (ldd): all found")
      end
   end

   table.insert(log, "Result: COMPATIBLE")
   return { ok = true, log = table.concat(log, "\n") }
end

-- the file manager's menu: is "Install" offered for FILE?
function M.offer(path)
   local home = os.getenv("HOME") or ""
   if path:sub(1, #home + 14) == home .. "/Applications/" then return false end
   local base = path:match("([^/]+)$") or path
   if base:lower():match("%.appimage$") then return true end
   local h = M.head(path, 12)
   if is_elf(h) and (h:sub(9, 11) == "AI\2" or h:sub(9, 11) == "AI\1") then return true end
   if M.package_name(base) then return true end
   if not M.archive_name(base) then return false end
   -- the menu must open quickly: the first 150 entries, at most 0.8 s (a big .tar.gz is read from
   -- the start); when that is not enough to tell, "Install" is offered and the installer decides
   local p = io.popen("timeout 0.8 " .. q(M.ARCHIVE) .. " list " .. q(path) .. " 150 2>/dev/null", "r")
   if not p then return false end
   local out = p:read("*a") or ""
   local _, _, code = p:close()
   if code == 124 then return true end
   local entries = {}
   for line in out:gmatch("[^\n]+") do
      local mode, size, name = line:match("^(%S+)\t(%d*)\t(.+)$")
      if mode then
         name = name:gsub("^%./", ""):gsub("/+$", "")
         if name ~= "" then table.insert(entries, { mode = mode, size = tonumber(size) or 0, name = name }) end
      end
   end
   return #M.analyse(entries).candidates > 0
end

if arg and arg[0] and arg[0]:match("app%-detect%.lua$") and arg[1] == "offer" and arg[2] then
   local yes = M.offer(arg[2])
   print(yes and "true" or "false")
   os.exit(yes and 0 or 1)   -- libfm's ShowIfTrue looks at the exit status
end
if arg and arg[0] and arg[0]:match("app%-detect%.lua$") and arg[1] == "kind" and arg[2] then
   local info = M.detect(arg[2])
   io.write(info.kind, "\t", info.top or info.name or "", "\t", (info.candidates and info.candidates[1] and info.candidates[1].rel) or "", "\n")
   os.exit(0)
end

return M
