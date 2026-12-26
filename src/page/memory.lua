const frames = require("luaprof.frames")
const page = require("luaprof.page")
const template = require("luaprof.page.memory-template")

--- The frames of a site are listed outermost first, so that the flamegraph reads from the entry point down to
--- the allocating line.
---@param memory luaprof.MemoryProfile
---@param locate fun(location: string): string
---@return table<string, unknown>[] buckets
---@return { label: string, frames: string[] }[] sites
local function collectBuckets(memory, locate)
	---@type table<string, integer>
	const siteIds = {}
	const sites = {}
	---@param stack string
	local function siteId(stack)
		const known = siteIds[stack]
		if known then return known end
		const parsed = frames.parse(stack, locate)
		const labels = {}
		for i = #parsed, 1, -1 do labels[#labels + 1] = frames.label(parsed[i]) end
		const id = #sites
		sites[id + 1] = { label = labels[#labels] or stack, frames = labels }
		siteIds[stack] = id
		return id
	end

	const buckets = {}
	for i, bucket in ipairs(memory.timeline) do
		const entries = {}
		for stack, bytes in pairs(bucket.sites) do entries[#entries + 1] = { siteId(stack), bytes } end
		buckets[i] = { t = bucket.atMs, b = bucket.bytes, p = bucket.peak, a = bucket.allocated, s = entries }
	end
	return buckets, sites
end

---@param profile luaprof.Profile
---@param title string?
---@param shorten (fun(location: string): string)?
---@return string? html
---@return string? err
local function memoryGraph(profile, title, shorten)
	const memory = profile.memory
	if not memory then return nil, "the memory was not profiled" end
	const buckets, sites = collectBuckets(memory, frames.locator(profile.cwd, shorten))
	const snapshots = {}
	for i, snapshot in ipairs(memory.snapshots) do
		snapshots[i] = { t = snapshot.atMs, bytes = snapshot.attributed }
	end
	const leaks = {}
	for index, leak in ipairs(memory.leaks) do
		leaks[index] = { name = leak.path, growth = leak.growth, items = leak.items, series = leak.series }
	end
	return page.render(template, title or "memory", {
		bucketMs = memory.bucketMs,
		peak = memory.peak,
		retained = memory.retained,
		allocated = memory.allocated,
		buckets = buckets,
		sites = sites,
		snapshots = snapshots,
		leaks = leaks,
	})
end

return memoryGraph
