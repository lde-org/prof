--- Runs a small program in a state of its own and profiles it.
const json = require("json")
const lua = require("lua-sys")
const prof = require("prof")

const guest = {}

--- Keeps the CPU busy for a time and not a number of rounds, so that a fast machine takes samples as well.
guest.WORK = [[
local function work(count)
	local sum = 0
	for i = 1, count do sum = sum + i % 7 end
	return sum
end
]]

---@param source string
---@param options prof.Options
---@param chunkName string?
---@return prof.Profile
function guest.profile(source, options, chunkName)
	const state = lua:lde():new()
	const chunk = assert(prof.compile(state, source, chunkName or "@/app/target/demo/main.lua"))
	const session = assert(prof.start(state, options))
	const isDone, err = pcall(chunk.eval, chunk)
	const profile = assert(session:stop())
	state:close()
	assert(isDone, err)
	return profile
end

---@param text string
---@return table<string, any>
---@return unknown # Of the shape which the test knows.
function guest.decode(text)
	return assert(json.decode(text)):unpack()
end

return guest
