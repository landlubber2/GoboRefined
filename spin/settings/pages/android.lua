-- Android (0.13.1 stage 4b, docs/android-plan.md §1): space used, where Android is shown ("Android on:"),
-- graphics, Update Android and Remove Android. Android itself is started and stopped from the Desktops window
-- (Win+Shift+Tab: "+" > Android desktop; the Android tile's x). The page runs the user command gobo-android
-- (it runs the root part through sudo; "Remove" asks the password).
--   ~/.config/goborefined/android-monitor   "screen8" or a monitor's name (xrandr): where Android is shown when
--                                           two monitors or more extend the desktop (else always screen 8)
--   ~/.config/goborefined/android-graphics  auto | gpu | sw (used at the next start)
local P = { id = "android", title = "Android", icon = "phone" }
local SYSTEM = "/Programs/GoboSpin/Current/share/gobo-android"

local function size(b)
   b = tonumber(b) or 0
   if b >= 1024 ^ 3 then return string.format("%.1f GB", b / 1024 ^ 3) end
   return string.format("%d MB", math.floor(b / 1024 ^ 2 + 0.5))
end

function P.build(C)
   local Gtk = C.Gtk
   local cfg = C.HOME .. "/.config/goborefined/"
   local outer, box = C.page("Android",
      "Android apps in their own desktop: Win+Shift+Tab, then + and Android desktop. F-Droid comes with it; no Google apps.")
   if not C.exists(SYSTEM .. "/bin/gobo-android") then
      box:pack_start(C.text("Android is not part of this system.", "dim-label"), false, false, 0)
      return outer
   end
   local function read1(name) return C.trim((C.read(cfg .. name) or ""):match("^[^\n]*") or "") end
   local function write1(name, v)
      C.GLib.mkdir_with_parents(cfg, tonumber("0755", 8))
      local f = io.open(cfg .. name, "w")
      if f then f:write(v, "\n"); f:close() end
   end

   -- 0.13.2 (owner): before the download. The desktop downloads nothing ("+ Android desktop" without the image
   -- points here): what Android is, how much it takes (from Waydroid's list when online), free space, and the
   -- download itself with its progress (gobo-android update: the image, checked, and F-Droid)
   local IMAGES_SUMS = "/Data/Variable/lib/waydroid/images/SHA256SUMS"
   local GLib = C.GLib
   local get = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 6 }
   box:pack_start(get, false, false, 0)
   local function free_data()
      local k = tonumber(C.pread("df -Pk /Data 2>/dev/null | awk 'NR == 2 { print $4 }'"):match("%d+") or "")
      return k and k * 1024 or nil
   end
   local function build_get()
      C.clear(get)
      if C.exists(IMAGES_SUMS) then get:hide(); return end
      get:pack_start(C.heading("Get Android"), false, false, 0)
      get:pack_start(C.text("Android is not on this computer yet. It is LineageOS 20 (Android 13) made for Waydroid, without "
         .. "Google services; F-Droid (free and open-source apps) comes with it. Nothing is downloaded until you press "
         .. "Download Android.", nil), false, false, 0)
      local sizes = C.text("Download: about 1 GB. Space on disk: about 2.5 GB (apps and their data need more).", "dim-label")
      get:pack_start(sizes, false, false, 0)
      local free = free_data()
      local freel = C.text("Free space on /Data: " .. (free and size(free) or "unknown")
         .. " (the download needs about 4 GB free while it runs).", "dim-label")
      get:pack_start(freel, false, false, 0)
      local bar = Gtk.ProgressBar { show_text = true, text = "", no_show_all = true }
      local function show_state(l)
         local pct = l:match("^download (%d+)")
         if pct then bar.fraction = tonumber(pct) / 100; bar.text = "Downloading Android\u{2026} " .. pct .. " %"
         elseif l:match("^checking") then bar.text = "Checking the download\u{2026}"
         elseif l:match("^unpacking") then bar.fraction = 1; bar.text = "Unpacking (about a minute)\u{2026}" end
      end
      local dl
      dl = C.button("Download Android", function()
         dl.sensitive = false
         bar.visible = true
         bar.text = "starting\u{2026}"
         C.desktop("if spin_android then spin_android.refresh() end")   -- the Desktops window shows the download tile
         local tick = GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1000, function()
            show_state((C.read("/run/gobo-android/download.state") or ""):match("^[^\n]*") or "")
            return true
         end)
         C.run({ "gobo-android", "update" }, nil, function(ok, out)
            GLib.source_remove(tick)
            C.desktop("if spin_android then spin_android.refresh() end")
            if ok then
               C.message("Android is ready. Start it from the Desktops window: Win+Shift+Tab, then + and Android desktop.")
            else
               C.error(C.clean_error(out))
            end
            build_get()
         end)
      end, "suggested-action")
      P.download_button = dl   -- lab tests
      if free and free < 4 * 1024 ^ 3 then
         dl.sensitive = false
         freel.label = freel.label .. " Not enough: free some space first."
      end
      get:pack_start(C.row(dl), false, false, 0)
      get:pack_start(bar, false, false, 0)
      get:show_all()
      -- a download started from a window that was closed since (it goes on: gobo-android update ignores the
      -- closed pipe): follow its state file until it ends (the pid is checked: /run is on disk)
      local function running()
         local l = (C.read("/run/gobo-android/download.state") or ""):match("^[^\n]*") or ""
         local pid = l:match(" pid (%d+)$")
         if pid and C.exists("/proc/" .. pid) then return l end
      end
      if running() then
         dl.sensitive = false
         bar.visible = true
         show_state(running())
         GLib.timeout_add(GLib.PRIORITY_DEFAULT, 1000, function()
            local l = running()
            if l then show_state(l) return true end
            C.desktop("if spin_android then spin_android.refresh() end")
            build_get()
            return false
         end)
      end
      -- the real sizes from Waydroid's list (the newest system and vendor image), when online
      local got, parts = 0, {}
      local function one(url, key)
         C.run({ "curl", "-fsSL", "--max-time", "20", url }, nil, function(ok, body)
            if ok then
               local best, bsize = -1, nil
               for e in (body or ""):gmatch("{[^{}]*}") do
                  local dt = tonumber(e:match('"datetime"%s*:%s*(%d+)') or "")
                  local sz = tonumber(e:match('"size"%s*:%s*"?(%d+)') or "")
                  if dt and sz and dt > best then best, bsize = dt, sz end
               end
               parts[key] = bsize
            end
            got = got + 1
            if got == 2 and parts.system and parts.vendor then
               sizes.label = "Download: " .. size(parts.system + parts.vendor) .. " (system " .. size(parts.system)
                  .. " + vendor " .. size(parts.vendor) .. ", from Waydroid's list). Space on disk: about 2.5 GB "
                  .. "(apps and their data need more)."
               P.sizes_from_list = true   -- lab tests
            end
         end)
      end
      one("https://ota.waydro.id/system/lineage/waydroid_x86_64/VANILLA.json", "system")
      one("https://ota.waydro.id/vendor/waydroid_x86_64/MAINLINE.json", "vendor")
   end
   build_get()

   local state = C.text("", nil)
   local space = C.text("Space used: \u{2026}", "dim-label")
   box:pack_start(state, false, false, 0)
   box:pack_start(space, false, false, 0)
   -- 0.13.1 stage 4c: the way back from Android's own screen (the same line as the one-time note on screen 8)
   box:pack_start(C.text("Win+Shift+Tab or Ctrl+Alt+F7 = back to Linux", nil), false, false, 0)

   -- 0.13.1 stage 4c: Safe FPS (docs/android-plan.md 12.2)
   box:pack_start(C.heading("Pause"), false, false, 0)
   local pa, pl
   local refresh
   pa = C.button("Pause Android", function()
      pa.sensitive = false
      C.run({ "gobo-android", pa.label == "Resume Android" and "resume" or "pause" }, nil, function(ok, out)
         if not ok then C.error(C.clean_error(out)) end
         C.desktop("if spin_android then spin_android.refresh() end")
         refresh()
      end)
   end)
   pl = C.button("Pause Linux", function()
      pl.sensitive = false
      C.run({ "awesome-client", "if spin_android then if spin_android.linux_paused then spin_android.resume_linux() "
         .. "else spin_android.pause_linux() end end" }, nil, function() refresh() end)
   end)
   box:pack_start(C.row(pa, pl), false, false, 0)
   box:pack_start(C.text("Pause Android: Android stops using the processor and the graphics card (its apps keep their place; "
      .. "its screen shows \"Android paused\"). Pause Linux: with Android in a window on a second monitor, the desktop's other "
      .. "monitors show \"Linux paused\" and the graphics card works for Android; Linux programs keep running. Unplugging "
      .. "a monitor, locking the screen or sleeping switches Linux on again.", "dim-label"), false, false, 0)

   -- Android on: <monitor>
   box:pack_start(C.heading("Android on"), false, false, 0)
   local on = Gtk.ComboBoxText {}
   local names = { "screen8" }
   on:append("screen8", "Its own screen (screen 8; Ctrl+Alt+F7 = back)")
   for line in C.pread("xrandr --query"):gmatch("[^\n]+") do
      local n = line:match("^(%S+) connected")
      if n then table.insert(names, n); on:append(n, "Monitor " .. n .. " (as a window filling it)") end
   end
   local want = read1("android-monitor")
   on.active_id = (want ~= "" and want) or "screen8"
   if not on.active_id then on.active_id = "screen8" end
   box:pack_start(C.row(on), false, false, 0)
   box:pack_start(C.text("A monitor is used when two monitors or more extend the desktop (Modes: Extension). "
      .. "With one monitor, Copy or Eco, and when that monitor is unplugged, Android is on screen 8. "
      .. "Moving it restarts Android's picture (about 30 seconds; apps start again).", "dim-label"), false, false, 0)

   -- graphics
   box:pack_start(C.heading("Graphics"), false, false, 0)
   local gfx = Gtk.ComboBoxText {}
   gfx:append("auto", "Automatic (the graphics card, if it can; else software)")
   gfx:append("gpu", "Graphics card")
   gfx:append("sw", "Software (slower, always works)")
   gfx.active_id = ({ auto = "auto", gpu = "gpu", sw = "sw" })[read1("android-graphics")] or "auto"
   box:pack_start(C.row(gfx, C.text("Used the next time Android starts.", "dim-label")), false, false, 0)

   -- update / remove
   box:pack_start(C.heading("Android itself"), false, false, 0)
   local busy = false
   local upd, rem
   upd = C.button("Update Android", function()
      if busy or not C.confirm("Download the newest Android image (about 1 GB) and check it?\n"
         .. "Android is stopped first if it runs; your apps and their data stay.", "Update") then return end
      busy = true; upd.sensitive = false; rem.sensitive = false
      state.label = "Updating Android\u{2026} (download and check)"
      C.run({ "gobo-android", "update" }, nil, function(ok, out)
         busy = false
         if ok then C.message("Android's image is up to date. Start Android again to use it.")
         else C.error(C.clean_error(out)) end
         refresh()
      end)
   end)
   rem = C.button("Remove Android\u{2026}", function()
      if busy or not C.confirm("Remove Android?\nAndroid is stopped; its image and ALL Android apps and their data are deleted "
         .. "(this cannot be undone). Starting Android again downloads it again.", "Remove") then return end
      busy = true; upd.sensitive = false; rem.sensitive = false
      C.run({ "gobo-android", "remove" }, nil, function(ok, out)
         busy = false
         if ok then C.message("Android was removed.") else C.error(C.clean_error(out)) end
         refresh()
      end)
   end, "destructive-action")
   box:pack_start(C.row(upd, rem), false, false, 0)

   local running = false
   refresh = function()
      C.run({ "gobo-android", "status" }, nil, function(ok, out)
         out = out or ""
         running = out:find("service=running", 1, true) ~= nil
         local place = out:match("place=([^\n]*)") or "off"
         if not running then state.label = "Android is not running."
         elseif place == "screen8" then state.label = "Android runs on screen 8 (Ctrl+Alt+F8)."
         elseif place:match("^window ") then state.label = "Android runs on monitor " .. place:sub(8) .. "."
         else state.label = "Android runs (not shown: Win+Shift+Tab, Android)." end
         local paused = running and out:find("container=FROZEN", 1, true) ~= nil
         if paused then state.label = state.label .. " Paused." end
         pa.label = paused and "Resume Android" or "Pause Android"
         pa.sensitive = running
         upd.sensitive = not busy
         rem.sensitive = not busy
      end)
      -- Pause Linux: only while Android is a window on a monitor of two or more (the desktop decides)
      C.run({ "awesome-client", "return spin_android and ((spin_android.linux_paused and 'lp=1') or "
         .. "(spin_android.can_pause_linux() and 'lp=0') or 'lp=no') or 'lp=no'" }, nil, function(_, out)
         local v = (out or ""):match("lp=([01no]+)") or "no"
         pl.label = (v == "1") and "Resume Linux" or "Pause Linux"
         pl.sensitive = (v == "1" or v == "0")
      end)
      C.run({ "gobo-android", "space" }, nil, function(ok, out)
         local i = (out or ""):match("images=(%d+)") or 0
         local d = (out or ""):match("data=(%d+)") or 0
         space.label = ok and ("Space used: " .. size(i + d) .. " (Android image " .. size(i) .. ", apps and data " .. size(d) .. ")")
            or "Space used: unknown"
      end)
   end
   on.on_changed = function()
      local id = on.active_id
      if not id then return end
      write1("android-monitor", id)
      -- the desktop moves a running Android itself when the monitor setup allows it (spin/android.lua)
      C.desktop("if spin_android then spin_android.apply_pref() end")
   end
   gfx.on_changed = function() if gfx.active_id then write1("android-graphics", gfx.active_id) end end
   P.refresh = refresh   -- lab tests
   refresh()
   return outer
end

return P
