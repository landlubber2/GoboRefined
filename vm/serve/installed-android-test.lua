-- Lab check (0.13.1 stage 3): Settings > Installed apps with the Android test kit, run as the desktop user.
--   lua installed-android-test.lua <askpass> rows | uninstall <label> | install <file.apk>
-- Builds the page off screen (as pages-render.lua does) and prints its Android rows ("row <label>|<version>|
-- <origin>|<uninstall sensitive>|<greyed>"); "uninstall" presses that row's trash button (the confirm dialog is
-- answered "Uninstall"), "install" presses "Install .apk..." (the file dialog returns <file.apk>). sudo's
-- password comes from <askpass> (a lab-only script; nothing is typed). Dialog texts are printed, not shown.
package.path = "/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;" .. package.path
package.cpath = "/System/Aliens/LuaRocks/lib/lua/5.3/?.so;" .. package.cpath
local here = "/Programs/GoboSpin/Current/share/gobo-settings"
package.path = here .. "/?.lua;" .. package.path
local lgi = require("lgi")
local Gtk = lgi.require("Gtk", "3.0")
local GLib = lgi.GLib
local C = require("common")
C.window = Gtk.Window {}
C.ASKPASS = arg[1]
local cmd, what = arg[2], arg[3]
local done = false
C.confirm = function(text) print("CONFIRM " .. text:gsub("\n", " / ")) return true end
C.error = function(text) print("ERROR " .. text) done = true end
C.message = function(text) print("MESSAGE " .. text) done = true end
C.choose_file = function() print("CHOOSE " .. tostring(what)) return what end
local P = require("pages.installed")
local page = P.build(C)

local function walk(w, f)
   f(w)
   if Gtk.Container:is_type_of(w) then
      for _, c in ipairs(w:get_children()) do walk(c, f) end
   end
end
-- the Android rows: a row box (class gobo-inst-row) whose origin pill says "Android"
local function rows()
   local out = {}
   walk(page, function(w)
      if Gtk.Box:is_type_of(w) and w:get_style_context():has_class("gobo-inst-row") then
         local kids = w:get_children()
         local left, pill, btn = kids[1], kids[2], kids[#kids]
         if pill and Gtk.Label:is_type_of(pill) and pill.label == "Android" then
            local name = left:get_children()[2].label
            table.insert(out, { name = name, pill = pill, btn = btn, row = w })
         end
      end
   end)
   return out
end
local function note()
   local n = ""
   walk(page, function(w) if Gtk.Label:is_type_of(w) and tostring(w.label):match("^Android is not running") then n = w.label end end)
   return n
end
local function apk_button()
   local b
   -- "Install .apk..." (stage 3), "Install..." with From F-Droid / From an .apk file (0.13.1 stage 4b)
   walk(page, function(w) if Gtk.Button:is_type_of(w) and (tostring(w.label or "") == "Install\u{2026}" or tostring(w.label or ""):match("^Install %.apk")) then b = w end end)
   return b
end
local function wait()
   local loop = GLib.MainLoop()
   local t = 0
   GLib.timeout_add(GLib.PRIORITY_DEFAULT, 200, function()
      t = t + 200
      if done or t > 120000 then
         -- one more turn so reload() (called after the dialog) has run
         GLib.timeout_add(GLib.PRIORITY_DEFAULT, 500, function() loop:quit() return false end)
         return false
      end
      return true
   end)
   loop:run()
end
local function print_rows()
   for _, r in ipairs(rows()) do
      print(string.format("row %s|%s|%s|%s", r.name, r.pill.label, tostring(r.btn.sensitive), r.row.opacity < 1 and "greyed" or "normal"))
   end
   local b = apk_button()
   print("apk-button " .. (b and tostring(b.sensitive) or "none"))
   print("note " .. note())
end

if cmd == "rows" then
   print_rows()
elseif cmd == "uninstall" then
   local hit
   for _, r in ipairs(rows()) do if r.name:match("^" .. what:gsub("%p", "%%%0") .. "  ") or r.name == what then hit = r end end
   if not hit then print("NO ROW " .. what) os.exit(1) end
   -- the page's own handler: confirm -> sudo -A <kit> apps uninstall <package> -> reload
   hit.btn:clicked()
   done = false
   local loop = GLib.MainLoop()
   local t = 0
   GLib.timeout_add(GLib.PRIORITY_DEFAULT, 250, function()
      t = t + 250
      local still = false
      for _, r in ipairs(rows()) do if r.name:match("^" .. what:gsub("%p", "%%%0")) then still = true end end
      if not still or done or t > 120000 then loop:quit() return false end
      return true
   end)
   loop:run()
   print_rows()
elseif cmd == "install" then
   local b = apk_button()
   if not b or not b.sensitive then print("APK BUTTON NOT USABLE") os.exit(1) end
   if P.android_install then P.android_install.apk() else b:clicked() end   -- 4b: the menu's "From an .apk file..."
   wait()
   print_rows()
else
   print("usage: installed-android-test.lua <askpass> rows | uninstall <label> | install <file.apk>")
   os.exit(2)
end
