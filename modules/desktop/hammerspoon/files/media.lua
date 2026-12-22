local hs = _G.hs
local ui = require("ui")

-- Seek-only media controls.
-- No target picker, no polling.
--
-- Priority:
--   1. If Spotify is running, seek Spotify.
--   2. Else try mpv IPC sockets.

local M = {}

local SEEK_AMOUNT = 10

local MPV_SOCKET_PATTERNS = {
	"/tmp/mpv*.sock",
	"/tmp/mpv/*.sock",
}

local function alert(msg)
	ui.show(msg, { kind = "warning" })
end

local function runAppleScript(script, quiet)
	local ok, result = hs.osascript.applescript(script)

	if not ok and not quiet then
		alert("AppleScript failed")
		print(result)
	end

	return ok, result
end

local function shellQuote(s)
	s = tostring(s or "")
	return "'" .. s:gsub("'", "'\\''") .. "'"
end

-- Spotify seek

local function spotifySeek(seconds)
	if not hs.application.get("com.spotify.client") then
		return false
	end

	local script = string.format(
		[[
tell application "Spotify"
  if player state is playing or player state is paused then
    set player position to ((player position) + %d)
    return "ok"
  end if
end tell
]],
		seconds
	)

	local ok, result = runAppleScript(script, true)

	if not ok then
		return false
	end

	return result == "ok"
end

-- mpv IPC seek

local function listMpvSockets()
	local sockets = {}

	for _, pattern in ipairs(MPV_SOCKET_PATTERNS) do
		local zshCode = "for f in " .. pattern .. '(N); do print -r -- "$f"; done'
		local cmd = "/bin/zsh -lc " .. shellQuote(zshCode)
		local output = hs.execute(cmd, true) or ""

		for line in output:gmatch("[^\r\n]+") do
			table.insert(sockets, line)
		end
	end

	table.sort(sockets)
	return sockets
end

local function mpvSeek(seconds)
	local sockets = listMpvSockets()

	if #sockets == 0 then
		return false
	end

	-- Seek the first live mpv socket.
	-- If you usually only have one mpv instance, this is perfect.
	for _, socketPath in ipairs(sockets) do
		local payload = hs.json.encode({
			command = { "seek", seconds, "relative+exact" },
		}) .. "\n"

		local cmd = table.concat({
			"printf",
			shellQuote(payload),
			"|",
			"/usr/bin/nc -U -w 1",
			shellQuote(socketPath),
			"2>/dev/null",
		}, " ")

		local output = hs.execute(cmd, true)

		if output and output:match('"error"%s*:%s*"success"') then
			return true
		end
	end

	return false
end

-- Public commands

local function seek(seconds)
	-- If Spotify is the player, control Spotify directly.
	if spotifySeek(seconds) then
		return
	end

	-- Otherwise try mpv.
	if mpvSeek(seconds) then
		return
	end

	alert("No seekable media target")
end

function M.seekForward()
	seek(SEEK_AMOUNT)
end

function M.seekBackward()
	seek(-SEEK_AMOUNT)
end

return M
