-- Android in the desktop (0.13.1 stage 4b, docs/android-plan.md §1 and §12.1): the Desktops window's Android
-- tile and "+ Android desktop" use this. Android (Waydroid) runs on screen 8, or as a window filling a monitor
-- the user chose ("Android on:"; only while two monitors or more extend the desktop). Everything goes through
-- the user command gobo-android (it runs the root part through sudo).
--   ~/.config/goborefined/android-monitor   "screen8" or a monitor's name (Settings > Android, or a drag of the
--                                           Android tile onto a monitor in the Desktops window)
--   ~/.config/goborefined/android-graphics  auto | gpu | sw
-- When Android's monitor goes away, Android keeps running without a screen (the monitor's desktop is Linux's
-- again) and is shown on screen 8 when the user goes to it; when that monitor comes back, Android returns to it.
local awful = require("awful")
local gears = require("gears")

local android = {
   state = "off",     -- off | starting | on | stopping
   place = nil,       -- "screen8", "window NAME", "none" while it runs
   moving = nil,      -- where it is being moved to ("moving Android..."), or nil
   available = false, -- gobo-android is installed
   paused = false,    -- 0.13.1 stage 4c: Android paused (Safe FPS: frozen, its screen shows "Android paused")
   linux_paused = false, -- 0.13.1 stage 4c: Linux paused (picom stopped, "Linux paused" over the Linux monitors)
}
local CFG = (os.getenv("HOME") or "") .. "/.config/goborefined/"
local on_change = {}
function android.on_change(fn) table.insert(on_change, fn) end
local function changed() for _, fn in ipairs(on_change) do pcall(fn) end end

local function read1(name)
   local f = io.open(CFG .. name, "r")
   local v = f and f:read("*l") or ""
   if f then f:close() end
   return v
end
local function write1(name, v)
   os.execute("mkdir -p '" .. CFG .. "'")
   local f = io.open(CFG .. name, "w")
   if f then f:write(v, "\n"); f:close() end
end
function android.pref() local v = read1("android-monitor"); return (v ~= "" and v:match("^[%w_-]+$")) and v or "screen8" end
function android.set_pref(v) if v:match("^[%w_-]+$") then write1("android-monitor", v) end end

do
   local f = io.open("/System/Index/bin/gobo-android", "r")
   if f then f:close(); android.available = true end
end

-- run gobo-android with arguments (lab tests replace android.run to see the calls)
function android.run(args, done)
   local argv = { "gobo-android" }
   for _, a in ipairs(args) do table.insert(argv, a) end
   awful.spawn.easy_async(argv, function(out, err, _, code)
      if done then done(code == 0, (out or "") .. (err or "")) end
   end)
end

-- the monitor Android should be on now: its chosen monitor, when that one is on and the desktop is extended
-- over two monitors or more (desktops.mode() == "extension"); else nil (= screen 8)
function android.target()
   local d = require("spin.desktops")
   local want = android.pref()
   if want == "screen8" then return nil end
   local mons = d.monitors()
   if d.mode(mons) ~= "extension" then return nil end
   for _, m in ipairs(mons) do
      if m.lit and m.name == want then return want end
   end
end

-- 0.13.2: is the Android image on this computer? (else "+ Android desktop" downloads nothing: it points to Settings)
android.IMAGES_SUMS = "/Data/Variable/lib/waydroid/images/SHA256SUMS"
function android.present()
   local f = io.open(android.IMAGES_SUMS, "r")
   if f then f:close(); return true end
   return false
end
-- 0.13.2: Settings > Android downloads the image: /run/gobo-android/download.state ("download <percent> pid <pid>",
-- "checking pid <pid>", "unpacking pid <pid>"; the pid is checked: /run is on disk). Returns the text for the tile
-- ("45 %", "checking", "unpacking") or nil
function android.download_state()
   local f = io.open("/run/gobo-android/download.state", "r")
   if not f then return nil end
   local l = f:read("*l") or ""
   f:close()
   local pid = l:match(" pid (%d+)$")
   if not pid or not gears.filesystem.dir_readable("/proc/" .. pid) then return nil end
   local pct = l:match("^download (%d+)")
   if pct then return pct .. " %" end
   return l:match("^(%a+)")
end
android.downloading = nil   -- 0.13.2: the download's state text while Settings downloads Android, else nil
android.booting = false     -- 0.13.2: Android runs but its home screen is not up yet ("Launching Android...")
-- while either lasts, the state is read again every 3 s
local poll = gears.timer { timeout = 3, callback = function() android.refresh() end }

function android.refresh(done)
   android.downloading = android.download_state()
   android.run({ "status" }, function(ok, out)
      local running = out:find("service=running", 1, true) ~= nil
      if android.state ~= "starting" and android.state ~= "stopping" then
         android.state = running and "on" or "off"
      end
      android.place = running and out:match("place=([^\n]*)") or nil
      android.paused = running and out:find("container=FROZEN", 1, true) ~= nil
      android.booting = running and out:find("booted=no", 1, true) ~= nil
      android.downloading = android.download_state()
      if android.downloading or android.booting then
         if not poll.started then poll:start() end
      elseif poll.started then poll:stop() end
      changed()
      if done then done() end
   end)
end

function android.start(done)
   if android.state ~= "off" then return end
   android.state = "starting"; changed()
   local args = { "start" }
   local g = read1("android-graphics")
   if g == "gpu" or g == "sw" then table.insert(args, g) end
   local t = android.target()
   if t then table.insert(args, "--window"); table.insert(args, t) end
   android.run(args, function(ok, out)
      android.state = "off"
      android.last_error = (not ok) and out or nil
      android.refresh(function() if done then done(ok, out) end end)
   end)
end

function android.stop(done)
   if android.state == "off" then return end
   android.state = "stopping"; changed()
   android.run({ "stop" }, function(ok, out)
      android.state = "off"
      android.place = nil
      android.refresh(function() if done then done(ok, out) end end)
   end)
end

-- the Android window of the desktop (Cage's X11 window; gobo-cage-helper marks it spin_android)
function android.window()
   for _, c in ipairs(client.get()) do
      if c.spin_android or c.name == "Waydroid" or (c.name or ""):match("^wlroots %- X11") then return c end
   end
end

-- go to Android: its window (brought forward, the mouse goes to its monitor), or screen 8
function android.switch(done)
   if android.state ~= "on" then return end
   local c = android.window()
   if c and android.place and android.place:match("^window ") then
      c.minimized = false
      awful.screen.focus(c.screen)
      client.focus = c
      c:raise()
      if done then done(true, "window") end
      return
   end
   android.run({ "switch" }, function(ok, out)
      android.refresh(function() if done then done(ok, out) end end)
   end)
end

-- move a running Android: "screen8", "none" or a monitor's name (shows "moving Android..." meanwhile)
function android.move(to, done)
   if android.state ~= "on" or android.moving then return end
   android.moving = to; changed()
   android.run({ "move", to }, function(ok, out)
      android.moving = nil
      android.last_error = (not ok) and out or nil
      android.refresh(function() if done then done(ok, out) end end)
   end)
end

-- the Desktops window: the Android tile dropped on monitor m (from desktops.monitors())
function android.drop_on(m)
   local d = require("spin.desktops")
   if d.mode() == "extension" and m and m.lit and m.name then
      android.set_pref(m.name)
      if android.place ~= "window " .. m.name then android.move(m.name) end
   else
      -- one monitor, Copy or Eco: screen 8
      android.set_pref("screen8")
      if android.place ~= "screen8" then android.move("screen8") else android.switch() end
   end
end

-- Settings > Android changed "Android on:": move a running Android if the monitors allow it
function android.apply_pref()
   android.refresh(function()
      if android.state ~= "on" or android.moving then return end
      local t = android.target()
      if t and android.place ~= "window " .. t then android.move(t)
      elseif not t and android.place and android.place:match("^window ") then android.move("none") end
   end)
end

-- monitors changing (RandR): Android's monitor gone -> no screen (Linux takes the monitor; Android keeps
-- running, shown on screen 8 when the user goes to it); its monitor back (and extended) -> Android returns
local settle
local function monitors_changed()
   if not android.available then return end
   if settle then settle:again(); return end
   settle = gears.timer.start_new(2, function()
      settle = nil
      android.refresh(function()
         if android.state ~= "on" or android.moving then return end
         local t = android.target()
         local p = android.place or ""
         if p:match("^window ") and p:sub(8) ~= t then
            android.move(t or "none")
         elseif t and (p == "none") then
            android.move(t)
         end
      end)
      return false
   end)
end
screen.connect_signal("list", monitors_changed)
android.monitors_changed = monitors_changed   -- lab tests

-- Safe FPS (0.13.1 stage 4c, docs/android-plan.md 12.2) -------------------------------------------------------------
-- Pause Android: frozen (LXC freeze: no CPU, memory kept); its screen shows a still "Android paused" picture
function android.pause(done)
   if android.state ~= "on" or android.moving then return end
   android.run({ "pause" }, function(ok, out)
      android.last_error = (not ok) and out or nil
      android.refresh(function() if done then done(ok, out) end end)
   end)
end
function android.resume(done)
   android.run({ "resume" }, function(ok, out)
      android.refresh(function() if done then done(ok, out) end end)
   end)
end
function android.toggle_pause(done)
   if android.paused then android.resume(done) else android.pause(done) end
end

-- Pause Linux: the desktop's compositor (picom) stops and every monitor except Android's shows a dark "Linux
-- paused" picture; Linux programs keep running (music, downloads). Only while Android is a window on a monitor of
-- an extended desktop with two monitors or more. Safety rule: a monitor change that leaves one screen (or Android
-- off its monitor), Android stopping, the lock (lock.sh, also before sleeping) and leaving the desktop switch Linux
-- on again.
local covers = {}
local picom_was = false
function android.android_screen()
   local p = android.place or ""
   local name = p:match("^window (.+)$")
   if not name or android.state ~= "on" then return nil end
   local c = android.window()
   if c and c.screen then return c.screen end
   for s in screen do if s.outputs and s.outputs[name] then return s end end
end
function android.can_pause_linux()
   return screen.count() >= 2 and android.android_screen() ~= nil
end
local function cover(s)
   local beautiful = require("beautiful")
   local wibox = require("wibox")
   local g = s.geometry
   local w = wibox({ x = g.x, y = g.y, width = g.width, height = g.height, ontop = true, visible = true,
                     bg = "#0f1218", fg = "#ffffff", type = "splash" })
   w:setup {
      {
         { markup = "<b>Linux paused</b>", font = "Inter Bold 34", align = "center", widget = wibox.widget.textbox },
         { markup = '<span foreground="#c7d0e0">Linux programs keep running (music, downloads); the graphics card works for Android.</span>',
           font = beautiful.font or "Inter 12", align = "center", widget = wibox.widget.textbox },
         { markup = '<span foreground="#3ddc84">Click here to switch Linux on again</span>',
           font = beautiful.font or "Inter 12", align = "center", widget = wibox.widget.textbox },
         spacing = 14, layout = wibox.layout.fixed.vertical,
      },
      valign = "center", halign = "center", widget = wibox.container.place,
   }
   w:buttons(awful.button({}, 1, nil, function() android.resume_linux() end))
   w.spin_linux_paused = true
   return w
end
function android.pause_linux()
   if android.linux_paused then return true end
   local as = android.android_screen()
   if screen.count() < 2 or not as then return false end
   android.linux_paused = true
   for s in screen do
      if s ~= as then table.insert(covers, cover(s)) end
   end
   awful.spawn.easy_async_with_shell("pgrep -u \"$(id -u)\" -x picom > /dev/null && pkill -u \"$(id -u)\" -x picom && echo stopped",
      function(out) picom_was = picom_was or (out or ""):find("stopped", 1, true) ~= nil end)
   changed()
   return true
end
function android.resume_linux()
   if not android.linux_paused then return end
   android.linux_paused = false
   for _, w in ipairs(covers) do w.visible = false end
   covers = {}
   if picom_was then
      picom_was = false
      awful.spawn.with_shell("[ -x /bin/picom ] && ! pgrep -u \"$(id -u)\" -x picom > /dev/null && picom -b --config ~/.config/picom.conf")
   end
   changed()
end
function android.toggle_linux()
   if android.linux_paused then android.resume_linux() else android.pause_linux() end
end
function android.covers() return covers end   -- lab tests
-- the safety rule: Linux on again when it could no longer be undone from a screen of its own
local function linux_check()
   if android.linux_paused and not android.can_pause_linux() then android.resume_linux() end
end
android.linux_check = linux_check   -- lab tests
screen.connect_signal("list", function() gears.timer.delayed_call(linux_check) end)
screen.connect_signal("removed", function() gears.timer.delayed_call(linux_check) end)
android.on_change(function() if android.linux_paused then gears.timer.delayed_call(linux_check) end end)
awesome.connect_signal("exit", function() if android.linux_paused then android.resume_linux() end end)

-- 0.13.1 stage 4c: log out / restart / shut down from the desktop: Android stops cleanly first (then fn runs; at
-- most 60 s of waiting, so the power menu never hangs on it)
function android.stop_then(fn)
   if not android.available then return fn() end
   local fired = false
   local function go() if not fired then fired = true; fn() end end
   gears.timer.start_new(60, function() go(); return false end)
   android.run({ "status" }, function(_, out)
      if (out or ""):find("service=running", 1, true) or (out or ""):find("cage=running", 1, true) then
         android.state = "on"
         require("naughty").notify({ title = "Android", text = "Stopping Android first\u{2026}", timeout = 5 })
         android.stop(function() go() end)
      else
         go()
      end
   end)
end

spin_android = android   -- Settings > Android (awesome-client) and lab tests
if android.available then gears.timer.delayed_call(android.refresh) end
return android
