#!/usr/bin/env bash
# Keyboard-focus regression test for the lab desktop (0.6, item 1: "keyboard input gets stuck").
# Opens and closes every popup of the look in different orders, with clicks and keys, while a
# terminal (urxvt) and a GTK window (zenity) are open, then clicks the terminal and types
# "touch /tmp/kb-<scenario>" + Enter. A scenario passes when that file appears.
#   vm/input-test.sh [scenario...]      (default: all; needs SSH into the VM and a running desktop)
#
# Mouse: Awesome's root.fake_input (vm/input-test.lua). Keyboard: VirtualBox's virtual PS/2
# keyboard (keyboardputscancode / keyboardputstring), i.e. the same path as a real keyboard.
# (Keys sent with root.fake_input confused urxvt: after a shortcut, the next typed letter
# sometimes arrived as the shortcut's letter. Real keyboard input never showed that.)
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VB="${VBOXMANAGE:-/c/Program Files/Oracle/VirtualBox/VBoxManage.exe}"
VM="${VM:-GoboLinux-017.01}"
export MSYS_NO_PATHCONV=1
L() { "$here/lua.sh" "$1"; }
S() { "$here/ssh.sh" "$1"; }
pause() { sleep "${1:-1}"; }

# key chords as PS/2 set-1 scancodes: press all in order, release in reverse order
declare -A SC=( [win]="e0 5b" [ctrl]="1d" [alt]="38" [shift]="2a" [esc]="01" [tab]="0f"
                [enter]="1c" [del]="e0 53" [print]="e0 37" [down]="e0 50" [up]="e0 48" [r]="13" [s]="1f" [t]="14" [v]="2f" [p]="19"
                [right]="e0 4d" [left]="e0 4b" [end]="e0 4f" )
rel() { local out=""; for b in $1; do if [ "$b" = e0 ]; then out="$out e0"; else out="$out $(printf '%02x' $((0x$b | 0x80)))"; fi; done; echo $out; }
keys() {   # keys win shift tab
   local down="" up=""
   for k in "$@"; do down="$down ${SC[$k]}"; up="$(rel "${SC[$k]}") $up"; done
   "$VB" controlvm "$VM" keyboardputscancode $down $up
}
typeline() { "$VB" controlvm "$VM" keyboardputstring "$1"; keys enter; }

setup() {
   S 'cat > /tmp/input-test.lua; chmod 644 /tmp/input-test.lua' < "$here/input-test.lua"
   L 'return dofile("/tmp/input-test.lua")' > /dev/null
   L 'return T.close_strays()' > /dev/null   # 0.8.4: start without leftover windows
   L 'if not T.find("inputtest") then require("awful").spawn("urxvt -name inputtest -geometry 80x20+20+20") end
      if not T.find("zenity") then require("awful").spawn("zenity --entry --title=gtktest --text=gtk") end
      return 1' > /dev/null
   pause 3
   S 'find /tmp -maxdepth 1 -name "kb-*" -delete'
}

# release everything before the next scenario (Win+Escape safety net when it exists)
reset() {
   # 0.8.4: windows a scenario opened by accident (Settings, ...) would keep the focus: close them
   local strays
   strays=$(L 'return T.close_strays and T.close_strays() or ""' | sed 's/^ *string //; s/"//g')
   [ -n "$strays" ] && echo "     (closed stray windows: $strays)" && pause 1
   # (0.5 and older bound Win+Escape to "previous desktop": only press it where it is the safety net)
   if L 'return tostring(spin_popups ~= nil)' | grep -q true; then keys win esc; pause 1; fi
   L 'for _, t in ipairs(screen.primary.tags) do if #t:clients() > 0 then t:view_only() break end end
      return 1' > /dev/null
   if L 'return tostring(keygrabber.isrunning())' | grep -q true; then keys esc; pause 1; fi
   if L 'return tostring(keygrabber.isrunning())' | grep -q true
   then
      echo "     (keyboard still grabbed after Win+Escape and Escape: restarting Awesome)"
      L 'awesome.restart()' > /dev/null 2>&1; pause 4
      L 'return dofile("/tmp/input-test.lua")' > /dev/null
   fi
}

pass=0 fail=0 failed=""
result() {   # result NAME FILE
   local state
   state=$(L 'return T.state()' | sed 's/^ *string //')
   if S "test -e $2"
   then echo "PASS $1   $state"; pass=$((pass + 1))
   else echo "FAIL $1   $state"; fail=$((fail + 1)); failed="$failed $1"
   fi
}
check() {
   L 'return T.click_client("inputtest")' > /dev/null
   pause 1
   typeline "touch /tmp/kb-$1"
   pause 2
   result "$1" "/tmp/kb-$1"
   reset
}

# steps, one second apart: "@k win r" = key chord, "@t text" = type text + Enter, else Lua
steps() {
   for step in "$@"; do
      case $step in
         "@k "*) keys ${step#@k } ;;
         "@t "*) typeline "${step#@t }" ;;
         *) L "$step" > /dev/null ;;
      esac
      pause 1
   done
}
run() { local name=$1; shift; steps "$@"; check "$name"; }

# screenshots saved by the look (0.8.1 scenarios): count before and after
shots() { S "ls /Users/${LAB_LOGIN:-lab}/Pictures/Screenshots 2>/dev/null | wc -l" | tr -d ' '; }
shots_before() { SHOTS0=$(shots); }
shots_after() {   # shots_after NAME
   sleep 2
   if [ "$(shots)" -gt "${SHOTS0:-0}" ]
   then echo "PASS $1"; pass=$((pass + 1))
   else echo "FAIL $1"; fail=$((fail + 1)); failed="$failed $1"
   fi
}

is() {   # is NAME LUA PATTERN : the Lua result matches
   if L "$2" | grep -q -- "$3"
   then echo "PASS $1"; pass=$((pass + 1))
   else echo "FAIL $1 ($(L "$2"))"; fail=$((fail + 1)); failed="$failed $1"
   fi
}

menu_open() {   # menu_open NAME true|false : is the dots menu (category menu) open?
   if L 'return tostring(spin_debug.mainmenu ~= nil and spin_debug.mainmenu.wibox.visible)' | grep -q "$2"
   then echo "PASS $1"; pass=$((pass + 1))
   else echo "FAIL $1"; fail=$((fail + 1)); failed="$failed $1"
   fi
}

scenario() {
   case $1 in
   plain)               run plain 'return 1' ;;
   menu-click-client)   run menu-click-client 'return T.click_pos("start")' ;;
   menu-click-desktop)  run menu-click-desktop 'return T.click_pos("start")' 'T.click_desktop() return 1' ;;
   menu-click-gtk)      # 0.8.4: click the GTK window where the open menu does not cover it
                        run menu-click-gtk 'return T.click_pos("start")' 'return T.click_client_free("zenity")' ;;
   menu-click-taskbar)  run menu-click-taskbar 'return T.click_pos("start")' 'local x, y = T.pos("start") T.click(x + 177, y) return 1' ;;
   menu-escape)         run menu-escape 'return T.click_pos("start")' '@k esc' ;;
   menu-then-editor)    # 0.10.6: a right click on the dots button opens the start menu editor (no longer the search).
                        # With the menu open, the first right click only closes it (the menu's click sheet covers
                        # the taskbar, as before 0.10.6); the second one opens the editor.
                        steps 'return T.click_pos("start")' 'return T.click_pos("start", 3)' 'return T.click_pos("start", 3)'; pause 3
                        is menu-then-editor-open 'for _, c in ipairs(client.get()) do if c.instance == "gobo-menu-editor" then return "editor-open" end end return "none"' editor-open
                        menu_open menu-then-editor-menu-closed false
                        L 'for _, c in ipairs(client.get()) do if c.instance == "gobo-menu-editor" then c:kill() end end return 1' > /dev/null; pause 1
                        check menu-then-editor ;;
   menu-rightclick-desktop) run menu-rightclick-desktop 'T.click_desktop(3) return 1' ;;
   search-click-out)    run search-click-out '@k win r' 'T.click_desktop() return 1' ;;   # 0.10.6: the search opens by key only
   search-click-client) run search-click-client '@k win r' ;;
   search-escape)       run search-escape '@k win r' '@k esc' ;;
   search-types)        # the search must take typing after the terminal had focus: run a command from it
                        L 'return T.click_client("inputtest")' > /dev/null; pause 1
                        steps '@k win r' '@t touch /tmp/kb-search-typed'; pause 1
                        result search-types /tmp/kb-search-typed; reset ;;
   panel-search)        # 0.10.6: with the panel shown, typing in the open start menu goes to the panel's search box;
                        # Escape closes the menu and the window gets the keys again (the panel setting is put back)
                        was=$(L 'return tostring(require("spin.startpanel").enabled())' | grep -o 'true\|false')
                        L 'require("spin.startpanel").set_enabled(true) return 1' > /dev/null
                        steps 'return T.click_pos("start")' '@t zzq'
                        is panel-search-typed 'return require("spin.startpanel").query()' zzq
                        steps '@k esc'
                        menu_open panel-search-closed false
                        L "require(\"spin.startpanel\").set_enabled(${was:-false}) return 1" > /dev/null
                        check panel-search ;;
   search-twice)        run search-twice '@k win r' 'T.click_desktop() return 1' '@k win r' '@k esc' ;;
   search-power)        run search-power '@k win r' 'local p = spin_debug.launcher_power_xy() if p then T.click(p.x, p.y) end return 1' 'T.click_desktop() return 1' ;;
   power-click-out)     run power-click-out '@k ctrl alt del' 'T.click_desktop() return 1' ;;
   power-escape)        run power-escape '@k ctrl alt del' '@k esc' ;;
   tasklist-menu)       run tasklist-menu 'local x, y = T.pos("start") T.click(x + 177, y, 3) return 1' ;;
   net-menu)            run net-menu 'return T.click_pos("net")' ;;
   usb-menu)            run usb-menu 'return T.click_pos("usb")' ;;
   window-menu)         run window-menu 'local c = T.find("inputtest") local g = c:geometry() T.click(g.x + 200, g.y + 14, 3) return 1' ;;
   hotkeys-click)       run hotkeys-click '@k win s' ;;
   hotkeys-key)         run hotkeys-key '@k win s' '@k esc' ;;
   alttab)              run alttab '@k alt tab' ;;
   alttab-twice)        run alttab-twice '@k alt tab' '@k alt tab' ;;
   desktops)            run desktops '@k win shift tab' 'T.click_desktop() return 1' ;;
   desktops-escape)     run desktops-escape '@k win shift tab' '@k esc' ;;
   shot-menu)           run shot-menu '@k win shift s' 'T.click_desktop() return 1' ;;
   shot-escape)         run shot-escape '@k win shift s' '@k esc' ;;
   clip-menu)           run clip-menu '@k win shift v' '@k esc' ;;
   two-popups)          run two-popups 'return T.click_pos("start")' 'return T.click_pos("net")' '@k ctrl alt del' 'T.click_desktop() return 1' ;;
   panic-in-menu)       # Win+Escape while the category menu holds the keyboard
                        run panic-in-menu 'return T.click_pos("start")' '@k win esc' ;;
   shot-print-in-menu)  # 0.8.1: Print while the category menu holds the keyboard: menu closes, screenshot saved
                        shots_before
                        run shot-print-in-menu 'return T.click_pos("start")' '@k print'
                        shots_after shot-print-in-menu-saved ;;
   shot-card-in-menu)   # 0.8.1: Win+Shift+S while the category menu is open: the card opens ("s" = whole screen)
                        shots_before
                        run shot-card-in-menu 'return T.click_pos("start")' '@k win shift s' '@k s'
                        shots_after shot-card-in-menu-saved ;;
   win-tap)             # 0.8.1: Win tapped alone opens the dots menu; Escape closes it
                        steps '@k win'
                        menu_open win-tap-opens true
                        run win-tap '@k esc' ;;
   win-hold)            # 0.8.1: Win held for a shortcut (Win+Up on the terminal) does not open the menu,
                        # and the window key still works while Win is bound
                        L 'return T.click_client("inputtest")' > /dev/null; pause 1
                        local g0 g1
                        g0=$(L 'local g = client.focus:geometry() return g.width .. "x" .. g.height')
                        steps '@k win up'
                        g1=$(L 'local g = client.focus:geometry() return g.width .. "x" .. g.height')
                        menu_open win-hold-no-menu false
                        if [ "$g0" != "$g1" ]; then echo "PASS win-hold-window-key"; pass=$((pass + 1))
                        else echo "FAIL win-hold-window-key ($g0)"; fail=$((fail + 1)); failed="$failed win-hold-window-key"; fi
                        steps '@k win up'   # back
                        check win-hold ;;
   power-keys)          # 0.8.2: arrows move the selection in the power menu, Escape closes it
                        # (0.8.2 part 2: "Lock" is pre-selected when the menu opens)
                        steps '@k ctrl alt del'
                        is power-keys-default 'return tostring(require("spin.power").selected())' '"1"'
                        steps '@k right' '@k right' '@k right' '@k left'
                        is power-keys-selection 'return tostring(require("spin.power").selected())' '"3"'
                        steps '@k esc'
                        is power-keys-closed 'return tostring(require("spin.power").is_open())' 'false'
                        check power-keys ;;
   power-enter)         # 0.8.2: End + Enter ran the last entry (Settings). 0.11.5: the card has 5 entries
                        # (Lock, Sleep, Log out, Restart, Shut down), so only End is pressed (selection on 5), then Escape
                        steps '@k ctrl alt del' '@k end'
                        is power-enter-count 'return tostring(require("spin.power").count())' '"5"'
                        is power-enter-last 'return tostring(require("spin.power").selected())' '"5"'
                        steps '@k esc'
                        is power-enter-closed 'return tostring(require("spin.power").is_open())' 'false'
                        check power-enter ;;
   desktop-menu)        # 0.9.5: a right click on the desktop opens the desktop menu, not the start menu
                        # (low right part of the desktop: the test's terminal can be as wide as the screen)
                        steps 'local g = screen.primary.geometry T.click(g.x + g.width - 60, g.y + g.height - 150, 3) return 1'; pause 2
                        is desktop-menu-open 'return tostring(spin_debug.desktopmenu.wibox.visible)' true
                        is desktop-menu-not-start 'return tostring(spin_debug.mainmenu.wibox.visible)' false
                        steps '@k esc'
                        check desktop-menu ;;
   show-desktop)        # 0.8.2: the strip at the right end hides the windows, a second click brings them back
                        steps 'return T.click_pos("showdesk")'
                        is show-desktop-hidden 'return tostring(T.find("inputtest").minimized and T.find("zenity").minimized)' 'true'
                        steps 'return T.click_pos("showdesk")'
                        is show-desktop-back 'return tostring(T.find("inputtest").minimized or T.find("zenity").minimized)' 'false'
                        check show-desktop ;;
   pcmanfm-csd-tabs)    # 0.11.6: PCManFM uses GtkHeaderBar (requests_no_titlebar=true) with our flat _ [] x
                        # buttons, [] + top-bar double-click maximize & restore (ewmh merge_maximization fix),
                        # Ctrl+T opens a second tab, and dragging it out detaches into a second CSD window
                        L 'require("awful").spawn("pcmanfm --new-win /Users/lab") return 1' > /dev/null; pause 2
                        is pcmanfm-csd-no-tb 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then c:raise() client.focus = c c.maximized = false return tostring(c.requests_no_titlebar) end end return "none"' 'true'
                        pause 0.5
                        # Click [] to maximize, click [] again to restore
                        L 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then local g = c:geometry() T.click(g.x + g.width - 69, g.y + 16) return 1 end end return 0' > /dev/null; pause 1
                        is pcmanfm-csd-max-btn 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then return tostring(c.maximized) end end return "none"' 'true'
                        L 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then local g = c:geometry() T.click(g.x + g.width - 69, g.y + 16) return 1 end end return 0' > /dev/null; pause 1
                        is pcmanfm-csd-unmax-btn 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then return tostring(c.maximized) end end return "none"' 'false'
                        # Double-click empty HeaderBar space to maximize, double-click again to restore
                        L 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then local g = c:geometry() T.click(g.x + 500, g.y + 16) T.click(g.x + 500, g.y + 16) return 1 end end return 0' > /dev/null; pause 1
                        is pcmanfm-csd-dbl-max 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then return tostring(c.maximized) end end return "none"' 'true'
                        L 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then local g = c:geometry() T.click(g.x + 500, g.y + 16) T.click(g.x + 500, g.y + 16) return 1 end end return 0' > /dev/null; pause 1
                        is pcmanfm-csd-dbl-unmax 'for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then return tostring(c.maximized) end end return "none"' 'false'
                        steps '@k ctrl t'; pause 1
                        L 'local pm for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then pm = c break end end
                           if not pm then return "none" end
                           local g = pm:geometry()
                           T._pm_drag = { x0 = g.x + 105, y0 = g.y + 100, x1 = math.min(screen.primary.geometry.width - 40, g.x + g.width + 120), y1 = math.min(screen.primary.geometry.height - 80, g.y + 320) }
                           T.move(T._pm_drag.x0, T._pm_drag.y0)
                           root.fake_input("button_press", 1)
                           return "pressed"' > /dev/null; sleep 0.25
                        L 'if T._pm_drag then T.move(T._pm_drag.x0 + 30, T._pm_drag.y0 + 30) end return 1' > /dev/null; sleep 0.25
                        L 'if T._pm_drag then T.move(T._pm_drag.x1, T._pm_drag.y1) end return 1' > /dev/null; sleep 0.25
                        L 'root.fake_input("button_release", 1) return 1' > /dev/null; pause 2
                        is pcmanfm-csd-detach 'local n, ok = 0, true for _, c in ipairs(client.get()) do if c.class == "Pcmanfm" and c.type == "normal" then n = n + 1; ok = ok and (c.requests_no_titlebar == true) end end return tostring(n >= 2 and ok)' 'true'
                        L 'T.close_strays() return 1' > /dev/null; pause 1
                        check pcmanfm-csd-tabs ;;
   *) echo "unknown scenario $1"; return 1 ;;
   esac
}

ALL="plain menu-click-client menu-click-desktop menu-click-gtk menu-click-taskbar menu-escape menu-then-editor
     menu-rightclick-desktop search-click-out search-click-client search-escape search-types panel-search
     search-twice search-power power-click-out power-escape tasklist-menu net-menu usb-menu window-menu
     hotkeys-click hotkeys-key alttab alttab-twice desktops desktops-escape shot-menu shot-escape clip-menu
     two-popups panic-in-menu shot-print-in-menu shot-card-in-menu win-tap win-hold
     power-keys show-desktop power-enter desktop-menu pcmanfm-csd-tabs"

setup
for s in ${*:-$ALL}; do scenario "$s"; done
echo "passed $pass, failed $fail${failed:+:$failed}"
