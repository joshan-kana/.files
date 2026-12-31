local hs = _G.hs
local ui = require("ui")
local yabai = require("yabai_utils")

local M = {}
local NEW_WINDOW_MODE_SETTING = "hs_app_switcher_new_window_mode"
local newWindowMode = hs.settings.get(NEW_WINDOW_MODE_SETTING) == true
-- Prefer top-level OS windows over application-internal windows.
local newWindowMenus =
	{ "New OS Window", "New Window", "New Code Window", "New Finder Window", "New Gateway Window..." }

function M.toggleMode()
	newWindowMode = not newWindowMode
	hs.settings.set(NEW_WINDOW_MODE_SETTING, newWindowMode)
	ui.mode("New-window mode", newWindowMode, newWindowMode and "Create on current Space" or "Switch to existing apps")
end

local function focusNewWindow(pid, existing, space, attempts)
	for _, window in ipairs(yabai.json("query --windows") or {}) do
		if window.pid == pid and not existing[window.id] and window.subrole == "AXStandardWindow" then
			if window.space ~= space and not yabai.windowCmd(window.id, "--space " .. space) then
				ui.error("Could not move new window to this Space")
				return
			end
			local focusedSpace = yabai.json("query --spaces --space")
			if (not focusedSpace or focusedSpace.index ~= space) and not yabai.ok("space --focus " .. space) then
				ui.error("Could not return to original Space")
				return
			end
			if not window["has-focus"] and not yabai.windowCmd(window.id, "--focus") then
				ui.error("Could not focus new window")
			end
			return
		end
	end

	if attempts < 20 then
		hs.timer.doAfter(0.1, function()
			focusNewWindow(pid, existing, space, attempts + 1)
		end)
	else
		ui.error("New app window did not appear")
	end
end

local function launchOrFocus(name, bundleID)
	local launched
	if bundleID then
		launched = hs.application.launchOrFocusByBundleID(bundleID)
	else
		launched = hs.application.launchOrFocus(name)
	end
	if not launched then
		ui.error("Could not launch " .. name)
	end
end

function M.open(name, bundleID)
	if not newWindowMode then
		launchOrFocus(name, bundleID)
		return
	end

	local app = (bundleID and hs.application.find(bundleID, true)) or hs.application.find(name, true)
	if not app then
		local candidate = hs.application.find(name)
		if candidate and type(candidate.bundleID) == "function" then
			app = candidate
		end
	end
	if not app then
		-- First launch already creates a window on the active Space.
		launchOrFocus(name, bundleID)
		return
	end

	local currentSpace = yabai.json("query --spaces --space")
	local windows = yabai.json("query --windows")
	if not currentSpace or not windows then
		ui.error("Could not identify current Space")
		return
	end

	local existing = {}
	for _, window in ipairs(windows) do
		existing[window.id] = true
	end

	for _, menu in ipairs(newWindowMenus) do
		if app:findMenuItem(menu) then
			if not app:selectMenuItem(menu) then
				ui.error("Could not open a new " .. name .. " window")
				return
			end
			hs.timer.doAfter(0.1, function()
				focusNewWindow(app:pid(), existing, currentSpace.index, 1)
			end)
			return
		end
	end

	ui.show(name .. " has no New Window command", { kind = "warning" })
end

-- Resolve the installed executable to its owning macOS application bundle.
local function bundleForDefault(app)
	local executable = app.executable
	local profileBin = require("nix_runtime").profileBin
	local path = hs.fs.pathToAbsolute(executable:sub(1, 1) == "/" and executable or profileBin .. "/" .. executable)
	if not path and not app.package then
		return nil, "Application is not installed: " .. executable
	end

	local bundle = path and path:match("^(.-%.app)/Contents/")
	if bundle then
		return bundle
	end

	-- Some packages expose a wrapper in bin/ rather than the bundle binary.
	local package = (path and path:match("^(.*)/bin/[^/]+$")) or app.package
	local applications = package and package .. "/Applications"
	if applications and hs.fs.attributes(applications, "mode") == "directory" then
		for name in hs.fs.dir(applications) do
			if name:sub(-4) == ".app" then
				if bundle then
					return nil, "Multiple application bundles for " .. executable
				end
				bundle = applications .. "/" .. name
			end
		end
	end
	return bundle, "No application bundle for " .. executable
end

function M.openDefault(app)
	local bundle, err = bundleForDefault(app)
	if not bundle then
		ui.error(err)
		return
	end
	local info = hs.application.infoForBundlePath(bundle)
	if not info or not info.CFBundleIdentifier then
		ui.error("Cannot read application identity for " .. app.executable)
		return
	end
	M.open(info.CFBundleName or app.executable, info.CFBundleIdentifier)
end

return M
