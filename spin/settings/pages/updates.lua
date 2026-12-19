-- Updates (0.11.3): System A/B updates and Kernel LTS status.
-- All mutating actions go through gobo-settings-helper.
local P = { id = "updates", title = "Updates", icon = "system-software-update" }

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }

local function read_kv(C, cmd)
   local s = {}
   local out = C.pread(cmd)
   for line in out:gmatch("[^\r\n]+") do
      local k, v = line:match("^([a-z_]+)=(.*)$")
      if k then s[k] = v end
   end
   return s
end

local function fmt_eol(ymd)
   local y, m = tostring(ymd or ""):match("^(%d%d%d%d)%-(%d%d)")
   if y and m then
      local mn = MONTHS[tonumber(m)]
      if mn then return mn .. " " .. y end
   end
   return ymd or ""
end

function P.build(C)
   local Gtk = C.Gtk
   local outer, box = C.page("System updates")
   local version = C.trim(C.read("/Programs/GoboSpin/Current/share/spin-version") or "?"):match("^[^\n]*")
   local scroll, append, clear = C.output_view(180)
   local busy = false
   local restart_btn, online_btn
   local latest_ver_avail, latest_size_str, latest_bytes_avail = "", "", 0

   local function fmt_bytes(b)
      local n = tonumber(b or "")
      if not n or n <= 0 then return "" end
      if n >= 1073741824 then return string.format("%.2f GB", n / 1073741824) end
      return string.format("%.0f MB", n / 1048576)
   end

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

   -- Compact system & kernel status overview -----------------------------------------------
   local overview = Gtk.Grid { row_spacing = 6, column_spacing = 14, margin_bottom = 6 }
   local ov_system = C.text("", "gobo-value")
   local ov_kernel = C.text("", "gobo-value")
   overview:attach(C.text("System", "dim-label"), 0, 0, 1, 1)
   overview:attach(ov_system, 1, 0, 1, 1)
   overview:attach(C.text("Kernel", "dim-label"), 0, 1, 1, 1)
   overview:attach(ov_kernel, 1, 1, 1, 1)
   box:pack_start(overview, false, false, 0)

   local sys_detail = C.text("", "dim-label")

   local function refresh_status()
      local sst = read_kv(C, "/System/Index/bin/gobo-update-check status")
      local s_inst = (sst.system_installed and sst.system_installed ~= "") and sst.system_installed or version
      local s_state = "not checked yet"
      if sst.last_status == "up-to-date" then
         s_state = "up to date"
      elseif sst.last_status == "update-available" and sst.latest_version and sst.latest_version ~= "" then
         s_state = "update available: " .. sst.latest_version
      elseif sst.last_status == "offline" then
         s_state = "could not check (offline)"
      elseif sst.last_status == "bad-signature" then
         s_state = "update index rejected (bad signature)"
      end
      ov_system.label = "GoboRefined " .. s_inst .. " — " .. s_state

      local k_ver = (sst.kernel_running and sst.kernel_running ~= "") and sst.kernel_running or C.trim(C.pread("uname -r")):gsub("%-.*", "")
      local k_eol = fmt_eol(sst.kernel_eol)
      if k_eol ~= "" then
         ov_kernel.label = k_ver .. " — LTS supported until " .. k_eol
      else
         ov_kernel.label = k_ver
      end

      local sparts = {}
      if sst.last_check and sst.last_check ~= "" then
         sparts[#sparts + 1] = "Last check: " .. sst.last_check
      end
      if sst.last_status == "update-available" and sst.latest_notes and sst.latest_notes ~= "" then
         sparts[#sparts + 1] = sst.latest_notes
      elseif sst.last_error and sst.last_error ~= "" then
         sparts[#sparts + 1] = sst.last_error
      end
      sys_detail.label = #sparts > 0 and table.concat(sparts, "  ·  ") or "Checks signed index.json from files.goborefined.org."

      latest_ver_avail = (sst.last_status == "update-available" and sst.latest_version) or ""
      latest_bytes_avail = tonumber(sst.latest_bytes or "") or 0
      latest_size_str = fmt_bytes(sst.latest_bytes)
      if online_btn then
         if latest_ver_avail ~= "" then
            local lbl = "Download & install " .. latest_ver_avail
            if latest_size_str ~= "" then lbl = lbl .. " (" .. latest_size_str .. ")" end
            online_btn.label = lbl
            online_btn.sensitive = C.is_admin()
            online_btn:show()
         else
            online_btn.sensitive = false
            online_btn:hide()
         end
      end
   end

   -- System (A/B slots) --------------------------------------------------------------------
   box:pack_start(C.text("System (GoboRefined A/B)", "gobo-heading"), false, false, 4)
   box:pack_start(sys_detail, false, false, 0)
   box:pack_start(C.text("GoboRefined keeps two versions of the system (A and B). An update becomes the version that is not running; the computer starts it after the next restart. If it does not start, the computer goes back to the other version by itself.", "dim-label"), false, false, 0)
   local avail = C.pread("df -h --output=avail /System/Data"):match("\n%s*(%S+)")
   if avail then
      box:pack_start(C.text("Free on the disk: about " .. avail .. " (shared by the system versions and your files)", "dim-label"), false, false, 0)
   end

   local check_sys = C.button("Check for system updates", function()
      run({ "update-check" }, "Checking signed release index...", function()
         refresh_status()
      end)
   end)
   check_sys.sensitive = C.is_admin()

   online_btn = C.button("Download & install update", function()
      if latest_ver_avail == "" then return end
      -- 0.13.7: low disk space guard before downloading a ~2.7 GB update file
      local avail_b = tonumber(C.trim(C.pread("df -B1 --output=avail /System/Data 2>/dev/null | tail -n 1"))) or 0
      local need_b = (latest_bytes_avail > 0) and (latest_bytes_avail + 1073741824) or 4294967296
      if avail_b > 0 and avail_b < need_b then
         C.error(string.format(
            "Not enough free disk space to download GoboRefined %s.\n\nFree on disk: %s\nNeeded: about %s (update file + safety margin).\n\nFree up some space in your home folder and try again.",
            latest_ver_avail, fmt_bytes(avail_b), fmt_bytes(need_b)))
         return
      end
      local sz = latest_size_str ~= "" and (" (~" .. latest_size_str .. ")") or ""
      if not C.confirm("Download and install GoboRefined " .. latest_ver_avail .. sz .. "?\nYou can keep working meanwhile.", "Download & install") then return end
      run({ "update-install-online" }, "Downloading and installing GoboRefined " .. latest_ver_avail .. " ...", function(ok)
         refresh_status()
         if ok then
            append("\nThe update is installed. It starts after a restart.\n")
            restart_btn.sensitive = true
            C.message("The update is installed. Restart the computer to start it.")
         else
            append("\nThe update was NOT installed (see above). Nothing was changed on the running system.\n")
         end
      end)
   end, "suggested-action")
   online_btn.sensitive = false
   online_btn.no_show_all = true
   online_btn:hide()

   local status = C.button("Show both system versions", function()
      run({ "update-status" }, "Asking for the system versions...")
   end)
   local install = C.button("Install update from file...", function()
      local file = C.choose_file("Choose an update file", "GoboRefined updates (*.update)", { "*.update" }, C.HOME .. "/Downloads")
      if not file then return end
      if not C.confirm("Install the update\n" .. file .. "?\nThis takes about a minute. You can keep working meanwhile.", "Install") then return end
      run({ "update-install", file }, "Installing " .. file .. " ...", function(ok)
         if ok then
            append("\nThe update is installed. It starts after a restart.\n")
            restart_btn.sensitive = true
            C.message("The update is installed. Restart the computer to start it.")
         else
            append("\nThe update was NOT installed (see above). Nothing was changed on the running system.\n")
         end
      end)
   end)
   local rollback = C.button("Go back to the previous version...", function()
      if not C.confirm("Start the other system version (the previous one) from the next restart on?\nYour files and settings are kept.", "Go back") then return end
      run({ "update-rollback" }, "Choosing the previous version...", function(ok)
         if ok then restart_btn.sensitive = true end
      end)
   end)
   restart_btn = C.button("Restart now", function()
      if C.confirm("Restart the computer now? Save your work first.", "Restart") then
         C.spawn({ "sudo", "-n", "/System/Index/bin/shutdown", "-r", "now" })
      end
   end)
   box:pack_start(C.row(check_sys, online_btn, install), false, false, 0)
   box:pack_start(C.row(status, rollback, restart_btn), false, false, 0)
   box:pack_start(scroll, true, true, 0)
   if not C.is_admin() then
      box:pack_start(C.text("Installing updates and going back can only be done from an administrator's account.", "dim-label"), false, false, 0)
   end
   refresh_status()
   return outer
end

return P
