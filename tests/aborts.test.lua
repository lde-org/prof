const test = require("lde-test")
const env = require("env")
const fs = require("fs")
const jitUtil = require("jit.util")
const path = require("path")
const aborts = require("luaprof.aborts")
const luaprof = require("luaprof")
const guest = require("tests.guest")

-- Making a closure is a bytecode which the JIT compiler does not know.
const CLOSURES = [[
local last

for i = 1, 100000 do
	last = function() return i end
end
]]

---@param func function
---@param name string
local function hasOpcode(func, name)
	const NYI_BYTECODE = 7
	for at = 0, 1000 do
		const instruction = jitUtil.funcbc(func, at)
		if not instruction then return false end
		if aborts.reason(NYI_BYTECODE, tostring(instruction & 0xff)) == name .. " is NYI" then return true end
	end
	return false
end

---@param next fun(): integer?
local function loopOverIterator(next)
	for _ in next do end
end

---@param step fun()?
local function loopWithCall(step)
	while step do step() end
end

test.it("names bytecodes the way this LuaJIT numbers them", function()
	-- None of these ever runs, so that no instruction is replaced with that of its trace.
	---@type { [1]: string, [2]: function }[]
	const samples = {
		{ "FUNCF", function() end },
		{ "FUNCV", function(...) end },
		{ "RET0", function() end },
		{ "RET1", function(value) return value end },
		{ "RET", function(value) return value, value end },
		{ "RETM", function(...) return ... end },
		{ "FNEW", function() return function() end end },
		{ "FORI", function() for _ = 1, 2 do end end },
		{ "FORL", function() for _ = 1, 2 do end end },
		{ "ITERL", loopOverIterator },
		{ "LOOP", loopWithCall },
		{ "JMP", loopWithCall },
		{ "BNOT", function(value) return ~(value --[[@as integer]]) end },
		{ "BAND", function(value) return (value --[[@as integer]]) & 1 end },
	}
	for _, sample in ipairs(samples) do
		const name, func = sample[1], sample[2]
		test.truthy(hasOpcode(func, name), name)
	end
end)

test.it("reports where a trace was aborted, and why", function()
	const dir = path.join(env.tmpdir(), "luaprof-aborts")
	fs.mkdir(dir)
	const file = path.join(dir, "main.lua")
	fs.write(file, CLOSURES)
	const seen = {}
	const profile = guest.profile(CLOSURES, {
		jit = true,
		cwd = dir,
		onAbort = function(site) seen[#seen + 1] = site.file .. ":" .. site.line end,
	}, "@" .. file)
	const text = luaprof.report(profile, { highlight = line -> "[" .. line .. "]" })
	fs.rmdir(dir)

	const found = assert(profile.jit)
	const site = assert(found.sites[1])
	test.equal(site.file, "main.lua")
	test.equal(site.line, 4)
	test.equal(site.reason, "FNEW is NYI")
	test.truthy(found.aborted >= site.count)
	test.equal(seen[1], "main.lua:4")
	test.equal(#seen, #found.sites, "only the first abort at a place is told")
	test.includes(text, "4 | [    last = function() return i end]\n  |     ^")
	test.includes(text, "main.lua:4 ")
end)

test.it("a source that is not there is shown as its place alone", function()
	const profile = guest.profile(CLOSURES, { jit = true }, "@/nowhere/main.lua")
	test.includes(luaprof.report(profile), "main.lua:4 - FNEW is NYI ")
end)

test.it("a program that compiles has no aborts", function()
	const profile = guest.profile("local sum = 0 for i = 1, 100000 do sum = sum + i end", { jit = true })
	test.truthy((luaprof.report(profile)):find("^jit: %d+ traces compiled, 0 aborted %(0 sites%)\n$"))
end)
