--- Reads the allocator of the guest on each profiler sample: growth since the previous sample is charged to
--- the stack that is running, and goes into a timeline of buckets of the same width.
const Heap = require("luaprof.heap")

const LUA_GCCOLLECT = 2
const MAX_BUCKETS = 400
const NO_STACK = "(no Lua frame)"

---@class luaprof.Bucket
---@field atMs number # Profiled CPU time where the bucket starts.
---@field bytes number # Guest bytes at the last sample in the bucket.
---@field peak number
---@field allocated number # Sampled growth inside the bucket.
---@field sites table<string, number> # Stack → sampled growth inside the bucket.

---@class luaprof.SnapshotSummary
---@field label string?
---@field atMs number # Profiled CPU time when the snapshot was taken.
---@field attributed number # Bytes which are reachable.
---@field objects number

---@class luaprof.MemoryProfile
---@field intervalMs number
---@field baseline number # Bytes after a full collection at the start.
---@field final number # The same at the end.
---@field retained number # final - baseline
---@field peak number
---@field allocated number # Sampled growth, also of what was collected later.
---@field stacks table<string, number> # Stack ("fn@file:line;caller@file:line", innermost first) → sampled growth.
---@field bucketMs number
---@field timeline luaprof.Bucket[]
---@field snapshots luaprof.SnapshotSummary[]
---@field leaks luaprof.Leak[]
---@field heapError string? # Why there are no more snapshots.

---@class luaprof.Memory
---@field intervalMs number
---@field baseline number
---@field current number
---@field peak number
---@field allocated number
---@field stacks table<string, number>
---@field bucketMs number
---@field timeline luaprof.Bucket[]
---@field lastStack string?
---@field state lua.State
---@field heap luaprof.Heap
const Memory = {}
Memory.__index = Memory

--- Two full collections: finalizers and weak tables can release more on the second.
---@param state lua.State
local function collect(state)
	const guest, raw = assert(state.L, "the state is closed"), state.rt.raw --[[@as unknown]] --[[@as luaprof.Raw]]
	raw.gc(guest, LUA_GCCOLLECT, 0)
	raw.gc(guest, LUA_GCCOLLECT, 0)
end

---@param state lua.State
---@param intervalMs number
---@param guestModule string?
---@return luaprof.Memory
function Memory.new(state, intervalMs, guestModule)
	return setmetatable({
		intervalMs = intervalMs,
		baseline = 0,
		current = 0,
		peak = 0,
		allocated = 0,
		stacks = {},
		bucketMs = intervalMs,
		timeline = {},
		state = state,
		heap = Heap.install(state, guestModule),
	}, Memory)
end

--- What the guest holds from here on counts. Both ends are measured after a collection.
function Memory:takeBaseline()
	collect(self.state)
	self.baseline = self.state:memory()
	self.current = self.baseline
	self.peak = self.baseline
end

-- Halve the timeline's resolution: it keeps MAX_BUCKETS buckets however long the run is.
function Memory:mergeBuckets()
	const merged = {}
	for i = 1, #self.timeline, 2 do
		const bucket, following = self.timeline[i], self.timeline[i + 1]
		if following then
			for site, bytes in pairs(following.sites) do bucket.sites[site] = (bucket.sites[site] or 0) + bytes end
			bucket.bytes = following.bytes
			bucket.peak = math.max(bucket.peak, following.peak)
			bucket.allocated += following.allocated
		end
		merged[#merged + 1] = bucket
	end
	self.timeline = merged
	self.bucketMs *= 2
end

---@param nowMs number
---@param bytes number
---@param growth number
---@param stack string
function Memory:record(nowMs, bytes, growth, stack)
	local index = math.floor(nowMs / self.bucketMs) + 1
	while index > MAX_BUCKETS do
		self:mergeBuckets()
		index = math.floor(nowMs / self.bucketMs) + 1
	end
	const timeline = self.timeline
	-- Samples dropped while a snapshot ran leave gaps: carry the heap size over them.
	for i = #timeline + 1, index do
		const previous = timeline[i - 1]
		const carried = previous and previous.bytes or bytes
		timeline[i] = { atMs = (i - 1) * self.bucketMs, bytes = carried, peak = carried, allocated = 0, sites = {} }
	end
	const bucket = assert(timeline[index])
	bucket.bytes = bytes
	if bytes > bucket.peak then bucket.peak = bytes end
	if growth > 0 then
		bucket.allocated += growth
		bucket.sites[stack] = (bucket.sites[stack] or 0) + growth
	end
end

-- Growth sampled before any stack was seen: the first samples can all land inside the GC, and a timer that delivers late and coarsely puts most of a short run in them. The first stack to show up is the closest there is to the code that ran.
---@param stack string
function Memory:claimUnattributed(stack)
	const bytes = self.stacks[NO_STACK]
	if not bytes then return end
	self.stacks[NO_STACK] = nil
	self.stacks[stack] = (self.stacks[stack] or 0) + bytes
	for _, bucket in ipairs(self.timeline) do
		const sites = bucket.sites
		const early = sites[NO_STACK]
		if early then
			sites[NO_STACK] = nil
			sites[stack] = (sites[stack] or 0) + early
		end
	end
end

---@param nowMs number
---@param stack string?
function Memory:account(nowMs, stack)
	const now = self.state:memory()
	const growth = now - self.current
	const site = stack or self.lastStack or NO_STACK
	if stack and not self.lastStack then self:claimUnattributed(stack) end
	self.current = now
	if now > self.peak then self.peak = now end
	if growth > 0 then
		self.allocated += growth
		self.stacks[site] = (self.stacks[site] or 0) + growth
	end
	if stack then self.lastStack = stack end
	self:record(nowMs, now, growth, site)
end

--- Called on each profiler sample. `stack` is the running Lua stack, innermost frame first, or nil inside the GC or without Lua frames: growth then goes to the previous stack, which ran the code that triggered it, or to the first one seen when there is none yet.
---@param nowMs number # Profiled CPU time.
---@param stack string?
function Memory:sample(nowMs, stack)
	self:account(nowMs, stack)
	self.heap:sample(nowMs)
end

--- Accounts for the time since the last sample, looks for leaks, then measures what is left.
---@param nowMs number
---@return luaprof.MemoryProfile
function Memory:finish(nowMs)
	self:account(nowMs, nil)
	const heap = self.heap
	const snapshots = {}
	for i, snapshot in ipairs(heap:series()) do
		snapshots[i] = {
			label = snapshot.label,
			atMs = snapshot.atMs,
			attributed = snapshot.attributed,
			objects = snapshot.objects,
		}
	end
	const leaks = heap:leaks()
	collect(self.state)
	const final = self.state:memory()
	-- Only now, as the baseline was measured with the module there.
	heap:close()
	return {
		intervalMs = self.intervalMs,
		baseline = self.baseline,
		final = final,
		retained = final - self.baseline,
		peak = math.max(self.peak, final),
		allocated = self.allocated,
		stacks = self.stacks,
		bucketMs = self.bucketMs,
		timeline = self.timeline,
		snapshots = snapshots,
		leaks = leaks,
		heapError = heap.error,
	}
end

return Memory
