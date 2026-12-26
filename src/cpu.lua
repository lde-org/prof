--- Counts CPU samples by stack, by the line which ran, and by what the VM was doing.

---@class luaprof.Hotspot
---@field loc string # module:line, or the name of a C function.
---@field count integer
---@field label string? # The name of the function.

---@class luaprof.CpuProfile
---@field total integer
---@field vmstates table<string, integer> # N: compiled code, I: interpreter, C: C code, G: GC, J: JIT compiler.
---@field hotspots luaprof.Hotspot[] # The largest first.
---@field stacks table<string, integer> # Names of functions joined by ";", the outermost first.

---@class luaprof.Cpu
---@field total integer
---@field vmstates table<string, integer>
---@field stacks table<string, integer>
---@field counts table<string, integer>
---@field labels table<string, string>
const Cpu = {}
Cpu.__index = Cpu

-- Lua builtins that top every stack and make poor hotspot keys.
const SKIP_FRAMES = {
	["require"] = true,
	["pcall"] = true,
	["xpcall"] = true,
	["[string]"] = true,
	["chunk"] = true,
}

---@return luaprof.Cpu
function Cpu.new()
	return setmetatable({ total = 0, vmstates = {}, stacks = {}, counts = {}, labels = {} }, Cpu)
end

--- The name without its location, and a bare file name for nameless functions ("init.lua:0" → "init.lua").
---@param frame string
---@return string
local function frameName(frame)
	const name = frame:match("^(.-)@") or frame
	return ((name:match("[^/\\]+$") or name):gsub(":%d+$", ""))
end

--- What a frame counts for. That is the line and not the name: two modules can each have a function of the
--- same name, and a name is taken from the bytecode of the call, where a stale PC of a trace can point at
--- the wrong one. A C function has only an address, so there the name has to do.
---@param frame string
---@param name string
---@return string key
---@return string? label
local function hotspotKey(frame, name)
	const location = frame:match("@(.+)$")
	if not (location and location:match(":%d+$")) then return name end
	const rawName = frame:match("^(.-)@")
	-- "file.lua:firstline" is a stand-in, not a name.
	if rawName and rawName ~= "" and not rawName:find(":%d+$") then return location, rawName end
	return location
end

---@param samples integer
---@param vmstate string
---@param stack string? # Nothing inside the GC, or without Lua frames.
function Cpu:add(samples, vmstate, stack)
	self.total += samples
	self.vmstates[vmstate] = (self.vmstates[vmstate] or 0) + samples
	if not stack then return end

	const names = {}
	local key, label
	for frame in stack:gmatch("[^;]+") do
		const name = frameName(frame)
		if name ~= "" and name ~= "?" then
			names[#names + 1] = name
			if not key and not SKIP_FRAMES[name] then key, label = hotspotKey(frame, name) end
		end
	end
	const count = #names
	if count == 0 then return end
	key = key or names[1]
	if label and not self.labels[key] then self.labels[key] = label end
	self.counts[key] = (self.counts[key] or 0) + samples

	-- LuaJIT lists the innermost function first, folded stacks begin with the outermost.
	for index = 1, math.floor(count / 2) do
		names[index], names[count + 1 - index] = names[count + 1 - index], names[index]
	end
	const folded = table.concat(names, ";")
	self.stacks[folded] = (self.stacks[folded] or 0) + samples
end

---@return luaprof.CpuProfile
function Cpu:finish()
	const hotspots = {}
	for location, count in pairs(self.counts) do
		hotspots[#hotspots + 1] = { loc = location, count = count, label = self.labels[location] }
	end
	table.sort(hotspots, |left, right| -> left.count > right.count)
	return { total = self.total, vmstates = self.vmstates, hotspots = hotspots, stacks = self.stacks }
end

return Cpu
