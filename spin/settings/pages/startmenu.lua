-- Start menu (0.13.3): a Customization tile that opens the start menu editor (gobo-menu-editor, menu-editor.lua,
-- 0.10.6; also a right click on the start button) directly: no page of its own (owner, 0.13.3 review). main.lua:
-- a page with "launch" is a launcher tile; "tip" is its hover text. Simple accounts have no editor (no tile:
-- main.lua's KIND_PAGES).
return {
   id = "startmenu", title = "Start menu", icon = "view-list",
   launch = { "gobo-menu-editor" },
   tip = "Choose which apps the start menu shows and in which category:\n"
      .. "add an installed app to a category, move it,\n"
      .. "hide it from the start menu, or put it back as it was.\n"
      .. "Your changes are kept in your home folder,\n"
      .. "so they stay through system updates.",
}
