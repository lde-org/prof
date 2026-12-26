const test = require("lde-test")
const luaprof = require("luaprof")
const buildTree = require("luaprof.page.tree")
const guest = require("tests.guest")

---@param stacks table<string, integer>
---@return luaprof.Profile
local function cpuProfile(stacks)
	return { intervalMs = 10, cpu = { total = 1, vmstates = {}, hotspots = {}, stacks = stacks } }
end

---@param sites table<string, number>
---@return luaprof.Profile
local function memoryProfile(sites)
	return {
		intervalMs = 1,
		cwd = "/app",
		memory = {
			intervalMs = 1,
			baseline = 100,
			final = 300,
			retained = 200,
			peak = 400,
			allocated = 500,
			stacks = sites,
			bucketMs = 1,
			timeline = { { atMs = 0, bytes = 100, peak = 400, allocated = 500, sites = sites } },
			snapshots = {},
			leaks = {},
		},
	}
end

--- The data in a page, the way its script sees it.
---@param html string?
---@return table<string, any>
---@return unknown # Of the shape which the test knows.
local function dataOf(html)
	return guest.decode(assert(assert(html):match("var D=(.-);\n")))
end

---@class luaprof.TestNode
---@field n string
---@field c luaprof.TestNode[]

const EVIL = "</script><b>&__TITLE__%1"

test.it("a tree sums the stacks", function()
	const root = buildTree({ ["outer;left"] = 4, ["outer;right"] = 6, ["outer"] = 2, ["other"] = 1 }, "root")
	test.equal(root.n, "root")
	test.equal(root.v, 13)
	test.equal(#root.c, 2)
	const values = {}
	for _, node in ipairs(root.c) do
		values[node.n] = node.v
		for _, child in ipairs(node.c) do values[node.n .. ";" .. child.n] = child.v end
	end
	test.deepEqual(values, { outer = 12, other = 1, ["outer;left"] = 4, ["outer;right"] = 6 })
end)

test.it("a tree is as deep as the stack", function()
	local node = buildTree({ ["a;b;c;d"] = 1 }, "root")
	for _, name in ipairs({ "a", "b", "c", "d" }) do
		node = assert(node.c[1])
		test.equal(node.n, name)
	end
	test.equal(#node.c, 0)
end)

test.it("a flamegraph has the tree and the interval in it", function()
	const html = assert(luaprof.flamegraph(cpuProfile({ ["bench;inner"] = 4 }), "My Script"))
	test.includes(html, "<!DOCTYPE html>")
	test.includes(html, "<title>Flamegraph · My Script</title>")
	test.falsy(html:find("__%u+__"), "nothing of the template is left")
	const data = dataOf(html) --[[@as { intervalMs: integer, tree: luaprof.TestNode }]]
	test.equal(data.intervalMs, 10)
	test.equal(data.tree.n, "My Script")
	test.equal(data.tree.c[1]?.n, "bench")
	test.equal(data.tree.c[1]?.c[1]?.n, "inner")
end)

test.it("a flamegraph shows titles and names as text", function()
	const html = assert(luaprof.flamegraph(cpuProfile({ [EVIL .. ";leaf"] = 3 }), EVIL))
	test.includes(html, "<title>Flamegraph · &lt;/script&gt;&lt;b&gt;&amp;__TITLE__%1</title>")
	test.equal(select(2, html:gsub("</script>", "")), 1, "a name cannot end the script")
	const data = dataOf(html) --[[@as { intervalMs: integer, tree: luaprof.TestNode }]]
	test.equal(data.tree.n, EVIL)
	test.equal(data.tree.c[1]?.n, EVIL)
	test.includes(html, "escapeHTML(node.n)")
end)

test.it("a memory graph lists the frames from the outside to the inside", function()
	const html = luaprof.memoryGraph(memoryProfile({
		["grow@/app/target/x/main.lua:3;/app/target/x/main.lua:0@/app/target/x/main.lua:8"] = 500,
	}), "demo", { shorten = location -> (location:gsub("^target/x/", "")) })
	const data = dataOf(html) --[[@as { retained: integer, sites: {}[], buckets: { s: integer[][] }[] }]]
	test.equal(data.retained, 200)
	test.deepEqual(data.sites, { { label = "grow main.lua:3", frames = { "main chunk main.lua:8", "grow main.lua:3" } } })
	test.deepEqual(data.buckets[1]?.s, { { 0, 500 } })
end)

test.it("a memory graph shows titles and names as text", function()
	const html = assert(luaprof.memoryGraph(memoryProfile({ [EVIL .. "@/app/a.lua:1"] = 5 }), EVIL))
	test.includes(html, "<h1>&lt;/script&gt;&lt;b&gt;&amp;__TITLE__%1</h1>")
	test.equal(select(2, html:gsub("</script>", "")), 1)
	test.equal((dataOf(html) --[[@as { sites: { label: string }[] }]]).sites[1]?.label, EVIL .. " a.lua:1")
end)

test.it("a page needs its part of the profile", function()
	const flamegraph, cpuError = luaprof.flamegraph(memoryProfile({}))
	test.equal(flamegraph, nil)
	test.includes(assert(cpuError), "not profiled")
	const graph, memoryError = luaprof.memoryGraph(cpuProfile({}))
	test.equal(graph, nil)
	test.includes(assert(memoryError), "not profiled")
end)
