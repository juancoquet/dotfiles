local keymap = require("keymap")
local remap = require("remap")

require("hs.ipc")
hs.autoLaunch(true)

local HIDUTIL = "/usr/bin/hidutil"
local KEYBOARDS = '{"PrimaryUsagePage":1,"PrimaryUsage":6}'
-- Marks replacement events so the tap passes them through untouched.
local SYNTHETIC = 0x6B6D6170

local types = hs.eventtap.event.types
local props = hs.eventtap.event.properties

local function clearHidutil()
	hs.execute(HIDUTIL .. [[ property --set '{"UserKeyMapping":[]}']])
end

local function applyHidutil()
	hs.execute(string.format("%s property --set '%s'", HIDUTIL, remap.hidutilMapping(keymap.hidutil)))
	local special = {}
	for _, kb in ipairs(keymap.excludedKeyboards) do special[#special + 1] = kb end
	for _, kb in ipairs(keymap.lockScreen.keyboards) do special[#special + 1] = kb end
	for _, kb in ipairs(special) do
		hs.execute(string.format([[%s property --matching '{"VendorID":%d,"ProductID":%d}' --set '%s']],
			HIDUTIL, kb.vendorID, kb.productID,
			remap.hidutilMapping(remap.keyboardMapping(keymap, kb.vendorID, kb.productID))))
	end
end

local kinds = {
	[types.keyDown] = "keyDown",
	[types.keyUp] = "keyUp",
	[types.leftMouseDown] = "mouseDown",
	[types.rightMouseDown] = "mouseDown",
	[types.otherMouseDown] = "mouseDown",
	[types.leftMouseUp] = "mouseUp",
	[types.rightMouseUp] = "mouseUp",
	[types.otherMouseUp] = "mouseUp",
}
local tapped = {}
for t in pairs(kinds) do tapped[#tapped + 1] = t end

local function modList(flags)
	local list = {}
	for mod in pairs(flags) do list[#list + 1] = mod end
	return list
end

local engine = remap.new(keymap)

-- Global: Hammerspoon garbage-collects taps and timers only held by locals.
keyboard = {}
keyboard.seen = 0
keyboard.tap = hs.eventtap.new(tapped, function(event)
	keyboard.seen = keyboard.seen + 1
	if event:getProperty(props.eventSourceUserData) == SYNTHETIC then return false end
	local kind = kinds[event:getType()]
	local key
	if kind == "keyDown" or kind == "keyUp" then key = hs.keycodes.map[event:getKeyCode()] end
	if key == keymap.lockScreen.key then
		if kind == "keyDown" and event:getProperty(props.keyboardEventAutorepeat) == 0 then
			hs.caffeinate.lockScreen()
		end
		return true
	end
	local result = engine:handle({ kind = kind, key = key, flags = event:getFlags(), time = hs.timer.absoluteTime() / 1e9 })
	if result.action == "modify" then
		event:setFlags(result.flags)
	elseif result.action == "replace" then
		for _, emit in ipairs(result.emit) do
			local out = hs.eventtap.event.newKeyEvent(modList(emit.flags), emit.key, emit.down)
			if emit.text then out:setUnicodeString(emit.text) end
			out:post()
		end
		return true
	end
	return false
end):start()

local function syncTap()
	if keyboard.disabled then
		if keyboard.tap:isEnabled() then keyboard.tap:stop() end
		if keyboard.active ~= false then clearHidutil() end
		keyboard.active = false
		return
	end
	if not keyboard.tap:isEnabled() then keyboard.tap:start() end
	local active = keyboard.tap:isEnabled()
	if active == keyboard.active then return end
	keyboard.active = active
	if active then applyHidutil() else clearHidutil() end
end

syncTap()

-- new keyboards start unmapped and macOS can replace a keyboard's mapping, so
-- re-apply whenever any keyboard's mapping is not the expected one.
keyboard.poll = hs.timer.doEvery(3, function()
	syncTap()
	if not keyboard.active or (keyboard.check and keyboard.check:isRunning()) then return end
	keyboard.check = hs.task.new(HIDUTIL, function(_, listing)
		keyboard.check = hs.task.new(HIDUTIL, function(_, current)
			if keyboard.active and remap.mappingDrifted(keymap, listing, current) then applyHidutil() end
		end, { "property", "--matching", KEYBOARDS, "--get", "UserKeyMapping" }):start()
	end, { "list", "--matching", KEYBOARDS }):start()
end)

local function updateMenu()
	local title = "⌨"
	local tip = "Typing remaps enabled"
	if keyboard.disabled then
		title = "⌨×"
		tip = "Typing remaps disabled"
	end
	keyboard.menu:setTitle(title)
	keyboard.menu:setTooltip(tip)
end

function keyboard.setEnabled(enabled)
	keyboard.disabled = not enabled
	if enabled then engine = remap.new(keymap) end
	syncTap()
	updateMenu()
end

keyboard.menu = hs.menubar.new()
keyboard.menu:setMenu(function()
	if keyboard.disabled then
		return {
			{ title = "Typing remaps: Disabled", disabled = true },
			{ title = "Enable typing remaps", fn = function() keyboard.setEnabled(true) end },
		}
	end
	return {
		{ title = "Typing remaps: Enabled", disabled = true },
		{ title = "Disable typing remaps", fn = function() keyboard.setEnabled(false) end },
	}
end)
updateMenu()

hs.shutdownCallback = clearHidutil
