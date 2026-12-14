#!/usr/bin/env bash
# vm/screens-test.sh (0.13.1 stage 4a): the one list of desktops across monitors (spin/desktops.lua).
# The VM's vmwgfx never reports a second monitor connected, so a second "monitor" is made with
# xrandr --setmonitor on the disconnected output Virtual-2, right of Virtual-1 (Awesome 4.3 makes a screen
# of it like of a real one; X keeps the mouse on real outputs, so "the focus moves" is checked as the call
# awful.screen.focus(screen 2)). Needs root SSH (vm/ssh.sh) and lab logged into the desktop with the look
# applied. Leaves one monitor and one desktop. Prints PASS/FAIL lines and "passed N, failed M".
set -u
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# X 'command': run as lab with lab's DISPLAY; LF FILE|-: run a Lua chunk in lab's Awesome
X() { printf '%s\n' "$1" | "$here/ssh.sh" 'cat > /tmp/screens-test.sh; chmod 644 /tmp/screens-test.sh; d=$(tr "\0" "\n" < /proc/$(pgrep -u lab -x awesome | head -1)/environ | sed -n "s/^DISPLAY=//p"); su lab -c "DISPLAY=$d sh /tmp/screens-test.sh" 2>&1'; }
LF() { cat "$1" | "$here/ssh.sh" 'cat > /tmp/screens-test.lua; chmod 644 /tmp/screens-test.lua; sh /tmp/lab-desktop.sh lab "return dofile(\"/tmp/screens-test.lua\")"'; }
L() { printf '%s' "$1" | LF - | sed -n 's/^ *string "\(.*\)"$/\1/p;s/^ *double \(.*\)$/\1/p'; }
ST() { LF "$here/screens-state.lua" | sed -n 's/^ *string "\(.*\)"$/\1/p'; }
pass=0 fail=0
ok() { echo "PASS $1"; pass=$((pass + 1)); }
no() { echo "FAIL $1 :: $2"; fail=$((fail + 1)); }
# expect NAME REGEX : the state matches
expect() { local s; s=$(ST); if echo "$s" | grep -qE "$2"; then ok "$1"; else no "$1" "$s"; fi; }
plug() { X "xrandr --fb 2560x800; xrandr --setmonitor ${1:-FAKE-2} 1280/339x800/212+1280+0 Virtual-2"; sleep 2; }
unplug() { X "xrandr --delmonitor ${1:-FAKE-2}; xrandr --fb 1280x800"; sleep 2; }
rename() { X "xrandr --delmonitor $1; xrandr --setmonitor $2 1280/339x800/212+1280+0 Virtual-2"; sleep 2; }
# set N desktops on one monitor, no test windows
reset() {
   X "xrandr --delmonitor FAKE-2 2>/dev/null; xrandr --delmonitor FAKE-3 2>/dev/null; xrandr --fb 1280x800" > /dev/null 2>&1; sleep 2
   L 'for _, c in ipairs(client.get()) do if (c.instance or ""):match("^T%w+$") then c:kill() end end return 1' > /dev/null; sleep 1
   L "local d = require('spin.desktops'); while #d.list() > 1 do d.remove(d.list()[#d.list()]) end; for i = 2, $1 do d.add() end; d.view(1); return #d.list()" > /dev/null
}
win() { L "require('awful').spawn('urxvt -name $1', { tag = require('spin.desktops').list()[$2] }); return 1" > /dev/null; }
L 'spin_s4_errors = {}; awesome.connect_signal("debug::error", function(e) table.insert(spin_s4_errors, tostring(e)) end); local a = require("awful"); if not spin_s4_f then spin_s4_f = a.screen.focus; a.screen.focus = function(s) spin_s4_focus = s.index; return spin_s4_f(s) end end; return 1' > /dev/null

echo "== 1 desktop, plug in: a new empty desktop for the new monitor"
reset 1
plug
expect "plug-1desk-new-desktop" '^D: 1@1\*\[\] 2@2\*\[\] \| screens: 1=Virtual-1\{1\} 2=FAKE-2\{2\}'
unplug
expect "unplug-1desk-kept" '^D: 1@1\*\[\] 2@1\[\] \| screens: 1=Virtual-1\{1,2\} \| focus=1'

echo "== 2 desktops with windows, plug in: monitor 2 shows desktop 2 with its window"
reset 2
win T1 1; win T2 2; sleep 2
expect "2desk-windows-placed" '^D: 1@1\*\[T1\] 2@1\[T2\]'
plug
expect "plug-2desk-shows-2" '^D: 1@1\*\[T1\] 2@2\*\[T2\] \| screens: 1=Virtual-1\{1\} 2=FAKE-2\{2\}'
L 'for _, c in ipairs(client.get()) do if c.instance == "T2" then return c.screen.index .. " " .. c:geometry().x end end return "none"'
unplug
expect "unplug-2desk-window-kept" '^D: 1@1\*\[T1\] 2@1\[T2\] \| screens: 1=Virtual-1\{1,2\} \|'
L 'for _, c in ipairs(client.get()) do if c.instance == "T2" then return c.screen.index .. " x=" .. c:geometry().x end end return "none"'
L 'require("spin.desktops").view(2); return 1' > /dev/null; sleep 1
expect "switch-to-parked-after-unplug" '^D: 1@1\[T1\] 2@1\*\[T2\]'
L 'for _, c in ipairs(client.get()) do if c.instance == "T2" then local g = c:geometry(); return (g.x >= 0 and g.x < 1280) and "on-screen" or ("off " .. g.x) end end return "none"' | grep -q on-screen && ok "unplugged-window-on-screen" || no "unplugged-window-on-screen" "$(L 'for _, c in ipairs(client.get()) do if c.instance == "T2" then return c:geometry().x end end')"
L 'require("spin.desktops").view(1); return 1' > /dev/null

echo "== 3 desktops: plug shows 2, switch on monitor 1 to desktop 2 (shown on monitor 2) = focus moves"
reset 3
win T1 1; win T2 2; win T3 3; sleep 2
plug
expect "plug-3desk-shows-2" '^D: 1@1\*\[T1\] 2@2\*\[T2\] 3@1\[T3\]'
L 'mouse.coords({ x = 100, y = 100 }); return 1' > /dev/null
L 'require("spin.desktops").view(2, screen[1]); return 1' > /dev/null; sleep 1
expect "goto-shown-elsewhere-nothing-moves" '^D: 1@1\*\[T1\] 2@2\*\[T2\] 3@1\[T3\] '
# the VM cannot show the mouse on an xrandr-made monitor (X keeps the pointer on real outputs): check
# that the focus was sent to screen 2 (awful.screen.focus called with it)
L 'return tostring(spin_s4_focus)' | grep -qx 2 && ok "goto-shown-elsewhere-focus-sent-to-2" || no "goto-shown-elsewhere-focus-sent-to-2" "focus call: $(L 'return tostring(spin_s4_focus)')"
L 'mouse.coords({ x = 100, y = 100 }); return 1' > /dev/null
L 'require("spin.desktops").view(3, screen[1]); return 1' > /dev/null; sleep 1
expect "goto-parked-comes-here" '^D: 1@1\[T1\] 2@2\*\[T2\] 3@1\*\[T3\] '
echo "-- next/prev on monitor 1 skip desktop 2 (monitor 2 shows it)"
L 'require("spin.desktops").step(1, screen[1]); return 1' > /dev/null; sleep 1
expect "next-skips-other-monitor" '^D: 1@1\*\[T1\] 2@2\*\[T2\] 3@1\[T3\]'
L 'require("spin.desktops").step(-1, screen[1]); return 1' > /dev/null; sleep 1
expect "prev-skips-other-monitor" '^D: 1@1\[T1\] 2@2\*\[T2\] 3@1\*\[T3\]'
echo "-- on monitor 2: go to desktop 1 (parked on screen 1) = it comes to monitor 2 with its window"
L 'require("spin.desktops").view(1, screen[2]); return 1' > /dev/null; sleep 1
expect "goto-parked-from-monitor2" '^D: 1@2\*\[T1\] 2@2\[T2\] 3@1\*\[T3\] \| screens: 1=Virtual-1\{3\} 2=FAKE-2\{1,2\}'
L 'for _, c in ipairs(client.get()) do if c.instance == "T1" then return c.screen.index .. " x=" .. c:geometry().x end end return "none"'
echo "-- rename the monitor (as DP-2 -> DP-3 on a replug): the same desktop comes back"
rename FAKE-2 FAKE-3
expect "rename-keeps-desktop" '^D: 1@2\*\[T1\] 2@1\[T2\] 3@1\*\[T3\] \| screens: 1=Virtual-1\{2,3\} 2=FAKE-3\{1\}'
echo "-- unplug + plug: the same desktop comes back"
unplug FAKE-3
expect "unplug-3desk" '^D: 1@1\[T1\] 2@1\[T2\] 3@1\*\[T3\] \| screens: 1=Virtual-1\{1,2,3\} \|'
plug FAKE-2
expect "replug-same-desktop-back" '^D: 1@2\*\[T1\] 2@1\[T2\] 3@1\*\[T3\]'
echo "-- remove the desktop monitor 2 shows: monitor 2 shows another not shown anywhere, windows next door"
L 'local d = require("spin.desktops"); return tostring(d.removable(d.list()[1]))' | grep -q true && ok "removable-shown-with-spare" || no "removable-shown-with-spare" "not removable"
L 'local d = require("spin.desktops"); d.remove(d.list()[1]); return 1' > /dev/null; sleep 1
expect "remove-shown-on-monitor2" '^D: 1@2\*\[T1?,?T2,?T1?\] 2@1\*\[T3\]|^D: 1@2\*\[T2,T1\] 2@1\*\[T3\]|^D: 1@2\*\[T1,T2\] 2@1\*\[T3\]'
echo "-- 2 desktops on 2 monitors: none can be removed (each monitor needs one)"
L 'local d = require("spin.desktops"); return tostring(d.removable(d.list()[1])) .. tostring(d.removable(d.list()[2]))' | grep -q falsefalse && ok "not-removable-when-all-shown" || no "not-removable-when-all-shown" "removable"
echo "-- add a desktop from monitor 2: added to the list"
L 'local d = require("spin.desktops"); local t = d.add(screen[2]); d.show_tag(t, screen[2]); return 1' > /dev/null; sleep 1
expect "add-from-monitor2" '^D: 1@2\[[^]]*\] 2@1\*\[T3\] 3@2\*\[\]'
echo "-- the taskbar's desktop buttons on both monitors list all 3"
L 'local n = 0; for s in screen do local w = require("awful").widget; end; local c = 0; for s in screen do if spin_debug.tag_area[s] and spin_debug.tag_area[s].visible then c = c + 1 end end return c' | grep -q '^2$' && ok "both-bars-show-desktops" || no "both-bars-show-desktops" "tag areas visible: $(L 'local c=0 for s in screen do if spin_debug.tag_area[s] and spin_debug.tag_area[s].visible then c=c+1 end end return c')"
echo "-- Awesome restart with 2 monitors: every monitor shows the same desktop again, windows kept"
before=$(ST)
L 'awesome.restart()' > /dev/null 2>&1; sleep 6
after=$(ST)
norm() { echo "${1%% | screens*}" | sed -E 's/@[0-9]+\[/[/g'; }
[ "$(norm "$before")" = "$(norm "$after")" ] && ok "restart-2-monitors-same" || no "restart-2-monitors-same" "before: $before / after: $after"
L 'spin_s4_errors = {}; awesome.connect_signal("debug::error", function(e) table.insert(spin_s4_errors, tostring(e)) end); local a = require("awful"); if not spin_s4_f then spin_s4_f = a.screen.focus; a.screen.focus = function(s) spin_s4_focus = s.index; return spin_s4_f(s) end end; return 1' > /dev/null
echo "-- unplug: back to one monitor, the list keeps 3 desktops in order"
unplug
expect "unplug-back-to-one" '^D: 1@1\[[^]]*\] 2@1\*?\[T3\] 3@1\*?\[\] \| screens: 1=Virtual-1\{1,2,3\} \|'
L 'local d = require("spin.desktops"); local s = screen[1]; for i, t in ipairs(d.list()) do if s.tags[i] ~= t then return "order-differs" end end return "same-order"' | grep -q same-order && ok "one-monitor-tags-equal-list" || no "one-monitor-tags-equal-list" "order differs"
echo "-- a monitor plugged in or out (RandR screen::change): Awesome runs displays.sh --hotplug once (1 s debounce)"
L 'local a = require("awful"); spin_s4_sp = {}; local f = a.spawn.with_shell; a.spawn.with_shell = function(c) table.insert(spin_s4_sp, c) end; awesome.emit_signal("screen::change", "DP-3", "Connected"); awesome.emit_signal("screen::change", "DP-2", "Disconnected"); require("gears").timer.start_new(4, function() a.spawn.with_shell = f; return false end); return 1' > /dev/null
sleep 3
sp=$(L 'return table.concat(spin_s4_sp, " | ")')
# (other commands may be spawned meanwhile, e.g. PCManFM's desktop after a screen change: count only displays.sh)
n=$(printf '%s' "$sp" | grep -o 'displays.sh --hotplug' | wc -l)
[ "$n" = 1 ] && ok "hotplug-runs-displays-once" || no "hotplug-runs-displays-once" "spawned: '$sp'"
echo "-- displays.sh --hotplug decisions (fixtures, a stub xrandr that records the commands)"
tmp=$(mktemp -d); mkdir "$tmp/bin"
printf '#!/bin/sh\nif [ "$1" = --query ]; then cat "$FIX"; else echo "xrandr $*" >> "$LOG"; fi\n' > "$tmp/bin/xrandr"; chmod +x "$tmp/bin/xrandr"
printf '%s\n' 'Screen 0: minimum 8 x 8, current 3840 x 1080, maximum 32767 x 32767' 'eDP-1 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 309mm x 174mm' '   1920x1080     60.01*+' 'DP-1 disconnected (normal left inverted right x axis y axis)' 'DP-2 disconnected 1920x1080+1920+0 (normal left inverted right x axis y axis) 0mm x 0mm' 'DP-3 connected (normal left inverted right x axis y axis)' '   1920x1080     60.00 +' > "$tmp/replug"
printf '%s\n' 'Screen 0: minimum 8 x 8, current 1920 x 1080, maximum 32767 x 32767' 'eDP-1 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 309mm x 174mm' '   1920x1080     60.01*+' 'DP-2 disconnected (normal left inverted right x axis y axis)' > "$tmp/nochange"
printf '%s\n' 'Screen 0: minimum 8 x 8' 'eDP-1 connected 1920x1080+0+0 (normal) 309mm x 174mm' 'HDMI-1 disconnected primary 2560x1440+1920+0 (normal)' > "$tmp/primarygone"
hp() { rm -f "$tmp/log"; FIX="$tmp/$1" LOG="$tmp/log" PATH="$tmp/bin:$PATH" sh "$here/../look/gobo11/awesome/displays.sh" --hotplug; cat "$tmp/log" 2> /dev/null | tr '\n' ';'; }
r=$(hp replug); [ "$r" = "xrandr --output DP-2 --off;xrandr --output DP-3 --auto --right-of eDP-1;" ] && ok "hotplug-replug-dp2-to-dp3" || no "hotplug-replug-dp2-to-dp3" "$r"
r=$(hp nochange); [ -z "$r" ] && ok "hotplug-nothing-changed-nothing-done" || no "hotplug-nothing-changed-nothing-done" "$r"
r=$(hp primarygone); [ "$r" = "xrandr --output HDMI-1 --off;xrandr --output eDP-1 --primary;" ] && ok "hotplug-primary-gone" || no "hotplug-primary-gone" "$r"
rm -rf "$tmp"
echo "== the Desktops window (0.13.1 §8): tiles, monitors, drag, Modes"
reset 3
win T1 1; win T3 3; sleep 2
L 'local d = require("spin.desktops"); d.lab_xrandr = nil; d.show(); return 1' > /dev/null; sleep 1
L 'return tostring(require("spin.desktops").last_mode)' | grep -qx none && ok "window-1-monitor-modes-unavailable" || no "window-1-monitor-modes-unavailable" "$(L 'return tostring(require("spin.desktops").last_mode)')"
n=$(L 'local r = require("spin.desktops").lab_places(); local n = 0; for _ in pairs(r.tiles) do n = n + 1 end; local m = 0; for _ in pairs(r.monitors) do m = m + 1 end; return n .. " " .. m')
[ "$n" = "3 1" ] && ok "window-3-tiles-1-monitor" || no "window-3-tiles-1-monitor" "tiles monitors: $n"
echo "-- keyboard as before (one monitor): Right + Return, a number key, Left + Delete"
L 'root.fake_input("key_press", "Right"); root.fake_input("key_release", "Right"); return 1' > /dev/null; sleep 0.5
L 'root.fake_input("key_press", "Return"); root.fake_input("key_release", "Return"); return 1' > /dev/null; sleep 1
expect "window-keys-right-enter" '^D: 1@1\[T1\] 2@1\*\[\] 3@1\[T3\]'
L 'require("spin.desktops").show(); return 1' > /dev/null; sleep 0.5
L 'root.fake_input("key_press", "3"); root.fake_input("key_release", "3"); return 1' > /dev/null; sleep 1
expect "window-number-key" '^D: 1@1\[T1\] 2@1\[\] 3@1\*\[T3\]'
L 'require("spin.desktops").show(); return 1' > /dev/null; sleep 0.5
L 'for _, k in ipairs({ "Left", "Delete" }) do root.fake_input("key_press", k); root.fake_input("key_release", k) end; return 1' > /dev/null; sleep 1
expect "window-delete-key-removes" '^D: 1@1\[T1\] 2@1\*\[T3\] \|'
L 'local d = require("spin.desktops"); d.hide(); d.add(); for _, c in ipairs(client.get()) do if c.instance == "T3" then c:move_to_tag(d.list()[3]) end end; d.view(1); return 1' > /dev/null
echo "-- two monitors (Extension): drag desktop 3 onto monitor 2 with the mouse (root.fake_input, as vm/input-test.lua)"
plug
L 'require("spin.desktops").view(1, screen[1]); require("spin.desktops").show(); return 1' > /dev/null; sleep 1
L 'return tostring(require("spin.desktops").last_mode)' | grep -qx extension && ok "window-2-monitors-extension" || no "window-2-monitors-extension" "$(L 'return tostring(require("spin.desktops").last_mode)')"
pos=$(L 'local r = require("spin.desktops").lab_places(); local t, m = r.tiles[3], r.monitors["FAKE-2"]; return t and m and (t.x .. " " .. t.y .. " " .. m.x .. " " .. m.y) or "none"')
read -r tx ty mx my <<< "$pos"
if [ -n "${my:-}" ]
then
   L "root.fake_input('motion_notify', false, $tx, $ty); return 1" > /dev/null; sleep 0.3
   L 'root.fake_input("button_press", 1); return 1' > /dev/null; sleep 0.3
   L "root.fake_input('motion_notify', false, $((tx - 20)), $((ty + 20))); return 1" > /dev/null; sleep 0.3
   L "root.fake_input('motion_notify', false, $mx, $my); return 1" > /dev/null; sleep 0.5
   L 'local d = require("spin.desktops").drag_state(); return d and d.moving and "dragging" or "no"' | grep -qx dragging && ok "drag-in-progress" || no "drag-in-progress" "no drag"
   L 'root.fake_input("button_release", 1); return 1' > /dev/null; sleep 1
   expect "drag-desktop3-onto-monitor2" '^D: 1@1\*\[T1\] 2@2\[\] 3@2\*\[T3\]'
else no "drag-desktop3-onto-monitor2" "places: $pos"
fi
echo "-- drop desktop 1 (monitor 1) onto monitor 2 (shows 3): the two monitors swap (desktops.drop, what the drop calls)"
L 'local d = require("spin.desktops"); for _, m in ipairs(d.monitors()) do if m.name == "FAKE-2" then d.drop(1, m) end end; return 1' > /dev/null; sleep 1
expect "drop-swaps-monitors" '^D: 1@2\*\[T1\] 2@[12]\[\] 3@1\*\[T3\]'
echo "-- a plain click on a tile = go there (no drag)"
pos=$(L 'local r = require("spin.desktops").lab_places(); local t = r.tiles[2]; return t and (t.x .. " " .. t.y) or "none"')
read -r tx ty <<< "$pos"
L "root.fake_input('motion_notify', false, $tx, $ty); return 1" > /dev/null; sleep 0.3
L 'root.fake_input("button_press", 1); root.fake_input("button_release", 1); return 1' > /dev/null; sleep 1
expect "click-tile-goes-there" '^D: 1@2\*\[T1\] 2@1\*\[\] 3@1\[T3\]'
echo "-- Modes (the displays.sh call is recorded, not run: the VM's second monitor is not a real output)"
L 'local d = require("spin.desktops"); spin_s4_disp = {}; if not spin_s4_df then spin_s4_df = d.displays end; d.displays = function(a, done) table.insert(spin_s4_disp, a) end; d.set_mode("copy"); d.set_mode("extension"); d.set_mode("eco", "Virtual-1"); d.set_mode("eco", "bad name;rm"); return 1' > /dev/null
r=$(L 'return table.concat(spin_s4_disp, " | ")')
[ "$r" = "--mode copy | --mode extension | --mode eco Virtual-1" ] && ok "modes-call-displays" || no "modes-call-displays" "$r"
L 'require("spin.desktops").hide(); return 1' > /dev/null
unplug
L 'local d = require("spin.desktops"); d.lab_xrandr = "Screen 0:\nVirtual-1 connected primary 1280x800+0+0 (normal)\n   1280x800 60.00*+\nVirtual-2 connected 1280x800+0+0 (normal)\n   1280x800 60.00*+\n"; d.show(); return 1' > /dev/null; sleep 1
L 'return tostring(require("spin.desktops").last_mode)' | grep -qx copy && ok "mode-copy-seen" || no "mode-copy-seen" "$(L 'return tostring(require("spin.desktops").last_mode)')"
L 'local d = require("spin.desktops"); d.lab_xrandr = "Screen 0:\nVirtual-1 connected primary 1280x800+0+0 (normal)\n   1280x800 60.00*+\nVirtual-2 connected (normal)\n   1920x1080 60.00 +\n"; d.redraw(); spin_s4_disp = {}; for _, m in ipairs(d.monitors()) do if not m.lit then d.monitor_clicked(m) end end; return d.last_mode' | grep -qx eco && ok "mode-eco-seen" || no "mode-eco-seen" "not eco"
r=$(L 'return table.concat(spin_s4_disp, " | ")')
[ "$r" = "--mode eco Virtual-2" ] && ok "eco-click-black-monitor-turns-it-on" || no "eco-click-black-monitor-turns-it-on" "$r"
L 'local d = require("spin.desktops"); spin_s4_disp = {}; for _, m in ipairs(d.monitors()) do if not m.lit then d.drop(2, m) end end; return 1' > /dev/null
r=$(L 'return table.concat(spin_s4_disp, " | ")')
[ "$r" = "--mode eco Virtual-2" ] && ok "eco-drop-on-black-monitor" || no "eco-drop-on-black-monitor" "$r"
L 'local d = require("spin.desktops"); d.lab_xrandr = nil; d.displays = spin_s4_df; d.hide(); return 1' > /dev/null
echo "-- displays.sh --mode, and --hotplug keeping the chosen mode (fixtures, stub xrandr)"
tmp=$(mktemp -d); mkdir -p "$tmp/bin" "$tmp/home/.config/goborefined"
printf '#!/bin/sh\nif [ "$1" = --query ]; then cat "$FIX"; else echo "xrandr $*" >> "$LOG"; fi\n' > "$tmp/bin/xrandr"; chmod +x "$tmp/bin/xrandr"
printf '%s\n' 'Screen 0: minimum 8 x 8' 'eDP-1 connected primary 1920x1080+0+0 (normal) 309mm x 174mm' '   1920x1080     60.01*+' '   1280x720      60.00' 'DP-2 connected (normal)' '   2560x1440     60.00 +' '   1920x1080     60.00' '   1280x720      60.00' > "$tmp/two"
printf '%s\n' 'Screen 0: minimum 8 x 8' 'eDP-1 connected (normal)' '   1920x1080     60.01 +' 'DP-2 disconnected 2560x1440+0+0 (normal)' > "$tmp/ecogone"
printf '%s\n' 'Screen 0:' 'eDP-1 connected primary 1920x1080+0+0 (normal)' '   1920x1080 60.0*+' 'DP-2 connected (normal)' '   1920x1080 60.0 +' > "$tmp/newmon"
dm() { rm -f "$tmp/log"; HOME="$tmp/home" XDG_CONFIG_HOME= FIX="$tmp/$1" LOG="$tmp/log" PATH="$tmp/bin:$PATH" sh "$here/../look/gobo11/awesome/displays.sh" "${@:2}"; cat "$tmp/log" 2> /dev/null | tr '\n' ';'; echo "|$(cat "$tmp/home/.config/goborefined/monitor-mode" 2> /dev/null)"; }
r=$(dm two --mode copy); [ "$r" = "xrandr --output eDP-1 --mode 1920x1080 --pos 0x0 --primary --output DP-2 --mode 1920x1080 --same-as eDP-1;|copy" ] && ok "displays-mode-copy" || no "displays-mode-copy" "$r"
r=$(dm two --mode extension); [ "$r" = "xrandr --output eDP-1 --auto --pos 0x0 --primary --output DP-2 --auto --right-of eDP-1;|extension" ] && ok "displays-mode-extension" || no "displays-mode-extension" "$r"
r=$(dm two --mode eco DP-2); [ "$r" = "xrandr --output DP-2 --auto --pos 0x0 --primary --output eDP-1 --off;|eco DP-2" ] && ok "displays-mode-eco" || no "displays-mode-eco" "$r"
echo "eco eDP-1" > "$tmp/home/.config/goborefined/monitor-mode"
r=$(dm two --hotplug); [ "$r" = "|eco eDP-1" ] && ok "hotplug-eco-keeps-other-off" || no "hotplug-eco-keeps-other-off" "$r"
echo "eco DP-2" > "$tmp/home/.config/goborefined/monitor-mode"
r=$(dm ecogone --hotplug); [ "$r" = "xrandr --output DP-2 --off;xrandr --output eDP-1 --auto --primary;|eco DP-2" ] && ok "hotplug-eco-on-monitor-gone-safety" || no "hotplug-eco-on-monitor-gone-safety" "$r"
r=$(dm two --hotplug); [ "$r" = "xrandr --output DP-2 --auto --primary --output eDP-1 --off;|eco DP-2" ] && ok "hotplug-eco-monitor-back" || no "hotplug-eco-monitor-back" "$r"
echo copy > "$tmp/home/.config/goborefined/monitor-mode"
r=$(dm newmon --hotplug); [ "$r" = "xrandr --output DP-2 --auto --same-as eDP-1;|copy" ] && ok "hotplug-copy-new-monitor-mirrors" || no "hotplug-copy-new-monitor-mirrors" "$r"
rm -rf "$tmp"
e=$(L 'return table.concat(spin_s4_errors or {}, " || ")')
[ -z "$e" ] && ok "no-lua-errors" || no "no-lua-errors" "$e"
reset 1
echo "passed $pass, failed $fail"
