--- Sampled stacks as text. A frame is "name@file.lua:line", a stack is its frames joined by ";", the
--- innermost first. Without a derivable name LuaJIT writes the function's file:firstline in its place.
const frames = {}

---@class luaprof.Frame
---@field name string # A function name, "main chunk" or "function".
---@field location string? # The file:line which is running in this frame.

--- What makes locations short enough to read: a location without the working directory in front, passed
--- through `shorten`.
---@param cwd string?
---@param shorten (fun(location: string): string)?
---@return fun(location: string): string
function frames.locator(cwd, shorten)
	-- Windows locations use backslashes, and the working directory may use either separator.
	const prefix = cwd and cwd:gsub("\\", "/")
	return function(location)
		if prefix and location:sub(1, #prefix):gsub("\\", "/") == prefix then
			const separator = location:sub(#prefix + 1, #prefix + 1)
			if separator == "/" or separator == "\\" then location = location:sub(#prefix + 2) end
		end
		return shorten and shorten(location) or location
	end
end

--- The frames of a stack, innermost first. Builtins (pcall, require) are dropped: they only pass calls on.
---@param stack string
---@param locate fun(location: string): string
---@return luaprof.Frame[]
function frames.parse(stack, locate)
	const parsed = {}
	for frame in stack:gmatch("[^;]+") do
		local name, location = frame:match("^(.-)@(.+)$")
		if not name then name = frame end
		if not (location and location:find("^%[builtin")) then
			-- Line 0 is a main chunk.
			if name:find(":%d+$") then name = name:find(":0$") and "main chunk" or "function" end
			parsed[#parsed + 1] = { name = name, location = location and locate(location) }
		end
	end
	return parsed
end

---@param frame luaprof.Frame
---@return string
function frames.label(frame)
	return frame.location and (frame.name .. " " .. frame.location) or frame.name
end

return frames
