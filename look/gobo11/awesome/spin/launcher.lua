-- A Start-style launcher: a popup above the taskbar with a search box and a
-- list of installed applications. Type to filter, Up/Down to choose, Enter to
-- start, Escape (or a click outside) to close. If nothing matches, Enter runs
-- what was typed as a command.
-- 0.11.3: bottom-left "List all apps" button expands into a 2-column scrollable
-- alphabetical directory of all installed apps (with mouse-wheel scrolling in both modes).

local awful = require("awful")
local wibox = require("wibox")
local gears = require("gears")
local beautiful = require("beautiful")
local menu_gen = require("menubar.menu_gen")
local popups = require("spin.popups")

local launcher = {}

local WIDTH, ROWS, ROW_H = 520, 8, 44
local ALL_WIDTH, ALL_COLS, ALL_ROWS = 740, 2, 10
local apps = {}        -- { name, cmdline, icon }
local matches = {}
local selected, offset = 1, 0
local all_mode = false
local popup, backdrop, prompt_box, list_layout, hint, all_btn_label
local on_power         -- callback for the power button
local allows           -- 0.9.1: function(entry) -> may this program be listed (Simple accounts)
local no_commands = false   -- 0.9.1: never run typed text as a command (Simple accounts)
local on_launch, on_context, on_hide   -- 0.9.6: start an app (counted), right click on an app, closed
local open = false

local function p() return beautiful.palette end

local function load_apps()
   menu_gen.generate(function(entries)
      local seen, list = {}, {}
      for _, e in ipairs(entries) do
         if e.name and e.cmdline and not seen[e.name] and (not allows or allows(e)) then
            seen[e.name] = true
            table.insert(list, { name = e.name, cmdline = e.cmdline, icon = e.icon })
         end
      end
      -- 0.8.1: the display settings (LXRandR calls itself "Monitor Settings") under the name
      -- the dots menu uses
      if not seen["Displays"] and not no_commands then
         table.insert(list, { name = "Displays", cmdline = "lxrandr", icon = nil })
      end
      table.sort(list, function(a, b) return a.name:lower() < b.name:lower() end)
      apps = list
   end)
end

-- the apps whose name matches `query` (names starting with it first, then names containing it;
-- both in alphabetical order). 0.10.6: also used by the start menu panel's search box.
function launcher.find(query)
   query = (query or ""):lower()
   local starts, contains = {}, {}
   for _, app in ipairs(apps) do
      local at = app.name:lower():find(query, 1, true)
      if at == 1 then table.insert(starts, app)
      elseif at then table.insert(contains, app) end
   end
   for _, app in ipairs(contains) do table.insert(starts, app) end
   return starts
end

local function cur_cols() return all_mode and ALL_COLS or 1 end
local function cur_rows() return all_mode and ALL_ROWS or ROWS end
local function cur_page_size() return cur_cols() * cur_rows() end

local function place_popup()
   if not popup then return end
   local s = awful.screen.focused()
   local wa = s.workarea
   local w = all_mode and ALL_WIDTH or WIDTH
   local rows = cur_rows()
   local h = 62 + rows * (ROW_H + 2) + 16 + 56
   popup.width = w
   popup.height = h
   popup.x = wa.x + math.floor((wa.width - w) / 2)
   popup.y = wa.y + wa.height - h - 10
end

local function filter(query)
   query = query or ""
   matches = launcher.find(query)
   if query ~= "" and #matches == 0 and not no_commands then
      table.insert(matches, { name = "Run command: " .. query, cmdline = query, shell = true })
   end
   selected, offset = 1, 0
end

local function start(app)
   launcher.hide()
   if not app then return end
   if app.shell then awful.spawn.with_shell(app.cmdline)
   elseif on_launch then on_launch(app)
   else awful.spawn(app.cmdline) end
end

local redraw

local function make_app_cell(idx, app, cell_w)
   local row = wibox.widget {
      {
         {
            {
               image = app.icon or beautiful.default_app_icon,
               forced_width = 28, forced_height = 28,
               widget = wibox.widget.imagebox,
            },
            {
               text = app.name, font = beautiful.font, ellipsize = "end",
               widget = wibox.widget.textbox,
            },
            spacing = 12,
            layout = wibox.layout.fixed.horizontal,
         },
         left = 12, right = 12, top = 8, bottom = 8,
         widget = wibox.container.margin,
      },
      forced_width = cell_w,
      forced_height = ROW_H,
      bg = (idx == selected) and beautiful.active_bg or nil,
      shape = beautiful.button_shape,
      widget = wibox.container.background,
   }
   row:connect_signal("mouse::enter", function()
      if selected ~= idx then selected = idx; redraw() end
   end)
   row:buttons(gears.table.join(
      awful.button({}, 1, function() start(app) end),
      -- 0.9.6: "Pin to start" / "Unpin from start" (not for "Run command: ...")
      awful.button({}, 3, function() if on_context and not app.shell then on_context(app) end end)))
   return row
end

redraw = function()
   list_layout:reset()
   local cols = cur_cols()
   local rows = cur_rows()
   local page = cols * rows
   local inner_w = (all_mode and ALL_WIDTH or WIDTH) - 28
   local cell_w = math.floor((inner_w - (cols - 1) * 6) / cols)

   if cols == 1 then
      for i = offset + 1, math.min(offset + rows, #matches) do
         list_layout:add(make_app_cell(i, matches[i], inner_w))
      end
   else
      for r = 0, rows - 1 do
         local line = wibox.layout.fixed.horizontal()
         line.spacing = 6
         local any = false
         for c = 0, cols - 1 do
            local idx = offset + r * cols + c + 1
            if idx <= #matches then
               line:add(make_app_cell(idx, matches[idx], cell_w))
               any = true
            end
         end
         if any then list_layout:add(line) end
      end
   end

   if all_btn_label then
      all_btn_label.text = all_mode and "Back to search" or "List all apps"
   end
   if #matches == 0 then
      hint.text = "No applications found"
   elseif all_mode then
      if #matches > page then
         hint.text = string.format("All apps (%d)  -  %d-%d  (Scroll / Up / Down)",
            #matches, offset + 1, math.min(offset + page, #matches))
      else
         hint.text = string.format("All apps (%d)", #matches)
      end
   else
      hint.text = (#matches > rows)
         and string.format("%d of %d  -  Up/Down or scroll", selected, #matches)
         or ""
   end
end

local function clamp_offset()
   local cols = cur_cols()
   local page = cur_page_size()
   if selected <= offset then
      offset = math.floor((selected - 1) / cols) * cols
   elseif selected > offset + page then
      offset = (math.floor((selected - 1) / cols) - cur_rows() + 1) * cols
   end
   local max_off = math.max(0, math.ceil(#matches / cols) * cols - page)
   offset = math.max(0, math.min(max_off, offset))
end

local function move(delta)
   if #matches == 0 then return end
   selected = math.max(1, math.min(#matches, selected + delta))
   clamp_offset()
   redraw()
end

local function scroll_rows(row_delta)
   if #matches == 0 then return end
   local cols = cur_cols()
   local page = cur_page_size()
   local max_off = math.max(0, math.ceil(#matches / cols) * cols - page)
   offset = math.max(0, math.min(max_off, offset + row_delta * cols))
   if selected <= offset then selected = offset + 1
   elseif selected > offset + page then selected = math.min(#matches, offset + page) end
   redraw()
end

local function set_all_mode(want)
   all_mode = want
   if all_mode then
      matches = launcher.find("")
      selected, offset = 1, 0
   else
      filter("")
   end
   place_popup()
   redraw()
end

local function build()
   prompt_box = wibox.widget.textbox()
   prompt_box.font = beautiful.font
   list_layout = wibox.layout.fixed.vertical()
   list_layout.spacing = 2
   hint = wibox.widget.textbox()
   hint.font = beautiful.font_small

   -- 0.11.3: bottom-left "List all apps" toggle button (replaces static username)
   all_btn_label = wibox.widget { text = "List all apps", font = beautiful.font, widget = wibox.widget.textbox }
   local all_btn = wibox.widget {
      {
         all_btn_label,
         left = 10, right = 10, top = 7, bottom = 7,
         widget = wibox.container.margin,
      },
      shape = beautiful.button_shape,
      widget = wibox.container.background,
   }
   all_btn:connect_signal("mouse::enter", function() all_btn.bg = beautiful.hover_bg end)
   all_btn:connect_signal("mouse::leave", function() all_btn.bg = nil end)
   all_btn:buttons(awful.button({}, 1, function() set_all_mode(not all_mode) end))

   local power = wibox.widget {
      {
         { image = beautiful.power_icon, forced_width = 22, forced_height = 22, widget = wibox.widget.imagebox },
         margins = 9, widget = wibox.container.margin,
      },
      shape = beautiful.button_shape,
      widget = wibox.container.background,
   }
   power:connect_signal("mouse::enter", function() power.bg = beautiful.hover_bg end)
   power:connect_signal("mouse::leave", function() power.bg = nil end)
   power:buttons(awful.button({}, 1, function()
      launcher.hide()
      if on_power then on_power() end
   end))

   local height = 62 + ROWS * (ROW_H + 2) + 16 + 56
   popup = wibox({
      width = WIDTH, height = height, ontop = true, visible = false,
      bg = beautiful.menu_bg_normal, fg = beautiful.fg_normal,
      border_width = 1, border_color = beautiful.menu_border_color,
      shape = function(cr, w, h) gears.shape.rounded_rect(cr, w, h, 10) end,
      type = "popup_menu",
   })
   popup:buttons(gears.table.join(
      awful.button({}, 4, function() scroll_rows(-1) end),
      awful.button({}, 5, function() scroll_rows(1) end)))
   popup:setup {
      {
         {
            { -- search box
               {
                  {
                     { text = "Search: ", font = beautiful.font, widget = wibox.widget.textbox },
                     prompt_box,
                     layout = wibox.layout.fixed.horizontal,
                  },
                  left = 14, right = 14, top = 9, bottom = 9,
                  widget = wibox.container.margin,
               },
               bg = p().surface2, shape = beautiful.button_shape,
               shape_border_width = 1, shape_border_color = p().border,
               forced_height = 40,
               widget = wibox.container.background,
            },
            { list_layout, top = 10, widget = wibox.container.margin },
            layout = wibox.layout.fixed.vertical,
         },
         nil,
         { -- footer: "List all apps", scroll hint, power button
            {
               all_btn,
               { hint, halign = "center", widget = wibox.container.place },
               power,
               layout = wibox.layout.align.horizontal,
            },
            top = 8,
            widget = wibox.container.margin,
         },
         layout = wibox.layout.align.vertical,
      },
      left = 14, right = 14, top = 14, bottom = 10,
      widget = wibox.container.margin,
   }

   -- A transparent sheet behind the popup: a click anywhere outside closes it (and a click
   -- on a window focuses that window).
   backdrop = popups.backdrop(function() launcher.hide() end, nil, function() return popup ~= nil and popup.visible end)
end

local prompt_grabber   -- the search prompt's awful.keygrabber function while it runs

function launcher.hide()
   if not open then return end
   open = false
   all_mode = false
   if on_hide then pcall(on_hide) end
   popup.visible = false
   backdrop.visible = false
   -- Stop exactly the search prompt's grabber. 0.5 called awful.keygrabber.stop() without
   -- an argument, which removes the OLDEST grabber on awful's stack, not the newest: with
   -- the category menu open underneath, the menu's grabber was removed and the hidden
   -- prompt kept the keyboard, so no window could get keys any more.
   if prompt_grabber then
      awful.keygrabber.stop(prompt_grabber)
      prompt_grabber = nil
   end
end

function launcher.show()
   if not popup then build() end
   if open then launcher.hide(); return end
   popups.close_all("launcher")
   open = true
   all_mode = false
   local s = awful.screen.focused()
   backdrop:geometry(s.geometry)
   place_popup()
   filter("")
   redraw()
   backdrop.show_on(s)
   popup.visible = true

   -- awful.prompt does not hand out its keygrabber: note it as it is registered.
   local run = awful.keygrabber.run
   awful.keygrabber.run = function(g) prompt_grabber = g; return run(g) end
   local ok, err = pcall(awful.prompt.run, {
      prompt = "",
      textbox = prompt_box,
      bg_cursor = beautiful.accent,
      changed_callback = function(input)
         if all_mode and input ~= "" then
            all_mode = false
            place_popup()
         end
         filter(input)
         redraw()
      end,
      keypressed_callback = function(_, key)
         local cols = cur_cols()
         if key == "Down" then move(cols)
         elseif key == "Up" then move(-cols)
         elseif key == "Right" and all_mode then move(1)
         elseif key == "Left" and all_mode then move(-1)
         elseif key == "Next" then move(cur_page_size())
         elseif key == "Prior" then move(-cur_page_size()) end
      end,
      exe_callback = function() start(matches[selected]) end,
      done_callback = function() launcher.hide() end,
   })
   awful.keygrabber.run = run
   if not ok then launcher.hide(); error(err) end
end

function launcher.toggle() launcher.show() end

-- the names the search can find (lab tests, 0.9.1)
function launcher.app_names()
   local names = {}
   for _, app in ipairs(apps) do table.insert(names, app.name) end
   return names
end
function launcher.matches_for(query)
   filter(query)
   local names = {}
   for _, app in ipairs(matches) do table.insert(names, app.name) end
   return names
end

-- centre of the power button on screen (lab input tests)
function launcher.power_xy()
   if not open then return nil end
   return { x = popup.x + popup.width - 14 - 20, y = popup.y + popup.height - 10 - 20 }
end

-- 0.10.6: read the list again (start menu editor, AppImage install; rc.lua's spin_menu_reload)
function launcher.reload() load_apps() end

function launcher.setup(args)
   on_power = args and args.on_power
   allows = args and args.allows
   no_commands = (args and args.no_commands) == true
   on_launch = args and args.on_launch
   on_context = args and args.on_context
   on_hide = args and args.on_hide
   load_apps()
   popups.register("launcher", launcher.hide)
end

return launcher
