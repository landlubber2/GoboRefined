-- Installed apps (0.11.6): unified view of all installed applications with their origin
-- (Rolling lane, AppImage user/system, Archive user/system, Gobo package, Pre-installed),
-- per-app Autostart toggle (default OFF, backed by ~/.config/autostart/<id>.desktop),
-- and a trash-icon Uninstall button.
-- 0.13.1 stage 3: Android apps (origin "Android") from the Android test kit (/Data/Lab/android-kit): the apps the
-- user installed in Android, read from the list the kit keeps (var/android-apps.tsv, written by root at every
-- "kit apps ..." and at "kit stop") plus, while Android runs, the app menu files Waydroid writes into the user's
-- part of the kit (new F-Droid installs show at once). Android not running: the last known list, greyed, with a
-- one-line note. Uninstall / Install .apk call the kit through sudo -A (the kit checks every argument).
local P = { id = "installed", title = "Installed apps", icon = "system-software-install" }   -- 0.13.3 v2: the old "Install from file" icon

local APPS_LIST = "/Data/Variable/lib/gobo-settings/apps.list"
local SYS_APPS_DIR = "/System/Index/share/applications"
local ANDROID_KIT = "/Data/Lab/android-kit"
local ANDROID_CMD = ANDROID_KIT .. "/kit"
-- 0.13.1 stage 4b: Android is part of the system (GoboSpin's share/gobo-android; its data on the data partition);
-- the user command gobo-android runs the root part itself (sudo, no password for these). The test kit still works.
local ANDROID_SYSTEM = "/Programs/GoboSpin/Current/share/gobo-android"
local ANDROID_VAR = ANDROID_KIT .. "/var"
local function android_cmd(...)
   if ANDROID_VAR ~= ANDROID_KIT .. "/var" then return { "gobo-android", ... } end
   return { "sudo", "-A", ANDROID_CMD, ... }
end
local ANDROID_PKG = "^[A-Za-z][A-Za-z0-9_]*%.[A-Za-z0-9_.]+$"
-- 0.13.3: Android is "installed" when its image is on this computer (Settings > Android "Get Android" downloads it)
local ANDROID_IMAGES_SUMS = "/Data/Variable/lib/waydroid/images/SHA256SUMS"

-- 0.13.3 (owner): the one Install... menu: its entries in order and their hover explanations (plain words)
local INSTALL_TIPS = {   -- 0.13.3 v2: owner's wording; lines kept short (the tooltip must not reach the screen edge)
   archive = "A ready program packed in an archive\n(.tar, .tar.gz, .tar.xz, .tar.bz2, .zip, .7z).\n"
      .. "no password if installed for current user only (~/Applications)\n"
      .. "to install globally an administrator's password is required\n"
      .. "It stays through system updates. The file manager\ndoes the same: right click > Install.",
   appimage = "A program in one .AppImage file.\n"
      .. "no password if installed for current user only (~/Applications)\n"
      .. "to install globally an administrator's password is required\n"
      .. "It stays through system updates.",
   package = "A GoboLinux package (Name--Version--x86_64.tar.bz2)\nfrom a folder, a USB drive or a public FTP server.\n"
      .. "Packages are installed for everyone (/Programs):\nthis needs an administrator's password.\n"
      .. "It stays through system updates.",
   apk = "An Android app file (.apk, or .xapk with its data files),\ninstalled inside Android.\n"
      .. "Data files (.obb) next to an .apk are offered too.\nNo password.",
   fdroid = "Opens F-Droid in Android: a store of free and open-source\nAndroid apps. "
      .. "You pick and install apps there. No password.",
   android_missing = "Install Android first: Settings \u{2192} Software \u{2192} Android",
   android_off = "Start Android first (Win+Shift+Tab: + Android desktop)",
   rolling = "lane for app with ability to self update separately from system updates.\n"
      .. "(recommended for browsers and other apps that need current security patches)",
}

-- Android's container service runs (its pid file is checked against the running process: /run is on disk)
local function android_running()
   local f = io.open("/run/gobo-android/container.pid", "r")
   if not f then return false end
   local pid = (f:read("*l") or ""):match("^(%d+)")
   f:close()
   if not pid then return false end
   local c = io.open("/proc/" .. pid .. "/cmdline", "r")
   if not c then return false end
   local cmd = (c:read("*a") or ""):gsub("%z", " ")
   c:close()
   return cmd:find("waydroid.py", 1, true) ~= nil and cmd:find("container start", 1, true) ~= nil
end

local function parse_desktop(path)
   local text = nil
   local f = io.open(path, "r")
   if not f then return nil end
   text = f:read("*a")
   f:close()
   if not text then return nil end
   local in_entry = false
   local d = { path = path, id = path:match("([^/]+)$") }
   for line in text:gmatch("[^\r\n]+") do
      local sec = line:match("^%s*%[(.-)%]%s*$")
      if sec then
         in_entry = (sec == "Desktop Entry")
      elseif in_entry then
         local k, v = line:match("^([A-Za-z0-9_-]+)%s*=%s*(.*)$")
         if k and not d[k] then d[k] = v end
      end
   end
   return d
end

local function is_autostart_on(autostart_dir, desktop_id)
   if not desktop_id or desktop_id == "" then return false end
   local path = autostart_dir .. "/" .. desktop_id
   local d = parse_desktop(path)
   if not d then return false end
   if (d.Hidden or ""):lower() == "true" then return false end
   if (d["X-GNOME-Autostart-enabled"] or ""):lower() == "false" then return false end
   return true
end

local function set_autostart(C, autostart_dir, desktop_path, desktop_id, enable)
   if not desktop_id or desktop_id == "" then return false end
   local target = autostart_dir .. "/" .. desktop_id
   if not enable then
      os.remove(target)
      return true
   end
   if not desktop_path or not C.exists(desktop_path) then return false end
   C.GLib.mkdir_with_parents(autostart_dir, tonumber("0755", 8))
   local src = C.read(desktop_path)
   if not src then return false end
   -- Ensure Hidden=false and mark as managed by GoboRefined
   local out = {}
   for line in src:gmatch("[^\r\n]*") do
      if not line:match("^Hidden%s*=") and not line:match("^X%-GNOME%-Autostart%-enabled%s*=")
         and not line:match("^X%-GoboRefined%-Autostart%s*=") then
         table.insert(out, line)
      end
   end
   table.insert(out, "Hidden=false")
   table.insert(out, "X-GNOME-Autostart-enabled=true")
   table.insert(out, "X-GoboRefined-Autostart=true")
   local f = io.open(target, "w")
   if not f then return false end
   f:write(table.concat(out, "\n") .. "\n")
   f:close()
   return true
end

function P.build(C)
   local lgi = require("lgi")
   local Gtk, GLib, Gio, Pango = C.Gtk, C.GLib, C.Gio, lgi.require("Pango", "1.0")
   local Gdk = lgi.require("Gdk", "3.0")
   local admin = C.kind() == "admin"
   local android_kit = C.exists(ANDROID_CMD)
   if C.exists(ANDROID_SYSTEM .. "/bin/gobo-android") then
      android_kit = true
      ANDROID_VAR = "/Data/Variable/lib/waydroid/var"
   end
   local android_on = false
   if android_kit and not P.android_css then
      -- the "Android" origin pill's own colour (purple: the greens and amber are taken)
      local css = Gtk.CssProvider()
      css:load_from_data(".gobo-pill-android { background-color: alpha(#9141ac, 0.30); }")
      Gtk.StyleContext.add_provider_for_screen(C.window:get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION + 1)
      P.android_css = css
   end
   local APPS_HOME = C.HOME .. "/Applications"
   local USER_APPS = GLib.get_user_data_dir() .. "/applications"
   local AUTOSTART_DIR = C.HOME .. "/.config/autostart"

   local outer, box = C.page("Installed apps",
      "View installed applications, where each came from, toggle launch on login (Autostart, off by default), or uninstall apps you no longer need.")

   local filter_row = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 8 }
   local search = Gtk.SearchEntry { placeholder_text = "Filter by name or origin...", hexpand = true }
   local count_lbl = C.text("", "dim-label")
   local refresh_btn = C.button("Refresh", function() end)
   filter_row:pack_start(search, true, true, 0)
   filter_row:pack_start(count_lbl, false, false, 0)
   filter_row:pack_start(refresh_btn, false, false, 0)
   -- 0.13.1 stage 4b: Android apps from F-Droid or an .apk file; 0.13.3: everything that installs, in one menu
   local apk_btn = C.button("Install\u{2026}", function() end)
   apk_btn.tooltip_text = "Install a program: from an archive, an AppImage, a GoboLinux package, Android, or Rolling apps"
   filter_row:pack_start(apk_btn, false, false, 0)
   box:pack_start(filter_row, false, false, 0)
   local inst_status = Gtk.Label { label = "", xalign = 0, no_show_all = true, wrap = true }
   inst_status:get_style_context():add_class("dim-label")
   box:pack_start(inst_status, false, false, 0)

   -- Column header (SizeGroups keep header & row columns aligned to the pixel)
   local sg_orig = Gtk.SizeGroup { mode = Gtk.SizeGroupMode.HORIZONTAL }
   local sg_auto = Gtk.SizeGroup { mode = Gtk.SizeGroupMode.HORIZONTAL }
   local sg_del  = Gtk.SizeGroup { mode = Gtk.SizeGroupMode.HORIZONTAL }

   local hdr = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 12 }
   hdr:get_style_context():add_class("gobo-inst-hdr")
   hdr:pack_start(C.text("Application", "dim-label"), true, true, 0)
   local h_orig = Gtk.Label { label = "Origin", xalign = 0.5 }
   h_orig:get_style_context():add_class("dim-label")
   sg_orig:add_widget(h_orig)
   local h_auto = Gtk.Label { label = "Autostart", xalign = 0.5 }
   h_auto:get_style_context():add_class("dim-label")
   sg_auto:add_widget(h_auto)
   local h_del = Gtk.Label { label = "", width_request = 36 }
   sg_del:add_widget(h_del)
   hdr:pack_start(h_orig, false, false, 0)
   hdr:pack_start(h_auto, false, false, 0)
   hdr:pack_start(h_del, false, false, 0)
   box:pack_start(hdr, false, false, 0)

   local list_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 6 }
   box:pack_start(list_box, false, false, 0)

   local all_items = {}
   local render_list, reload

   local function remove_user_app(folder, name, desktop_id)
      local dir_name = folder:sub(#APPS_HOME + 2)
      if folder:sub(1, #APPS_HOME + 1) ~= APPS_HOME .. "/" or dir_name == "" or dir_name:find("/") or dir_name:match("^%.") then return end
      local info = Gio.File.new_for_path(folder):query_info("standard::type,standard::is-symlink", Gio.FileQueryInfoFlags.NOFOLLOW_SYMLINKS, nil)
      if not info or info:get_file_type() ~= "DIRECTORY" or info:get_is_symlink() then return end
      if not C.confirm("Uninstall " .. name .. "?\nThe folder ~/Applications/" .. dir_name .. " will be deleted. Your personal settings in your home folder are kept.", "Uninstall") then return end
      local ids = {}
      for f in C.pread("grep -l -s -F -x -e " .. C.q("X-GoboRefined-AppImage=" .. folder) .. " -- " .. C.q(USER_APPS) .. "/*.desktop"):gmatch("[^\n]+") do
         local did = f:match("([^/]+)$")
         if did then
            ids[did] = true
            os.remove(AUTOSTART_DIR .. "/" .. did)
         end
         os.remove(f)
      end
      if desktop_id then os.remove(AUTOSTART_DIR .. "/" .. desktop_id) end
      os.execute("rm -rf --one-file-system -- " .. C.q(folder))
      for _, list in ipairs({ C.HOME .. "/.config/goborefined/start-pins", C.HOME .. "/.config/goborefined/taskbar-pins" }) do
         local text = C.read(list)
         if text then
            local out, changed = {}, false
            for line in text:gmatch("[^\n]+") do
               local id = line:match("^app\t(.+)$")
               if id and ids[id] then changed = true else table.insert(out, line) end
            end
            if changed then
               local f = io.open(list .. ".new", "w")
               if f then f:write(table.concat(out, "\n") .. "\n"); f:close(); os.rename(list .. ".new", list) end
            end
         end
      end
      C.desktop("if spin_menu_reload then spin_menu_reload() end; if spin_start_pins_reload then spin_start_pins_reload() end; "
         .. "if spin_taskbar_pins_refresh then spin_taskbar_pins_refresh() end; pcall(function() require('spin.launcher').refresh() end)")
      reload()
   end

   local function scan_all()
      local items = {}
      local claimed = {}   -- desktop_id -> true

      -- Pre-index system & user desktop files
      local sys_desktops = {}
      for f in C.pread("ls -1 " .. C.q(SYS_APPS_DIR) .. "/*.desktop 2>/dev/null"):gmatch("[^\n]+") do
         local d = parse_desktop(f)
         if d and d.id then sys_desktops[d.id] = d end
      end

      -- 1. Rolling lanes (installed only)
      -- gobo-lane list columns: 1:id 2:name 3:summary 4:category 5:type 6:origin 7:installed ... 14:removable
      for line in C.pread("gobo-lane list 2>/dev/null"):gmatch("[^\n]+") do
         local f = {}
         for field in (line .. "\t"):gmatch("([^\t]*)\t") do table.insert(f, field) end
         local lid, lname, linst = f[1], f[2], f[7]
         if lid and lid ~= "" and linst and linst ~= "" and linst ~= "none" then
            -- Locate matching .desktop file
            local lprog = C.trim(C.pread("gobo-lane status " .. C.q(lid) .. " 2>/dev/null | sed -n 's/^program=//p' | head -n 1"))
            local desk = nil
            if lprog ~= "" then
               local pdesk = C.trim(C.pread("ls -1 /Programs/" .. C.q(lprog) .. "/Current/share/applications/*.desktop 2>/dev/null | head -n 1"))
               if pdesk ~= "" then desk = parse_desktop(pdesk) end
            end
            if not desk then
               local cand = (lid == "firefox-esr") and "firefox.desktop" or (lid .. ".desktop")
               desk = sys_desktops[cand]
            end
            local did = desk and desk.id or nil
            if did then claimed[did] = true end
            table.insert(items, {
               name = lname or lid,
               version = linst,
               origin = "Rolling lane",
               origin_cls = "gobo-pill-rolling",
               icon = (desk and desk.Icon) or (lid == "firefox-esr" and "firefox.png" or "applications-internet"),
               desktop_id = did,
               desktop_path = desk and desk.path or (did and (SYS_APPS_DIR .. "/" .. did) or nil),
               can_uninstall = admin,
               uninstall_tip = admin and ("Uninstall " .. (lname or lid)) or "Administrator account required",
               on_uninstall = function()
                  if not C.confirm("Uninstall " .. (lname or lid) .. "?\nYour browser profile and bookmarks are kept. You can reinstall it anytime from Rolling apps.", "Uninstall") then return end
                  C.helper({ "lane-remove", lid }, nil, function(ok, out)
                     if not ok then C.error(C.clean_error(out)) return end
                     if did then os.remove(AUTOSTART_DIR .. "/" .. did) end
                     C.desktop("if spin_menu_reload then spin_menu_reload() end; pcall(function() require('spin.launcher').refresh() end)")
                     reload()
                  end)
               end,
            })
         end
      end

      -- 2. System-installed apps (apps.list)
      local SYS_ORIGIN = { appimage = "AppImage (system)", folder = "Archive (system)", package = "Gobo package" }
      for line in (C.read(APPS_LIST) or ""):gmatch("[^\n]+") do
         local f = {}
         for field in (line .. "\t"):gmatch("([^\t]*)\t") do table.insert(f, field) end
         local name, version, _, _, kind = f[1], f[2], f[3] or "", f[4] or "", f[5] or ""
         if name and version and name ~= "" then
            local pdesk = C.trim(C.pread("ls -1 /Programs/" .. C.q(name) .. "/" .. C.q(version) .. "/share/applications/*.desktop 2>/dev/null | head -n 1"))
            local desk = (pdesk ~= "") and parse_desktop(pdesk) or nil
            local did = desk and desk.id or nil
            if did then claimed[did] = true end
            local title = (desk and desk.Name) or name
            table.insert(items, {
               name = title,
               version = version,
               origin = SYS_ORIGIN[kind ~= "" and kind or "package"] or "System package",
               origin_cls = "gobo-pill-system",
               icon = (desk and desk.Icon) or "application-x-executable",
               desktop_id = did,
               desktop_path = desk and desk.path or nil,
               can_uninstall = admin,
               uninstall_tip = admin and ("Uninstall " .. title .. " for everyone") or "Administrator account required",
               on_uninstall = function()
                  if not C.confirm("Uninstall " .. title .. " " .. version .. " for everyone?\nSettings in user home folders are kept.", "Uninstall") then return end
                  C.helper({ "app-remove", name, version }, nil, function(ok, out)
                     if not ok then C.error(C.clean_error(out)) return end
                     if did then os.remove(AUTOSTART_DIR .. "/" .. did) end
                     C.desktop("if spin_menu_reload then spin_menu_reload() end; pcall(function() require('spin.launcher').refresh() end)")
                     reload()
                  end)
               end,
            })
         end
      end

      -- 3. User-installed apps (~/Applications/*)
      local USER_ORIGIN = { appimage = "AppImage (user)", folder = "Archive (user)" }
      for dir in C.pread("ls -1 -- " .. C.q(APPS_HOME) .. " 2>/dev/null"):gmatch("[^\n]+") do
         local folder = APPS_HOME .. "/" .. dir
         local manifest = C.read(folder .. "/.goborefined-app")
         local name, version, kind
         if manifest then
            name = manifest:match("\nname=([^\n]*)") or manifest:match("^name=([^\n]*)") or dir
            version = manifest:match("\nversion=([^\n]*)") or ""
            kind = manifest:match("\nkind=([^\n]*)") or "folder"
         elseif C.pread("ls -1 -- " .. C.q(folder) .. " 2>/dev/null | grep -i '\\.appimage$'") ~= "" then
            name, version, kind = dir, "", "appimage"
         end
         if name then
            local dpath = C.trim(C.pread("grep -l -s -F -x -e " .. C.q("X-GoboRefined-AppImage=" .. folder) .. " -- " .. C.q(USER_APPS) .. "/*.desktop 2>/dev/null | head -n 1"))
            local desk = (dpath ~= "") and parse_desktop(dpath) or nil
            local did = desk and desk.id or nil
            if did then claimed[did] = true end
            table.insert(items, {
               name = name,
               version = version,
               origin = USER_ORIGIN[kind] or "User app",
               origin_cls = "gobo-pill-user",
               icon = (desk and desk.Icon) or "application-x-executable",
               desktop_id = did,
               desktop_path = desk and desk.path or nil,
               can_uninstall = true,
               uninstall_tip = "Uninstall " .. name,
               on_uninstall = function() remove_user_app(folder, name, did) end,
            })
         end
      end

      -- 4. Pre-installed desktop apps (from /System/Index/share/applications/*.desktop)
      local SKIP_INTERNAL = {
         ["gobo-settings.desktop"] = true,
         ["gobo-install-app.desktop"] = true,
         ["gobo-devices.desktop"] = true,
         ["pcmanfm-desktop-pref.desktop"] = true,
         ["lxshortcut.desktop"] = true,
      }
      for did, desk in pairs(sys_desktops) do
         if not claimed[did] and not SKIP_INTERNAL[did]
            and (desk.Type or "") == "Application"
            and (desk.NoDisplay or ""):lower() ~= "true"
            and (desk.Hidden or ""):lower() ~= "true"
            and desk.Name and desk.Name ~= "" then
            table.insert(items, {
               name = desk.Name,
               version = "",
               origin = "Pre-installed",
               origin_cls = "gobo-pill-builtin",
               icon = desk.Icon or "application-x-executable",
               desktop_id = did,
               desktop_path = desk.path,
               can_uninstall = false,
               uninstall_tip = "Pre-installed system app",
            })
         end
      end

      -- 5. Android apps (0.13.1 stage 3, the Android test kit)
      if android_kit then
         local tsv = C.read(ANDROID_VAR .. "/android-apps.tsv") or ""
         local system = {}
         for pkg in (C.read(ANDROID_VAR .. "/android-system-apps.txt") or ""):gmatch("[^\n]+") do system[pkg] = true end
         local udata = ANDROID_VAR .. "/user/" .. C.USER
         local seen, apps = {}, {}
         for line in tsv:gmatch("[^\n]+") do
            local pkg, label, ver = line:match("^([^\t#][^\t]*)\t([^\t]*)\t([^\t]*)$")
            if pkg and pkg:match(ANDROID_PKG) and not seen[pkg] then
               seen[pkg] = true
               table.insert(apps, { pkg = pkg, label = (label ~= "" and label or pkg), version = ver })
            end
         end
         if android_on then
            -- apps installed in Android since the list was written (F-Droid): Waydroid's menu files, minus system apps
            for f in C.pread("ls -1 -- " .. C.q(udata .. "/applications") .. " 2>/dev/null"):gmatch("[^\n]+") do
               local pkg = f:match("^waydroid%.(.+)%.desktop$")
               if pkg and pkg:match(ANDROID_PKG) and not seen[pkg] and not system[pkg] and next(system) then
                  local d = parse_desktop(udata .. "/applications/" .. f)
                  seen[pkg] = true
                  table.insert(apps, { pkg = pkg, label = (d and d.Name) or pkg, version = "" })
               end
            end
         end
         for _, a in ipairs(apps) do
            local icon = udata .. "/waydroid/data/icons/" .. a.pkg .. ".png"
            local tip
            if not android_on then tip = "Android is not running: start Android to uninstall " .. a.label
            else tip = "Uninstall " .. a.label .. " from Android" end
            table.insert(items, {
               name = a.label,
               version = a.version,
               origin = "Android",
               origin_cls = "gobo-pill-android",
               icon = C.exists(icon) and icon or "android",
               greyed = not android_on,
               no_autostart = true,   -- 0.13.1 stage 4b: an Android app does not start with the desktop
               can_uninstall = android_on,
               uninstall_tip = tip,
               on_uninstall = function()
                  if not C.confirm("Uninstall " .. a.label .. " from Android?\nThe app and its data inside Android are removed.", "Uninstall") then return end
                  C.run(android_cmd("apps", "uninstall", a.pkg), nil, function(ok, out)
                     if not ok then C.error(C.clean_error(out)) end
                     reload()
                  end)
               end,
            })
         end
      end

      -- Sort: removable user/rolling/system apps first, then Pre-installed, alphabetically within each group
      table.sort(items, function(a, b)
         local ga = (a.origin == "Pre-installed") and 1 or 0
         local gb = (b.origin == "Pre-installed") and 1 or 0
         if ga ~= gb then return ga < gb end
         return a.name:lower() < b.name:lower()
      end)
      return items
   end

   local icon_theme = Gtk.IconTheme.get_default()
   local function make_icon(icon_name)
      if icon_name and icon_name ~= "" then
         local file_cand = nil
         if icon_name:sub(1, 1) == "/" and C.exists(icon_name) then
            file_cand = icon_name
         elseif C.exists("/System/Index/share/icons/" .. icon_name) then
            file_cand = "/System/Index/share/icons/" .. icon_name
         elseif C.exists("/System/Index/share/pixmaps/" .. icon_name) then
            file_cand = "/System/Index/share/pixmaps/" .. icon_name
         end
         if file_cand then
            local ok, pb = pcall(C.GdkPixbuf.Pixbuf.new_from_file_at_scale, file_cand, 24, 24, true)
            if ok and pb then return Gtk.Image.new_from_pixbuf(pb) end
         end
         local clean = icon_name:gsub("%.png$", ""):gsub("%.svg$", ""):gsub("%.xpm$", "")
         if icon_theme and icon_theme:has_icon(clean) then
            return Gtk.Image { icon_name = clean, pixel_size = 24 }
         end
      end
      return Gtk.Image { icon_name = "application-x-executable", pixel_size = 24 }
   end

   render_list = function()
      C.clear(list_box)
      local q = C.trim(search.text):lower()
      local shown = 0
      if android_kit and not android_on then
         for _, it in ipairs(all_items) do
            if it.origin == "Android" then
               list_box:pack_start(C.text("Android is not running: its apps are shown as last seen (greyed). Start Android to install or uninstall them.", "dim-label"), false, false, 0)
               break
            end
         end
      end
      for _, it in ipairs(all_items) do
         local hay = (it.name .. " " .. (it.version or "") .. " " .. it.origin):lower()
         if q == "" or hay:find(q, 1, true) then
            shown = shown + 1
            local row = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 12 }
            row:get_style_context():add_class("gobo-inst-row")
            if it.greyed then row.opacity = 0.55 end

            local left = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 10 }
            left:pack_start(make_icon(it.icon), false, false, 0)
            local title_str = it.name .. ((it.version and it.version ~= "") and ("  " .. it.version) or "")
            local name_lbl = Gtk.Label { label = title_str, xalign = 0, ellipsize = Pango.EllipsizeMode.END }
            name_lbl:get_style_context():add_class("gobo-value")
            left:pack_start(name_lbl, true, true, 0)
            row:pack_start(left, true, true, 0)

            -- Origin pill
            local pill = Gtk.Label { label = it.origin, xalign = 0.5, width_chars = 16 }
            pill:get_style_context():add_class("gobo-origin-pill")
            if it.origin_cls then pill:get_style_context():add_class(it.origin_cls) end
            sg_orig:add_widget(pill)
            row:pack_start(pill, false, false, 0)

            -- Autostart switch (default OFF)
            local sw_wrap = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, width_request = 76, halign = Gtk.Align.CENTER }
            local sw = Gtk.Switch { valign = Gtk.Align.CENTER, halign = Gtk.Align.CENTER, no_show_all = it.no_autostart or false }
            local has_desk = (it.desktop_id ~= nil and it.desktop_path ~= nil)
            sw.sensitive = has_desk
            sw.active = has_desk and is_autostart_on(AUTOSTART_DIR, it.desktop_id) or false
            sw.tooltip_text = has_desk and ("Start " .. it.name .. " automatically on login") or "No desktop launcher entry"
            sw.on_state_set = function(_, want)
               local ok = set_autostart(C, AUTOSTART_DIR, it.desktop_path, it.desktop_id, want)
               if not ok then
                  C.error("Could not update autostart for " .. it.name .. ".")
                  return true
               end
               sw.state = want
               return true
            end
            sw_wrap:pack_start(sw, true, false, 0)
            sg_auto:add_widget(sw_wrap)
            row:pack_start(sw_wrap, false, false, 0)

            -- Trash-icon Uninstall button
            local del_btn = Gtk.Button {
               relief = Gtk.ReliefStyle.NONE,
               valign = Gtk.Align.CENTER,
               tooltip_text = it.uninstall_tip or "Uninstall",
               sensitive = it.can_uninstall,
            }
            del_btn:get_style_context():add_class("gobo-trash-btn")
            local trash_img = Gtk.Image.new_from_icon_name("user-trash-symbolic", Gtk.IconSize.BUTTON)
            del_btn:set_image(trash_img)
            if it.can_uninstall and it.on_uninstall then
               del_btn.on_clicked = it.on_uninstall
            end
            sg_del:add_widget(del_btn)
            row:pack_start(del_btn, false, false, 0)

            list_box:pack_start(row, false, false, 0)
         end
      end
      if shown == 0 then
         list_box:pack_start(C.text("No matching applications.", "dim-label"), false, false, 0)
      end
      count_lbl.label = shown .. (shown == 1 and " app" or " apps")
      list_box:show_all()
   end

   reload = function()
      android_on = android_kit and android_running()
      apk_btn.sensitive = true
      all_items = scan_all()
      render_list()
   end
   local from_apk, from_fdroid
   if android_kit then
      -- 0.13.2 (item 3.2): an .apk with its expansion files (.obb: main|patch.<version>.<package>.obb next to it are
      -- found and offered), or one .xapk. A small window shows the progress of big files.
      local function human(b)
         b = tonumber(b) or 0
         if b >= 1073741824 then return string.format("%.1f GB", b / 1073741824) end
         return string.format("%d MB", math.floor(b / 1048576 + 0.5))
      end
      local function install_with_progress(argv, title)
         local w = Gtk.Window { title = "Installing", transient_for = C.window, modal = true, default_width = 460,
                                resizable = false, window_position = Gtk.WindowPosition.CENTER_ON_PARENT, deletable = false }
         local box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 10, margin = 16 }
         local head = Gtk.Label { label = title, xalign = 0, wrap = true, max_width_chars = 60 }
         local bar = Gtk.ProgressBar { show_text = true, text = "" }
         local line = Gtk.Label { label = "", xalign = 0, wrap = true, max_width_chars = 60 }
         line:get_style_context():add_class("dim-label")
         box:pack_start(head, false, false, 0)
         box:pack_start(bar, false, false, 0)
         box:pack_start(line, false, false, 0)
         w:add(box)
         w:show_all()
         P.android_progress = { window = w, bar = bar, line = line }   -- lab tests
         local pulse = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 300, function() if bar.fraction == 0 then bar:pulse() end return true end)
         apk_btn.sensitive = false
         C.run(argv, nil, function(ok, out)
            GLib.source_remove(pulse)
            w:destroy()
            P.android_progress = nil
            if ok then C.message(C.trim(out):match("[^\n]*$") or "Installed.")
            else C.error(C.clean_error(out)) end
            reload()
         end, function(l)
            local name, pct = l:match("^obb: (%S+) (%d+) %%")
            if name then
               bar.fraction = tonumber(pct) / 100
               bar.text = pct .. " %"
               line.label = "Copying " .. name .. " " .. (l:match("%((.-)%)") or "")
            elseif l:match("^installing ") or l:match("^installed") or l:match("^obb: installed") then
               line.label = l
            end
         end)
      end
      from_apk = function()
         local file = C.choose_file("Install an Android app", "Android apps (.apk, .xapk)", { "*.apk", "*.APK", "*.xapk", "*.XAPK" }, C.HOME .. "/Downloads")
         if not file then return end
         if file:lower():match("%.xapk$") then
            install_with_progress(android_cmd("apps", "install", file), "Installing " .. GLib.path_get_basename(file) .. " (the app and its data files)")
            return
         end
         -- the package name from the APK (read as the user), then its .obb files in the same folder
         local info = C.pread("python3 -I " .. C.q(ANDROID_SYSTEM .. "/bin/gobo-apk-info") .. " info " .. C.q(file) .. " 2>/dev/null")
         local pkg = info:match("package=([%w_%.]+)")
         local obbs, others, total = {}, {}, 0
         if pkg then
            local dir = GLib.path_get_dirname(file)
            local names = {}
            local en = Gio.File.new_for_path(dir):enumerate_children("standard::name", Gio.FileQueryInfoFlags.NONE, nil)
            if en then
               while true do
                  local fi = en:next_file(nil)
                  if not fi then break end
                  local n = fi:get_name()
                  if n and n:lower():match("%.obb$") then table.insert(names, n) end
               end
               en:close(nil)
            end
            table.sort(names)
            local want = pkg:gsub("%.", "%%.")
            for _, n in ipairs(names) do
               if n:match("^main%.%d+%." .. want .. "%.obb$") or n:match("^patch%.%d+%." .. want .. "%.obb$") then
                  local f = Gio.File.new_for_path(dir .. "/" .. n)
                  local fi = f:query_info("standard::size", Gio.FileQueryInfoFlags.NONE, nil)
                  local sz = fi and fi:get_size() or 0
                  total = total + sz
                  table.insert(obbs, { path = dir .. "/" .. n, name = n, size = sz })
               else
                  table.insert(others, n)
               end
            end
         end
         local argv = android_cmd("apps", "install", file)
         if #obbs > 0 or #others > 0 then
            local t = {}
            if #obbs > 0 then
               table.insert(t, "Data files of " .. pkg .. " found next to the app:")
               for _, o in ipairs(obbs) do table.insert(t, "   " .. o.name .. " (" .. human(o.size) .. ")") end
            end
            if #others > 0 then
               table.insert(t, (#obbs > 0 and "\n" or "") .. "Not data files of " .. pkg .. " (left out; a data file of this app is named main.<version>." .. pkg .. ".obb):")
               for _, n in ipairs(others) do table.insert(t, "   " .. n) end
            end
            local go, with = C.confirm(table.concat(t, "\n"), "Install", #obbs > 0 and { label = "Also copy the data file" .. (#obbs > 1 and "s" or "") .. " into Android (" .. human(total) .. ")", active = true } or nil)
            P.android_obb_offer = { obbs = obbs, others = others }   -- lab tests
            if not go then return end
            if with then
               for _, o in ipairs(obbs) do table.insert(argv, o.path) end
            end
         end
         local n_obb = #argv - #android_cmd("apps", "install", file)
         if n_obb > 0 then
            install_with_progress(argv, "Installing " .. pkg .. " with " .. n_obb .. " data file(s), " .. human(total))
            return
         end
         apk_btn.sensitive = false
         C.run(argv, nil, function(ok, out)
            if ok then C.message(C.trim(out):match("[^\n]*$") or "Installed.")
            else C.error(C.clean_error(out)) end
            reload()
         end)
      end
      P.android_install_file = function(file) return install_with_progress(android_cmd("apps", "install", file), "Installing " .. file) end   -- lab tests
      from_fdroid = function()
         -- F-Droid opens in Android (screen 8, or its window); the user picks and installs there
         C.run(android_cmd("fdroid", "open"), nil, function(ok, out)
            if not ok then C.error(C.clean_error(out)) end
         end)
      end
      P.android_install = { fdroid = from_fdroid, apk = from_apk }   -- lab tests
   end

   -- 0.13.3: programs from a file go through gobo-install-app (the same window as the file manager's Install;
   -- it asks "only for me" / "for everyone"); the list is read again when it closes
   local function install_file(file)
      if not file then return end
      inst_status.label = "The installer is open for " .. (file:match("([^/]+)$") or file) .. " \u{2026}"
      inst_status:show()
      C.run({ "/System/Index/bin/gobo-install-app", file }, nil, function()
         inst_status.label = ""
         inst_status:hide()
         reload()
      end)
   end
   local function downloads() return C.exists(C.HOME .. "/Downloads") and (C.HOME .. "/Downloads") or C.HOME end
   local function from_archive()
      install_file(C.choose_file("Install a program from an archive", "Program archives (.tar, .tar.gz, .zip ...)",
         { "*.tar", "*.tar.gz", "*.tgz", "*.tar.xz", "*.txz", "*.tar.bz2", "*.tbz2", "*.tar.zst", "*.tzst", "*.zip", "*.7z",
           "*.TAR", "*.TAR.GZ", "*.TGZ", "*.ZIP", "*.7Z" }, downloads()))
   end
   local function from_appimage()
      install_file(C.choose_file("Install an AppImage", "AppImages", { "*.AppImage", "*.appimage", "*.APPIMAGE" }, downloads()))
   end
   local function from_package()
      local ok, apps = pcall(require, "pages.apps")
      if not ok or type(apps) ~= "table" or not apps.browse then C.error("The package browser is missing.") return end
      install_file(apps.browse(C))
   end
   local function open_rolling()
      if C.open_page and C.open_page("rolling") then return end
      C.run({ "gobo-settings", "rolling" }, nil, function() end)
   end
   P.install_entries = function()   -- the menu's entries (label, tip, active, action); lab tests read it too
      local e = {
         { "Program from an archive (.tar, .tar.gz, .zip)\u{2026}", INSTALL_TIPS.archive, true, from_archive },
         { "AppImage\u{2026}", INSTALL_TIPS.appimage, true, from_appimage },
         { "GoboLinux package from a folder or FTP\u{2026}", INSTALL_TIPS.package, true, from_package },
      }
      local installed = android_kit and (ANDROID_VAR ~= "/Data/Variable/lib/waydroid/var" or C.exists(ANDROID_IMAGES_SUMS))
      local why = (not installed and INSTALL_TIPS.android_missing) or (not android_on and INSTALL_TIPS.android_off) or nil
      table.insert(e, { "Android app (.apk / .xapk)\u{2026}", why or INSTALL_TIPS.apk, why == nil, from_apk })
      table.insert(e, { "From F-Droid", why or INSTALL_TIPS.fdroid, why == nil, from_fdroid })
      table.insert(e, false)
      table.insert(e, { "Rolling apps\u{2026}", INSTALL_TIPS.rolling, true, open_rolling })
      return e
   end
   apk_btn.on_clicked = function()
      local menu = Gtk.Menu()
      for _, it in ipairs(P.install_entries()) do
         if not it then
            menu:append(Gtk.SeparatorMenuItem {})
         else
            local m = Gtk.MenuItem { label = it[1], tooltip_text = it[2], sensitive = it[3] }
            if it[3] and it[4] then m.on_activate = it[4] end
            menu:append(m)
         end
      end
      menu:show_all()
      P.android_menu = menu
      P.install_menu = menu
      menu:popup_at_widget(apk_btn, Gdk.Gravity.SOUTH_WEST, Gdk.Gravity.NORTH_WEST, nil)
   end

   search.on_search_changed = render_list
   refresh_btn.on_clicked = reload
   reload()
   return outer
end

return P
