-- Network: state and addresses; the network menu of the taskbar does the choosing (Wi-Fi list,
-- wired, rescan). Wi-Fi hotspot: 0.8.2 part 2 (pages/hotspot.lua placeholder).
local P = { id = "network", title = "Network", icon = "network-wired" }

-- 0.12.0: the networks saved by GoboNet for this user (~/.cache/GoboNet/wifi/<name>-<md5>), as ESSIDs
local function saved_networks(C)
   local list, seen = {}, {}
   local dir = C.HOME .. "/.cache/GoboNet/wifi"
   for f in C.pread("ls -1 " .. C.q(dir) .. " 2>/dev/null"):gmatch("[^\n]+") do
      if not f:match("^%.") then
         local body = C.read(dir .. "/" .. f) or ""
         local essid = body:match('\n%s*ssid="([^"\n]*)"') or body:match('^%s*ssid="([^"\n]*)"')
         if not essid then
            local h = body:match("\n%s*ssid=(%x+)%s") or body:match("^%s*ssid=(%x+)%s")
            if h and #h % 2 == 0 then essid = h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end) end
         end
         if essid and essid ~= "" and not seen[essid] then
            seen[essid] = true
            table.insert(list, essid)
         end
      end
   end
   table.sort(list, function(a, b) return a:lower() < b:lower() end)
   return list
end
P.saved_networks = saved_networks

local function hex(s) return (s:gsub(".", function(c) return string.format("%02x", c:byte()) end)) end

function P.build(C)
   local outer, main = C.page("Network")
   local admin = C.is_admin()

   -- 0.12.0 (owner): the main page shows the saved networks, each with Forget.
   -- 0.13.2 (owner): each also gets "Mark as trusted" / "Use as untrusted" next to Forget (the
   -- same gobo-firewall trust calls as before); the trusted-networks list left Advanced, and
   -- Advanced is a plain heading with one collapsed expander per section.
   local SETTINGS = "/Data/Variable/lib/gobo-settings/"
   local FW_NET = "/Data/Variable/run/gobo-firewall.network"
   local TIP_TRUST = "Safe home network. Use for a more seamless experience."
   local TIP_UNTRUST = "For public and office networks."
   local function id_name(id)
      local h = id:match("^wifi:(%x+)$")
      if h then
         return "Wi-Fi " .. h:gsub("%x%x", function(x) return string.char(tonumber(x, 16)) end)
      end
      local mac = id:match("^wired:(.+)$")
      return mac and ("Wired network (router " .. mac .. ")") or id
   end
   main:pack_start(C.heading("Saved networks"), false, false, 0)
   local saved_box = C.Gtk.Box { orientation = C.Gtk.Orientation.VERTICAL, spacing = 4 }
   main:pack_start(saved_box, false, false, 0)
   P.trust_buttons = {}   -- lab hook: id -> button
   local saved_refresh
   local function trust_button(id, is)
      local b = C.button(is and "Use as untrusted" or "Mark as trusted", function()
         C.helper({ "net-trust", is and "untrust" or "trust", id }, nil, function(ok, out)
            if not ok then C.error(C.clean_error(out)) end
            saved_refresh()
         end)
      end)
      b.tooltip_text = is and TIP_UNTRUST or TIP_TRUST
      b.sensitive = admin
      P.trust_buttons[id] = b
      return b
   end
   local function state_label(is)
      local l = C.Gtk.Label { label = is and "Trusted" or "Public", xalign = 0, width_chars = 8 }
      l:get_style_context():add_class("dim-label")
      return l
   end
   saved_refresh = function()
      C.clear(saved_box)
      P.trust_buttons = {}
      local trusted = {}
      for id in (C.read(SETTINGS .. "trusted-networks") or ""):gmatch("(%S+)[^\n]*") do trusted[id] = true end
      local fw = C.read(FW_NET) or ""
      local now = {}
      for name in C.pread("ls -1 /sys/class/net"):gmatch("[^\n]+") do
         local e = C.trim(C.pread("iwgetid -r " .. C.q(name) .. " 2>/dev/null"))
         if e ~= "" then now[e] = true end
      end
      local seen = {}
      local list = saved_networks(C)
      for _, essid in ipairs(list) do
         local id = "wifi:" .. hex(essid)
         seen[id] = true
         local label = C.Gtk.Label { label = essid .. (now[essid] and "   (connected)" or ""), xalign = 0, width_chars = 46 }
         label:get_style_context():add_class("gobo-value")
         local forget = C.button("Forget", function()
            if not C.confirm("Forget " .. essid .. "?\n\nThis computer will no longer connect to it by itself, "
               .. "and its password is removed. You can connect again from the network menu.", "Forget") then return end
            C.run({ "gobonet", "forget", essid }, nil, function() saved_refresh() end)
         end)
         saved_box:pack_start(C.row(label, state_label(trusted[id]), trust_button(id, trusted[id]), forget), false, false, 0)
      end
      if #list == 0 then
         saved_box:pack_start(C.text("No saved networks. Connect to one from the network menu (the network icon on the taskbar).", "dim-label"), false, false, 0)
      end
      -- the network this computer is on now when it is not a saved Wi-Fi (wired), and trusted
      -- networks that are no longer saved (they stay listed so they can still be made untrusted)
      local extra = {}
      for id in fw:gmatch("current (%S+)") do if not seen[id] then seen[id] = true; table.insert(extra, id) end end
      local rest = {}
      for id in pairs(trusted) do if not seen[id] then table.insert(rest, id) end end
      table.sort(rest)
      for _, id in ipairs(rest) do table.insert(extra, id) end
      for _, id in ipairs(extra) do
         local here = fw:find("current " .. id, 1, true) ~= nil
         local label = C.Gtk.Label { label = id_name(id) .. (here and "   (connected)" or (trusted[id] and "   (not saved)" or "")),
            xalign = 0, width_chars = 46 }
         label:get_style_context():add_class("gobo-value")
         saved_box:pack_start(C.row(label, state_label(trusted[id]), trust_button(id, trusted[id])), false, false, 0)
      end
      saved_box:show_all()
   end
   saved_refresh()
   P.refresh_saved = saved_refresh   -- lab hook
   main:pack_start(C.text("Every network is Public (untrusted) until you mark it as trusted. On a Public network (cafés, hotels, "
      .. "school, office) the ports you opened and Remote access are closed; on a trusted one they are open, and local "
      .. "WebRTC / P2P discovery (mDNS and LAN UDP for tools like ToffeeShare or PairDrop) is allowed.", "dim-label"), false, false, 0)
   if not admin then
      main:pack_start(C.text("Only an administrator can mark networks as trusted or untrusted.", "dim-label"), false, false, 0)
   end

   -- Advanced: a plain heading, then one collapsed expander per section
   local adv_heading = C.heading("Advanced:")
   adv_heading.margin_top = 12
   main:pack_start(adv_heading, false, false, 0)
   P.expanders = {}   -- lab hook: title -> expander
   local function section(title)
      local b = C.Gtk.Box { orientation = C.Gtk.Orientation.VERTICAL, spacing = 8, margin_top = 6, margin_start = 18, margin_bottom = 6 }
      local e = C.Gtk.Expander { label = title, expanded = false }
      e:add(b)
      main:pack_start(e, false, false, 0)
      P.expanders[title] = e
      return b
   end

   local box = section("Adapters (info)")
   local info = C.Gtk.Box { orientation = C.Gtk.Orientation.VERTICAL, spacing = 6 }
   local function refresh()
      C.clear(info)
      local any = false
      for name in C.pread("ls -1 /sys/class/net"):gmatch("[^\n]+") do
         if name ~= "lo" then
            any = true
            local base = "/sys/class/net/" .. name
            local wifi = C.exists(base .. "/wireless") or C.exists(base .. "/phy80211")
            local oper = C.trim(C.read(base .. "/operstate") or "?")
            local addr = {}
            for a in C.pread("ip -o addr show dev " .. C.q(name)):gmatch("inet6? ([%x:.]+/%d+)") do table.insert(addr, a) end
            local essid = wifi and C.trim(C.pread("iwgetid -r " .. C.q(name))) or ""
            info:pack_start(C.text(string.format("%s %s: %s%s", wifi and "Wi-Fi" or "Wired", name,
               oper == "up" and "connected" or oper, essid ~= "" and (" to " .. essid) or ""), "gobo-value"), false, false, 0)
            info:pack_start(C.text(#addr > 0 and table.concat(addr, "   ") or "no address", "dim-label"), false, false, 0)
         end
      end
      if not any then info:pack_start(C.text("No network adapter found."), false, false, 0) end
      local route = C.pread("ip route show default"):match("via ([%d.]+)")
      if route then info:pack_start(C.text("Router (default gateway): " .. route), false, false, 0) end
      info:show_all()
   end
   box:pack_start(info, false, false, 0)
   box:pack_start(C.row(
      C.button("Open the network menu", function() C.desktop("if spin_open_network_menu then spin_open_network_menu() end") end, "suggested-action"),
      C.button("Refresh", refresh)), false, false, 0)
   box:pack_start(C.text("The network menu (the network icon on the taskbar) lists Wi-Fi networks, connects and disconnects.", "dim-label"), false, false, 0)
   refresh()

   box = section("Firewall")
   -- 0.9.1: firewall (gobo-firewall): nothing comes in unless it answers this computer; Remote
   -- access and the hotspot open what they need while they are on. Administrators switch it.
   local OFF_FLAG = "/Data/Variable/lib/gobo-settings/firewall-off"
   local ACTIVE = "/Data/Variable/run/gobo-firewall.active"
   local fw_state = C.text("")
   local sw = C.Gtk.Switch { valign = C.Gtk.Align.CENTER }
   local setting = false
   local function fw_refresh()
      setting = true
      sw.active = not C.exists(OFF_FLAG)
      sw.state = sw.active
      setting = false
      local on, active = not C.exists(OFF_FLAG), C.exists(ACTIVE)
      fw_state.label = on and (active and "On: other computers cannot connect to this one (except Remote access and the hotspot while they are on)."
                                      or "On, but not running (see /Data/Variable/log/gobo-firewall.log).")
                          or "Off: other computers on the network can reach every service of this computer."
   end
   sw.on_state_set = function(_, want)
      if setting then return false end
      C.helper({ "firewall", want and "on" or "off" }, nil, function(ok, out)
         if not ok then C.error(C.clean_error(out)) end
         fw_refresh()
      end)
      return true
   end
   sw.sensitive = C.is_admin()
   local line = C.Gtk.Box { orientation = C.Gtk.Orientation.HORIZONTAL, spacing = 12 }
   line:pack_start(sw, false, false, 0)
   line:pack_start(C.Gtk.Label { label = "Firewall", xalign = 0 }, false, false, 0)
   box:pack_start(line, false, false, 0)
   box:pack_start(fw_state, false, false, 0)
   if not C.is_admin() then
      box:pack_start(C.text("Only an administrator can switch the firewall.", "dim-label"), false, false, 0)
   end
   fw_refresh()

   -- 0.11.7: open single ports instead of switching the whole firewall off (games, peer-to-peer
   -- file sharing, a server you run). Kept in PORTS (gobo-firewall open|close|ports).
   local PORTS = "/Data/Variable/lib/gobo-settings/open-ports"
   box:pack_start(C.heading("Open ports"), false, false, 0)
   box:pack_start(C.text("For a program that other computers must connect to (a game, peer-to-peer file sharing, "
      .. "a server you run): open only its port instead of switching the firewall off. "
      .. "Open ports stay open after a restart, until you close them.", "dim-label"), false, false, 0)
   local port_list = C.Gtk.Box { orientation = C.Gtk.Orientation.VERTICAL, spacing = 4 }
   box:pack_start(port_list, false, false, 0)
   local ports_refresh
   local function change(what, proto, port)
      C.helper({ "firewall-port", what, proto, port }, nil, function(ok, out)
         if not ok then C.error(C.clean_error(out)) end
         ports_refresh()
      end)
   end
   ports_refresh = function()
      C.clear(port_list)
      local any = false
      for proto, port in (C.read(PORTS) or ""):gmatch("(%a+) ([%d:]+)") do
         any = true
         local close = C.button("Close", function() change("close", proto, port) end)
         close.sensitive = admin
         local label = C.Gtk.Label { label = proto:upper() .. " " .. port, xalign = 0, width_chars = 16 }
         label:get_style_context():add_class("gobo-value")
         port_list:pack_start(C.row(label, close), false, false, 0)
      end
      if not any then port_list:pack_start(C.text("No ports are open.", "dim-label"), false, false, 0) end
      port_list:show_all()
   end
   local entry = C.Gtk.Entry { placeholder_text = "Port or range, e.g. 5353 or 8000:8010", width_chars = 24, max_length = 11 }
   local proto = C.Gtk.ComboBoxText {}
   proto:append("both", "TCP and UDP")
   proto:append("tcp", "TCP")
   proto:append("udp", "UDP")
   proto.active_id = "both"
   local open = C.button("Open port", function()
      local raw = C.trim(entry.text)
      local spec
      local a, b = raw:match("^(%d+):(%d+)$")
      if a and b then
         local na, nb = tonumber(a), tonumber(b)
         if na and nb and na >= 1 and nb <= 65535 and na <= nb then
            spec = (na == nb) and tostring(na) or (tostring(na) .. ":" .. tostring(nb))
         end
      else
         local n = tonumber(raw:match("^%d+$") or "")
         if n and n >= 1 and n <= 65535 then spec = tostring(n) end
      end
      if not spec then
         C.error("A port is a number from 1 to 65535 (or a range like 8000:8010).")
         return
      end
      change("open", proto.active_id or "both", spec)
      entry.text = ""
   end)
   entry.on_activate = function() open:clicked() end
   for _, w in ipairs({ entry, proto, open }) do w.sensitive = admin end
   box:pack_start(C.row(entry, proto, open), false, false, 0)
   if not admin then
      box:pack_start(C.text("Only an administrator can open or close ports.", "dim-label"), false, false, 0)
   end
   ports_refresh()

   box = section("Private DNS")
   -- 0.12.0: Private DNS (gobo-net dns): DNS over TLS through Unbound on this computer
   local DNS_FILE = "/Data/Variable/lib/gobo-net/private-dns"
   local NET_STATE = "/Data/Variable/run/gobo-net/state"
   box:pack_start(C.text("Encrypts the look-ups of website names, so the network cannot read or change them. "
      .. "Waits until you have signed in to a network that asks for it (hotels, cafés).", "dim-label"), false, false, 0)
   local dns = C.Gtk.ComboBoxText {}
   dns:append("off", "Off (the network's own DNS)")
   dns:append("quad9", "Quad9 (dns.quad9.net)")
   dns:append("cloudflare", "Cloudflare (one.one.one.one)")
   dns:append("google", "Google (dns.google)")
   dns:append("custom", "Another provider...")
   local dns_name = C.Gtk.Entry { placeholder_text = "Provider name, e.g. dns.example.org", width_chars = 30 }
   local dns_state = C.text("", "dim-label")
   local function dns_refresh()
      local c, n = (C.read(DNS_FILE) or "off"):match("^(%S+)%s*(%S*)")
      dns.active_id = c or "off"
      if c == "custom" then dns_name.text = n or "" end
      dns_name.visible = (dns.active_id == "custom")
      local st = (C.read(NET_STATE) or ""):match("dns=(%S+)")
      dns_state.label = ({ on = "Working: names are looked up over an encrypted connection.",
         unreachable = "Not reachable on this network: websites do not open (no unencrypted fallback). Choose another provider or Off.",
         waiting = "Waits until this network's sign-in page is done." })[st or ""] or ""
   end
   local apply = C.button("Apply", function()
      local id = dns.active_id or "off"
      local args = { "net-dns", id }
      if id == "custom" then
         local n = C.trim(dns_name.text)
         if not n:match("^[%w][%w%.%-]*%.[%a][%w%-]*$") then C.error("A provider name looks like dns.example.org.") return end
         table.insert(args, n)
      end
      C.helper(args, nil, function(ok, out)
         if not ok then C.error(C.clean_error(out)) end
         dns_refresh()
      end)
   end, "suggested-action")
   dns.on_changed = function() dns_name.visible = (dns.active_id == "custom") end
   for _, w in ipairs({ dns, dns_name, apply }) do w.sensitive = admin end
   box:pack_start(C.row(dns, dns_name, apply), false, false, 0)
   box:pack_start(dns_state, false, false, 0)
   if not admin then
      box:pack_start(C.text("Only an administrator can change Private DNS.", "dim-label"), false, false, 0)
   end
   dns_refresh()
   dns_name.no_show_all = true

   box = section("Wi-Fi with username and password (eduroam)")
   -- 0.12.0: "username + password" Wi-Fi (eduroam) that does not show in the list (or to add it first)
   box:pack_start(C.text("Networks like eduroam appear in the network menu: picking one asks for the username, "
      .. "password and domain. To add one by name:", "dim-label"), false, false, 0)
   local ent = C.Gtk.Entry { placeholder_text = "Network name, e.g. eduroam", width_chars = 24, max_length = 32, text = "eduroam" }
   box:pack_start(C.row(ent, C.button("Connect...", function()
      local n = ent.text
      if n == "" then return end
      C.spawn({ "gobo-net-enterprise", n })
   end)), false, false, 0)
   return outer
end

return P
