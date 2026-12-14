-- Rolling apps (0.11.2): optional self-updating app lanes (gobo-lane).
-- Keeps the system lean: install only the rolling apps you want (e.g. Google Chrome),
-- remove ones you do not want (including Firefox ESR), and plug/unplug custom lanes.
-- All mutating actions go through gobo-settings-helper.
local P = { id = "rolling", title = "Rolling apps", icon = "applications-internet" }

local function split_tabs(line)
   local out, pos = {}, 1
   while true do
      local i = line:find("\t", pos, true)
      if not i then
         out[#out + 1] = line:sub(pos)
         break
      end
      out[#out + 1] = line:sub(pos, i - 1)
      pos = i + 1
   end
   return out
end

local function list_lanes(C)
   local lanes = {}
   local raw = C.pread("/System/Index/bin/gobo-lane list 2>/dev/null")
   for line in raw:gmatch("[^\r\n]+") do
      local f = split_tabs(line)
      if f[1] and f[1] ~= "" then
         lanes[#lanes + 1] = {
            id           = f[1],
            name         = f[2] or f[1],
            summary      = f[3] or "",
            category     = f[4] or "Apps",
            kind         = f[5] or "",
            origin       = f[6] or "builtin",
            installed    = f[7] or "none",
            latest       = f[8] or "",
            auto         = f[9] or "on",
            undo         = f[10] or "",
            last_status  = f[11] or "",
            last_check   = f[12] or "",
            last_error   = f[13] or "",
            removable    = (f[14] ~= "no"),
            profile_hint = f[15] or "",
         }
      end
   end
   return lanes
end

function P.build(C)
   local Gtk = C.Gtk
   local outer, box = C.page("Rolling apps",
      "Optional official apps that update themselves independently of system releases. Install what you use and remove what you do not need.")
   local scroll, append, clear = C.output_view(160)
   local busy = false
   local list_box = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 10 }
   box:pack_start(list_box, false, false, 0)

   local refresh
   local function run(args, title, after)
      if busy then return end
      busy = true
      clear()
      append(title .. "\n")
      C.helper(args, nil, function(ok, out, code)
         busy = false
         if not ok and code ~= 0 and not out:match("\n") then append(C.clean_error(out) .. "\n") end
         if after then after(ok, out) end
      end, function(line) append(line .. "\n") end)
   end

   local function lane_state_text(L)
      if L.installed == "none" or L.installed == "" or L.installed == "unknown" then
         if L.latest ~= "" then
            return "Not installed  ·  Latest available: " .. L.latest
         end
         return "Not installed"
      end
      local st = "installed"
      if L.last_status == "up-to-date" then
         st = "up to date"
      elseif L.last_status == "update-available" and L.latest ~= "" then
         st = "update available (" .. L.latest .. ")"
      elseif L.last_status == "bad-signature" then
         st = "signature check failed"
      elseif L.last_error ~= "" then
         st = "could not check"
      end
      local parts = { "Installed: " .. L.installed .. " — " .. st }
      if L.last_check ~= "" then parts[#parts + 1] = "Last check: " .. L.last_check end
      if L.undo ~= "" then parts[#parts + 1] = "Previous kept: " .. L.undo end
      if L.last_error ~= "" then parts[#parts + 1] = "Error: " .. L.last_error end
      return table.concat(parts, "  ·  ")
   end

   refresh = function()
      for _, child in ipairs(list_box:get_children()) do list_box:remove(child) end
      local lanes = list_lanes(C)
      if #lanes == 0 then
         list_box:pack_start(C.text("No rolling app lanes found.", "dim-label"), false, false, 0)
         list_box:show_all()
         return
      end

      for _, L in ipairs(lanes) do
         local card = Gtk.Box { orientation = Gtk.Orientation.VERTICAL, spacing = 4, margin_bottom = 6 }
         local tag = (L.origin == "custom") and "  [custom lane]" or ""
         card:pack_start(C.text(L.name .. tag, "gobo-heading"), false, false, 0)
         if L.summary ~= "" then
            card:pack_start(C.text(L.summary, "dim-label"), false, false, 0)
         end
         card:pack_start(C.text(lane_state_text(L), "gobo-value"), false, false, 0)

         local installed = (L.installed ~= "none" and L.installed ~= "" and L.installed ~= "unknown")
         if installed then
            local ignore_toggle = false
            local auto_cb = Gtk.CheckButton { label = "Update " .. L.name .. " automatically (daily check)" }
            ignore_toggle = true
            auto_cb.active = (L.auto ~= "off")
            ignore_toggle = false
            auto_cb.sensitive = C.is_admin()
            auto_cb.on_toggled = function()
               if ignore_toggle then return end
               local want = auto_cb.active and "on" or "off"
               run({ "lane-auto", L.id, want }, "Saving " .. L.name .. " automatic update (" .. want .. ")...", function()
                  refresh()
               end)
            end
            card:pack_start(auto_cb, false, false, 0)

            local upd_btn = C.button("Check & update", function()
               run({ "lane-update", L.id }, "Checking upstream for " .. L.name .. " updates...", function()
                  refresh()
               end)
            end)
            upd_btn.sensitive = C.is_admin()

            local undo_btn = C.button("Undo last", function()
               if L.undo == "" then return end
               if not C.confirm("Switch " .. L.name .. " back to " .. L.undo .. "?", "Undo") then return end
               run({ "lane-undo", L.id }, "Switching " .. L.name .. " back to " .. L.undo .. "...", function()
                  refresh()
               end)
            end)
            undo_btn.sensitive = C.is_admin() and (L.undo ~= "")

            local btns = { upd_btn, undo_btn }
            if L.removable then
               local rem_btn = C.button("Remove", function()
                  local note = (L.profile_hint ~= "") and ("\nYour personal profile in " .. L.profile_hint .. " is kept.") or ""
                  if not C.confirm("Remove " .. L.name .. " from this computer?" .. note, "Remove") then return end
                  run({ "lane-remove", L.id }, "Removing " .. L.name .. "...", function()
                     refresh()
                  end)
               end)
               rem_btn.sensitive = C.is_admin()
               btns[#btns + 1] = rem_btn
            end
            card:pack_start(C.row(table.unpack(btns)), false, false, 0)
         else
            local inst_btn = C.button("Install " .. L.name, function()
               run({ "lane-install", L.id }, "Installing " .. L.name .. " (verifying upstream signature)...", function()
                  refresh()
               end)
            end, "suggested-action")
            inst_btn.sensitive = C.is_admin()

            local btns = { inst_btn }
            if L.origin == "custom" then
               local unplug_btn = C.button("Unplug lane", function()
                  if not C.confirm("Unplug custom lane '" .. L.id .. "' from /System/Settings/gobo-lanes/?", "Unplug") then return end
                  run({ "lane-unplug", L.id }, "Unplugging custom lane " .. L.id .. "...", function()
                     refresh()
                  end)
               end)
               unplug_btn.sensitive = C.is_admin()
               btns[#btns + 1] = unplug_btn
            end
            card:pack_start(C.row(table.unpack(btns)), false, false, 0)
         end
         list_box:pack_start(card, false, false, 0)
      end
      list_box:show_all()
   end

   -- Power-user section: plug in custom lanes ----------------------------------------------
   box:pack_start(C.text("Custom lanes (power users)", "gobo-heading"), false, false, 4)
   box:pack_start(C.text("Plug in any official signed APT app lane (.tar.gz / .tgz / .zip with lane.conf + signing-key.asc), or drop a folder into /System/Settings/gobo-lanes/.", "dim-label"), false, false, 0)
   local add_btn = C.button("Add custom lane...", function()
      local file = C.choose_file("Choose a rolling lane archive",
         "Lane archives (*.tar.gz, *.tgz, *.tar.xz, *.zip)",
         { "*.tar.gz", "*.tgz", "*.tar.xz", "*.zip" }, C.HOME .. "/Downloads")
      if not file then return end
      run({ "lane-add", file }, "Adding custom lane from " .. file .. "...", function()
         refresh()
      end)
   end)
   add_btn.sensitive = C.is_admin()
   local ref_btn = C.button("Refresh list", function() refresh() end)
   box:pack_start(C.row(add_btn, ref_btn), false, false, 0)

   box:pack_start(scroll, true, true, 0)
   if not C.is_admin() then
      box:pack_start(C.text("Installing, updating, removing, or plugging lanes requires an administrator account.", "dim-label"), false, false, 0)
   end
   refresh()
   return outer
end

return P
