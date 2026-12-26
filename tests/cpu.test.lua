const test = require("lde-test")
const json = require("json")
const luaprof = require("luaprof")
const guest = require("tests.guest")

-- A compiled loop is only interrupted at its end, where the sample may already be one of the caller.
const NESTED = "jit.off() " .. guest.WORK .. [[
local function outerCaller()
	local sum = 0
	local stopAt = os.clock() + 0.3
	while os.clock() < stopAt do sum = sum + work(100000) end
	return sum
end
local sum = outerCaller()
return sum
]]

const profile = guest.profile(NESTED, { cpu = true, cwd = "/app" })
const cpu = assert(profile.cpu)

test.it("a stack names the caller before the callee", function()
	test.truthy(cpu.stacks["main.lua;outerCaller;work"], json.encode(cpu.stacks))
end)

test.it("a hotspot is a line with the name of its function", function()
	const hotspot = assert(cpu.hotspots[1])
	test.equal(hotspot.label, "work")
	test.truthy((hotspot.loc):find("^/app/target/demo/main%.lua:[1-5]$"))
	test.truthy(hotspot.count > 0)
end)

test.it("only the parts that were asked for are there", function()
	test.equal(profile.memory, nil)
	test.equal(profile.jit, nil)
end)

test.it("JSON has the samples", function()
	const data = guest.decode(assert(luaprof.toJson(profile))) --[[@as { version: integer, intervalMs: integer, total: integer, totalMs: integer, vmstates: table<string, integer>, stacks: table<string, integer>, hotspots: {}[], memory: {}? }]]
	test.equal(data.version, 1)
	test.equal(data.intervalMs, 1)
	test.equal(data.total, cpu.total)
	test.equal(data.totalMs, cpu.total)
	test.deepEqual(data.vmstates, cpu.vmstates)
	test.deepEqual(data.stacks, cpu.stacks)
	test.equal(#data.hotspots, #cpu.hotspots)
	test.equal(data.memory, nil)
end)

test.it("the report shows the states of the VM and the hotspots", function()
	const text = luaprof.report(profile, { shorten = location -> (location:gsub("^target/[^/]+/", "")) })
	test.includes(text, "VM State")
	test.includes(text, "Hotspots")
	test.truthy((text):find("%%  ~%d+ms +main%.lua:%d+  work\n"))
end)

test.it("the report has no escapes unless a style adds them", function()
	test.falsy(luaprof.report(profile):find("\27", 1, true))
	const styled = luaprof.report(profile, { style = |style, text| -> "<" .. style .. ">" .. text .. "</>" })
	test.includes(styled, "<bold>Hotspots</>")
end)

test.it("the report leaves out what is not wanted", function()
	test.equal(luaprof.report(profile, { cpu = false }), "")
end)

test.it("a profile without samples says so", function()
	const empty = { intervalMs = 1, cpu = { total = 0, vmstates = {}, hotspots = {}, stacks = {} } }
	test.equal(luaprof.report(empty), "  Profile: no samples collected\n")
	const html, err = luaprof.flamegraph(empty)
	test.equal(html, nil)
	test.equal(err, "no stack data collected")
end)
