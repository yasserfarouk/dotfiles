-- `hs -c CODE` from the shell (e.g. hs -c "hs.reload()")
require("hs.ipc")

-- Maximize every standard window as soon as it is created
-- local filter = hs.window.filter.new():setDefaultFilter({})
-- filter:subscribe(hs.window.filter.windowCreated, function(win)
-- 	if win:isStandard() then
-- 		win:maximize() -- fills the screen, keeps the menu bar and Dock
-- 	end
-- end)

-- alt-shift-e: toggle AeroSpace window management.
-- Lives here (not in aerospace.toml) because a disabled AeroSpace ignores its own hotkeys.
hs.hotkey.bind({"alt", "shift"}, "e", function()
	hs.execute("/opt/homebrew/bin/aerospace enable toggle")
	hs.alert.show("AeroSpace toggled")
end)

-- A closed window (cmd-w…) leaves AeroSpace with nothing focused and the layout as it was:
-- on-window-closed.sh focuses a remaining window on the workspace and re-arranges it.
-- Global so the filter is not garbage-collected.
closedWindows = hs.window.filter.new(nil)
closedWindows:subscribe(hs.window.filter.windowDestroyed, function()
	hs.task.new(os.getenv("HOME") .. "/.config/aerospace/on-window-closed.sh", nil):start()
end)

-- Keep Alfred alive: after the 2026-12-06 restart something sent Alfred a Quit event 35 s
-- after login (just after its first use) and ⌘Space was dead for 7 minutes. Relaunch it
-- whenever it goes away (unless the session is logging out / shutting down), and log the
-- frontmost app at that moment to ~/Library/Logs/alfred-watchdog.log to find the culprit.
local alfredId = "com.runningwithcrayons.Alfred"
local alfredLog = os.getenv("HOME") .. "/Library/Logs/alfred-watchdog.log"
local poweringOff = false
local function alfredNote(msg)
	local f = io.open(alfredLog, "a")
	if f then
		f:write(os.date("%Y-%m-%d %H:%M:%S "), msg, "\n")
		f:close()
	end
end
local function ensureAlfred(why)
	if poweringOff or hs.application.get(alfredId) then return end
	alfredNote("relaunching Alfred (" .. why .. ")")
	hs.application.launchOrFocusByBundleID(alfredId)
end
powerWatcher = hs.caffeinate.watcher.new(function(ev)
	if ev == hs.caffeinate.watcher.systemWillPowerOff then poweringOff = true end
end):start()
-- hs.application.watcher never reports Alfred (a menu-bar-only app), so poll: cheap.
-- A deliberate restart (alfred-kitty install, Alfred Preferences) relaunches within a
-- second or two by itself; only an Alfred missing on two checks in a row is relaunched.
local alfredMissing = 0
alfredTimer = hs.timer.doEvery(5, function()
	if poweringOff or hs.application.get(alfredId) then
		alfredMissing = 0
		return
	end
	alfredMissing = alfredMissing + 1
	if alfredMissing == 1 then
		local front = hs.application.frontmostApplication()
		alfredNote("Alfred is gone; frontmost: " .. (front and front:name() or "?"))
	else
		ensureAlfred("it quit")
	end
end)

-- Start at login so the toggle hotkey is always available
hs.autoLaunch(true)
