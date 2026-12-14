-- Virtual desktops (0.6): one desktop per screen to start with; Win+Shift+Tab opens a list
-- of the desktops (number + the windows on each) with "Add desktop" and a remove button.
--   keys in the list: Tab / Down / Right = next, Shift+Tab / Up / Left = previous,
--   Enter = go there (or add), Delete = remove the selected desktop, 1-9 = go to desktop N,
--   Escape = close. Mouse: click a row, the "x" on a row, or "Add desktop".
-- Removing a desktop moves its windows to the neighbouring one (the previous, or the next
-- for the first). The last remaining desktop cannot be removed.
-- The number of desktops is saved (~/.cache/awesome/spin-desktops) and every
-- window remembers its desktop in an X property, so an Awesome restart (the light/dark
-- switch does one) keeps windows where they were.
--
-- 0.13.1: ONE list of desktops for the whole PC (owner: "one shared list"), whatever the
-- number of monitors. Each monitor shows one desktop of the list; a desktop is shown on at
-- most one monitor. A desktop is an Awesome tag; a desktop not shown anywhere is "parked" on
-- some screen (not selected). Every screen keeps its tags in the list's order, so with one
-- monitor screen.tags IS the list and everything works exactly as before.
--   plug a monitor in   -> it shows the desktop its monitor showed before it went away (if
--                          that one is not shown elsewhere), else the next desktop not shown
--                          anywhere, else a new empty desktop
--   unplug              -> its desktop (with its windows) is parked on another monitor; nothing
--                          is closed; it stays in the list
--   go to a desktop that the OTHER monitor shows -> the focus (and the mouse) moves to that
--                          monitor; no window moves (i3's behaviour; simpler and safer than
--                          swapping, which would move and resize the windows of both monitors)
--   go to a parked desktop -> it comes to this monitor with its windows
-- Awesome makes and removes screens itself when RandR changes (a monitor renamed DP-2 ->
-- DP-3 is one screen removed and one added: its desktop comes back on the new one).
local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local beautiful = require("beautiful")
local popups = require("spin.popups")

local desktops = {}

local STATE = gears.filesystem.get_cache_dir() .. "spin-desktops"
local SHOWN = gears.filesystem.get_cache_dir() .. "spin-desktops-shown"   -- 0.13.1: per monitor, over a restart
local MAX = 9
local layout_default
local on_change = {}   -- callbacks after desktops were added/removed (taskbar indicator)

awesome.register_xproperty("_SPIN_DESKTOP", "number")

-- 0.13.1: the one list of desktops (tags), in order, for every monitor
local D = {}
local orphans = {}     -- desktops whose monitor went away (newest last): shown again when a monitor comes
local shown_at_start   -- { ["x y w h"] = index } from before an Awesome restart (two monitors or more)

local function multi() return screen.count() > 1 end
desktops.multi = multi

local function prune()
   for i = #D, 1, -1 do
      if not D[i].activated then table.remove(D, i) end
   end
end

function desktops.list() prune(); return D end

function desktops.index_of(t)
   for i, x in ipairs(D) do
      if x == t then return i end
   end
end

-- shown on a monitor other than s
local function elsewhere(t, s) return t.selected and t.screen ~= s end
desktops.elsewhere = elsewhere

-- saved count: the sum of the lines (before 0.13.1 one line per screen: "<screen> <n>")
local function load_total()
   local n = 0
   local f = io.open(STATE, "r")
   if f then
      for line in f:lines() do
         local s, k = line:match("^(%d+)%s+(%d+)")
         if s then n = n + math.max(1, math.min(MAX, tonumber(k))) end
      end
      f:close()
   end
   return math.max(1, math.min(MAX, n))
end

local function save_counts()
   local f = io.open(STATE, "w")
   if not f then return end
   f:write(1, " ", #D, "\n")
   f:close()
end

-- every screen keeps its tags in the list's order (so screen.tags = the list with one monitor)
local function sort_screens()
   for s in screen do
      local k = 0
      for _, t in ipairs(D) do
         if t.screen == s then
            k = k + 1
            if t.index ~= k then t.index = k end
         end
      end
   end
end

local function renumber()
   for i, t in ipairs(D) do t.name = tostring(i) end
end

local function changed()
   prune()
   renumber()
   save_counts()
   for s in screen do
      for _, fn in ipairs(on_change) do fn(s) end
   end
end

function desktops.on_change(fn) table.insert(on_change, fn) end

-- move desktop t (with its windows) to screen s. The desktop window (PCManFM's icons, sticky)
-- stays on its own monitor: it goes to another desktop of the old screen first.
local function move_tag(t, s)
   local old = t.screen
   if old == s then return end
   if old then
      local keep
      for _, o in ipairs(old.tags) do
         if o ~= t and (not keep or o.selected) then keep = o end
      end
      for _, c in ipairs(t:clients()) do
         if keep and (c.sticky or c.type == "desktop") then c:tags({ keep }) end
      end
   end
   t.screen = s
   sort_screens()
end

local function geo_key(s)
   local g = s.geometry
   return g.x .. " " .. g.y .. " " .. g.width .. " " .. g.height
end

-- the desktop a newly added screen shows (not shown anywhere yet)
local function pick_for(s)
   if shown_at_start then
      local t = D[shown_at_start[geo_key(s)] or 0]
      if t and not t.selected then return t end
   end
   while #orphans > 0 do
      local t = table.remove(orphans)
      if t.activated and not t.selected then return t end
   end
   for _, t in ipairs(D) do
      if not t.selected then return t end
   end
end

-- create the desktops of a screen (call from connect_for_each_screen)
function desktops.setup_screen(s, layout)
   layout_default = layout_default or layout
   prune()
   if #D == 0 then
      -- the first screen: the saved number of desktops (as before 0.13.1)
      local n = load_total()
      local names = {}
      for i = 1, n do names[i] = tostring(i) end
      for _, t in ipairs(awful.tag(names, s, layout)) do table.insert(D, t) end
      return
   end
   -- 0.13.1: another monitor shows a desktop of the one list
   local t = pick_for(s)
   if t then
      move_tag(t, s)
   else
      t = awful.tag.add(tostring(#D + 1), { screen = s, layout = layout_default or awful.layout.suit.floating })
      table.insert(D, t)
   end
   t:view_only()
   changed()
end

-- a monitor goes away: its desktops (and their windows) move to another monitor, not shown
-- there; the one it showed comes back when a monitor is plugged in (awful.tag asks every tag
-- of a removed screen with "request::screen" before it would delete them)
tag.connect_signal("request::screen", function(t)
   if not desktops.index_of(t) then return end
   local gone = t.screen
   local to = screen.primary
   if not to or not to.valid or to == gone then
      to = nil
      for s in screen do
         if s ~= gone then to = s; break end
      end
   end
   if not to then return end
   if t.selected then
      table.insert(orphans, t)
      t.selected = false
   end
   move_tag(t, to)
end)
screen.connect_signal("removed", function()
   gears.timer.delayed_call(changed)
end)

-- remember each window's desktop (its number in the list) across restarts
local function remember(c)
   -- 0.13.1: not while Awesome starts: a window is first put on its screen's desktop, which would
   -- overwrite the number it is restored from (seen with two monitors)
   if not c.valid or awesome.startup then return end
   local t = c.first_tag
   local i = t and desktops.index_of(t)
   if i then c:set_xproperty("_SPIN_DESKTOP", i) end
end
client.connect_signal("tagged", remember)
client.connect_signal("untagged", remember)
client.connect_signal("manage", function(c)
   if not awesome.startup then return remember(c) end
   local i = c:get_xproperty("_SPIN_DESKTOP")
   if i and D[i] then c:move_to_tag(D[i]) end
end)

-- 0.13.1: over an Awesome restart with two monitors or more, every monitor shows what it showed
-- before (one monitor: nothing is written, as before)
awesome.connect_signal("exit", function()
   -- every window's number again (removing a desktop renumbers the ones after it)
   for _, c in ipairs(client.get()) do remember(c) end
   if not multi() then os.remove(SHOWN); return end
   local f = io.open(SHOWN, "w")
   if not f then return end
   for s in screen do
      local i = s.selected_tag and desktops.index_of(s.selected_tag)
      if i then f:write(geo_key(s), " ", i, "\n") end
   end
   f:close()
end)
do
   local f = io.open(SHOWN, "r")
   if f then
      shown_at_start = {}
      for line in f:lines() do
         local k, i = line:match("^(%-?%d+ %-?%d+ %d+ %d+) (%d+)$")
         if k then shown_at_start[k] = tonumber(i) end
      end
      f:close()
      os.remove(SHOWN)
      gears.timer.delayed_call(function()
         -- the first screen made the list; it shows its own desktop again too
         local s = screen.primary
         local t = s and D[shown_at_start[geo_key(s)] or 0]
         if t and multi() and not elsewhere(t, s) then
            move_tag(t, s)
            t:view_only()
         end
         shown_at_start = nil
      end)
   end
end

function desktops.add(s)
   s = s or awful.screen.focused()
   prune()
   if #D >= MAX then return nil end
   local t = awful.tag.add(tostring(#D + 1), { screen = s, layout = layout_default or awful.layout.suit.floating })
   table.insert(D, t)
   sort_screens()
   changed()
   return t
end

-- 0.13.1: what a monitor shows instead of t when t is removed: a neighbour, else any desktop
-- not shown anywhere
local function replacement(t)
   local idx = desktops.index_of(t)
   if not idx then return nil end
   for _, o in ipairs({ D[idx - 1] or false, D[idx + 1] or false }) do
      if o and not o.selected then return o end
   end
   for _, o in ipairs(D) do
      if o ~= t and not o.selected then return o end
   end
end
-- can t be removed? One monitor: when there are two desktops or more (as before). More monitors:
-- also, a desktop that a monitor shows needs another one not shown anywhere for that monitor.
function desktops.removable(t)
   prune()
   if #D <= 1 then return false end
   if not multi() or not t.selected then return true end
   return replacement(t) ~= nil
end

function desktops.remove(t)
   local s = t.screen
   if not multi() then
      -- one monitor: exactly as before 0.13.1
      if #s.tags <= 1 then return false end
      local idx = t.index
      local to = s.tags[idx - 1] or s.tags[idx + 1]
      for _, c in ipairs(t:clients()) do
         c:move_to_tag(to)
      end
      local was_selected = t.selected
      t:delete(to, true)
      if was_selected then to:view_only() end
      changed()
      return true
   end
   if not desktops.removable(t) then return false end
   local idx = desktops.index_of(t)
   local to = D[idx - 1] or D[idx + 1]   -- the windows go next door (on whatever monitor it is)
   -- the monitor that shows t shows another desktop first
   if t.selected then
      local r = replacement(t)
      move_tag(r, s)
      r:view_only()
   end
   local keep   -- a desktop of the same screen for the sticky desktop window
   for _, o in ipairs(s.tags) do
      if o ~= t and (not keep or o.selected) then keep = o end
   end
   for _, c in ipairs(t:clients()) do
      if (c.sticky or c.type == "desktop") and keep then c:tags({ keep })
      else c:move_to_tag(to) end
   end
   t:delete(keep or to, true)
   prune()
   sort_screens()
   changed()
   return true
end

-- show desktop t on screen s (0.13.1): shown on another monitor -> the focus goes there;
-- else it comes to s
function desktops.show_tag(t, s)
   s = s or awful.screen.focused()
   if elsewhere(t, s) then
      awful.screen.focus(t.screen)
      return t
   end
   move_tag(t, s)
   t:view_only()
   return t
end

function desktops.view(i, s)
   s = s or awful.screen.focused()
   if not multi() then
      local t = s.tags[i]
      if t then t:view_only() end
      return t
   end
   local t = D[i]
   if t then desktops.show_tag(t, s) end
   return t
end

-- previous / next desktop (Win+, / Win+.): one monitor: as before (awful.tag.viewprev/next);
-- more: through the list, skipping the desktops the other monitors show
function desktops.step(dir, s)
   s = s or awful.screen.focused()
   if not multi() then
      if dir > 0 then awful.tag.viewnext(s) else awful.tag.viewprev(s) end
      return
   end
   prune()
   local n = #D
   local cur = desktops.index_of(s.selected_tag) or 1
   for k = 1, n - 1 do
      local t = D[(cur - 1 + dir * k) % n + 1]
      if not elsewhere(t, s) then return desktops.show_tag(t, s) end
   end
end

-- 0.13.1 (owner, stage 4 brief §8): drag a desktop onto a monitor. On the monitor that shows
-- desktop t: if another monitor showed t, the two monitors swap desktops. Desktop windows
-- (PCManFM's icons, one per monitor) stay on their own monitor.
function desktops.show_on(t, s)
   if not elsewhere(t, s) then return desktops.show_tag(t, s) end
   local o, cur = t.screen, s.selected_tag
   local stay = {}
   for _, c in ipairs(client.get()) do
      if c.type == "desktop" then stay[c] = c.screen end
   end
   if cur and cur ~= t then
      move_tag(cur, o)
      cur:view_only()      -- o shows s's desktop (t is not shown any more)
   end
   move_tag(t, s)
   t:view_only()
   for c, sc in pairs(stay) do
      if c.valid and sc.valid and c.screen ~= sc and sc.selected_tag then c:move_to_tag(sc.selected_tag) end
   end
   return t
end

-- Monitors -----------------------------------------------------------------------------
-- 0.13.1: the monitors as X sees them (xrandr): connected ones, with their area when they show a
-- picture (lit) or none (off). Each lit one is matched to Awesome's screen at that place.
-- desktops.lab_xrandr (lab tests only) replaces the xrandr output.
local function xrandr_query()
   if desktops.lab_xrandr then return desktops.lab_xrandr end
   local f = io.popen("xrandr --query 2>/dev/null")
   if not f then return "" end
   local q = f:read("*a") or ""
   f:close()
   return q
end

local function screen_at(x, y)
   for s in screen do
      local g = s.geometry
      if x >= g.x and x < g.x + g.width and y >= g.y and y < g.y + g.height then return s end
   end
end

local last_x = {}   -- monitor name -> its place (1, 2, ...) when the monitors were last side by side
-- { { name=, lit=bool, primary=bool, geo={x,y,width,height}|nil, screen=s|nil, w=, h= (preferred) } ... }
function desktops.monitors()
   local list, last = {}, nil
   for line in xrandr_query():gmatch("[^\n]+") do
      local name, rest = line:match("^(%S+) connected(.*)$")
      if name then
         local w, h, x, y = rest:match("(%d+)x(%d+)%+(%-?%d+)%+(%-?%d+)")
         last = { name = name, lit = w ~= nil, primary = rest:match("^ primary") ~= nil }
         if w then
            last.geo = { x = tonumber(x), y = tonumber(y), width = tonumber(w), height = tonumber(h) }
            last.screen = screen_at(last.geo.x + 1, last.geo.y + 1)
         end
         table.insert(list, last)
      elseif line:match("^%S") then
         last = nil
      elseif last and not last.w then
         local w, h = line:match("^%s+(%d+)x(%d+)")
         if w then last.w, last.h = tonumber(w), tonumber(h) end   -- the first listed = preferred
      end
   end
   -- screens xrandr does not explain (lab: monitors made with xrandr --setmonitor)
   for s in screen do
      local found = false
      for _, m in ipairs(list) do
         if m.screen == s then found = true end
      end
      if not found then
         local name = next(s.outputs or {}) or ("screen " .. s.index)
         local g = s.geometry
         table.insert(list, { name = name, lit = true, screen = s,
            geo = { x = g.x, y = g.y, width = g.width, height = g.height } })
      end
   end
   -- left to right as placed. With one monitor on (Eco) the order is the one they had when both were
   -- on side by side (so the black box stays on its side); else the off ones after the others.
   local lit = {}
   for _, m in ipairs(list) do if m.lit then table.insert(lit, m) end end
   table.sort(lit, function(a, b) return a.geo.x < b.geo.x end)
   if #lit >= 2 and lit[1].geo.x ~= lit[#lit].geo.x then
      last_x = {}
      for k, m in ipairs(lit) do last_x[m.name] = k end
   end
   for _, m in ipairs(list) do
      m.x = last_x[m.name] or (m.lit and (100 + m.geo.x / 10000)) or math.huge
   end
   table.sort(list, function(a, b)
      if a.x ~= b.x then return a.x < b.x end
      if a.lit ~= b.lit then return a.lit end
      return a.name < b.name
   end)
   return list
end

-- the mode the monitors are in now: "none" (one monitor), "copy", "eco" or "extension"
function desktops.mode(mons)
   mons = mons or desktops.monitors()
   if #mons < 2 then return "none" end
   local lit, off = {}, 0
   for _, m in ipairs(mons) do
      if m.lit then table.insert(lit, m) else off = off + 1 end
   end
   if off > 0 and #lit == 1 then return "eco" end
   for i = 2, #lit do
      local a, b = lit[1].geo, lit[i].geo
      if a.x == b.x and a.y == b.y and a.width == b.width and a.height == b.height then return "copy" end
   end
   return "extension"
end

-- run displays.sh with arguments (lab tests replace this to see the command)
function desktops.displays(args, done)
   awful.spawn.easy_async_with_shell("sh ~/.config/awesome/displays.sh " .. args, function() if done then done() end end)
end

-- set a mode: "copy", "extension", or "eco" with the name of the monitor that stays on
function desktops.set_mode(mode, on, done)
   if mode == "eco" then
      if not (on and on:match("^[%w_.-]+$")) then return end
      desktops.displays("--mode eco " .. on, done)
   elseif mode == "copy" or mode == "extension" then
      desktops.displays("--mode " .. mode, done)
   end
end

-- Window ----------------------------------------------------------------------------
-- Win+Shift+Tab (0.13.1, owner's sketches): Modes on the left, Desktops (tiles, "+" next to the
-- title, x on each tile) at the top, Monitors (one box per monitor, as placed) at the bottom.
-- Keys as before: Tab / arrows = next / previous (the "+" is the last entry), Enter = go there (or
-- add), Delete = remove, 1-9 = go to desktop N, Escape = close. Mouse: click a tile = go there,
-- drag a tile onto a monitor = that monitor shows it, x = remove, "+" = add, Modes = Copy /
-- Extension / Eco, click a black (off) monitor in Eco = that one is on instead, "Displays..." at
-- the bottom = resolution and placement.

local W, MODES_W = 760, 150
local TILE_W, TILE_H, PER_ROW = 176, 92, 3
local MON_AREA_H = 120
local popup, backdrop, ghost
local tiles_layout, modes_layout, mon_area, add_button
local grabber
local sel = 1
local cur_screen
local open = false
local pending_show    -- a desktop to show once the monitors changed (Eco: dropped on a black monitor)

local function p() return beautiful.palette end
local function green() return (beautiful.mode == "light") and "#1a7f37" or "#3fb950" end

local function client_icon(c)
   return c.icon or (desktops.icon_for and desktops.icon_for(c)) or beautiful.default_app_icon
end

local function apps_of(t)
   local cls = {}
   -- 0.8.1: not the desktop window (PCManFM --desktop, listed as "Pcmanfm" on every desktop)
   for _, c in ipairs(t and t:clients() or {}) do
      if c.type ~= "desktop" and not c.spin_android then table.insert(cls, c) end   -- 4b: not Android's window
   end
   return cls
end

local function icons_row(t, n, size)
   local icons = wibox.layout.fixed.horizontal()
   icons.spacing = 4
   for k, c in ipairs(apps_of(t)) do
      if k <= n then
         icons:add(wibox.widget { image = client_icon(c), forced_width = size, forced_height = size,
            widget = wibox.widget.imagebox })
      end
   end
   return icons
end

local function dim(text)
   return '<span foreground="' .. p().fg_dim .. '">' .. gears.string.xml_escape(text) .. '</span>'
end

local redraw

-- 0.13.1 stage 4b: Android (spin/android.lua): its tile after the desktops (while it runs), "+" > Android desktop.
-- Entries of the window: 1..n the desktops, n+1 Android (while it runs), then the "+" (keys as before)
local A
local function android_mod()
   if A == nil then
      local ok, m = pcall(require, "spin.android")
      A = ok and m or false
      if A then A.on_change(function() desktops.redraw() end) end
   end
   return A or nil
end
local function android_shown()
   local a = android_mod()
   -- 0.13.2: also while Settings downloads Android ("Downloading Android... 45 %")
   return (a and a.available and (a.state ~= "off" or a.moving or a.downloading)) and true or false
end
local function idx_android() return android_shown() and (#desktops.list() + 1) or nil end
local function idx_add() return #desktops.list() + (android_shown() and 1 or 0) + 1 end
desktops.idx_android, desktops.idx_add = idx_android, idx_add   -- lab tests
local android_confirm = false   -- the Android tile's x was pressed once: "Stop Android?"
local choice_open = false       -- "+" clicked: Linux desktop / Android desktop

-- start Android from the window. 0.13.2 (owner): no surprise downloads: without the Android image on this computer
-- nothing starts and nothing is downloaded; the window shows "Android not present. Go to Settings > Software >
-- Android to download it." with a button that opens that page (the download, with its sizes, is there).
-- (Before 0.13.2 the first start ran in a terminal window with the download; that path is kept below for the
-- lab, desktops.first_start_terminal, but nothing calls it.)
local android_missing = false   -- 0.13.2: "+ Android desktop" was chosen without the image: the message row shows
function desktops.start_android()
   local a = android_mod()
   if not a or not a.available or a.state ~= "off" then return end
   if a.downloading then return end   -- Settings is downloading it right now
   if a.present() then android_missing = false; return a.start() end
   android_missing = true
   desktops.redraw()
end
function desktops.open_android_settings()
   android_missing = false
   desktops.hide()
   awful.spawn({ "gobo-settings", "android" })
end
function desktops.first_start_terminal()
   local a = android_mod()
   if not a or not a.available or a.state ~= "off" then return end
   a.state = "starting"
   local args = "gobo-android start"
   local g = io.open((os.getenv("HOME") or "") .. "/.config/goborefined/android-graphics", "r")
   local gv = g and g:read("*l") or ""
   if g then g:close() end
   if gv == "gpu" or gv == "sw" then args = args .. " " .. gv end
   local t = a.target()
   if t then args = args .. " --window " .. t end
   awful.spawn.easy_async({ "urxvt", "-title", "Android: first start", "-geometry", "100x24", "-e", "sh", "-c",
      args .. '; echo; echo "This window can be closed (Enter)."; read x' }, function()
      a.state = "off"
      a.refresh()
   end)
end

local function activate(i)
   local s = cur_screen
   local add, ai = idx_add(), idx_android()
   desktops.hide()
   if i == add then
      local t = desktops.add(s)
      if t then t:view_only() end
   elseif ai and i == ai then
      local a = android_mod()
      if a.state == "off" and a.downloading then   -- 0.13.2: the download's tile: its page in Settings
         awful.spawn({ "gobo-settings", "android" })
      else
         a.switch()
      end
   else
      desktops.view(i, s)
   end
end

local function remove_at(i)
   local ai = idx_android()
   if ai and i == ai then
      -- asks first: the first x (or Delete) shows "Stop Android?", the second stops it
      if android_confirm then
         android_confirm = false
         android_mod().stop()
      else
         android_confirm = true
      end
      redraw()
      return
   end
   local t = desktops.list()[i]
   if t and desktops.removable(t) and desktops.remove(t) then
      sel = math.min(sel, idx_add())
      redraw()
   end
end

-- drop desktop i on monitor m (also what the lab tests call)
function desktops.drop(i, m)
   local ai = idx_android()
   if ai and i == ai then
      if m then android_mod().drop_on(m) end
      redraw()
      return m ~= nil
   end
   local t = desktops.list()[i]
   if not t or not m then return false end
   if not m.lit then
      -- Eco: a black monitor -> that one is on (the other off), then it shows t
      pending_show = t
      desktops.set_mode("eco", m.name, function()
         gears.timer.start_new(0.5, function() redraw(); return false end)
      end)
      return true
   end
   local s = m.screen
   if not s or not s.valid then return false end
   if desktops.multi() then desktops.show_on(t, s) else t:view_only() end
   redraw()
   return true
end

-- a click on a monitor box: in Eco, a black monitor is turned on instead of the other
function desktops.monitor_clicked(m)
   if m and not m.lit and desktops.mode() == "eco" then
      desktops.set_mode("eco", m.name, function()
         gears.timer.start_new(0.5, function() redraw(); return false end)
      end)
   end
end

-- Drag ---------------------------------------------------------------------------------
local x_pressed = false
local drag   -- { i =, x0 =, y0 =, moving = bool }

local function ghost_widget(i)
   if not ghost then
      ghost = wibox({ width = 120, height = 56, ontop = true, visible = false, type = "dnd",
         bg = beautiful.menu_bg_normal, fg = beautiful.fg_normal,
         border_width = 1, border_color = beautiful.accent or p().accent,
         shape = function(cr, w, h) gears.shape.rounded_rect(cr, w, h, 8) end })
   end
   local ai = idx_android()
   local t = (i ~= ai) and desktops.list()[i] or nil
   ghost:setup {
      {
         { text = (i == ai) and "Android" or ("Desktop " .. i), font = beautiful.font, widget = wibox.widget.textbox },
         icons_row(t, 4, 16),
         spacing = 4, layout = wibox.layout.fixed.vertical,
      },
      margins = 8, widget = wibox.container.margin,
   }
   return ghost
end

-- the monitor box under a point of the screen (absolute coordinates), if any
local function monitor_at(x, y)
   if not popup or not popup.visible then return nil end
   local px, py = x - popup.x, y - popup.y
   for _, e in ipairs(popup:find_widgets(px, py) or {}) do
      if e.widget.spin_monitor then return e.widget.spin_monitor end
   end
end
desktops.monitor_at = monitor_at   -- lab tests

local function end_drag(x, y)
   local d = drag
   drag = nil
   if ghost then ghost.visible = false end
   if not d then return end
   if not d.moving then
      return activate(d.i)   -- a click
   end
   local m = monitor_at(x, y)
   if m then desktops.drop(d.i, m) end
end

local function start_drag(i)
   local c = mouse.coords()
   if not (c.buttons and c.buttons[1]) then return activate(i) end   -- already released: a click
   drag = { i = i, x0 = c.x, y0 = c.y, moving = false }
   mousegrabber.run(function(m)
      if not drag then return false end
      if not m.buttons[1] then
         end_drag(m.x, m.y)
         return false
      end
      if not drag.moving and (math.abs(m.x - drag.x0) > 6 or math.abs(m.y - drag.y0) > 6) then
         drag.moving = true
         ghost_widget(drag.i).visible = true
      end
      if drag.moving and ghost then
         ghost.x, ghost.y = m.x + 12, m.y + 12
      end
      return true
   end, "fleur")
end
desktops.drag_state = function() return drag end   -- lab tests

-- Tiles --------------------------------------------------------------------------------
local function hover(w, i)
   w:connect_signal("mouse::enter", function() if sel ~= i then sel = i; redraw() end end)
end

local function tile_widget(i, t)
   local s = cur_screen
   local cls = apps_of(t)
   local names = {}
   for _, c in ipairs(cls) do table.insert(names, c.class or c.name or "?") end
   local where = (t.selected and t.screen == s) and "current"
      or (t.selected and "other monitor") or nil
   local title = wibox.widget {
      { markup = gears.string.xml_escape("Desktop " .. i) .. ((where == "current") and ("  " .. dim("(current)")) or ""),
        font = beautiful.font, widget = wibox.widget.textbox },
      nil, nil, layout = wibox.layout.align.horizontal,
   }
   local remove
   if #desktops.list() > 1 and desktops.removable(t) then
      remove = wibox.widget {
         { text = "×", font = "Inter 11", align = "center", valign = "center", widget = wibox.widget.textbox },
         forced_width = 22, forced_height = 22, shape = beautiful.button_shape,
         widget = wibox.container.background,
      }
      remove:connect_signal("mouse::enter", function() remove.bg = "#c42b1c"; remove.fg = "#ffffff" end)
      remove:connect_signal("mouse::leave", function() remove.bg = nil; remove.fg = nil end)
      remove:connect_signal("button::press", function(_, _, _, b) if b == 1 then x_pressed = true end end)
      remove:buttons(awful.button({}, 1, nil, function() x_pressed = false; remove_at(i) end))
      title.third = remove
   end
   local body = wibox.widget {
      title,
      { markup = dim(((where == "other monitor") and "on the other monitor: " or "")
           .. (#cls == 0 and "empty" or table.concat(names, ", "))), font = beautiful.font_small,
        ellipsize = "end", forced_height = 16, widget = wibox.widget.textbox },
      icons_row(t, 6, 20),
      spacing = 6, layout = wibox.layout.fixed.vertical,
   }
   local tile = wibox.widget {
      { body, left = 10, right = 6, top = 6, bottom = 6, widget = wibox.container.margin },
      forced_width = TILE_W, forced_height = TILE_H,
      bg = (i == sel) and beautiful.active_bg or p().surface2,
      shape = beautiful.button_shape,
      shape_border_width = (where == "current") and 2 or 1,
      shape_border_color = (where == "current") and (beautiful.accent or p().accent) or p().border,
      widget = wibox.container.background,
   }
   hover(tile, i)
   -- press: a click (go there) or the start of a drag; the x button wins (both see the press)
   tile:connect_signal("button::press", function(_, _, _, b)
      if b ~= 1 then return end
      gears.timer.delayed_call(function()
         if x_pressed then x_pressed = false; return end
         start_drag(i)
      end)
   end)
   tile.spin_desktop = i
   return tile
end

-- the Android tile (0.13.1 stage 4b)
local function android_tile(i)
   local a = android_mod()
   local detail
   if android_confirm then detail = "Stop Android? Press \u{00d7} again (or Delete)"
   elseif a.moving then detail = "moving Android\u{2026} (about 30 s)"
   -- 0.13.2 (owner, android-plan.md 12.17): what happens, so nobody adds the desktop a second time
   elseif a.downloading and a.state == "off" then
      detail = "Downloading Android\u{2026}" .. (a.downloading:match("%%") and (" " .. a.downloading) or (" (" .. a.downloading .. ")"))
   elseif a.state == "starting" or (a.state == "on" and a.booting) then detail = "Launching Android\u{2026}"
   elseif a.state == "stopping" then detail = "stopping\u{2026}"
   elseif a.paused then detail = "paused (" .. (a.place == "screen8" and "screen 8" or ((a.place or ""):gsub("^window ", "monitor "))) .. ")"
   elseif a.place == "screen8" then detail = "on screen 8 (Win+Shift+Tab or Ctrl+Alt+F7 = back)"
   elseif a.place and a.place:match("^window ") then detail = "on monitor " .. a.place:sub(8)
   else detail = "running, not shown: click to show it" end
   desktops.android_detail = detail   -- lab tests
   local remove = wibox.widget {
      { text = "\u{00d7}", font = "Inter 11", align = "center", valign = "center", widget = wibox.widget.textbox },
      forced_width = 22, forced_height = 22, shape = beautiful.button_shape,
      bg = android_confirm and "#c42b1c" or nil, fg = android_confirm and "#ffffff" or nil,
      widget = wibox.container.background,
   }
   remove:connect_signal("mouse::enter", function() remove.bg = "#c42b1c"; remove.fg = "#ffffff" end)
   remove:connect_signal("mouse::leave", function() if not android_confirm then remove.bg = nil; remove.fg = nil end end)
   remove:connect_signal("button::press", function(_, _, _, b) if b == 1 then x_pressed = true end end)
   remove:buttons(awful.button({}, 1, nil, function() x_pressed = false; remove_at(i) end))
   -- 0.13.1 stage 4c (Safe FPS): Pause / Resume Android; Pause / Resume Linux while Android is a window on a monitor
   local function small(label, fn)
      local b = wibox.widget {
         { { markup = label, font = beautiful.font_small, widget = wibox.widget.textbox },
           left = 6, right = 6, top = 1, bottom = 1, widget = wibox.container.margin },
         shape = beautiful.button_shape, shape_border_width = 1, shape_border_color = "#3ddc84",
         widget = wibox.container.background,
      }
      b:connect_signal("mouse::enter", function() b.bg = beautiful.hover_bg end)
      b:connect_signal("mouse::leave", function() b.bg = nil end)
      b:connect_signal("button::press", function(_, _, _, btn) if btn == 1 then x_pressed = true end end)
      b:buttons(awful.button({}, 1, nil, function() x_pressed = false; fn() end))
      return b
   end
   local actions = wibox.layout.fixed.horizontal()
   actions.spacing = 6
   if a.state == "on" and not a.moving then
      actions:add(small(a.paused and "Resume" or "Pause", function() a.toggle_pause(function() redraw() end) end))
      if a.linux_paused or (a.can_pause_linux and a.can_pause_linux()) then
         actions:add(small(a.linux_paused and "Resume Linux" or "Pause Linux", function() a.toggle_linux(); redraw() end))
      end
   end
   desktops.android_actions = actions   -- lab tests
   local body = wibox.widget {
      { { text = "Android", font = beautiful.font, widget = wibox.widget.textbox }, nil, remove,
        layout = wibox.layout.align.horizontal },
      { markup = dim(detail), font = beautiful.font_small, wrap = "word", widget = wibox.widget.textbox },
      actions,
      spacing = 4, layout = wibox.layout.fixed.vertical,
   }
   local tile = wibox.widget {
      { body, left = 10, right = 6, top = 6, bottom = 6, widget = wibox.container.margin },
      forced_width = TILE_W, forced_height = TILE_H,
      bg = (i == sel) and beautiful.active_bg or p().surface2,
      shape = beautiful.button_shape, shape_border_width = 1,
      shape_border_color = "#3ddc84",   -- Android's green
      widget = wibox.container.background,
   }
   hover(tile, i)
   tile:connect_signal("button::press", function(_, _, _, b)
      if b ~= 1 then return end
      gears.timer.delayed_call(function()
         if x_pressed then x_pressed = false; return end
         start_drag(i)
      end)
   end)
   tile.spin_desktop = i
   tile.spin_android = true
   return tile
end

-- "+" clicked: Linux desktop | Android desktop (greyed while Android runs)
local choice_row
local function build_choice()
   local a = android_mod()
   local function btn(label, enabled, fn)
      local b = wibox.widget {
         { markup = enabled and gears.string.xml_escape(label) or dim(label), font = beautiful.font_small,
           widget = wibox.widget.textbox },
         left = 10, right = 10, top = 4, bottom = 4, widget = wibox.container.margin,
      }
      local bg = wibox.container.background(b)
      bg.shape = beautiful.button_shape
      bg.shape_border_width = 1
      bg.shape_border_color = p().border
      if enabled then
         bg:connect_signal("mouse::enter", function() bg.bg = beautiful.hover_bg end)
         bg:connect_signal("mouse::leave", function() bg.bg = nil end)
         bg:buttons(awful.button({}, 1, nil, fn))
      end
      return bg
   end
   choice_row:reset()
   -- 0.13.2: "+ Android desktop" without the Android image: nothing is downloaded, this message instead
   if android_missing and not (a and a.downloading) then
      choice_row:add(wibox.widget { markup = gears.string.xml_escape("Android not present. Go to Settings \u{2192} Software \u{2192} Android to download it."),
         font = beautiful.font_small, valign = "center", widget = wibox.widget.textbox })
      choice_row:add(btn("Open Settings \u{2192} Android", true, function() desktops.open_android_settings() end))
      desktops.android_missing_shown = true   -- lab tests
      return
   end
   desktops.android_missing_shown = false
   if not choice_open then return end
   choice_row:add(btn("+ Linux desktop", true, function() choice_open = false; activate(#desktops.list() + (android_shown() and 1 or 0) + 1) end))
   local running = a and a.state ~= "off"
   local can = a and a.available and not running and not a.downloading
   local label = (not (a and a.available)) and "+ Android desktop (not installed)"
      or (running and "Android desktop (running)")
      or (a.downloading and "+ Android desktop (downloading\u{2026})" or "+ Android desktop")
   choice_row:add(btn(label, can, function()
      choice_open = false
      desktops.start_android()
      redraw()
   end))
end
desktops.choice = function(open_it) choice_open = open_it; redraw() end   -- lab tests

-- Monitors area --------------------------------------------------------------------------
local function monitor_box(m, w, h)
   local t = m.screen and m.screen.selected_tag
   local i = t and desktops.index_of(t)
   local inner
   local a = android_mod()
   if m.lit and a and a.place == "window " .. m.name then
      inner = wibox.widget { markup = '<span foreground="#3ddc84"><b>Android</b></span>', align = "center",
         font = beautiful.font, widget = wibox.widget.textbox }
   elseif m.lit then
      inner = wibox.widget {
         { text = i and tostring(i) or "?", font = "Inter Bold 18", align = "center", widget = wibox.widget.textbox },
         wibox.container.place(icons_row(t, 3, 14)),
         spacing = 2, layout = wibox.layout.fixed.vertical,
      }
   else
      inner = wibox.widget { markup = '<span foreground="#808080">off</span>', align = "center",
         font = beautiful.font_small, widget = wibox.widget.textbox }
   end
   local box = wibox.widget {
      wibox.container.place(inner),
      forced_width = w, forced_height = h,
      bg = m.lit and p().surface2 or "#000000",
      shape = function(cr, ww, hh) gears.shape.rounded_rect(cr, ww, hh, 4) end,
      shape_border_width = 2,
      shape_border_color = (m.screen and m.screen == cur_screen) and (beautiful.accent or p().accent) or p().border,
      widget = wibox.container.background,
   }
   box.spin_monitor = m
   box:buttons(awful.button({}, 1, nil, function() desktops.monitor_clicked(m) end))
   return wibox.widget {
      box,
      { markup = dim(m.name .. (m.primary and "  (main)" or "")), font = beautiful.font_small, align = "center",
        forced_width = w, widget = wibox.widget.textbox },
      spacing = 2, layout = wibox.layout.fixed.vertical,
   }
end

local function build_monitors(mons, mode)
   local row = wibox.layout.fixed.horizontal()
   row.spacing = 10
   -- every box at the same scale: the tallest fits MON_AREA_H - 24
   local maxh = 1
   for _, m in ipairs(mons) do
      local h = m.geo and m.geo.height or m.h or 1080
      if h > maxh then maxh = h end
   end
   local width_left = W - MODES_W - 60
   local sum = 0
   for _, m in ipairs(mons) do sum = sum + (m.geo and m.geo.width or m.w or 1920) end
   local k = math.min((MON_AREA_H - 24) / maxh, (width_left - 30 * #mons) / sum)
   for n, m in ipairs(mons) do
      if n > 1 and mode == "copy" and m.lit then
         row:add(wibox.container.place(wibox.widget { text = "=", font = "Inter 14", widget = wibox.widget.textbox }))
      end
      local gw = m.geo and m.geo.width or m.w or 1920
      local gh = m.geo and m.geo.height or m.h or 1080
      row:add(monitor_box(m, math.max(40, math.floor(gw * k)), math.max(24, math.floor(gh * k))))
   end
   return wibox.container.place(row)
end

-- Modes column ----------------------------------------------------------------------------
local MODE_TEXT = { copy = "Copy", extension = "Extension", eco = "Eco" }
local MODE_TIP = {
   copy = "every monitor shows the same",
   extension = "each monitor its own desktop",
   eco = "one monitor on, the other off",
}

local function build_modes(mons, mode)
   modes_layout:reset()
   modes_layout:add(wibox.widget { text = "Modes", font = beautiful.font_title or beautiful.font,
      widget = wibox.widget.textbox })
   if mode == "none" then
      modes_layout:add(wibox.widget { markup = dim("Unavailable for this setup"), font = beautiful.font_small,
         wrap = "word", forced_width = MODES_W - 20, widget = wibox.widget.textbox })
      return
   end
   for _, id in ipairs({ "copy", "extension", "eco" }) do
      local active = (id == mode)
      local label = active
         and ('<span foreground="' .. green() .. '"><b>' .. MODE_TEXT[id] .. '</b></span>')
         or gears.string.xml_escape(MODE_TEXT[id])
      local b = wibox.widget {
         {
            { markup = label, font = beautiful.font, widget = wibox.widget.textbox },
            { markup = dim(MODE_TIP[id]), font = beautiful.font_small, wrap = "word", widget = wibox.widget.textbox },
            layout = wibox.layout.fixed.vertical,
         },
         left = 8, right = 6, top = 5, bottom = 5, widget = wibox.container.margin,
      }
      local bg = wibox.container.background(b)
      bg.shape = beautiful.button_shape
      bg.forced_width = MODES_W - 16
      bg:connect_signal("mouse::enter", function() bg.bg = beautiful.hover_bg end)
      bg:connect_signal("mouse::leave", function() bg.bg = nil end)
      bg:buttons(awful.button({}, 1, nil, function()
         if active then return end
         -- Eco keeps the monitor this window is on (or the main one)
         local on
         for _, m in ipairs(mons) do
            if m.lit and m.screen == cur_screen then on = m.name end
         end
         if not on then
            for _, m in ipairs(mons) do if m.primary or (not on and m.lit) then on = m.name end end
         end
         desktops.set_mode(id, on, function()
            gears.timer.start_new(0.5, function() redraw(); return false end)
         end)
      end))
      bg.spin_mode = id
      modes_layout:add(bg)
   end
end

redraw = function()
   if not popup then return end
   if not cur_screen or not cur_screen.valid then cur_screen = awful.screen.focused() end
   -- Eco: the desktop dropped on a black monitor, now that it is on
   if pending_show and pending_show.activated then
      local t = pending_show
      pending_show = nil
      local s = desktops.multi() and t.screen or screen.primary
      for sc in screen do s = sc end   -- Eco: one screen is left
      if s then desktops.show_on(t, s) end
   end
   local list = desktops.list()
   local mons = desktops.monitors()
   local mode = desktops.mode(mons)
   desktops.last_mode = mode   -- lab tests
   build_modes(mons, mode)
   tiles_layout:reset()
   for i, t in ipairs(list) do tiles_layout:add(tile_widget(i, t)) end
   local ai = idx_android()
   if ai then tiles_layout:add(android_tile(ai)) else android_confirm = false end
   build_choice()
   -- "+" next to the title; selected (keyboard) as the entry after the last desktop (and Android)
   add_button.bg = (sel == idx_add()) and beautiful.active_bg or nil
   add_button.opacity = (#list >= MAX) and 0.4 or 1
   mon_area:reset()
   mon_area:add(build_monitors(mons, mode))
   local rows = math.ceil((#list + (ai and 1 or 0)) / PER_ROW)
   popup.height = 14 + 34 + (choice_open and 34 or 0) + rows * (TILE_H + 10) + 10 + 30 + MON_AREA_H + 30 + 14
   local g = cur_screen.geometry
   popup.x = g.x + math.floor((g.width - W) / 2)
   popup.y = g.y + math.floor((g.height - popup.height) / 2)
end
desktops.redraw = function() if open then redraw() end end
-- lab tests: the centres (screen coordinates) of the tiles and monitor boxes of the open window
function desktops.lab_places()
   local r = { tiles = {}, monitors = {} }
   if not (popup and popup.visible) then return r end
   for y = 0, popup.height - 1, 6 do
      for x = 0, popup.width - 1, 6 do
         for _, e in ipairs(popup:find_widgets(x, y) or {}) do
            local w = e.widget
            if w.spin_desktop and not r.tiles[w.spin_desktop] then
               r.tiles[w.spin_desktop] = { x = popup.x + e.x + math.floor(e.width / 2), y = popup.y + e.y + math.floor(e.height / 2) }
            elseif w.spin_monitor and not r.monitors[w.spin_monitor.name] then
               r.monitors[w.spin_monitor.name] = { x = popup.x + e.x + math.floor(e.width / 2), y = popup.y + e.y + math.floor(e.height / 2) }
            end
         end
      end
   end
   return r
end

local function line(vertical)
   return wibox.widget { orientation = vertical and "vertical" or "horizontal", thickness = 1,
      color = p().border, forced_width = vertical and 1 or nil, forced_height = vertical and nil or 1,
      widget = wibox.widget.separator }
end

local function build()
   tiles_layout = wibox.layout.grid()
   tiles_layout.forced_num_cols = PER_ROW
   tiles_layout.homogeneous = true
   tiles_layout.spacing = 10
   tiles_layout.expand = false
   modes_layout = wibox.layout.fixed.vertical()
   modes_layout.spacing = 6
   mon_area = wibox.layout.fixed.vertical()
   add_button = wibox.widget {
      { text = "+", font = "Inter 14", align = "center", valign = "center", widget = wibox.widget.textbox },
      forced_width = 28, forced_height = 28, shape = beautiful.button_shape,
      widget = wibox.container.background,
   }
   add_button:connect_signal("mouse::enter", function() add_button.bg = beautiful.hover_bg end)
   add_button:connect_signal("mouse::leave", function() add_button.bg = nil end)
   -- 0.13.1 stage 4b: a click offers Linux desktop / Android desktop (Enter on "+" adds a Linux desktop, as before)
   add_button:buttons(awful.button({}, 1, nil, function()
      if android_mod() and android_mod().available then choice_open = not choice_open; redraw()
      else activate(idx_add()) end
   end))
   choice_row = wibox.layout.fixed.horizontal()
   choice_row.spacing = 8
   awful.tooltip({ objects = { add_button }, text = "Add a desktop" })
   local displays = wibox.widget { markup = '<span foreground="' .. (beautiful.accent or p().accent) .. '">Displays...</span>',
      font = beautiful.font_small, widget = wibox.widget.textbox }
   displays:buttons(awful.button({}, 1, nil, function() desktops.hide(); awful.spawn("lxrandr") end))
   popup = wibox({
      width = W, height = 300, ontop = true, visible = false,
      bg = beautiful.menu_bg_normal, fg = beautiful.fg_normal,
      border_width = 1, border_color = beautiful.menu_border_color,
      shape = function(cr, w, h) gears.shape.rounded_rect(cr, w, h, 10) end,
      type = "popup_menu",
   })
   popup:setup {
      {
         { modes_layout, right = 10, forced_width = MODES_W, widget = wibox.container.margin },
         line(true),
         {
            {
               {
                  { text = "Desktops", font = beautiful.font_title or beautiful.font, widget = wibox.widget.textbox },
                  wibox.container.place(add_button),
                  spacing = 10, layout = wibox.layout.fixed.horizontal,
               },
               { choice_row, top = 8, widget = wibox.container.margin },
               { tiles_layout, top = 10, bottom = 10, widget = wibox.container.margin },
               line(false),
               { { text = "Monitors", font = beautiful.font_title or beautiful.font, widget = wibox.widget.textbox },
                 top = 8, bottom = 6, widget = wibox.container.margin },
               { mon_area, forced_height = MON_AREA_H, widget = wibox.container.constraint },
               {
                  { markup = dim("Drag a desktop onto a monitor. Enter: go there. × or Delete: remove (windows move next door)"),
                    font = beautiful.font_small, widget = wibox.widget.textbox },
                  nil, displays,
                  layout = wibox.layout.align.horizontal,
               },
               layout = wibox.layout.fixed.vertical,
            },
            left = 14, widget = wibox.container.margin,
         },
         layout = wibox.layout.fixed.horizontal,
      },
      margins = 14, widget = wibox.container.margin,
   }
   backdrop = popups.backdrop(function() desktops.hide() end, nil, function() return popup ~= nil and popup.visible end)
end

function desktops.hide()
   if not open then return end
   open = false
   popup.visible = false
   backdrop.visible = false
   if ghost then ghost.visible = false end
   if drag then drag = nil; mousegrabber.stop() end
   if grabber then awful.keygrabber.stop(grabber); grabber = nil end
end

-- the window follows monitor changes while it is open
screen.connect_signal("list", function() if open then gears.timer.delayed_call(redraw) end end)

function desktops.show()
   if not popup then build() end
   if open then
      -- Win+Shift+Tab again while open: next entry
      sel = sel % idx_add() + 1
      redraw()
      return
   end
   popups.close_all("desktops")
   open = true
   android_confirm, choice_open, android_missing = false, false, false
   if android_mod() and android_mod().available then android_mod().refresh() end
   cur_screen = awful.screen.focused()
   local t = cur_screen.selected_tag
   sel = t and desktops.index_of(t) or 1
   redraw()
   backdrop.show_on(cur_screen)
   popup.visible = true
   grabber = awful.keygrabber.run(function(mods, key, event)
      if event ~= "press" then return end
      local n = idx_add()
      local shift = false
      for _, m in ipairs(mods) do if m == "Shift" then shift = true end end
      if key == "Escape" then desktops.hide()
      elseif key == "Return" or key == "KP_Enter" or key == "space" then activate(sel)
      elseif key == "Delete" or key == "BackSpace" then remove_at(sel)
      elseif ((key == "Tab" or key == "ISO_Left_Tab") and shift) or key == "Up" or key == "Left" then
         sel = (sel - 2) % n + 1; redraw()
      elseif key == "Tab" or key == "Down" or key == "Right" then
         sel = sel % n + 1; redraw()
      elseif key:match("^%d$") and tonumber(key) >= 1 and tonumber(key) <= #desktops.list() then
         activate(tonumber(key))
      end
   end)
end

popups.register("desktops", desktops.hide)

return desktops
