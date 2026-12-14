-- vm/screens-test.sh: one line of state. "D: 1@1*[T1] 2@2*[T2] 3@1[T3] | screens: 1=Virtual-1{1,3} 2=FAKE-2{2} | focus=1"
-- (desktop number @ screen, * = shown, [test windows on it]; per screen its tags; the focused screen)
local awful = require("awful")
local d = require("spin.desktops")
local r = {}
for i, t in ipairs(d.list()) do
   local cl = {}
   for _, c in ipairs(t:clients()) do
      if c.type ~= "desktop" then cl[#cl + 1] = (c.instance or "?"):match("^(T%w+)") or "x" end
   end
   table.sort(cl)
   r[#r + 1] = t.name .. "@" .. t.screen.index .. (t.selected and "*" or "") .. "[" .. table.concat(cl, ",") .. "]"
end
local sc = {}
for s in screen do
   local o = {}
   for k in pairs(s.outputs) do o[#o + 1] = k end
   local tn = {}
   for _, t in ipairs(s.tags) do tn[#tn + 1] = t.name end
   sc[#sc + 1] = s.index .. "=" .. table.concat(o, ",") .. "{" .. table.concat(tn, ",") .. "}"
end
return "D: " .. table.concat(r, " ") .. " | screens: " .. table.concat(sc, " ") .. " | focus=" .. awful.screen.focused().index
