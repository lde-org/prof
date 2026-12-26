const test = require("lde-test")
const lua = require("lua-sys")
const luaprof = require("luaprof")
const Memory = require("luaprof.memory")
const guest = require("tests.guest")

---@param source string
---@param chunkName string
local function memoryOf(source, chunkName)
	return assert(guest.profile(source, { memory = true, guestModule = "snapshots" }, chunkName).memory)
end

test.it("counts strings and cdata that are kept", function()
	const memory = memoryOf([[
		-- Unique strings, so that they cannot be interned into one.
		kept = {}
		for i = 1, 2000 do kept[i] = string.rep("x", 1024) .. i end
		buffer = require("ffi").new("char[?]", 1024 * 1024)
	]], "@keep.lua")
	test.truthy(memory.retained > 2000000, "got " .. memory.retained)
	test.equal(memory.retained, memory.final - memory.baseline)
	test.truthy(memory.peak >= memory.final)
end)

test.it("does not count the program's own bytecode as retained", function()
	const functions = {}
	for i = 1, 2000 do
		functions[i] = ("local function f() local value = { name = 'entry %d', index = %d } return value end"):format(i, i)
		functions[i] = "do " .. functions[i] .. " end"
	end
	const source = table.concat(functions, "\n")
	test.truthy(#source > 170000, "the program has to be large")
	const memory = memoryOf(source, "@large.lua")
	test.truthy(math.abs(memory.retained) < 20000, "keeps nothing, but got " .. memory.retained)
end)

test.it("suspects a local of the main chunk that grows", function()
	-- The store is only reachable from a local of the entry chunk, so it is gone by exit:
	-- only snapshots taken while the chunk runs can see it.
	const memory = memoryOf(guest.WORK .. [[
		local store = {}
		-- Runs for a fixed CPU time, not a fixed count: snapshots are due at 10, 20, 40...
		-- profiled ms, and a fast runner finished a fixed count before the second one. A
		-- virtual machine's profiler timer can deliver samples late and coarsely, so the run
		-- spans enough due points (up to 640 ms) that two of them land whatever the timer does.
		local round, stopAt = 0, os.clock() + 1.0
		while os.clock() < stopAt do
			round = round + 1
			store[#store + 1] = string.rep("x", 1024) .. round
			work(100000)
		end
	]], "@leak.lua")
	test.truthy(#memory.snapshots >= 2, "automatic heap snapshots during the run")
	const leak = memory.leaks[1]
	test.truthy(leak, "no leak suspect") ---@cast leak -nil
	test.equal(leak.path, "leak.lua:local store")
	test.truthy(leak.items > 0)
end)

test.it("compares labeled snapshots and names the upvalue that holds the leak", function()
	const memory = memoryOf([[
		local snapshots = require("snapshots")
		local cache = (function()
			local entries = {}
			return { put = function(k, v) entries[k] = v end }
		end)()
		for round = 1, 4 do
			snapshots.snapshot("round " .. round)
			for i = 1, 500 do cache.put(round * 1000 + i, string.rep("y", 256) .. round .. ":" .. i) end
		end
	]], "@labeled.lua")
	test.equal(#memory.snapshots, 4)
	test.equal(assert(memory.snapshots[1]).label, "round 1")
	const leak = memory.leaks[1]
	test.truthy(leak, "no leak suspect") ---@cast leak -nil
	test.equal(leak.path, "labeled.lua:local cache.put<upvalue entries>")
	test.equal(leak.items, 1500)
	const text = luaprof.report({ intervalMs = 1, memory = memory })
	test.includes(text, '4 heap snapshots ("round 1" → "round 4")')
	test.includes(text, "cache.put<upvalue entries>  +1500 items")
end)

test.it("does not suspect what is released between snapshots", function()
	const memory = memoryOf([[
		local snapshots = require("snapshots")
		local current = {}
		for round = 1, 4 do
			current = {}
			for i = 1, 2000 do current[i] = string.rep("z", 256) .. i end
			snapshots.snapshot("round " .. round)
		end
	]], "@churn.lua")
	test.equal(#memory.snapshots, 4)
	test.equal(#memory.leaks, 0, "a replaced table must not look like a leak")
end)

test.it("the module for snapshots is gone afterwards", function()
	const state = lua:lde():new()
	const session = assert(luaprof.start(state, { memory = true, guestModule = "snapshots" }))
	test.equal(state:eval('return type(require("snapshots").snapshot)'), "function")
	session:stop()
	test.equal(state:eval('return package.loaded["snapshots"]'), nil)
	state:close()
end)

test.it("charges allocations to the function and line that ran", function()
	const memory = memoryOf([[
		local keep = {}
		local function grow(n)
			for i = 1, n do keep[#keep + 1] = { i } end
		end
		-- Long enough that a timer delivering late and coarsely (Windows on ARM) still lands
		-- samples outside the GC: a run of a few of them can be all GC and name no stack.
		local stopAt = os.clock() + 0.6
		while os.clock() < stopAt do
			keep = {}
			for _ = 1, 100 do grow(2000) end
		end
	]], "@sites.lua")
	local growBytes = 0
	for stack, bytes in pairs(memory.stacks) do
		if stack:find("^grow@sites%.lua:%d+") then growBytes += bytes end
	end
	test.truthy(growBytes > memory.allocated / 2, "got " .. growBytes .. " of " .. memory.allocated)
	test.truthy((luaprof.report({ intervalMs = 1, memory = memory })):find("grow  sites%.lua:%d+\n +← main chunk sites%.lua:%d+"))
end)

test.it("charges growth sampled before any stack to the first one seen", function()
	const state = lua:lde():new()
	const memory = Memory.new(state, 1)
	local bytes = 1000
	---@diagnostic disable-next-line: assign-type-mismatch
	memory.state = { memory = function() return bytes end } --[[@as lua.State]]
	-- The first samples land inside the GC, where there is no stack to read.
	bytes = 5000
	memory:account(1, nil)
	bytes = 8000
	memory:account(2, nil)
	bytes = 9000
	memory:account(3, "grow@a.lua:1")
	bytes = 9500
	memory:account(4, "other@a.lua:9")
	state:close()
	test.equal(memory.stacks["(no Lua frame)"], nil)
	test.equal(memory.stacks["grow@a.lua:1"], 9000)
	test.equal(memory.stacks["other@a.lua:9"], 500)
	test.equal(memory.allocated, 9500)
	local sites = 0
	for _, bucket in ipairs(memory.timeline) do
		test.equal(bucket.sites["(no Lua frame)"], nil)
		for _, grown in pairs(bucket.sites) do sites += grown end
	end
	test.equal(sites, 9500, "the timeline's sites keep the total")
end)

test.it("the timeline keeps its bucket count bounded and its totals exact", function()
	const state = lua:lde():new()
	const memory = Memory.new(state, 1)
	local allocated = 0
	for ms = 0, 2999 do
		allocated += ms % 7
		memory:record(ms, 1000 + ms, ms % 7, ms % 2 == 0 and "a" or "b")
	end
	state:close()
	test.truthy(#memory.timeline <= 400, "got " .. #memory.timeline .. " buckets")
	test.equal(memory.bucketMs, 8, "3000ms at 1ms needs three halvings to fit 400 buckets")
	local sum = 0
	for i, bucket in ipairs(memory.timeline) do
		sum += bucket.allocated
		test.equal(bucket.atMs, (i - 1) * memory.bucketMs)
	end
	test.equal(sum, allocated)
	test.equal(assert(memory.timeline[#memory.timeline]).bytes, 1000 + 2999, "a bucket keeps the heap size of its last sample")
end)

test.it("JSON has the memory without the paths of every snapshot", function()
	const profile = guest.profile([[
		local snapshots = require("snapshots")
		snapshots.snapshot("before")
		kept = string.rep("x", 100000)
		snapshots.snapshot("after")
	]], { memory = true, guestModule = "snapshots" })
	const data = guest.decode(assert(luaprof.toJson(profile))) --[[@as { memory: { snapshots: { label: string, retained: {}? }[], leaks: { path: string }[], retained: integer } }]]
	test.equal(data.memory.snapshots[2]?.label, "after")
	test.equal(data.memory.snapshots[2]?.retained, nil)
	test.equal(data.memory.leaks[1]?.path, "_G.kept")
	test.truthy(data.memory.retained >= 100000)
end)
