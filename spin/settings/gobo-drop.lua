-- gobo-drop.lua — Wi-Fi File Drop GUI for GoboRefined (GTK 3 + Cairo QR code).
-- Starts a local Python HTTP server (gobo-drop-server) sharing ~/Downloads (or any chosen
-- folder), opens TCP port 8090 in gobo-firewall while active, and displays a scannable QR
-- code + URL so phones and other devices on the same Wi-Fi/hotspot can upload and download
-- files in their browser with zero external internet required.

package.path = "/Programs/GoboSpin/Current/share/gobo-settings/?.lua;" .. package.path

local lgi   = require("lgi")
local Gtk   = lgi.require("Gtk", "3.0")
local Gdk   = lgi.require("Gdk", "3.0")
local GLib  = lgi.require("GLib", "2.0")
local Gio   = lgi.require("Gio", "2.0")
local Pango = lgi.require("Pango", "1.0")
local qrcode = require("qrcode")

local PORT = 8090
local SERVER_BIN = "/System/Index/bin/gobo-drop-server"
local HELPER_BIN = "/System/Index/bin/gobo-settings-helper"

local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end
local function pread(cmd)
   local f = io.popen(cmd .. " 2>/dev/null", "r")
   if not f then return "" end
   local out = f:read("*a") or ""
   f:close()
   return out
end

local IS_ROOT = (trim(pread("id -u")) == "0")

local function fmt_bytes(n)
   n = tonumber(n) or 0
   if n < 1024 then return string.format("%d B", n) end
   local units = { "KB", "MB", "GB", "TB" }
   local u = 0
   while n >= 1024 and u < #units do
      n = n / 1024
      u = u + 1
   end
   if n >= 100 then return string.format("%.0f %s", n, units[u])
   elseif n >= 10 then return string.format("%.1f %s", n, units[u])
   else return string.format("%.2f %s", n, units[u]) end
end

local function list_lan_ips()
   local out = pread("ip -4 -o addr show scope global")
   local list = {}
   for line in out:gmatch("[^\n]+") do
      local iface, ip = line:match("^%d+:%s+([^%s]+)%s+inet%s+([%d%.]+)/")
      if iface and ip and not ip:match("^127%.") and not ip:match("^169%.254%.") then
         local score = 2
         if iface:match("^wl") then score = 0
         elseif iface:match("^en") or iface:match("^eth") then score = 1 end
         list[#list + 1] = { iface = iface, ip = ip, score = score }
      end
   end
   table.sort(list, function(a, b)
      if a.score ~= b.score then return a.score < b.score end
      return a.iface < b.iface
   end)
   return list
end

local function default_folder()
   if arg and arg[1] and arg[1] ~= "" and GLib.file_test(arg[1], "IS_DIR") then
      return arg[1]
   end
   local home = os.getenv("HOME") or "/tmp"
   local dl = home .. "/Downloads"
   if GLib.file_test(dl, "IS_DIR") then return dl end
   return home
end

local function fw_port(action)
   if IS_ROOT then
      os.execute(HELPER_BIN .. " drop-port " .. action .. " >/dev/null 2>&1")
   else
      os.execute("sudo -n " .. HELPER_BIN .. " drop-port " .. action .. " >/dev/null 2>&1")
   end
end

-- Simple JSON field extractor for flat single-line JSON emitted by gobo-drop-server
local function json_str(line, key)
   return line:match('"' .. key .. '"%s*:%s*"([^"]*)"')
end
local function json_num(line, key)
   return tonumber(line:match('"' .. key .. '"%s*:%s*(%d+)'))
end

local css = Gtk.CssProvider()
css:load_from_data([[
   .drop-title { font-size: 16px; font-weight: 700; }
   .drop-url { font-size: 15px; font-weight: 700; font-family: "JetBrains Mono", monospace; }
   .drop-card { border-radius: 10px; padding: 12px; background: alpha(@theme_fg_color, 0.05); }
   .drop-status-on { color: #38c172; font-weight: 700; }
   .drop-status-off { color: alpha(@theme_fg_color, 0.55); font-weight: 600; }
]])
Gtk.StyleContext.add_provider_for_screen(
   Gdk.Screen.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
)

local win = Gtk.Window {
   title = "Wi-Fi File Drop",
   default_width = 560,
   default_height = 460,
   border_width = 16,
   icon_name = "network-wireless",
}
win:set_wmclass("gobo-drop", "Gobo-drop")

local root = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 12 }
win:add(root)

-- State
local shared_dir = default_folder()
local server_proc = nil
local server_gen = 0
local running = false
local setting_switch = false
local ips = list_lan_ips()
local selected_idx = 1

-- Header row: icon + title + switch
local hdr = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 10 }
local title_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 2 }
local title_lbl = Gtk.Label { label = "Wi-Fi File Drop", xalign = 0 }
title_lbl:get_style_context():add_class("drop-title")
local status_lbl = Gtk.Label { label = "Stopped", xalign = 0 }
status_lbl:get_style_context():add_class("drop-status-off")
title_box:pack_start(title_lbl, false, false, 0)
title_box:pack_start(status_lbl, false, false, 0)
hdr:pack_start(title_box, true, true, 0)

local sw = Gtk.Switch { valign = Gtk.Align.CENTER }
hdr:pack_end(sw, false, false, 0)
root:pack_start(hdr, false, false, 0)

-- Folder bar
local folder_row = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 8 }
local folder_lbl = Gtk.Label { label = "Folder: " .. shared_dir, xalign = 0, ellipsize = Pango.EllipsizeMode.MIDDLE }
local btn_choose = Gtk.Button { label = "Change folder..." }
local btn_open = Gtk.Button { label = "Open folder" }
folder_row:pack_start(folder_lbl, true, true, 0)
folder_row:pack_end(btn_open, false, false, 0)
folder_row:pack_end(btn_choose, false, false, 0)
root:pack_start(folder_row, false, false, 0)

-- Main card: QR on the left, URL + instructions on the right
local card = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 16 }
card:get_style_context():add_class("drop-card")
root:pack_start(card, false, false, 0)

local qr_holder = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4, valign = Gtk.Align.CENTER }
card:pack_start(qr_holder, false, false, 0)

local info_col = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 8, valign = Gtk.Align.CENTER }
card:pack_start(info_col, true, true, 0)

local url_lbl = Gtk.Label { label = "", xalign = 0, selectable = true }
url_lbl:get_style_context():add_class("drop-url")
info_col:pack_start(url_lbl, false, false, 0)

local iface_row = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 8 }
local iface_combo = Gtk.ComboBoxText()
local btn_refresh_net = Gtk.Button { label = "Refresh IP" }
iface_row:pack_start(iface_combo, true, true, 0)
iface_row:pack_end(btn_refresh_net, false, false, 0)
info_col:pack_start(iface_row, false, false, 0)

local btn_copy = Gtk.Button { label = "Copy link", halign = Gtk.Align.START }
info_col:pack_start(btn_copy, false, false, 0)

local hint_lbl = Gtk.Label {
   label = "Scan the QR code with your phone or type the address in any browser on the same Wi-Fi or hotspot. No external network needed.",
   xalign = 0,
   wrap = true,
   max_width_chars = 36,
}
hint_lbl:get_style_context():add_class("dim-label")
info_col:pack_start(hint_lbl, false, false, 0)

local fw_lbl = Gtk.Label {
   label = "Port " .. PORT .. " opens while active and closes automatically when stopped or closed.",
   xalign = 0,
   wrap = true,
   max_width_chars = 36,
}
fw_lbl:get_style_context():add_class("dim-label")
info_col:pack_start(fw_lbl, false, false, 0)

-- Activity log
local log_hdr = Gtk.Label { label = "Transfer activity", xalign = 0 }
log_hdr:get_style_context():add_class("dim-label")
root:pack_start(log_hdr, false, false, 0)

local log_buf = Gtk.TextBuffer()
local log_view = Gtk.TextView {
   buffer = log_buf,
   editable = false,
   cursor_visible = false,
   wrap_mode = Gtk.WrapMode.WORD_CHAR,
   left_margin = 8,
   right_margin = 8,
   top_margin = 6,
   bottom_margin = 6,
}
local sc = Gtk.ScrolledWindow {
   shadow_type = Gtk.ShadowType.IN,
   min_content_height = 110,
   vexpand = true,
}
sc:add(log_view)
root:pack_start(sc, true, true, 0)

local function append_log(msg)
   local iter = log_buf:get_end_iter()
   log_buf:insert(iter, msg .. "\n", -1)
   local mark = log_buf:create_mark(nil, log_buf:get_end_iter(), false)
   log_view:scroll_to_mark(mark, 0, false, 0, 1)
   log_buf:delete_mark(mark)
end

local function current_url()
   local entry = ips[selected_idx]
   if not entry then return nil end
   return string.format("http://%s:%d/", entry.ip, PORT)
end

local function make_qr_widget(payload)
   local mat, n = qrcode.encode(payload)
   if not mat then return nil end
   local quiet = 3
   local total = n + quiet * 2
   local scale = math.max(4, math.floor(196 / total))
   local px = total * scale
   local da = Gtk.DrawingArea { width_request = px, height_request = px }
   da.on_draw = function(_, cr)
      cr:set_source_rgb(1, 1, 1)
      cr:rectangle(0, 0, px, px)
      cr:fill()
      cr:set_source_rgb(0, 0, 0)
      for y = 1, n do
         for x = 1, n do
            if mat[y][x] then
               cr:rectangle((x - 1 + quiet) * scale, (y - 1 + quiet) * scale, scale, scale)
            end
         end
      end
      cr:fill()
      return false
   end
   return da
end

local function clear_box(b)
   for _, child in ipairs(b:get_children()) do
      b:remove(child)
   end
end

local function update_qr_and_url()
   clear_box(qr_holder)
   local url = current_url()
   if running and url then
      local da = make_qr_widget(url)
      if da then qr_holder:pack_start(da, false, false, 0) end
      url_lbl.label = url
      btn_copy.sensitive = true
   elseif not url then
      local ph = Gtk.Label {
         label = "No network\nconnected",
         justify = Gtk.Justification.CENTER,
         width_request = 180,
         height_request = 180,
      }
      ph:get_style_context():add_class("dim-label")
      qr_holder:pack_start(ph, false, false, 0)
      url_lbl.label = "Connect to Wi-Fi, Ethernet, or Hotspot"
      btn_copy.sensitive = false
   else
      local ph = Gtk.Label {
         label = "Server is off\n\nFlip the switch\nto start",
         justify = Gtk.Justification.CENTER,
         width_request = 180,
         height_request = 180,
      }
      ph:get_style_context():add_class("dim-label")
      qr_holder:pack_start(ph, false, false, 0)
      url_lbl.label = url .. " (stopped)"
      btn_copy.sensitive = false
   end
   qr_holder:show_all()
end

local updating_combo = false
local function refresh_ips()
   local prev_ip = ips[selected_idx] and ips[selected_idx].ip or nil
   ips = list_lan_ips()
   selected_idx = 1
   updating_combo = true
   iface_combo:remove_all()
   for i, e in ipairs(ips) do
      iface_combo:append_text(e.iface .. " (" .. e.ip .. ")")
      if prev_ip and e.ip == prev_ip then selected_idx = i end
   end
   if #ips > 0 then
      iface_combo:set_active(selected_idx - 1)
      iface_combo.sensitive = #ips > 1
   else
      iface_combo:append_text("No LAN IP detected")
      iface_combo:set_active(0)
      iface_combo.sensitive = false
   end
   updating_combo = false
   update_qr_and_url()
end

local function set_status(is_on, text)
   running = is_on
   status_lbl.label = text
   local sc_ctx = status_lbl:get_style_context()
   sc_ctx:remove_class("drop-status-on")
   sc_ctx:remove_class("drop-status-off")
   sc_ctx:add_class(is_on and "drop-status-on" or "drop-status-off")
   setting_switch = true
   sw.active = is_on
   sw.state = is_on
   setting_switch = false
   update_qr_and_url()
end

local function stop_server()
   server_gen = server_gen + 1
   local proc = server_proc
   server_proc = nil
   if proc then
      pcall(function() proc:send_signal(15) end)
      pcall(function() proc:force_exit() end)
   end
   fw_port("close")
   if running then
      append_log("[" .. os.date("%H:%M:%S") .. "] Server stopped; firewall port " .. PORT .. " closed.")
   end
   set_status(false, "Stopped")
end

local function start_server()
   stop_server()
   refresh_ips()
   fw_port("open")
   local gen = server_gen
   local launcher = Gio.SubprocessLauncher.new({ "STDOUT_PIPE", "STDERR_MERGE" })
   launcher:setenv("PYTHONUNBUFFERED", "1", true)
   local proc, err = launcher:spawnv({ SERVER_BIN, "--dir", shared_dir, "--port", tostring(PORT) })
   if not proc then
      fw_port("close")
      append_log("ERROR: Could not launch gobo-drop-server: " .. tostring(err))
      set_status(false, "Failed to start")
      return
   end
   server_proc = proc
   local stream = Gio.DataInputStream.new(proc:get_stdout_pipe())
   local function next_line()
      stream:read_line_async(GLib.PRIORITY_DEFAULT, nil, function(s, res)
         local line = s:read_line_finish_utf8(res)
         if gen ~= server_gen then return end
         if line then
            local ev = json_str(line, "event")
            if ev == "ready" then
               set_status(true, "Running — ready to receive & send")
               append_log("[" .. os.date("%H:%M:%S") .. "] Sharing " .. shared_dir .. " on port " .. PORT)
            elseif ev == "upload_done" then
               local nm = json_str(line, "name") or "file"
               local sz = fmt_bytes(json_num(line, "size"))
               local cl = json_str(line, "client") or "?"
               local tm = json_str(line, "time") or os.date("%H:%M:%S")
               append_log("[" .. tm .. "] Received: " .. nm .. " (" .. sz .. ") from " .. cl)
            elseif ev == "upload_fail" then
               local nm = json_str(line, "name") or "file"
               local rsn = json_str(line, "reason") or "error"
               append_log("[" .. os.date("%H:%M:%S") .. "] Upload failed (" .. nm .. "): " .. rsn)
            elseif ev == "download" then
               local nm = json_str(line, "name") or "file"
               local sz = fmt_bytes(json_num(line, "size"))
               local cl = json_str(line, "client") or "?"
               local tm = json_str(line, "time") or os.date("%H:%M:%S")
               append_log("[" .. tm .. "] Sent: " .. nm .. " (" .. sz .. ") to " .. cl)
            elseif ev == "error" then
               local msg = json_str(line, "message") or "Unknown error"
               append_log("ERROR: " .. msg)
               stop_server()
               return
            end
            next_line()
         else
            if running and gen == server_gen then stop_server() end
         end
      end)
   end
   next_line()
end

-- Signals
sw.on_state_set = function(_, want)
   if setting_switch then return true end
   if want then start_server() else stop_server() end
   return true
end

iface_combo.on_changed = function()
   if updating_combo then return end
   local idx = iface_combo:get_active()
   if idx >= 0 and ips[idx + 1] then
      selected_idx = idx + 1
      update_qr_and_url()
   end
end

btn_refresh_net.on_clicked = function()
   refresh_ips()
end

btn_copy.on_clicked = function()
   local url = current_url()
   if not url then return end
   local cb = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
   cb:set_text(url, -1)
   cb:store()
   btn_copy.label = "Copied!"
   GLib.timeout_add_seconds(GLib.PRIORITY_DEFAULT, 2, function()
      btn_copy.label = "Copy link"
      return false
   end)
end

btn_open.on_clicked = function()
   pcall(GLib.spawn_async, nil, { "pcmanfm", shared_dir }, nil, { "SEARCH_PATH" }, nil)
end

btn_choose.on_clicked = function()
   local dlg = Gtk.FileChooserDialog {
      title = "Choose folder to share",
      transient_for = win,
      action = Gtk.FileChooserAction.SELECT_FOLDER,
   }
   dlg:add_button("Cancel", Gtk.ResponseType.CANCEL)
   dlg:add_button("Select", Gtk.ResponseType.ACCEPT)
   dlg:set_current_folder(shared_dir)
   if dlg:run() == Gtk.ResponseType.ACCEPT then
      local chosen = dlg:get_filename()
      if chosen and chosen ~= "" and chosen ~= shared_dir then
         shared_dir = chosen
         folder_lbl.label = "Folder: " .. shared_dir
         if running then start_server() end
      end
   end
   dlg:destroy()
end

win.on_destroy = function()
   stop_server()
   Gtk.main_quit()
end

win:show_all()
start_server()
Gtk.main()
