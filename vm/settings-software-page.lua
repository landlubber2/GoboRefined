-- Lab helper for vm/settings-test.sh (0.13.3): starts Settings (main.lua) as the desktop user on the page
-- Installed apps, without its main loop, and prints:
--   TILES:<category>:<tile>|<tile>|...      every category of the overview, its tiles in order
--   ENTRY:<label>|<active>|<tooltip, newlines as \n>   the Install... menu of Installed apps, in order ("ENTRY:-" = separator)
--   BUTTON:<label>|<sensitive>               the Install... button
--   OPEN:<window title>|<breadcrumb>         after the menu's "Rolling apps..." entry
--   TIP:<category>:<tooltip>  a tile with a hover text;  SPAWN:<argv> / STARTMENU-PAGE:<page built>|<title>  Start menu tile
--   lua settings-software-page.lua            (as the user, with DISPLAY and HOME set)
package.path = "/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;" .. package.path
package.cpath = "/System/Aliens/LuaRocks/lib/lua/5.3/?.so;" .. package.cpath
local DIR = "/Programs/GoboSpin/Current/share/gobo-settings"
local lgi = require("lgi")
local Gtk = lgi.require("Gtk", "3.0")

local function walk(w, f)
   f(w)
   if Gtk.Container:is_type_of(w) then for _, c in ipairs(w:get_children()) do walk(c, f) end end
end
local function one_line(s) return (tostring(s or ""):gsub("\n", "\\n")) end

Gtk.main = function()
   local C = require("common")
   local win = C.window
   -- the overview ("home" of the stack): headings and the tiles after each
   local cat, tiles, out = nil, {}, {}
   local function flush() if cat then table.insert(out, "TILES:" .. cat .. ":" .. table.concat(tiles, "|")) end end
   local stack
   walk(win, function(w) if Gtk.Stack:is_type_of(w) then stack = w end end)
   walk(stack:get_child_by_name("home"), function(w)
      if Gtk.Label:is_type_of(w) and w:get_style_context():has_class("gobo-heading") then
         flush(); cat, tiles = w.label, {}
      elseif Gtk.FlowBoxChild:is_type_of(w) and cat then
         walk(w, function(l)
            if Gtk.Label:is_type_of(l) then table.insert(tiles, l.label) end
            if Gtk.Button:is_type_of(l) and l.tooltip_text then table.insert(out, "TIP:" .. cat .. ":" .. one_line(l.tooltip_text)) end
         end)
      end
   end)
   flush()
   for _, l in ipairs(out) do print(l) end
   -- 0.13.3: the Start menu tile opens the editor itself, no page (C.spawn caught here)
   local spawn = C.spawn
   C.spawn = function(argv) print("SPAWN:" .. table.concat(argv, " ")) end
   C.open_page("startmenu")
   print("STARTMENU-PAGE:" .. tostring(stack:get_child_by_name("startmenu") ~= nil) .. "|" .. tostring(win.title))
   C.spawn = spawn
   local P = require("pages.installed")
   walk(stack:get_child_by_name("installed"), function(w)
      if Gtk.Button:is_type_of(w) and w.label == "Install\u{2026}" then print("BUTTON:" .. w.label .. "|" .. tostring(w.sensitive)) end
   end)
   local rolling
   for _, e in ipairs(P.install_entries()) do
      if not e then print("ENTRY:-")
      else
         print("ENTRY:" .. e[1] .. "|" .. tostring(e[3]) .. "|" .. one_line(e[2]))
         if e[1]:match("^Rolling apps") then rolling = e[4] end
      end
   end
   if rolling then rolling() end
   local crumb = ""
   walk(win, function(w) if Gtk.Label:is_type_of(w) and tostring(w.label):match("  \u{203a}  ") then crumb = w.label end end)
   print("OPEN:" .. tostring(win.title) .. "|" .. crumb)
   win:destroy()
end
Gtk.main_quit = function() end
arg = { [0] = DIR .. "/main.lua", "installed" }
dofile(DIR .. "/main.lua")
