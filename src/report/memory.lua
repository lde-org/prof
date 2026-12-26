const frames = require("luaprof.frames")

const SPARK_CHARS = { "▁", "▂", "▃", "▄", "▅", "▆", "▇", "█" }
const MAX_CALLERS = 4
const MAX_LEAKS = 10
const MAX_SITES = 15
const CALLER_INDENT = string.rep(" ", 20)

---@param bytes number
local function formatBytes(bytes)
	const size = math.abs(bytes)
	if size < 1024 then return string.format("%d B", bytes) end
	if size < 1024 * 1024 then return string.format("%.1f KiB", bytes / 1024) end
	if size < 1024 * 1024 * 1024 then return string.format("%.1f MiB", bytes / (1024 * 1024)) end
	return string.format("%.1f GiB", bytes / (1024 * 1024 * 1024))
end

---@param values number[]
local function sparkline(values)
	local low, high = math.huge, -math.huge
	for _, value in ipairs(values) do
		low = math.min(low, value)
		high = math.max(high, value)
	end
	const parts = {}
	for i, value in ipairs(values) do
		const level = high > low and math.floor((value - low) / (high - low) * (#SPARK_CHARS - 1) + 0.5) or 0
		parts[i] = SPARK_CHARS[level + 1]
	end
	return table.concat(parts)
end

---@param rank integer
---@return luaprof.Style
local function rankColor(rank)
	return rank == 1 and "red" or rank <= 3 and "yellow" or "white"
end

---@param lines string[]
---@param memory luaprof.MemoryProfile
---@param style fun(style: luaprof.Style, text: string): string
---@param separator string
local function reportLeaks(lines, memory, style, separator)
	lines[#lines + 1] = ""
	if memory.heapError then
		lines[#lines + 1] = "  " .. style("red", "Heap snapshots failed: " .. memory.heapError)
		return
	end
	const snapshots = memory.snapshots
	const first, last = snapshots[1], snapshots[#snapshots]
	if not first or not last or #snapshots < 2 then
		lines[#lines + 1] = "  " .. style("gray", "Leak suspects: the run was too short for two heap snapshots")
		return
	end
	const span = first.label and string.format("%q → %q", first.label, last.label)
		or string.format("%dms → %dms", first.atMs, last.atMs)
	lines[#lines + 1] = "  " .. style("bold", "Leak suspects") .. " · "
		.. style("gray", string.format("%d heap snapshots (%s), reachable %s → %s",
			#snapshots, span, formatBytes(first.attributed), formatBytes(last.attributed)))
	lines[#lines + 1] = style("gray", "  what kept growing, by the variable or field that holds it")
	lines[#lines + 1] = separator
	if #memory.leaks == 0 then
		lines[#lines + 1] = "  " .. style("green", "No steadily growing retainers")
		return
	end
	for i, leak in ipairs(memory.leaks) do
		if i > MAX_LEAKS then break end
		lines[#lines + 1] = "  " .. style(rankColor(i), string.format("%-10s", "+" .. formatBytes(leak.growth)))
			.. "  " .. style("gray", sparkline(leak.series))
			.. "  " .. leak.path
			.. (leak.items > 0 and style("gray", string.format("  +%d items", leak.items)) or "")
	end
end

--- "caller ← its caller ← …", for the frames above the first.
---@param stack luaprof.Frame[]
local function callersOf(stack)
	const callers = {}
	for i, frame in ipairs(stack) do
		if i > MAX_CALLERS + 1 then
			callers[#callers + 1] = "…"
			break
		elseif i > 1 then
			callers[#callers + 1] = frames.label(frame)
		end
	end
	return table.concat(callers, " ← ")
end

---@param lines string[]
---@param memory luaprof.MemoryProfile
---@param style fun(style: luaprof.Style, text: string): string
---@param locate fun(location: string): string
---@param separator string
local function reportSites(lines, memory, style, locate, separator)
	const sites = {}
	for stack, bytes in pairs(memory.stacks) do sites[#sites + 1] = { stack = stack, bytes = bytes } end
	if #sites == 0 then return end
	table.sort(sites, |left, right| -> left.bytes > right.bytes)

	lines[#lines + 1] = ""
	lines[#lines + 1] = "  " .. style("bold", "Allocation sites")
	lines[#lines + 1] = style("gray", string.format(
		"  memory that grew between %dms samples, charged to the line running at the sample", memory.intervalMs))
	lines[#lines + 1] = separator
	for i, site in ipairs(sites) do
		if i > MAX_SITES then break end
		const share = memory.allocated > 0 and site.bytes / memory.allocated or 0
		const stack = frames.parse(site.stack, locate)
		const top = stack[1] or { name = site.stack }
		lines[#lines + 1] = "  " .. style(rankColor(i), string.format("%5.1f%%", share * 100))
			.. "  " .. style("gray", string.format("%-10s", formatBytes(site.bytes)))
			.. "  " .. style("bold", top.name)
			.. (top.location and style("cyan", "  " .. top.location) or "")
		if #stack > 1 then lines[#lines + 1] = CALLER_INDENT .. style("gray", "← " .. callersOf(stack)) end
	end
end

---@param lines string[]
---@param memory luaprof.MemoryProfile
---@param style fun(style: luaprof.Style, text: string): string
---@param locate fun(location: string): string
local function reportMemory(lines, memory, style, locate)
	const separator = "  " .. style("gray", string.rep("─", 54))
	lines[#lines + 1] = ""
	lines[#lines + 1] = "  " .. style("bold", "Memory") .. " · "
		.. style("cyan", formatBytes(memory.retained)) .. " retained after exit · "
		.. style("gray", formatBytes(memory.peak) .. " peak")
	lines[#lines + 1] = separator
	lines[#lines + 1] = "  " .. style("gray", string.format(
		"Sampled growth: %s in total, including garbage that was collected later", formatBytes(memory.allocated)))
	reportLeaks(lines, memory, style, separator)
	reportSites(lines, memory, style, locate, separator)
	lines[#lines + 1] = ""
end

return reportMemory
