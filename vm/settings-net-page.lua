-- Lab helper for vm/settings-test.sh (0.13.2): builds Settings > Network as the desktop user and
-- prints its layout in order, one widget per line:
--   H:<heading>   L:<label>   B:<button>|<tooltip>|<sensitive>   E:<expander>|<expanded>
-- Lines inside an expander start with ">". With "click ID" it then clicks that network's trust
-- button (Mark as trusted / Use as untrusted), waits for the helper and prints the layout again.
--   lua settings-net-page.lua ASKPASS [click ID]      (as the user, with DISPLAY and HOME set)
package.path = "/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;" .. package.path
package.cpath = "/System/Aliens/LuaRocks/lib/lua/5.3/?.so;" .. package.cpath
local DIR = "/Programs/GoboSpin/Current/share/gobo-settings"
package.path = DIR .. "/?.lua;" .. package.path
local lgi = require("lgi")
local Gtk = lgi.require("Gtk", "3.0")
local GLib = lgi.GLib
local C = require("common")
C.ASKPASS = arg[1]
C.error = function(t) print("ERROR:" .. tostring(t)) end
local P = dofile(DIR .. "/pages/network.lua")
local page = P.build(C)

local function walk(w, depth)
   local pre = string.rep(">", depth)
   if Gtk.Expander:is_type_of(w) then
      print(pre .. "E:" .. tostring(w.label) .. "|" .. tostring(w.expanded))
      local c = w:get_child()
      if c then walk(c, depth + 1) end
      return
   elseif Gtk.Button:is_type_of(w) then
      print(pre .. "B:" .. tostring(w.label) .. "|" .. tostring(w.tooltip_text or "") .. "|" .. tostring(w.sensitive))
      return
   elseif Gtk.Label:is_type_of(w) then
      local heading = w:get_style_context():has_class("gobo-heading")
      print(pre .. (heading and "H:" or "L:") .. tostring(w.label))
      return
   end
   if Gtk.Container:is_type_of(w) then
      for _, c in ipairs(w:get_children()) do walk(c, depth) end
   end
end

walk(page, 0)
if arg[2] == "click" then
   local b = P.trust_buttons[arg[3]]
   if not b then print("NO_BUTTON:" .. arg[3]) os.exit(1) end
   print("CLICK:" .. b.label)
   b:clicked()
   local loop = GLib.MainLoop()
   GLib.timeout_add(GLib.PRIORITY_DEFAULT, 8000, function() loop:quit() return false end)
   loop:run()
   print("== after")
   walk(page, 0)
end
