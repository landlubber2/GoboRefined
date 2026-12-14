-- Lab check (0.9.5; 0.9.6: + hotkeys): build every Settings page off screen as the desktop user; prints ok/FAIL per page.
package.path = "/System/Aliens/LuaRocks/share/lua/5.3/?.lua;/System/Aliens/LuaRocks/share/lua/5.3/?/init.lua;" .. package.path
package.cpath = "/System/Aliens/LuaRocks/lib/lua/5.3/?.so;" .. package.cpath
local here = "/Programs/GoboSpin/Current/share/gobo-settings"
package.path = here .. "/?.lua;" .. package.path
local lgi = require("lgi")
local Gtk = lgi.require("Gtk", "3.0")
local C = require("common")
C.window = Gtk.Window {}
for _, id in ipairs({ "network", "bluetooth", "hotspot", "remote", "appearance", "hotkeys", "trash", "displays", "sound",
                      "devices", "updates", "rolling", "installed", "apps", "android", "accounts", "about", "manual", "config" }) do   -- 0.13.1: + android
   local ok, page = pcall(require, "pages." .. id)
   local ok2, w = false, page
   if ok then ok2, w = pcall(page.build, C) end
   print(string.format("%-11s %s", id, (ok and ok2 and w) and "ok" or ("FAIL " .. tostring(w))))
end
-- Verify SVG pixbuf loader & Papirus icon theme resolve and decode real .svg icons (guards against P5b LoaderDir regression)
local GdkPixbuf = lgi.require("GdkPixbuf", "2.0")
local theme = Gtk.IconTheme.get_default()
for _, name in ipairs({ "folder", "system-file-manager", "utilities-terminal", "applications-internet" }) do
   local info = theme:lookup_icon(name, 48, 0)
   local fname = info and info:get_filename() or nil
   local okp, pb = pcall(function() return fname and GdkPixbuf.Pixbuf.new_from_file_at_scale(fname, 48, 48, true) or nil end)
   local good = okp and fname and fname:match("%.svg$") and pb and pb:get_width() > 0
   print(string.format("svg-%-21s %s", name, good and "ok" or ("FAIL " .. tostring(fname) .. " " .. tostring(pb))))
end
