-- Input (0.13.8): Mouse and Touchpad settings powered by xf86-input-libinput.
-- Per-user (no administrator password required): saved to ~/.config/goborefined/input.conf
-- and applied live via /System/Index/bin/gobo-input-apply.
local P = { id = "input", title = "Input", icon = "input-mouse" }

local DEFAULTS = {
   mouse_natural_scroll = 0,
   mouse_speed = 50,
   mouse_accel = 1,
   touchpad_natural_scroll = 0,
   touchpad_scroll_speed = 50,
   touchpad_tap_click = 1,
   touchpad_disable_typing = 1,
   touchpad_speed = 50,
   touchpad_accel = 1,
}

local function load_conf(C, path)
   local cfg = {}
   for k, v in pairs(DEFAULTS) do cfg[k] = v end
   local text = C.read(path) or ""
   for line in text:gmatch("[^\r\n]+") do
      local k, v = line:match("^([a-z_]+)=(%d+)$")
      if k and DEFAULTS[k] ~= nil then cfg[k] = tonumber(v) end
   end
   return cfg
end

local function save_and_apply(C, dir, path, cfg)
   C.GLib.mkdir_with_parents(dir, tonumber("0755", 8))
   local keys = {
      "mouse_natural_scroll", "mouse_speed", "mouse_accel",
      "touchpad_natural_scroll", "touchpad_scroll_speed",
      "touchpad_tap_click", "touchpad_disable_typing",
      "touchpad_speed", "touchpad_accel",
   }
   local lines = { "# GoboRefined input settings (managed by Settings > Devices > Input)" }
   for _, k in ipairs(keys) do
      table.insert(lines, string.format("%s=%d", k, math.floor(cfg[k] or DEFAULTS[k])))
   end
   local f = io.open(path .. ".new", "w")
   if f then
      f:write(table.concat(lines, "\n") .. "\n")
      f:close()
      os.rename(path .. ".new", path)
   end
   C.spawn({ "/System/Index/bin/gobo-input-apply" })
end

function P.build(C)
   local Gtk = C.Gtk
   local conf_dir = C.HOME .. "/.config/goborefined"
   local conf_path = conf_dir .. "/input.conf"
   local cfg = load_conf(C, conf_path)
   local loading = false

   local outer, box = C.page("Input",
      "Configure scroll direction, scroll speed, tapping, and pointer feel for connected devices. Saved for your account.")

   -- Detected pointer devices summary (updated dynamically by refresh_devices)
   local det_lbl = C.text("", "dim-label")
   box:pack_start(det_lbl, false, false, 0)

   local function apply()
      if loading then return end
      save_and_apply(C, conf_dir, conf_path, cfg)
   end

   local function make_switch_row(title, subtitle, key, on_change)
      local row = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 12, margin_top = 4, margin_bottom = 4 }
      local tbox = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 2 }
      tbox:pack_start(C.text(title), false, false, 0)
      if subtitle then tbox:pack_start(C.text(subtitle, "dim-label"), false, false, 0) end
      local sw = Gtk.Switch { active = (cfg[key] == 1), valign = Gtk.Align.CENTER }
      sw.on_notify["active"] = function()
         cfg[key] = sw.active and 1 or 0
         if on_change then on_change(sw.active) end
         apply()
      end
      row:pack_start(tbox, true, true, 0)
      row:pack_end(sw, false, false, 0)
      return row, sw
   end

   local function make_slider_row(title, subtitle, key, left_lbl, right_lbl)
      local wrap = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4, margin_top = 4, margin_bottom = 4 }
      local hdr = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 8 }
      hdr:pack_start(C.text(title), true, true, 0)
      local val_lbl = C.text(tostring(cfg[key]) .. "%", "dim-label")
      hdr:pack_end(val_lbl, false, false, 0)
      wrap:pack_start(hdr, false, false, 0)
      if subtitle then wrap:pack_start(C.text(subtitle, "dim-label"), false, false, 0) end

      local srow = Gtk.Box { orientation = Gtk.Orientation.HORIZONTAL, spacing = 8 }
      srow:pack_start(C.text(left_lbl, "dim-label"), false, false, 0)
      local adj = Gtk.Adjustment { value = cfg[key], lower = 0, upper = 100, step_increment = 5, page_increment = 10 }
      local sc = Gtk.Scale { orientation = Gtk.Orientation.HORIZONTAL, adjustment = adj, draw_value = false, hexpand = true }
      sc:add_mark(50, Gtk.PositionType.BOTTOM, nil)
      sc.on_value_changed = function()
         local v = math.floor(sc:get_value() + 0.5)
         cfg[key] = v
         val_lbl.label = tostring(v) .. "%"
         apply()
      end
      srow:pack_start(sc, true, true, 0)
      srow:pack_start(C.text(right_lbl, "dim-label"), false, false, 0)
      wrap:pack_start(srow, false, false, 0)
      return wrap, sc, val_lbl
   end

   -- Mouse section (shown only when a mouse is connected) ----------------------------------
   local mouse_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4 }
   mouse_box:pack_start(C.text("Mouse", "gobo-heading"), false, false, 6)
   local r_m_nat, sw_m_nat = make_switch_row(
      "Reverse scroll direction (natural scrolling)",
      "Scroll content in the direction of finger movement, independent of touchpad.",
      "mouse_natural_scroll"
   )
   local r_m_spd, sc_m_spd, lbl_m_spd = make_slider_row(
      "Pointer speed",
      "Adjusts how fast the mouse cursor moves across the screen.",
      "mouse_speed", "Slow", "Fast"
   )
   local r_m_acc, sw_m_acc = make_switch_row(
      "Pointer acceleration",
      "Faster hand movements move the cursor further; turn off for a flat 1:1 gaming response.",
      "mouse_accel"
   )
   mouse_box:pack_start(r_m_nat, false, false, 0)
   mouse_box:pack_start(r_m_spd, false, false, 0)
   mouse_box:pack_start(r_m_acc, false, false, 0)
   mouse_box:show_all()
   mouse_box.no_show_all = true
   box:pack_start(mouse_box, false, false, 0)

   -- Touchpad section (shown only when a touchpad is connected) ----------------------------
   local pad_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4 }
   pad_box:pack_start(C.text("Touchpad", "gobo-heading"), false, false, 10)
   local r_t_nat, sw_t_nat = make_switch_row(
      "Reverse scroll direction (natural scrolling)",
      "Two-finger scrolling moves content like a touchscreen, independent of mouse.",
      "touchpad_natural_scroll"
   )
   local r_t_scrl, sc_t_scrl, lbl_t_scrl = make_slider_row(
      "Scroll speed",
      "Controls how fast two-finger scrolling moves across the page.",
      "touchpad_scroll_speed", "Gentle", "Fast"
   )
   local r_t_tap, sw_t_tap = make_switch_row(
      "Tap to click",
      "One finger = left click, two fingers = right click, three fingers = middle click.",
      "touchpad_tap_click"
   )
   local r_t_dwt, sw_t_dwt = make_switch_row(
      "Disable while typing",
      "Ignores accidental palm brushes on the touchpad while you type.",
      "touchpad_disable_typing"
   )
   local r_t_spd, sc_t_spd, lbl_t_spd = make_slider_row(
      "Pointer speed",
      "Adjusts how fast the cursor moves with the touchpad.",
      "touchpad_speed", "Slow", "Fast"
   )
   local r_t_acc, sw_t_acc = make_switch_row(
      "Pointer acceleration",
      "Faster finger swipes cover more screen distance; turn off for a flat 1:1 response.",
      "touchpad_accel"
   )

   pad_box:pack_start(r_t_nat, false, false, 0)
   pad_box:pack_start(r_t_scrl, false, false, 0)
   pad_box:pack_start(r_t_tap, false, false, 0)
   pad_box:pack_start(r_t_dwt, false, false, 0)
   pad_box:pack_start(r_t_spd, false, false, 0)
   pad_box:pack_start(r_t_acc, false, false, 0)
   pad_box:show_all()
   pad_box.no_show_all = true
   box:pack_start(pad_box, false, false, 0)

   -- Empty state (shown only if neither mouse nor touchpad is detected) --------------------
   local empty_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4, margin_top = 8 }
   empty_box:pack_start(C.text("No mouse or touchpad is currently detected. Connect a device and click Refresh devices.", "dim-label"), false, false, 0)
   empty_box:show_all()
   empty_box.no_show_all = true
   box:pack_start(empty_box, false, false, 0)

   local function refresh_devices()
      local mice, pads = {}, {}
      local det = C.pread("/System/Index/bin/gobo-input-apply --detect 2>/dev/null")
      for line in det:gmatch("[^\r\n]+") do
         local kind, _, name = line:match("^(%u+)\t(%d+)\t(.+)$")
         if kind == "TOUCHPAD" then table.insert(pads, name)
         elseif kind == "MOUSE" then table.insert(mice, name) end
      end
      local det_parts = {}
      if #mice > 0 then table.insert(det_parts, "Mouse: " .. table.concat(mice, ", ")) end
      if #pads > 0 then table.insert(det_parts, "Touchpad: " .. table.concat(pads, ", ")) end
      det_lbl.label = (#det_parts > 0) and ("Connected — " .. table.concat(det_parts, "  ·  "))
         or "No pointer devices detected."
      mouse_box:set_visible(#mice > 0)
      pad_box:set_visible(#pads > 0)
      empty_box:set_visible(#mice == 0 and #pads == 0)
   end

   refresh_devices()

   -- Action buttons ------------------------------------------------------------------------
   local refresh_btn = C.button("Refresh devices", function()
      refresh_devices()
   end)
   local reset_btn = C.button("Reset to defaults", function()
      loading = true
      for k, v in pairs(DEFAULTS) do cfg[k] = v end
      sw_m_nat.active = (cfg.mouse_natural_scroll == 1)
      sc_m_spd:set_value(cfg.mouse_speed); lbl_m_spd.label = cfg.mouse_speed .. "%"
      sw_m_acc.active = (cfg.mouse_accel == 1)
      sw_t_nat.active = (cfg.touchpad_natural_scroll == 1)
      sc_t_scrl:set_value(cfg.touchpad_scroll_speed); lbl_t_scrl.label = cfg.touchpad_scroll_speed .. "%"
      sw_t_tap.active = (cfg.touchpad_tap_click == 1)
      sw_t_dwt.active = (cfg.touchpad_disable_typing == 1)
      sc_t_spd:set_value(cfg.touchpad_speed); lbl_t_spd.label = cfg.touchpad_speed .. "%"
      sw_t_acc.active = (cfg.touchpad_accel == 1)
      loading = false
      apply()
   end)
   box:pack_start(C.row(refresh_btn, reset_btn), false, false, 10)

   return outer
end

return P
