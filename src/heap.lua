--- Heap snapshots. state:heapSnapshot() of lua-sys attributes reachable bytes to the paths that hold them.
--- What is suspected to leak are the paths that keep growing from one snapshot to the next.
---
--- Automatic snapshots run from the profiler callback, where the locals of the guest are still live. The
--- guest can take labeled ones itself, if it is given a module for it.

const FIRST_SNAPSHOT_MS = 10
const MAX_SNAPSHOT_GAP_MS = 10000
const MAX_SNAPSHOTS = 16
const WALK_BUDGET = 0.1 -- automatic walks may take this share of the profiled CPU time
const MIN_LEAK_BYTES = 16 * 1024
const LEAK_SHARE_OF_TOP = 0.05
const DESCEND_SHARE = 0.8
const STEADY_SHARE = 0.6

---@class luaprof.Snapshot
---@field label string?
---@field atMs number # Profiled CPU time when the snapshot was taken.
---@field attributed number # Bytes the walk attributed to paths.
---@field objects number
---@field retained table<string, number> # Path → bytes reachable through it.
---@field counts table<string, number> # Path → objects whose path is exactly this one.

---@class luaprof.Leak
---@field path string
---@field growth number # Retained bytes, last snapshot minus first.
---@field items integer # By how many elements the collection at this path grew.
---@field series number[] # Retained bytes per snapshot.

---@class luaprof.Heap
---@field state lua.State
---@field guestModule string?
---@field parents table<string, string|false>
---@field auto luaprof.Snapshot[]
---@field manual luaprof.Snapshot[]
---@field clockMs number
---@field nextAtMs number
---@field gapMs number
---@field skipMs number # CPU time spent walking; the profiler would charge it to unrelated stacks.
---@field walkedMs number # CPU time of all automatic walks so far.
---@field isWalking boolean
---@field error string?
const Heap = {}
Heap.__index = Heap

---@param list luaprof.Snapshot[]
local function thin(list)
	if #list <= MAX_SNAPSHOTS then return list end
	const kept = {}
	for i = 1, #list do
		if i % 2 == 1 or i == #list then kept[#kept + 1] = list[i] end
	end
	return kept
end

---@param state lua.State
---@param guestModule string? # The guest gets `require(guestModule).snapshot(label)`.
---@return luaprof.Heap
function Heap.install(state, guestModule)
	const self = setmetatable({
		state = state,
		guestModule = guestModule,
		parents = {},
		auto = {},
		manual = {},
		clockMs = 0,
		nextAtMs = FIRST_SNAPSHOT_MS,
		gapMs = FIRST_SNAPSHOT_MS,
		skipMs = 0,
		walkedMs = 0,
		isWalking = false,
	}, Heap)

	if guestModule then
		self:loadedModules()[guestModule] = state:table({
			---@param label unknown
			snapshot = function(label)
				self:take(label ~= nil and tostring(label) or "")
			end,
		})
	end
	return self
end

---@return table<string, unknown> # package.loaded of the guest
function Heap:loadedModules()
	const globals = self.state:globals() --[[@as { package: { loaded: table<string, unknown> } }]]
	return globals.package.loaded
end

--- A nil label is an automatic snapshot, taken from the profiler callback.
---@param label string?
function Heap:take(label)
	if self.error then return end
	const started = os.clock()
	-- The walk can call the guest's ffi.sizeof, which can fire the profiler callback: it skips samples while this is set.
	self.isWalking = true
	const isDone, result = pcall(self.state.heapSnapshot, self.state)
	self.isWalking = false
	if not label then self.skipMs += (os.clock() - started) * 1000 end

	if not isDone then
		self.error = tostring(result)
		return
	end
	const walked = result --[[@as lua.HeapSnapshot]]
	for path, parent in pairs(walked.parents) do self.parents[path] = parent end
	---@type luaprof.Snapshot
	const snapshot = {
		label = label,
		atMs = self.clockMs,
		attributed = walked.attributed,
		objects = walked.objects,
		retained = walked.retained,
		counts = walked.counts,
	}
	if label then
		self.manual[#self.manual + 1] = snapshot
		self.manual = thin(self.manual)
	else
		self.auto[#self.auto + 1] = snapshot
		self.auto = thin(self.auto)
	end
end

--- The samples without those that the profiler accumulated while a snapshot ran.
---@param samples integer
---@param msPerSample number
---@return integer
function Heap:discount(samples, msPerSample)
	if self.isWalking then return 0 end
	if self.skipMs <= 0 then return samples end
	const skipped = math.min(samples, math.floor(self.skipMs / msPerSample + 0.5))
	self.skipMs = math.max(0, self.skipMs - skipped * msPerSample)
	return samples - skipped
end

--- Called from the profiler callback with the profiled CPU time. Takes an automatic snapshot when one is due: the gap doubles up to MAX_SNAPSHOT_GAP_MS, and walks wait while they used more than WALK_BUDGET of the run so far.
---@param nowMs number
function Heap:sample(nowMs)
	self.clockMs = nowMs
	if nowMs < self.nextAtMs or self.walkedMs > nowMs * WALK_BUDGET then return end
	const skippedBefore = self.skipMs
	self:take(nil)
	self.walkedMs += self.skipMs - skippedBefore
	self.gapMs = math.min(self.gapMs * 2, MAX_SNAPSHOT_GAP_MS)
	self.nextAtMs = nowMs + self.gapMs
end

--- The snapshots to compare: the labeled ones when there are two or more, otherwise the automatic ones.
---@return luaprof.Snapshot[]
function Heap:series()
	return #self.manual >= 2 and self.manual or self.auto
end

---@param series luaprof.Snapshot[]
---@param path string
---@return number[]
local function retainedOver(series, path)
	const values = {}
	for i, snapshot in ipairs(series) do values[i] = snapshot.retained[path] or 0 end
	return values
end

--- From the first to the last value.
---@param values number[]
---@return number
local function growthOf(values)
	return (values[#values] or 0) - (values[1] or 0)
end

---@param values number[]
local function isSteady(values)
	if #values < 3 then return true end
	local rises = 0
	local previous = math.huge
	for _, value in ipairs(values) do
		if value > previous then rises += 1 end
		previous = value
	end
	return rises >= (#values - 1) * STEADY_SHARE
end

--- By how many elements the collection at a path grew.
---@param series luaprof.Snapshot[]
---@param path string
---@return integer
local function itemsAdded(series, path)
	const counts = {}
	for i, snapshot in ipairs(series) do
		counts[i] = (snapshot.counts[path .. "[]"] or 0) + (snapshot.counts[path .. "[*]"] or 0)
	end
	return growthOf(counts)
end

--- The paths of a snapshot as a tree.
---@param snapshot luaprof.Snapshot
---@return string[] roots
---@return table<string, string[]> children
function Heap:pathTree(snapshot)
	---@type string[]
	const roots = {}
	---@type table<string, string[]>
	const children = {}
	for path in pairs(snapshot.retained) do
		const parent = self.parents[path]
		if parent then
			const list = children[parent] or {}
			list[#list + 1] = path
			children[parent] = list
		else
			roots[#roots + 1] = path
		end
	end
	return roots, children
end

--- Adds the deepest named paths which still hold most of the growth, so that `cache.entries` is reported
--- rather than `cache`.
---@param found string[]
---@param path string
---@param children table<string, string[]>
---@param series luaprof.Snapshot[]
---@param threshold number
local function descend(found, path, children, series, threshold)
	const named = {}
	local namedGrowth = 0
	for _, child in ipairs(children[path] or {}) do
		const segment = child:sub(#path + 1)
		if segment ~= "[]" and segment ~= "[*]" then
			const childGrowth = growthOf(retainedOver(series, child))
			if childGrowth >= threshold then
				named[#named + 1] = child
				namedGrowth += childGrowth
			end
		end
	end
	const values = retainedOver(series, path)
	if #named > 0 and namedGrowth >= growthOf(values) * DESCEND_SHARE then
		for _, child in ipairs(named) do descend(found, child, children, series, threshold) end
	elseif isSteady(values) then
		found[#found + 1] = path
	end
end

--- Paths whose retained bytes grew steadily, the largest growth first.
---@return luaprof.Leak[]
function Heap:leaks()
	const series = self:series()
	const last = series[#series]
	if not last or #series < 2 then return {} end
	const roots, children = self:pathTree(last)

	local topGrowth = 0
	for _, root in ipairs(roots) do topGrowth = math.max(topGrowth, growthOf(retainedOver(series, root))) end
	const threshold = math.max(MIN_LEAK_BYTES, topGrowth * LEAK_SHARE_OF_TOP)

	---@type string[]
	const found = {}
	for _, root in ipairs(roots) do
		if growthOf(retainedOver(series, root)) >= threshold then descend(found, root, children, series, threshold) end
	end

	---@type luaprof.Leak[]
	const leaks = {}
	for i, path in ipairs(found) do
		const values = retainedOver(series, path)
		leaks[i] = {
			path = path,
			growth = growthOf(values),
			items = itemsAdded(series, path),
			series = values,
		}
	end
	table.sort(leaks, |left, right| -> left.growth > right.growth)
	return leaks
end

--- Takes the module away from the guest.
function Heap:close()
	const guestModule = self.guestModule
	if guestModule then self:loadedModules()[guestModule] = nil end
end

return Heap
