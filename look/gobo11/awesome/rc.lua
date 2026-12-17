--
-- Standard awesome library
local gears = require("gears")
local awful = require("awful")
awful.rules = require("awful.rules")
require("awful.autofocus")
-- Widget and layout library
local wibox = require("wibox")
-- Notification library
local naughty = require("naughty")
local menubar = require("menubar")
local GLib = require("lgi").GLib

local gobonet = require("spin.gobonet_menu")   -- 0.8.1: patched copy of GoboNet's menu
local docking = require("gobo.awesome.docking")
-- The spin's own modules (in ~/.config/awesome/spin/)
local popups = require("spin.popups")   -- first: it filters every keyboard grab (Win+Escape)
spin_popups = popups                     -- (the lab's input test checks for it)
local status = require("spin.status")
local alttab = require("spin.alttab")
local launcher = require("spin.launcher")
local power = require("spin.power")
local usb = require("spin.usb")
local network = require("spin.network")
local wifi_switch = require("spin.wifi_switch")
local desktops = require("spin.desktops")
-- 0.13.1 stage 4b: Android (its monitor follows RandR changes; the Desktops window's Android tile)
pcall(require, "spin.android")
local screenshot = require("spin.screenshot")
local cliphist = require("spin.cliphist")
local desktop_icons = require("spin.desktop_icons")   -- 0.6: ~/Desktop icons (PCManFM), Trash clean-up
local bluetooth = require("spin.bluetooth")   -- 0.8.4: our menu (upstream widget paired without an agent)
local newitem = require("spin.newitem")   -- 0.9.5: New folder / text / Word document on the desktop
-- 0.9.6: pinned and frequently used apps next to the start menu (loaded before the first menu
-- scan: it notes the desktop file of every menu entry); right-click menus on top of popups
local startpanel = require("spin.startpanel")
local ctxmenu = require("spin.ctxmenu")
-- 0.9.6: user hotkeys (Settings > Hotkeys): the list of actions, defaults and the user's file
local hotkeys = require("spin.hotkeys_list")
-- 0.9.1: Simple accounts (group "simple"): only the chosen programs, no terminal or desktop tools
local simple = require("spin.simple")
spin_simple = simple   -- lab tests
local window_menu = require("gobo.awesome.window_menu")
local menu_gen = require("menubar.menu_gen")
local appmenu = require("spin.appmenu")   -- 0.10.6: the program list the XDG way (user copies win)
appmenu.install()
local icon_theme = require("menubar.icon_theme")
local hotkeys_popup = require("awful.hotkeys_popup.widget")

-- C API
local screen = screen
local mouse = mouse
local client = client
local awesome = awesome
local root = root

local terminal = "urxvt"
local editor = os.getenv("EDITOR") or "nano"
local editor_cmd = terminal .. " -e " .. editor
local browser = "firefox"

-- Programs added by the spin (stage 3). The sound control falls back to ncpamixer in a
-- terminal on a system without PaVuControl.
local function have(cmd)
   local ok = os.execute("command -v " .. cmd .. " > /dev/null 2>&1")
   return ok == true or ok == 0
end
local file_manager = "pcmanfm"
local mixer = have("pavucontrol") and "pavucontrol"
   or (terminal .. " -title ncpamixer -geometry 90x18 -e ncpamixer")
local displays_tool = "lxrandr"

local titlebars_enabled = true
local sloppy_focus = false

-- Theme handling library
local beautiful = require("beautiful")
beautiful.init(gears.filesystem.get_configuration_dir() .. "themes/gobo11/theme.lua")

local light_widget = status.brightness()
local sound_widget = status.volume(mixer)

awful.titlebar.enable_tooltip = false
hotkeys_popup.group_margin = 20

-- Variable definitions
-- Themes define colors, icons, font and wallpapers.

local ALT = "Mod1"

-- Default modkey.
-- Usually, Mod4 is the key with a logo between Control and Alt.
-- If you do not like this or do not have such a key,
-- I suggest you to remap Mod4 to another key using xmodmap or other tools.
-- However, you can use another modifier like Mod1, but it may interact with others.
local modkey = "Mod4"

-- Check if awesome encountered an error during startup and fell back to
-- another config (This code will only ever execute for the fallback config)
if awesome.startup_errors then
   naughty.notify({ preset = naughty.config.presets.critical,
                    title = "Oops, there were errors during startup!",
                    text = awesome.startup_errors })
end


-- Handle runtime errors after startup
do
   local in_error = false
   awesome.connect_signal("debug::error", function(err)
      -- Make sure we don't go into an endless error loop
      if in_error then return end
      in_error = true
      naughty.notify({ preset = naughty.config.presets.critical,
                       title = "Oops, an error happened!",
                       text = err })
      in_error = false
   end)
end

-- Table of layouts to cover with awful.layout.inc, order matters.
local layouts = {
   awful.layout.suit.floating,
   awful.layout.suit.tile,
   awful.layout.suit.tile.left,
   awful.layout.suit.tile.bottom,
   awful.layout.suit.tile.top,
   awful.layout.suit.fair,
   awful.layout.suit.fair.horizontal,
   awful.layout.suit.spiral,
   awful.layout.suit.spiral.dwindle,
   awful.layout.suit.max,
   awful.layout.suit.max.fullscreen,
   awful.layout.suit.magnifier
}

-- Wallpaper (drawn by the theme at each screen's size)
-- 0.8.2: a picture chosen in Settings > Appearance (a copy at ~/.config/goborefined/wallpaper,
-- outside ~/.config/awesome, which apply.sh rewrites after every system update), scaled to
-- cover the screen; else the theme's drawn wallpaper.
local user_wallpaper = (os.getenv("HOME") or "") .. "/.config/goborefined/wallpaper"
local function set_wallpaper(s)
   if gears.filesystem.file_readable(user_wallpaper) then
      local surf = gears.surface.load_uncached_silently(user_wallpaper, false)
      if surf then
         gears.wallpaper.maximized(surf, s, false)
         return
      end
   end
   gears.wallpaper.maximized(beautiful.wallpaper(s), s, true)
end
awful.screen.connect_for_each_screen(set_wallpaper)
screen.connect_signal("property::geometry", set_wallpaper)


-- Tags = virtual desktops (0.6): one per screen to start with (also screens plugged in
-- later), more from the Win+Shift+Tab list; the count survives an Awesome restart.
awful.screen.connect_for_each_screen(function(s)
   desktops.setup_screen(s, layouts[1])
end)

-- Hotkeys help: closes on any key, and (0.6) on a click anywhere, like the other popups.
local function hotkeys_visible()
   local w = hotkeys_popup.default_widget
   local list = {}
   for _, per_screen in pairs(w and w._cached_wiboxes or {}) do
      for _, hw in pairs(per_screen) do
         if hw.wibox.visible then table.insert(list, hw) end
      end
   end
   return list
end
local hotkeys_backdrop
local function hide_help()
   for _, hw in ipairs(hotkeys_visible()) do hw:hide() end
   if hotkeys_backdrop then hotkeys_backdrop.visible = false end
end
popups.register("hotkeys", hide_help)
local function show_help()
   popups.close_all("hotkeys")
   hotkeys_backdrop = hotkeys_backdrop or popups.backdrop(hide_help, nil, function() return #hotkeys_visible() > 0 end)
   hotkeys_backdrop.show_on(awful.screen.focused())
   hotkeys_popup.show_help()
   for _, hw in ipairs(hotkeys_visible()) do
      if not hw.spin_wrapped then   -- a key or a click on the popup hides it: drop the backdrop too
         hw.spin_wrapped = true
         local hide = hw.hide
         hw.hide = function(self)
            hide(self)
            if hotkeys_backdrop then hotkeys_backdrop.visible = false end
         end
      end
   end
end

local function layout_fn(mode) return function() awful.layout.set(mode) end end

local function regenerate_wallpaper()
   for s in screen do
      set_wallpaper(s)
   end
end

-- Menus
-- 0.9.5: the old "Desktop" submenu of the start menu is gone. Its window layouts ("Window
-- control mode") are in the desktop's right-click menu as "Window layout", with Displays... and
-- Detect displays; the rest is reachable by keys (Win+S hotkeys, Win+Ctrl+R restart the desktop,
-- Win+Shift+Q quit, Win+Space next layout) and in Settings (Manual, Config).
local layout_items = {
   { "Floating windows", layout_fn(awful.layout.suit.floating), beautiful.layout_floating },
   { "Tiled", layout_fn(awful.layout.suit.tile), beautiful.layout_tile },
   { "Tiled left", layout_fn(awful.layout.suit.tile.left), beautiful.layout_tileleft },
   { "Tiled bottom", layout_fn(awful.layout.suit.tile.bottom), beautiful.layout_tilebottom },
   { "Tiled top", layout_fn(awful.layout.suit.tile.top), beautiful.layout_tiletop },
   { "Fair vertical", layout_fn(awful.layout.suit.fair), beautiful.layout_fairv },
   { "Fair horizontal", layout_fn(awful.layout.suit.fair.horizontal), beautiful.layout_fairh },
   { "Spiral", layout_fn(awful.layout.suit.spiral), beautiful.layout_spiral },
   { "Dwindle", layout_fn(awful.layout.suit.spiral.dwindle), beautiful.layout_dwindle },
   { "All windows maximized", layout_fn(awful.layout.suit.max), beautiful.layout_max },
   { "Full screen", layout_fn(awful.layout.suit.max.fullscreen), beautiful.layout_fullscreen },
   { "Magnifier", layout_fn(awful.layout.suit.magnifier), beautiful.layout_magnifier },
}

-- Menus: rounded corners, and rows with padded, evenly sized icons
-- (the stock rows stretch each icon to the full row height).
do
   local new_menu = awful.menu.new
   awful.menu.new = function(...)
      local m = new_menu(...)
      if m and m.wibox and beautiful.menu_shape then
         m.wibox.shape = beautiful.menu_shape
      end
      -- one popup at a time; a click outside closes the menu (it holds the keyboard)
      return m and popups.manage_menu(m)
   end

   local ICON, PAD = 20, 12
   awful.menu.entry = function(parent, args)
      args = args or {}
      args.text = args[1] or args.text or ""
      args.cmd = args[2] or args.cmd
      args.icon = args[3] or args.icon

      local label = wibox.widget.textbox()
      label:set_font(parent.theme.font)
      label:set_text(args.text)

      local iconbox
      if args.icon then
         iconbox = wibox.widget.imagebox()
         iconbox.forced_width, iconbox.forced_height = ICON, ICON
         if not iconbox:set_image(gears.surface.load_silently(args.icon)) then iconbox = nil end
      end

      local left = wibox.layout.fixed.horizontal()
      local slot = wibox.container.place(iconbox)   -- an empty slot keeps labels aligned
      slot.forced_width = ICON
      left:add(wibox.container.margin(slot, PAD, PAD, 0, 0))
      left:add(label)

      local submenu
      if type(args.cmd) == "table" then
         submenu = wibox.widget.imagebox()
         submenu.forced_width, submenu.forced_height = 14, 14
         submenu:set_image(parent.theme.submenu_icon)
      end

      local layout = wibox.layout.align.horizontal()
      layout:set_left(left)
      if submenu then
         layout:set_right(wibox.container.margin(wibox.container.place(submenu), 0, PAD, 0, 0))
      end

      return {
         label = label, sep = submenu, icon = iconbox, widget = layout,
         cmd = args.cmd, theme = args.theme, akey = "",
      }
   end

   -- 0.9.6: a right click on an app entry (one that carries `app`, see the start menu below)
   -- opens "Pin to start" / "Unpin from start" on top of the menu; awful.menu's own right click
   -- closes the whole menu. Other entries keep the stock buttons.
   local menu_add = awful.menu.add
   awful.menu.add = function(self, args, index)
      local r = menu_add(self, args, index)
      local item = args and args.app and self.items[index or #self.items]
      if item and item._background then
         item._background:buttons(gears.table.join(
            awful.button({}, 3, function() startpanel.app_context(args.app) end),
            awful.button({}, 1, function()
               ctxmenu.hide()
               local num = gears.table.hasitem(self.items, item)
               self:item_enter(num, { mouse = true })
               self:exec(num, { exec = true, mouse = true })
            end)))
      end
      return r
   end
end
startpanel.allow_files = not simple.is_simple   -- 0.9.6: Simple accounts pin programs only
startpanel.file_manager = file_manager

-- icons by name at menu size (menubar.utils.lookup_icon finds only application-sized icons)
local function menu_icon(name)
   return icon_theme():find_icon_path(name, 24) or menubar.utils.lookup_icon(name)
end

-- 0.10.6: no "Search applications..." here any more (the panel has a search box; the key and the
-- desktop menu still open the search popup); "<- Frequently used apps" is the first entry, so
-- "Power..." is the last.
local mymainmenu = awful.menu({
   items = awful.util.table.join({
      -- 0.9.6: the panel switch (the menu stays open; the label says what a click does next)
      { startpanel.toggle_label(), function(item, m)
         startpanel.set_enabled(not startpanel.enabled())
         if item and item.label then item.label:set_text(startpanel.toggle_label()) end
         return true   -- keep the menu open: awful.menu re-shows it, which shows or hides the panel
      end, menu_icon("view-list") or menu_icon("go-previous") },
   }, (not simple.is_simple) and {   -- 0.9.1: no terminal for Simple accounts
      { "Terminal", terminal, menubar.utils.lookup_icon("utilities-terminal") or beautiful.default_app_icon },
   } or {}, gears.filesystem.file_readable("/System/Index/bin/gobo-settings")   -- 0.8.2: Settings app (gear)
      and { { "Settings", "gobo-settings", menubar.utils.lookup_icon("preferences-system") or beautiful.default_app_icon } } or {}),
   theme = { width = beautiful.menu_width, height = beautiful.menu_height },
})
local fixed_items = #mymainmenu.items

-- 0.10.6: keys typed while the start menu or one of its category menus has the keyboard go to
-- the panel's search box first (only while the panel is shown; spin/startpanel.lua)
local function search_first(m)
   local grab = m._keygrabber
   m._keygrabber = function(mods, key, event)
      if startpanel.search_key(mods, key, event) then return end
      return grab(mods, key, event)
   end
end
search_first(mymainmenu)

local function fill_start_menu(entries)
   -- 0.10.6: built again by spin_menu_reload(): drop the categories and "Power..." first
   while #mymainmenu.items > fixed_items do mymainmenu:delete(#mymainmenu.items) end
   local cat_keys = {}
   local cat_submenus = {}

   for k, _ in pairs(menu_gen.all_categories) do
      table.insert(cat_keys, k)
      cat_submenus[k] = {}
   end

   local allowed = {}
   for _, entry in ipairs(entries) do
      if entry.name ~= nil and entry.cmdline ~= nil and simple.allows(entry) then
         table.insert(allowed, entry)
         -- entries whose icon is not found keep their place, with the generic icon
         -- 0.9.6: started through startpanel.launch (counted for "frequently used"); `app` lets
         -- a right click pin it. 0.10.6: an entry can be in more than one category (spin/appmenu.lua)
         local app = { id = entry.id or startpanel.id_for(entry.name, entry.cmdline), name = entry.name,
                       cmdline = entry.cmdline, icon = entry.icon, wmclass = entry.wmclass }
         for _, cat in ipairs(entry.categories or { entry.category }) do
            if cat_submenus[cat] then
               table.insert(cat_submenus[cat], { entry.name, function() startpanel.launch(app) end,
                  entry.icon or beautiful.default_app_icon, app = app })
            end
         end
      end
   end
   startpanel.set_apps(allowed)
   if spin_taskbar_pins_refresh then spin_taskbar_pins_refresh() end   -- 0.10.7: pinned app icons
   table.sort(cat_keys)
   for _, k in ipairs(cat_keys) do
      if #cat_submenus[k] > 0 then
         local cat = menu_gen.all_categories[k]
         mymainmenu:add({ cat.name, cat_submenus[k], icon_theme():find_icon_path(cat.icon_name) })
         -- the category menu made now (awful.menu would make it on first use) so typing reaches
         -- the search box there too
         local n = #mymainmenu.items
         mymainmenu.child[n] = awful.menu.new(cat_submenus[k], mymainmenu)
         search_first(mymainmenu.child[n])
      end
   end
   mymainmenu:add({ "Power...", function() power.show() end, beautiful.power_icon })
end
menu_gen.generate(fill_start_menu)

-- 0.10.6: read the program list again and rebuild the start menu, the search and the panel
-- (start menu editor and AppImage install call it through awesome-client)
function spin_menu_reload()
   mymainmenu:hide()
   appmenu.scan(true)
   menu_gen.generate(fill_start_menu)
   launcher.reload()
   return #mymainmenu.items
end

-- 0.9.6: the panel opens and closes with the start menu
do
   local show, hide = mymainmenu.show, mymainmenu.hide
   mymainmenu.show = function(self, args)
      show(self, args)
      startpanel.show_for(self)
   end
   mymainmenu.hide = function(self)
      startpanel.hide()
      hide(self)
   end
end

-- 0.9.5: the desktop's own right-click menu (bare desktop and PCManFM's desktop window); the
-- start button keeps mymainmenu. New items go to ~/Desktop (spin/newitem.lua).
local have_settings = gears.filesystem.file_readable("/System/Index/bin/gobo-settings")
local desktop_menu = awful.menu({
   items = awful.util.table.join({
      { "Search applications...", function() launcher.show() end, beautiful.search_icon },
   }, (not simple.is_simple) and {   -- no terminal for Simple accounts
      { "Terminal", terminal, menubar.utils.lookup_icon("utilities-terminal") or beautiful.default_app_icon },
   } or {}, {
      { "New", {
         { "Folder", function() newitem.create("folder") end, menu_icon("folder-new") or menu_icon("folder") },
         { "Text document", function() newitem.create("text") end, menu_icon("text-x-generic") },
         { "Word document", function() newitem.create("docx") end, menu_icon("x-office-document") },
      }, menu_icon("document-new") },
      { "Window layout", layout_items, beautiful.layout_tile },
      { (beautiful.mode == "light") and "Dark mode" or "Light mode", function() power.toggle_mode() end, beautiful.mode_icon },
   }, have_settings and {
      { "Personalization...", function() awful.spawn({ "gobo-settings", "appearance" }, false) end,
        menu_icon("preferences-desktop-wallpaper") or menu_icon("preferences-system") },
   } or {}, {
      { "Displays...", displays_tool, menu_icon("preferences-desktop-display") or beautiful.desktop_icon },
      { "Detect displays", function() awful.spawn.with_shell("sh ~/.config/awesome/displays.sh --auto") end,
        menu_icon("video-display") or beautiful.desktop_icon },
   }),
   theme = { width = beautiful.menu_width, height = beautiful.menu_height },
})


-- Menubar configuration
menubar.utils.terminal = terminal -- Set the terminal for applications that require it

-- Taskbar: launcher, pinned apps and running windows centred at the bottom;
-- status icons and the clock on the right.

-- A widget on a rounded background that lights up under the mouse.
local function hoverable(widget, margin)
   local bg = wibox.container.background(wibox.container.margin(widget, margin, margin, margin, margin))
   bg.shape = beautiful.button_shape
   bg:connect_signal("mouse::enter", function() bg.bg = beautiful.hover_bg end)
   bg:connect_signal("mouse::leave", function() bg.bg = nil end)
   return bg
end

local function find_icon(...)
   for _, name in ipairs({ ... }) do
      local path = menubar.utils.lookup_icon(name)
      if path then return path end
   end
   return beautiful.default_app_icon
end

local function pinned(icon, command, tip, on_right)
   local w = hoverable(wibox.widget.imagebox(icon), 8)
   w:buttons(awful.util.table.join(
      awful.button({}, 1, function() if type(command) == "function" then command() else awful.spawn(command) end end),
      awful.button({}, 3, function() if on_right then on_right() end end)))
   awful.tooltip({ objects = { w }, text = tip })
   return w
end

local start_button = hoverable(wibox.widget.imagebox(beautiful.start_icon), 4)
-- 0.9.1: a Simple account's search finds only its programs and runs no typed commands
launcher.setup({ on_power = power.show, allows = simple.allows, no_commands = simple.is_simple,
                 -- 0.9.6: counted for "frequently used"; right click pins
                 on_launch = startpanel.launch, on_context = startpanel.app_context, on_hide = ctxmenu.hide })
spin_launcher = launcher   -- lab tests
popups.register("alttab", function() alttab.cancel() end)
startpanel.find = launcher.find   -- 0.10.6: the panel's search box matches like the search popup
start_button:buttons(awful.util.table.join(
   awful.button({}, 1, function() mymainmenu:toggle() end),   -- left click: the category menu
   -- right click: 0.10.6 the start menu editor (Simple accounts: the category menu, they have no editor)
   awful.button({}, 3, function()
      if simple.is_simple then mymainmenu:toggle()
      else mymainmenu:hide(); awful.spawn({ "gobo-menu-editor" }, false) end
   end)
))

local mytextclock = wibox.widget.textclock("%H:%M\n%d.%m.%Y", 5)
mytextclock.align = "right"
mytextclock.font = beautiful.font_small

local function status_icon(widget)
   return wibox.container.margin(widget, 4, 4, 14, 14)
end

-- 0.8.2: "show desktop" strip at the far right of the taskbar (as on Windows 11): a click
-- minimizes every window of the screen's current desktop; the next click brings exactly those
-- back. If a window is showing again (opened or restored since), a click hides again.
local desktop_shown = {}   -- screen -> { tag = t, clients = {...}, focus = c }
local function toggle_show_desktop(s)
   local visible = {}
   for _, c in ipairs(s.clients) do   -- the clients visible on this screen now
      if not c.minimized and c.type ~= "desktop" and c.type ~= "dock" then table.insert(visible, c) end
   end
   local saved = desktop_shown[s]
   if #visible == 0 and saved and saved.tag == s.selected_tag then
      for _, c in ipairs(saved.clients) do
         if c.valid then c.minimized = false end
      end
      if saved.focus and saved.focus.valid then client.focus = saved.focus; saved.focus:raise() end
      desktop_shown[s] = nil
   elseif #visible > 0 then
      desktop_shown[s] = { tag = s.selected_tag, clients = visible, focus = client.focus }
      for _, c in ipairs(visible) do c.minimized = true end
   end
end
spin_show_desktop = toggle_show_desktop   -- lab tests

local function show_desktop_strip(s)
   local line = wibox.widget {
      orientation = "vertical", thickness = 1, span_ratio = 0.5,
      color = beautiful.fg_normal .. "40", forced_width = 1,
      widget = wibox.widget.separator,
   }
   local strip = wibox.widget {
      { line, nil, nil, layout = wibox.layout.align.horizontal },
      forced_width = 6,
      widget = wibox.container.background,
   }
   strip:connect_signal("mouse::enter", function() strip.bg = beautiful.hover_bg end)
   strip:connect_signal("mouse::leave", function() strip.bg = nil end)
   strip:buttons(awful.button({}, 1, function() toggle_show_desktop(s) end))
   awful.tooltip({ objects = { strip }, text = "Show desktop" })
   if s == screen.primary then spin_debug.showdesk = strip end   -- lab tests (T.pos)
   return strip
end

local mywibox = {}
-- Taskbar widgets by name, for the lab's input tests (vm/input-test.lua finds them on screen).
spin_debug = { start = start_button, bars = mywibox, launcher_power_xy = launcher.power_xy,
               desktopmenu = desktop_menu, newitem = newitem }

-- 0.9.5: taskbar alignment (Settings > Appearance): "center" (default: start button, pinned and
-- running apps in the middle) or "left" (at the left edge, like Windows 10). Per user in
-- ~/.config/goborefined/taskbar-align (not touched by apply.sh, so it survives updates; a missing
-- or unknown value means centre). The Settings page calls spin_taskbar_align() to apply it at once.
local align_file = (os.getenv("HOME") or "") .. "/.config/goborefined/taskbar-align"
local function read_align()
   local f = io.open(align_file, "r")
   local v = f and f:read("*l") or ""
   if f then f:close() end
   return (v == "left") and "left" or "center"
end
local bar_parts = {}   -- screen -> { tags = ..., center = ..., right = ... }
local function arrange_bar(s)
   local parts = bar_parts[s]
   if not parts or not mywibox[s] then return end
   local layout = wibox.layout.align.horizontal()
   layout.expand = "none"
   if read_align() == "left" then
      -- start button at the left edge, running apps after it; desktop numbers move to the right side
      local left = wibox.layout.fixed.horizontal()
      left:add(wibox.container.margin(parts.center, 6, 0, 4, 4))
      local right = wibox.layout.fixed.horizontal()
      right:add(parts.tags)
      right:add(parts.right)
      layout:set_left(left)
      layout:set_right(right)
   else
      layout:set_left(parts.tags)
      layout:set_middle(wibox.container.margin(parts.center, 0, 0, 4, 4))
      layout:set_right(parts.right)
   end
   mywibox[s]:set_widget(layout)
end
function spin_taskbar_align()
   for s in screen do arrange_bar(s) end
   return read_align()
end
-- 0.10.7: pinned buttons on the taskbar (Terminal, Files, Firefox by default; right click on a
-- window's button pins its app, right click on a pinned button unpins it)
taskbar_pins_box = {}
local taskbar_builtins = {
   terminal = { names = { "utilities-terminal", "terminal" }, command = terminal, tip = "Terminal" },
   files = { names = { "system-file-manager", "folder" }, command = file_manager, tip = "Files" },
   browser = { names = { "firefox" }, command = browser, tip = "Firefox" },
}
startpanel.taskbar_default = simple.is_simple
   and { { kind = "builtin", target = "files" }, { kind = "builtin", target = "browser" } }
   or { { kind = "builtin", target = "terminal" }, { kind = "builtin", target = "files" }, { kind = "builtin", target = "browser" } }
local taskbar_menu
local function taskbar_pin_menu(kind, target, app)
   if taskbar_menu and taskbar_menu.wibox.visible then taskbar_menu:hide() end
   local items = { { "Unpin from taskbar", function() startpanel.taskbar_unpin(kind, target) end } }
   local boost = {}
   startpanel.add_boost(boost, app)
   for _, it in ipairs(boost) do table.insert(items, { it[1], it[2] }) end
   taskbar_menu = awful.menu({ theme = { width = 240, height = 30 }, items = items })
   taskbar_menu:show()
end
function spin_taskbar_pins_refresh()
   for s, box in pairs(taskbar_pins_box) do
      if s.valid then
         box:reset()
         for _, p in ipairs(startpanel.taskbar_pins()) do
            if p.kind == "builtin" then
               local b = taskbar_builtins[p.target]
               if b and not (p.target == "terminal" and simple.is_simple) then
                  box:add(pinned(find_icon((table.unpack or unpack)(b.names)), b.command, b.tip,
                     function() taskbar_pin_menu("builtin", p.target, { cmdline = b.command }) end))
               end
            else
               local a = startpanel.app(p.target)   -- not shown while its app is not in the menu
               if a then
                  box:add(pinned(a.icon or beautiful.default_app_icon, function() startpanel.launch(a) end, a.name,
                     function() taskbar_pin_menu("app", p.target, a) end))
               end
            end
         end
      end
   end
   return #startpanel.taskbar_pins()
end
startpanel.on_taskbar_change = spin_taskbar_pins_refresh

local mytaglist = {}
-- 0.13.1: the desktop buttons show the one list of desktops (spin/desktops.lua) on every monitor;
-- with one monitor that is the screen's own tags, as before
mytaglist.buttons = awful.util.table.join(
   awful.button({}, 1, function(t)
      if screen.count() > 1 then desktops.show_tag(t, mouse.screen) else awful.tag.viewonly(t) end
   end),
   awful.button({ modkey }, 1, awful.client.movetotag),
   awful.button({}, 3, function(t)
      if screen.count() == 1 or t.screen == mouse.screen then awful.tag.viewtoggle(t) end
   end),
   awful.button({ modkey }, 3, awful.client.toggletag)
)
local mytasklist = {}
local clients_menu
mytasklist.buttons = awful.util.table.join(
   awful.button({}, 1, function(c)
      if clients_menu then
         clients_menu:hide()
         clients_menu = nil
      end
      if c == client.focus then
         c.minimized = true
      else
         c.minimized = false
         if not c:isvisible() then
            awful.tag.viewonly(c:tags()[1])
         end
         client.focus = c
         c:raise()
      end
   end),
   awful.button({}, 2, function(c) c:kill() end),
   awful.button({}, 3, function(c)
      if clients_menu and clients_menu.wibox.visible then
         clients_menu:hide()
         clients_menu = nil
         return
      end
      -- 0.10.7: "Pin to taskbar" / "Unpin from taskbar" for a window whose app is known
      local kind, target = spin_taskbar_target(c)
      if not kind then
         clients_menu = awful.menu.clients({ theme = { width = 280, height = 30 } })
         return
      end
      local at = startpanel.taskbar_index(kind, target)
      clients_menu = awful.menu({ theme = { width = 240, height = 30 }, items = {
         { at and "Unpin from taskbar" or "Pin to taskbar", function()
            if at then startpanel.taskbar_unpin(kind, target) else startpanel.taskbar_pin(kind, target) end
         end },
         { "All windows...", function()
            gears.timer.delayed_call(function()
               clients_menu = awful.menu.clients({ theme = { width = 280, height = 30 } })
            end)
         end },
      } })
      clients_menu:show()
   end)
)

-- One taskbar button: the window's icon, with a short accent line under it
-- (longer for the focused window).
-- Windows without an icon of their own (urxvt, xterm, ...) get one from the
-- icon theme by window class, so they do not all show the generic icon.
local class_icon_alias = { urxvt = "utilities-terminal", xterm = "utilities-terminal", zenity = "gnome-info" }
local class_icons = {}
-- 0.10.3: an icon that draws nothing (0x0) counts as no icon
local function usable(icon)
   if not icon then return nil end
   local ok, w, h = pcall(function() return gears.surface.get_size(gears.surface(icon)) end)
   if ok and w and h and w > 0 and h > 0 then return icon end
   return nil
end
-- 0.10.3: AppImages (Flutter apps such as AppImage Pool, many Electron apps) often set no
-- window icon and a class no icon theme knows: their taskbar button showed the generic
-- fallback, easy to take for the terminal they were started from. The AppImage's own icon is
-- .DirIcon in its mounted folder ($APPDIR in the program's environment).
local appimage_icons = {}           -- APPDIR -> surface, or false
local client_fallback = setmetatable({}, { __mode = "k" })
local function appimage_icon(c)
   if not c.pid or c.pid <= 0 then return nil end
   local f = io.open("/proc/" .. c.pid .. "/environ", "rb")
   if not f then return nil end
   local env = f:read("a") or ""
   f:close()
   local appdir, pos = nil, 1
   while pos <= #env do
      local e = env:find("\0", pos, true) or (#env + 1)
      if env:sub(pos, pos + 6) == "APPDIR=" then appdir = env:sub(pos + 7, e - 1); break end
      pos = e + 1
   end
   if not appdir or appdir == "" or appdir:find("\n", 1, true) then return nil end
   if appimage_icons[appdir] == nil then
      local icon = false
      for _, name in ipairs({ ".DirIcon", (c.instance or ""):lower() .. ".png", (c.instance or ""):lower() .. ".svg" }) do
         if name ~= ".png" and name ~= ".svg" then
            local s = usable(gears.surface.load_silently(appdir .. "/" .. name, false))
            if s then icon = s; break end
         end
      end
      appimage_icons[appdir] = icon
   end
   return appimage_icons[appdir] or nil
end
-- 0.10.7: the environment value NAME of a window's program (nil when unknown)
local function client_env(c, name)
   if not c.pid or c.pid <= 0 then return nil end
   local f = io.open("/proc/" .. c.pid .. "/environ", "rb")
   if not f then return nil end
   local env = f:read("a") or ""
   f:close()
   local key, pos = name .. "=", 1
   while pos <= #env do
      local e = env:find("\0", pos, true) or (#env + 1)
      if env:sub(pos, pos + #key - 1) == key then
         local v = env:sub(pos + #key, e - 1)
         if v ~= "" and not v:find("\n", 1, true) then return v end
         return nil
      end
      pos = e + 1
   end
end
-- the start menu app (desktop id) of a window: an AppImage by its file ($APPIMAGE), else the
-- window class against StartupWMClass, the desktop id and the command's program name
local function app_for_client(c)
   local apps = startpanel.all_apps()
   local appimage = client_env(c, "APPIMAGE")
   if appimage then
      for id, a in pairs(apps) do
         if a.cmdline and a.cmdline:find(appimage, 1, true) then return id, a end
      end
   end
   local class, inst = (c.class or ""):lower(), (c.instance or ""):lower()
   if class == "" and inst == "" then return nil end
   local function is(v) v = (v or ""):lower() return v ~= "" and (v == class or v == inst) end
   local best, rank
   for id, a in pairs(apps) do
      local stem = id:gsub("%.desktop$", "")
      local prog = ((a.cmdline or ""):match('^"([^"]+)"') or (a.cmdline or ""):match("^(%S+)") or ""):match("([^/]+)$")
      local r = (is(a.wmclass) and 1) or (is(stem) and 2) or (is(stem:match("([^.]+)$")) and 3) or (is(prog) and 4) or nil
      if r and (not rank or r < rank or (r == rank and id < best)) then best, rank = id, r end
   end
   return best, best and apps[best]
end
-- what "Pin to taskbar" pins for a window: the three built-in buttons by window class, else its app
local builtin_class = { urxvt = "terminal", ["rxvt-unicode"] = "terminal", pcmanfm = "files", firefox = "browser", navigator = "browser" }
function spin_taskbar_target(c)
   local b = builtin_class[(c.class or ""):lower()] or builtin_class[(c.instance or ""):lower()]
   if b and not (b == "terminal" and simple.is_simple) then return "builtin", b end
   local id = app_for_client(c)
   if id then return "app", id end
end
local appimage_entry_icons = {}       -- AppImage file -> surface, or false
local function client_icon(c)
   local own = usable(c.icon)
   if own then return own end
   if client_fallback[c] then return client_fallback[c] end
   local from_appimage = appimage_icon(c)
   if from_appimage then client_fallback[c] = from_appimage; return from_appimage end
   -- 0.10.7: an installed AppImage without .DirIcon: the icon of its start menu entry
   local appimage = client_env(c, "APPIMAGE")
   if appimage then
      if appimage_entry_icons[appimage] == nil then
         local _, a = app_for_client(c)
         appimage_entry_icons[appimage] = (a and a.icon and usable(gears.surface.load_silently(a.icon, false))) or false
      end
      if appimage_entry_icons[appimage] then
         client_fallback[c] = appimage_entry_icons[appimage]
         return client_fallback[c]
      end
   end
   local class = (c.class or ""):lower()
   if class_icons[class] == nil then
      local names = {}
      for _, n in ipairs({ class_icon_alias[class] or "", class, (c.instance or ""):lower() }) do
         if n ~= "" then table.insert(names, n) end
      end
      class_icons[class] = find_icon((table.unpack or unpack)(names))
   end
   return class_icons[class]
end

desktops.icon_for = client_icon   -- the desktops list shows the same icons as the taskbar

local function update_task(self, c)
   self:get_children_by_id("icon")[1].image = client_icon(c)
   local line = self:get_children_by_id("line")[1]
   line.forced_width = (c == client.focus) and 16 or 6
   line.color = c.minimized and "#00000000" or (c == client.focus and beautiful.accent or beautiful.fg_normal .. "80")
end

local task_template = {
   {
      {
         { id = "icon", widget = wibox.widget.imagebox },
         left = 8, right = 8, top = 6, bottom = 8,
         widget = wibox.container.margin,
      },
      {
         {
            id = "line", forced_height = 3, forced_width = 6,
            orientation = "horizontal", thickness = 3, span_ratio = 1,
            widget = wibox.widget.separator,
         },
         valign = "bottom", halign = "center",
         widget = wibox.container.place,
      },
      layout = wibox.layout.stack,
   },
   id = "background_role",
   widget = wibox.container.background,
   create_callback = update_task,
   update_callback = update_task,
}

awful.screen.connect_for_each_screen(function(s)
   mytaglist[s] = awful.widget.taglist({ screen = s, filter = awful.widget.taglist.filter.all,
      buttons = mytaglist.buttons, source = function() return desktops.list() end })

   mytasklist[s] = awful.widget.tasklist({
      screen = s,
      filter = awful.widget.tasklist.filter.currenttags,
      buttons = mytasklist.buttons,
      layout = { spacing = 4, layout = wibox.layout.fixed.horizontal },
      widget_template = task_template,
   })

   mywibox[s] = awful.wibar({
      position = "bottom", screen = s, ontop = true, -- stays above windows; fullscreen still covers it
      height = beautiful.bar_height, bg = beautiful.bar_bg,
   })

   local center_layout = wibox.layout.fixed.horizontal()
   center_layout.spacing = 4
   center_layout:add(start_button)
   -- 0.10.7: the pinned buttons come from the user's list (spin/startpanel.lua, taskbar-pins);
   -- by default Terminal (not for Simple accounts, 0.9.1), Files and Firefox as before
   taskbar_pins_box[s] = wibox.layout.fixed.horizontal()
   taskbar_pins_box[s].spacing = 4
   center_layout:add(taskbar_pins_box[s])
   center_layout:add(mytasklist[s])
   spin_taskbar_pins_refresh()

   local right_layout = wibox.layout.fixed.horizontal()
   if s == screen.primary then
      right_layout:add(screenshot.record_widget())
      right_layout:add(status_icon(wibox.widget.systray()))
      right_layout:add(status_icon(bluetooth.new({ icon_on = icon_theme():find_icon_path("bluetooth-active", 48) or find_icon("bluetooth"), icon_off = icon_theme():find_icon_path("bluetooth-disabled", 48) or find_icon("bluetooth") })))
      spin_debug.usb = usb.new({ icon = icon_theme():find_icon_path("drive-removable-media-usb", 48) or find_icon("drive-removable-media"), file_manager = file_manager })
      right_layout:add(status_icon(spin_debug.usb))
      -- our own icon (real state, drawn in the theme); GoboNet's widget runs hidden for its menu
      spin_debug.net = network.new({ menu_widget = gobonet.new() })
      right_layout:add(status_icon(spin_debug.net))
      right_layout:add(status_icon(status.battery()))
      right_layout:add(status_icon(light_widget))
      right_layout:add(status_icon(sound_widget))
   end
   right_layout:add(wibox.container.margin(mytextclock, 8, 8, 0, 0))
   right_layout:add(show_desktop_strip(s))

   -- desktop numbers on the left (0.9.5: on the right when the taskbar is aligned left), only
   -- while the screen has more than one desktop
   local tag_area = wibox.container.margin(mytaglist[s], 10, 0, 12, 12)
   tag_area.visible = #desktops.list() > 1
   desktops.on_change(function(changed_s)
      if changed_s == s and s.valid then tag_area.visible = #desktops.list() > 1 end
   end)
   spin_debug.tag_area = spin_debug.tag_area or {}
   spin_debug.tag_area[s] = tag_area
   bar_parts[s] = { tags = tag_area, center = center_layout, right = right_layout }
   arrange_bar(s)
end)
screen.connect_signal("removed", function(s) bar_parts[s] = nil; taskbar_pins_box[s] = nil; mytaglist[s] = nil end)
-- 0.13.1: with two monitors or more every taskbar shows every desktop: a change on one monitor
-- redraws the desktop buttons of the others too
local function taglists_update()
   if screen.count() < 2 then return end
   for s in screen do
      if mytaglist[s] and mytaglist[s]._do_taglist_update then mytaglist[s]._do_taglist_update() end
   end
end
tag.connect_signal("property::selected", taglists_update)
tag.connect_signal("property::screen", taglists_update)
tag.connect_signal("property::name", taglists_update)
client.connect_signal("tagged", taglists_update)
client.connect_signal("untagged", taglists_update)
-- 0.13.1: a monitor plugged in or out (RandR): X does not light a new monitor by itself and keeps
-- the area of one that is gone; displays.sh --hotplug does only that (a new monitor right of the
-- others, a gone one off). Awesome then adds or removes its screen; spin/desktops.lua gives it a
-- desktop of the one list or keeps the gone one's desktop with its windows.
do
   local hotplug_timer
   awesome.connect_signal("screen::change", function(output, state)
      if hotplug_timer then hotplug_timer:again(); return end
      hotplug_timer = gears.timer.start_new(1, function()
         hotplug_timer = nil
         awful.spawn.with_shell("sh ~/.config/awesome/displays.sh --hotplug")
         return false
      end)
   end)
end
spin_taskbar_pins_refresh()   -- 0.10.7: the pinned buttons, now that every screen has its taskbar


-- Realtek USB Wi-Fi adapters that start as a "driver CD": switch them from the session too,
-- in case udev's rule did not (spin/wifi_switch.lua, /var/log/gobo-wifi-switch.log).
wifi_switch.start({ icon = find_icon("network-wireless", "network-wireless-symbolic") })

-- Files in ~/Desktop on the desktop (PCManFM --desktop, spin/desktop_icons.lua); Trash clean-up
desktop_icons.start({ menu = function() desktop_menu:toggle() end })   -- same as a root right click (0.9.5: own menu)

-- 0.8.2: called by the Settings app through awesome-client
function spin_reload_wallpaper()
   for s in screen do set_wallpaper(s) end
   gears.timer.start_new(1, function() desktop_icons.refresh() return false end)   -- PCManFM's copy
end
function spin_open_network_menu()
   if spin_debug.net then
      spin_debug.net:emit_signal("button::press", 0, 0, 1, {}, {})
      spin_debug.net:emit_signal("button::release", 0, 0, 1, {}, {})
   end
end

-- 0.8: "System updated" / "System update undone" notice after a system update (spin/updates.lua)
require("spin.updates").start()

-- 0.8.1: after the light/dark switch (spin/power.lua) show the desktop that was shown before
do
   local path = (os.getenv("HOME") or "") .. "/.cache/awesome-restart-desktop"
   local f = io.open(path, "r")
   if f then
      local i = tonumber(f:read("*l") or "")
      f:close()
      os.remove(path)
      -- 0.13.1: with two monitors or more spin/desktops.lua puts every monitor's desktop back
      local t = i and screen.count() == 1 and screen.primary.tags[i]
      if t then gears.timer.delayed_call(function() t:view_only() end) end
   end
end

-- Mouse bindings
root.buttons(awful.util.table.join(
   awful.button({}, 1, function() popups.close_all() end),
   awful.button({}, 3, function() desktop_menu:toggle() end)   -- 0.9.5: the desktop menu
   --awful.button({}, 4, awful.tag.viewnext),
   --awful.button({}, 5, awful.tag.viewprev)
))


-- Key bindings
-- 0.9.6: built by build_keys() from spin/hotkeys_list.lua (actions, defaults, fixed keys) and the
-- user's file ~/.config/goborefined/hotkeys (Settings > Hotkeys). spin_hotkeys_reload() builds
-- them again and applies them at once, no restart. Simple accounts: defaults only, and the keys
-- that open power tools (terminal, restarting or quitting the desktop) are not bound (0.9.1).
-- 0.8.1/0.9.6: the screenshot keys also work while a menu or popup holds the keyboard
-- (spin/popups.lua lets them through; the screenshot is taken BEFORE the popup closes).
local hotkeys_file = (os.getenv("HOME") or "") .. hotkeys.FILE_NAME

local global_actions = {
   screenshot = function() screenshot.show() end,
   ["screenshot-screen"] = function() screenshot.take("screen") end,
   clipboard = function() cliphist.show() end,
   help = function() show_help() end,
   ["start-menu"] = function() mymainmenu:show() end,
   search = function() launcher.show() end,
   desktops = function() desktops.show() end,
   ["desktop-prev"] = function() desktops.step(-1) end,   -- one monitor: awful.tag.viewprev(), as before
   ["desktop-next"] = function() desktops.step(1) end,
   ["previous-window"] = function()
      awful.client.focus.history.previous()
      if client.focus then client.focus:raise() end
   end,
   lock = function() power.lock() end,
   ["power-menu"] = function() power.show() end,
   terminal = function() awful.spawn(terminal) end,
   files = function() awful.spawn(file_manager) end,
   browser = function() awful.spawn(browser) end,
   ["restart-desktop"] = function() awesome.restart() end,
   ["quit-desktop"] = function() power.android_first(function() awesome.quit() end)() end,   -- 0.13.1: Android stops first
   ["layout-next"] = function() awful.layout.inc(layouts, 1) end,
   ["layout-prev"] = function() awful.layout.inc(layouts, -1) end,
   ["focus-next"] = function()
      awful.client.focus.byidx(1)
      if client.focus then client.focus:raise() end
   end,
   ["focus-prev"] = function()
      awful.client.focus.byidx(-1)
      if client.focus then client.focus:raise() end
   end,
   restore = function()
      local c = awful.client.restore()
      if c then client.focus = c; c:raise() end   -- focus the restored window
   end,
}
local window_actions = {
   ["win-fullscreen"] = function(c) c.fullscreen = not c.fullscreen end,
   ["win-maximize"] = function(c)
      c.maximized_vertical   = not c.maximized_vertical
      c.maximized_horizontal = not c.maximized_horizontal
   end,
   -- the window has the input focus, so it cannot be minimized... it is, and loses the focus
   ["win-minimize"] = function(c) c.minimized = true end,
   ["win-close"] = function(c) window_menu.hide(c); c:kill() end,
   ["win-ontop"] = function(c) c.ontop = not c.ontop end,
   ["win-floating"] = function(c) awful.client.floating.toggle(c) end,
   ["win-menu"] = function(c)
      local geo = c:geometry()
      window_menu.show(c, { coords = { x = geo.x, y = geo.y } })
   end,
   ["win-screen"] = function(c) c:move_to_screen() end,
}

-- a user's own shortcut: start a program (desktop file id) or run a command
local function custom_action(entry)
   if entry.kind == "app" then
      return function()
         local app = startpanel.app(entry.value)
         if app then awful.spawn(app.cmdline)
         else awful.spawn({ "gtk-launch", (entry.value:gsub("%.desktop$", "")) }) end
      end
   end
   return function() awful.spawn.with_shell(entry.value) end
end

-- keys that never change (the safety net first)
local function fixed_globalkeys()
   local keys = awful.util.table.join(
      -- Safety net (0.6): closes every popup and menu, releases keyboard and mouse grabs and
      -- focuses the window under the pointer. Also works inside a grab (spin/popups.lua).
      awful.key({ modkey }, "Escape", function() popups.panic() end,
         { description = "Close all popups, free the keyboard", group = "awesome" }),
      awful.key({ modkey, "Shift" }, "j", function() awful.client.swap.byidx(1) end,
         { description = "Swap with next client by index", group = "client" }),
      awful.key({ modkey, "Shift" }, "k", function() awful.client.swap.byidx(-1) end,
         { description = "Swap with previous client by index", group = "client" }),
      awful.key({ modkey, "Control" }, "j", function() awful.screen.focus_relative(1) end,
         { description = "Focus the next screen", group = "screen" }),
      awful.key({ modkey, "Control" }, "k", function() awful.screen.focus_relative(-1) end,
         { description = "Focus the previous screen", group = "screen" }),
      awful.key({ modkey }, "u", awful.client.urgent.jumpto,
         { description = "Jump to urgent client", group = "client" }),
      awful.key({ modkey }, "bracketright", function() awful.tag.incmwfact(0.05) end,
         { description = "Increase master width factor", group = "layout" }),
      awful.key({ modkey }, "bracketleft", function() awful.tag.incmwfact(-0.05) end,
         { description = "Decrease master width factor", group = "layout" }),
      awful.key({ modkey, "Shift" }, "h", function() awful.tag.incnmaster(1, nil, true) end,
         { description = "Increase the number of master clients", group = "layout" }),
      awful.key({ modkey, "Shift" }, "l", function() awful.tag.incnmaster(-1, nil, true) end,
         { description = "Decrease the number of master clients", group = "layout" }),
      awful.key({ modkey, "Control" }, "h", function() awful.tag.incncol(1, nil, true) end,
         { description = "Increase the number of columns", group = "layout" }),
      awful.key({ modkey, "Control" }, "l", function() awful.tag.incncol(-1, nil, true) end,
         { description = "Decrease the number of columns", group = "layout" }),
      -- Switch windows
      awful.key({ ALT }, "Tab", function() alttab.switch(1, "Alt_L", "Tab", "ISO_Left_Tab") end,
         { description = "Switch between windows", group = "awesome gobolinux" }),
      awful.key({ ALT, "Shift" }, "Tab", function() alttab.switch(-1, "Alt_L", "Tab", "ISO_Left_Tab") end,
         { description = "Switch between windows backwards", group = "awesome gobolinux" }),
      -- Multimedia keys
      awful.key({}, "XF86HomePage", function() awful.util.spawn(browser) end,
         { description = "Open a browser", group = "multimedia" }),
      awful.key({}, "XF86AudioRaiseVolume", function() sound_widget:set_volume(5, "+") end,
         { description = "Raise audio volume", group = "multimedia" }),
      awful.key({}, "XF86AudioLowerVolume", function() sound_widget:set_volume(5, "-") end,
         { description = "Lower audio volume", group = "multimedia" }),
      awful.key({}, "XF86AudioMute", function() sound_widget:toggle_mute() end,
         { description = "Toggle mute", group = "multimedia" }),
      awful.key({}, "XF86MonBrightnessDown", function() light_widget:dec_brightness(5) end,
         { description = "Lower screen brightness", group = "multimedia" }),
      awful.key({}, "XF86MonBrightnessUp", function() light_widget:inc_brightness(5) end,
         { description = "Raise screen brightness", group = "multimedia" }),
      awful.key({}, "XF86Sleep", function() power.sleep() end,
         { description = "Suspend to RAM (sleep)", group = "multimedia" })
   )
   -- Bind all key numbers to tags.
   -- Be careful: we use keycodes to make it works on any keyboard layout.
   -- Win+1..9 = desktop 1..9 (those that exist); only the first is listed in the hotkeys help.
   for i = 1, 9 do
      local function d(text) return i == 1 and { description = text, group = "desktops" } or nil end
      keys = awful.util.table.join(keys,
         awful.key({ modkey }, "#" .. i + 9,
            function()
               if screen.count() > 1 then return desktops.view(i, mouse.screen) end   -- 0.13.1: the one list
               local tag = awful.tag.gettags(mouse.screen)[i]
               if tag then awful.tag.viewonly(tag) end
            end,
            d("Go to desktop 1 (Win+1 ... Win+9)")),
         awful.key({ modkey, "Control" }, "#" .. i + 9,
            function()
               local tag = awful.tag.gettags(mouse.screen)[i]
               if screen.count() > 1 then   -- 0.13.1: only a desktop of this monitor
                  tag = desktops.list()[i]
                  if tag and tag.screen ~= mouse.screen then tag = nil end
               end
               if tag then awful.tag.viewtoggle(tag) end
            end,
            d("Also show desktop 1 (Win+Ctrl+1 ... 9)")),
         awful.key({ modkey, "Shift" }, "#" .. i + 9,
            function()
               if client.focus then
                  local tag = awful.tag.gettags(client.focus.screen)[i]
                  if screen.count() > 1 then tag = desktops.list()[i] end   -- 0.13.1: the one list
                  if tag then awful.client.movetotag(tag) end
               end
            end,
            d("Move window to desktop 1 (Win+Shift+1 ... 9)")),
         awful.key({ modkey, "Control", "Shift" }, "#" .. i + 9,
            function()
               if client.focus then
                  local tag = awful.tag.gettags(client.focus.screen)[i]
                  if tag then awful.client.toggletag(tag) end
               end
            end,
            d("Window also on desktop 1 (Win+Ctrl+Shift+1 ... 9)")))
   end
   return keys
end

local delta = 64
local function fixed_clientkeys()
   return awful.util.table.join(
      awful.key({ modkey, "Control" }, "Return", function(c) c:swap(awful.client.getmaster()) end,
         { description = "Move to master", group = "client" }),

      docking.move_key("vertical",   -delta, { modkey, ALT }, "Up"),
      docking.move_key("vertical",    delta, { modkey, ALT }, "Down"),
      docking.move_key("horizontal", -delta, { modkey, ALT }, "Left"),
      docking.move_key("horizontal",  delta, { modkey, ALT }, "Right"),

      docking.resize_key("vertical",   -delta, { modkey, ALT, "Ctrl" }, "Up"),
      docking.resize_key("vertical",    delta, { modkey, ALT, "Ctrl" }, "Down"),
      docking.resize_key("horizontal", -delta, { modkey, ALT, "Ctrl" }, "Left"),
      docking.resize_key("horizontal",  delta, { modkey, ALT, "Ctrl" }, "Right"),

      docking.corner_key("top",    "left",  { modkey }, "KP_Home"),
      docking.corner_key("top",    "right", { modkey }, "KP_Prior"),
      docking.corner_key("bottom", "left",  { modkey }, "KP_End"),
      docking.corner_key("bottom", "right", { modkey }, "KP_Next"),

      awful.key({ modkey }, "KP_Left",  docking.dock_left),
      awful.key({ modkey }, "KP_Right", docking.dock_right),
      awful.key({ modkey }, "KP_Up",    docking.dock_up),
      awful.key({ modkey }, "KP_Down",  docking.dock_down),

      awful.key({ modkey }, "Left",  docking.dock_left,  { description = "Dock / move docked window", group = "awesome gobolinux" }),
      awful.key({ modkey }, "Right", docking.dock_right, { description = "Dock / move docked window", group = "awesome gobolinux" }),
      awful.key({ modkey }, "Up",    docking.dock_up,    { description = "Dock / move docked window", group = "awesome gobolinux" }),
      awful.key({ modkey }, "Down",  docking.dock_down,  { description = "Dock / move docked window", group = "awesome gobolinux" })
   )
end

local clientbuttons = awful.util.table.join(

   awful.button({}, 1,
      function(c)
         client.focus = c
         c:raise()
      end),

   awful.button({ ALT }, 1,
      function(c) client.focus = c
         c:raise()
         docking.smart_mouse_move(c)
      end),

   awful.button({ "Control", ALT }, 1,
      function(c) client.focus = c
         c:raise()
         awful.mouse.client.resize(c)
      end),

   awful.button({ ALT }, 3,
      function(c)
         client.focus = c
         c:raise()
         awful.mouse.client.resize(c)
      end)
)

-- 0.8.1: a tap on the Win key alone (press and release, nothing else in between, under
-- 0.6 s) opens the dots menu; holding Win for a shortcut does not.
-- Binding Super_L makes X send every key to that grab (the root window) while Win is held,
-- so the window keys with Win (Win+F, Win+arrows, ...) would no longer reach the window's
-- own bindings: they are mirrored as global keys acting on the focused window.
local tap = { down = false, used = false, t = 0 }
local function tap_now() return GLib.get_monotonic_time() / 1e6 end
local function tap_used() tap.used = true end
spin_debug.mainmenu = mymainmenu   -- lab input test (win-tap scenarios)
-- a click with Win held also counts (the click still reaches the window)
for _, b in ipairs({ 1, 2, 3 }) do
   clientbuttons = awful.util.table.join(clientbuttons, awful.button({ modkey }, b, tap_used))
end

local help_entries = {}   -- what the last build put into the Win+S help (awful.key.hotkeys)
local function build_keys()
   local cfg = simple.is_simple and hotkeys.parse("") or hotkeys.load(hotkeys_file)
   -- the previous build's help lines go (the help is built again from awful.key.hotkeys)
   local mine = {}
   for _, d in ipairs(help_entries) do mine[d] = true end
   for i = #awful.key.hotkeys, 1, -1 do
      if mine[awful.key.hotkeys[i]] then table.remove(awful.key.hotkeys, i) end
   end
   local n0 = #awful.key.hotkeys

   local used = hotkeys.fixed_combos()
   local g, ck = fixed_globalkeys(), fixed_clientkeys()
   local function bind(list, combo, fn, desc, group)
      local n = hotkeys.normalize(combo)
      local mods, key = hotkeys.split(n)
      if not mods or used[n] then return false end
      used[n] = desc or true
      for _, k in ipairs(awful.key(mods, key, fn, desc and { description = desc, group = group } or nil)) do
         table.insert(list, k)
      end
      return true
   end
   popups.clear_passes()
   for _, a in ipairs(hotkeys.ACTIONS) do
      if not (simple.is_simple and a.power) then
         for _, combo in ipairs(hotkeys.keys_of(cfg, a.id)) do
            if a.window then
               bind(ck, combo, window_actions[a.id], a.label, a.group)
            elseif bind(g, combo, global_actions[a.id], a.label, a.group)
               and (a.id == "screenshot" or a.id == "screenshot-screen") then
               local mods, key = hotkeys.split(combo)
               popups.pass(mods, key, global_actions[a.id], { keep_open = true })
            end
         end
      end
   end
   for _, c in ipairs(cfg.custom) do
      bind(g, c.combo, custom_action(c), c.name, "your own shortcuts")
   end

   -- the Win-key tap (see above)
   for _, k in ipairs(g) do k:connect_signal("press", tap_used) end
   for _, k in ipairs(ck) do k:connect_signal("press", tap_used) end
   local extra = {}
   for _, k in ipairs(ck) do
      local mods = k.modifiers or {}
      if gears.table.hasitem(mods, modkey) and not gears.table.hasitem(mods, "Lock")
         and not gears.table.hasitem(mods, "Mod2") then
         for _, x in ipairs(awful.key(mods, k.key, function()
            local c = client.focus
            if c then k:emit_signal("press", c) end
         end)) do table.insert(extra, x) end
      end
   end
   for _, x in ipairs(awful.key({}, "Super_L", function()
      if not tap.down then tap.down, tap.used, tap.t = true, false, tap_now() end
   end)) do table.insert(extra, x) end
   for _, x in ipairs(awful.key({ modkey }, "Super_L", nil, function()
      local open = tap.down and not tap.used and tap_now() - tap.t < 0.6
      tap.down = false
      if open then mymainmenu:toggle() end
   end)) do table.insert(extra, x) end
   g = awful.util.table.join(g, extra)

   help_entries = {}
   for i = n0 + 1, #awful.key.hotkeys do table.insert(help_entries, awful.key.hotkeys[i]) end
   return g, ck
end

local globalkeys, clientkeys = build_keys()
local default_properties   -- the rules below; the client keys are swapped on a reload

-- Set keys
root.keys(globalkeys)

-- 0.9.6: Settings > Hotkeys saved the file: build and apply the keys again (no restart); the
-- Win+S help is built again the next time it opens
function spin_hotkeys_reload()
   globalkeys, clientkeys = build_keys()
   root.keys(globalkeys)
   if default_properties then default_properties.keys = clientkeys end
   for _, c in ipairs(client.get()) do c.keys = clientkeys end
   local w = hotkeys_popup.default_widget
   if w then
      hide_help()
      w._cached_awful_keys = {}
      w._cached_wiboxes = {}
   end
   return #globalkeys
end
-- 0.9.6: while Settings waits for "press the new keys", the desktop must not act on them: only
-- Win+Escape stays bound (and every window loses its keys) until spin_hotkeys_capture(false),
-- or after 30 s at the latest (Settings closed in the middle)
local capture_timer
function spin_hotkeys_capture(on)
   if capture_timer then capture_timer:stop(); capture_timer = nil end
   if on then
      root.keys(awful.key({ modkey }, "Escape", function() popups.panic() end))
      for _, c in ipairs(client.get()) do c.keys = {} end
      capture_timer = gears.timer.start_new(30, function() spin_hotkeys_capture(false) return false end)
      return "capturing"
   end
   root.keys(globalkeys)
   for _, c in ipairs(client.get()) do c.keys = clientkeys end
   return "normal"
end

-- Rules to apply to new clients (through the "manage" signal).

default_properties = {
   border_width = beautiful.border_width,
   focus = awful.client.focus.filter,
   raise = true,
   keys = clientkeys,
   screen = awful.screen.focused,
   buttons = clientbuttons
}

awful.rules.rules = {
   { rule = {}, properties = default_properties },  -- All clients will match this rule.
   { rule = { class = "MPlayer" }, properties = { floating = true } },
   { rule = { class = "pinentry" }, properties = { floating = true } },
   { rule = { class = "gimp" }, properties = { floating = true } },
   -- Sound control opens above the volume icon; display settings in the middle of the screen.
   { rule = { class = "Pavucontrol" }, properties = { floating = true, width = 660, height = 480,
      placement = function(c) awful.placement.bottom_right(c, { honor_workarea = true, margins = 8 }) end } },
   { rule = { class = "Lxrandr" }, properties = { floating = true, placement = awful.placement.centered } },
   -- Add titlebars to normal clients and dialogs
   { rule_any = {type = { "normal", "dialog" } }, properties = { titlebars_enabled = true } },
   -- 0.6: PCManFM's desktop window (icons of ~/Desktop): on every desktop, never in the taskbar,
   -- and it never takes the keyboard focus (a click on an icon or the desktop leaves it where it was)
   { rule = { type = "desktop" }, properties = { sticky = true, border_width = 0, titlebars_enabled = false,
      skip_taskbar = true, focusable = false, below = true } },
   -- Its dialogs (Move to Trash?, Rename, Properties...) are transient for it, and Awesome gives a
   -- transient window its parent's desktop: the sticky desktop window's own tag, desktop 1. Open
   -- them on the desktop being looked at (0.6 ISO test: from desktop 2 they appeared on desktop 1).
   { rule = {}, callback = function(c)
        if c.transient_for and c.transient_for.type == "desktop" then
           c:tags(c.transient_for.screen.selected_tags)
        end
     end },}

local no_decorations = {
    ["plugin-container"] = true,
    ["Audacious"] = true,
    ["alsamixer"] = true,
    ["ncpamixer"] = true,
}

for name, _ in pairs(no_decorations) do
   table.insert(awful.rules.rules, { rule = { class = name }, properties = { floating = true, border_width = 0, titlebars_enabled = false }})
   table.insert(awful.rules.rules, { rule = { name  = name }, properties = { floating = true, border_width = 0, titlebars_enabled = false }})
end

local function hover_bright(name, w)
   local hover_img = beautiful["titlebar_"..name.."_button_hover"]
   if hover_img then
      w:connect_signal( "mouse::enter", function() w:set_image(hover_img) end )
      w:connect_signal( "mouse::leave", w.update )
   end
   return w
end

local function adjust_border_width(c)
   if c.maximized or (no_decorations[c.name] or no_decorations[c.class]) then
      c.border_width = 0
   else
      c.border_width = beautiful.border_width
   end
end

local function normal_border(c)
   if c == client.focus then
      c.border_color = beautiful.border_focus
   else
      c.border_color = beautiful.border_normal
   end
end

-- Signals
-- Signal function to execute when a new client appears.
client.connect_signal("manage", function(c, startup)

   adjust_border_width(c)
    
   -- When we only have one screen and we are restoring
   -- windows that were closed in the second screen,
   -- move them to the first screen.
   if screen.count() == 1 then
      local geo = screen[1].geometry
      if c.x > geo.width or c.x < geo.x then
         c.x = geo.x
      end
      if c.y > geo.height or c.y < geo.y then
         c.y = geo.y
      end
   end

   if sloppy_focus then
      c:connect_signal("mouse::enter", function(c)
         if awful.layout.get(c.screen) ~= awful.layout.suit.magnifier
            and awful.client.focus.filter(c) then
            client.focus = c
         end
      end)
   end

   -- Border resize + border hover highlight (for both server-side and CSD windows)
   c:connect_signal("button::press", function(c, x, y, button)
      if not c.maximized and button == 1 and (x < 0 or x >= c.width or y < 0 or y >= c.height) then
         awful.mouse.client.resize(c)
      end
   end)
   if c.type == "normal" or c.type == "dialog" then
      c:connect_signal("mouse::move", function(c, x, y)
         if x < 0 or x >= c.width or y < 0 or y >= c.height then
            c.border_color = beautiful.border_hover
         else
            normal_border(c)
         end
      end)
      c:connect_signal("mouse::enter", normal_border)
      c:connect_signal("mouse::leave", normal_border)
   end

   if not startup then
      -- Put windows in a smart way, only if they does not set an initial position.
      if not c.size_hints.user_position and not c.size_hints.program_position then
         awful.placement.no_overlap(c)
         awful.placement.no_offscreen(c)
      end
   end

end)

client.connect_signal("request::titlebars", function(c, context, hints)
   if not titlebars_enabled or c.requests_no_titlebar then
      return
   end

   -- buttons for the titlebar: press + drag moves the window, a second press
   -- within 300 ms (a double click) maximizes or restores it
   local last_press = 0
   local buttons = awful.util.table.join(
      awful.button({}, 1,
         function()
            client.focus = c
            c:raise()
            window_menu.hide(c)
            local now = GLib.get_monotonic_time()   -- microseconds
            if now - last_press < 300000 then
               last_press = 0
               c.maximized = not c.maximized
               return
            end
            last_press = now
            -- Start moving only once the pointer really moves (> 3 px): a plain click
            -- must not trigger awful's edge snapping when the window touches the top.
            local start = mouse.coords()
            mousegrabber.run(function(m)
               if not m.buttons[1] then return false end
               if math.abs(m.x - start.x) > 3 or math.abs(m.y - start.y) > 3 then
                  gears.timer.delayed_call(function()
                     if c.valid and mouse.coords().buttons[1] then docking.smart_mouse_move(c) end
                  end)
                  return false
               end
               return true
            end, "fleur")
         end),
      awful.button({}, 3,
         function()
            client.focus = c
            c:raise()
            window_menu.show(c)
         end)
   )

   -- Icon and title on the left
   local title = awful.titlebar.widget.titlewidget(c)
   title:set_align("left")
   title.font = beautiful.font_title
   local left_layout = wibox.layout.fixed.horizontal()
   left_layout:add(wibox.container.margin(awful.titlebar.widget.iconwidget(c), 10, 8, 8, 8))
   left_layout:add(title)
   left_layout:buttons(buttons)

   -- Minimise, maximise, close on the right
   local right_layout = wibox.layout.fixed.horizontal()
   right_layout:add(hover_bright("minimize", awful.titlebar.widget.minimizebutton(c)))
   right_layout:add(hover_bright("maximized", awful.titlebar.widget.maximizedbutton(c)))
   right_layout:add(hover_bright("close", awful.titlebar.widget.closebutton(c)))

   -- Empty space in the middle still drags the window
   local middle = wibox.widget.base.empty_widget()
   middle:buttons(buttons)

   local layout = wibox.layout.align.horizontal()
   layout:set_left(left_layout)
   layout:set_middle(middle)
   layout:set_right(right_layout)

   awful.titlebar(c, { size = beautiful.titlebar_height }):set_widget(layout)

end)

-- 0.11.6: Dynamically hide/show Awesome's titlebar when an app toggles CSD
-- (e.g. Chrome "Use system title bar and borders", Firefox "Title Bar", GTK HeaderBar).
client.connect_signal("property::requests_no_titlebar", function(c)
   if c.requests_no_titlebar then
      awful.titlebar.hide(c, "top")
   elseif titlebars_enabled and (c.type == "normal" or c.type == "dialog")
      and not (no_decorations[c.name] or no_decorations[c.class]) then
      c:emit_signal("request::titlebars", "rules", {})
      awful.titlebar.show(c, "top")
   end
end)

-- 0.11.6: AwesomeWM 4.3's awful.ewmh.merge_maximization checks
-- `if c._delayed_max_h and c._delayed_max_v` (falsy when both are false!) and
-- toggles against `c.maximized_horizontal` instead of `c.maximized`, which silently
-- breaks unmaximizing via □ or top-bar double-click on all CSD windows (PCManFM,
-- Firefox, Chrome, Electron). Replace it with a fixed merge handler.
client.disconnect_signal("request::geometry", awful.ewmh.merge_maximization)
client.connect_signal("request::geometry", function(c, context, hints)
   if context ~= "client_maximize_horizontal" and context ~= "client_maximize_vertical" then
      return
   end
   hints = hints or {}
   if not c._gobo_delay_max then
      c._gobo_delay_max = true
      gears.timer.start_new(1/60, function()
         if c.valid then
            local h, v = c._gobo_max_h, c._gobo_max_v
            c._gobo_delay_max, c._gobo_max_h, c._gobo_max_v = nil, nil, nil
            if h ~= nil and v ~= nil and h == v then
               c.maximized = h
               if not h then
                  c.maximized_horizontal = false
                  c.maximized_vertical = false
               end
            else
               if h ~= nil then c.maximized_horizontal = h end
               if v ~= nil then c.maximized_vertical = v end
            end
         end
         return false
      end)
   end
   local function next_val(field, long_field)
      if hints.toggle then
         if c[field] ~= nil then return not c[field] end
         return not (c.maximized or c[long_field])
      end
      return hints.status
   end
   if context == "client_maximize_horizontal" then
      c._gobo_max_h = next_val("_gobo_max_h", "maximized_horizontal")
   else
      c._gobo_max_v = next_val("_gobo_max_v", "maximized_vertical")
   end
end)

-- 0.11.6: Smooth unmaximize when dragging a CSD window (Chrome, Firefox, PCManFM) out of maximized.
client.connect_signal("request::geometry", function(c, context)
   if context == "mouse.move" and c.maximized then
      local m = mouse.coords()
      c.maximized = false
      local g = c:geometry()
      c:geometry({ x = math.max(0, math.floor(m.x - g.width / 2)), y = math.max(0, m.y - 16) })
   end
end)

-- 0.11.7: windows that draw their own frame (Google Chrome, Chromium/Electron apps) do not move or
-- resize themselves: a press on their tab strip or edge asks the window manager with a
-- _NET_WM_MOVERESIZE message, which Awesome 4.3 ignores (so Chrome with its own frame could not
-- be dragged or resized, and 0.11.6 had to give it the system title bar back). gobo-wm-moveresize
-- reports those requests; here they start the same move (with docking/snapping) and resize as
-- Awesome's own title bar and border.
do
   local helper = "/System/Index/bin/gobo-wm-moveresize"
   local corners = { [0] = "top_left", "top", "top_right", "right",
                     "bottom_right", "bottom", "bottom_left", "left" }
   local function on_request(line)
      local win, dir = line:match("^(%d+) (%d+) ")
      win, dir = tonumber(win), tonumber(dir)
      if not win or not dir then return end
      if dir == 11 then   -- the program cancels
         if mousegrabber.isrunning() then mousegrabber.stop() end
         return
      end
      if dir > 8 or mousegrabber.isrunning() then return end   -- 9/10: keyboard move/resize, not used
      local c
      for _, cl in ipairs(client.get()) do
         if cl.window == win then c = cl break end
      end
      if not c or not c.valid or c.fullscreen then return end
      -- the button may already be up (a quick click): then there is nothing to drag
      local buttons = mouse.coords().buttons
      if not (buttons[1] or buttons[2] or buttons[3]) then return end
      client.focus = c
      c:raise()
      if dir == 8 then
         docking.smart_mouse_move(c)
      elseif not c.maximized then
         awful.mouse.client.resize(c, corners[dir])
      end
   end
   if gears.filesystem.file_executable(helper) then
      -- one per session: an old copy (before an Awesome restart) is stopped first
      awful.spawn.easy_async_with_shell("pkill -u \"$(id -u)\" -f 'bin/gobo-wm-moveresize$' ; true", function()
         awful.spawn.with_line_callback({ helper }, { stdout = on_request })
      end)
   end
end

-- 0.13.6: Print and Win+Shift+S via XInput2 raw key events, so screenshots still fire even while a
-- GTK, Qt or Chrome popup/context menu holds an active XGrabKeyboard.
do
   local helper = "/System/Index/bin/gobo-screenshot-keys"
   local function on_key(line)
      if line == "screenshot-screen" then
         screenshot.take("screen")
      elseif line == "screenshot" then
         screenshot.show()
      end
   end
   if gears.filesystem.file_executable(helper) then
      awful.spawn.easy_async_with_shell("pkill -u \"$(id -u)\" -f 'bin/gobo-screenshot-keys$' ; true", function()
         awful.spawn.with_line_callback({ helper }, { stdout = on_key })
      end)
   end
end

-- 0.13.8: apply saved per-user mouse & touchpad settings on login / restart
if gears.filesystem.file_executable("/System/Index/bin/gobo-input-apply") then
   awful.spawn({ "/System/Index/bin/gobo-input-apply" }, false)
end

-- Rounded corners, except when a window fills the screen.
local function update_shape(c)
   if c.fullscreen or c.maximized then
      c.shape = gears.shape.rectangle
   else
      c.shape = beautiful.client_shape
   end
end
client.connect_signal("manage", update_shape)
client.connect_signal("property::maximized", update_shape)
client.connect_signal("property::fullscreen", update_shape)

client.connect_signal("focus", function(c) c.border_color = beautiful.border_focus end)
client.connect_signal("unfocus", function(c) c.border_color = beautiful.border_normal end)
client.connect_signal("property::maximized", adjust_border_width)


-- devmon (USB automounter, started in ~/.xinitrc) belongs to this session: stop it when
-- the desktop ends (not on a restart), so it unmounts the drives it mounted.
awesome.connect_signal("exit", function(restart)
   if not restart then
      screenshot.stop_recording()
      awful.spawn.with_shell("pkill -u \"$(id -u)\" -x devmon")
   end
end)
