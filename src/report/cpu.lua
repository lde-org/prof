const BAR_WIDTH = 20
const MAX_HOTSPOTS = 20

---@type { code: string, label: string, color: luaprof.Style }[]
const VM_STATES = {
	{ code = "N", label = "JIT compiled", color = "green" },
	{ code = "I", label = "Interpreted", color = "yellow" },
	{ code = "C", label = "C code", color = "cyan" },
	{ code = "G", label = "GC", color = "red" },
	{ code = "J", label = "JIT compiler", color = "magenta" },
}

---@param milliseconds number
local function formatTime(milliseconds)
	if milliseconds < 1000 then return string.format("~%dms", milliseconds) end
	return string.format("~%.1fs", milliseconds / 1000)
end

---@param share number # 0 to 1
---@param color luaprof.Style
---@param style fun(style: luaprof.Style, text: string): string
local function bar(share, color, style)
	const filled = math.max(0, math.min(BAR_WIDTH, math.floor(share * BAR_WIDTH + 0.5)))
	const empty = BAR_WIDTH - filled
	return (filled > 0 and style(color, string.rep("█", filled)) or "")
		.. (empty > 0 and style("gray", string.rep("░", empty)) or "")
end

---@param lines string[]
---@param cpu luaprof.CpuProfile
---@param intervalMs number
---@param style fun(style: luaprof.Style, text: string): string
---@param locate fun(location: string): string
local function reportCpu(lines, cpu, intervalMs, style, locate)
	const total = cpu.total
	if total == 0 then
		lines[#lines + 1] = "  " .. style("yellow", "Profile: no samples collected")
		return
	end
	const separator = "  " .. style("gray", string.rep("─", 54))

	lines[#lines + 1] = ""
	lines[#lines + 1] = "  " .. style("bold", "Profile") .. " · " .. style("cyan", formatTime(total * intervalMs))
		.. " · " .. style("gray", string.format("%d samples @ %dms", total, intervalMs))
	lines[#lines + 1] = separator
	lines[#lines + 1] = ""
	lines[#lines + 1] = "  " .. style("bold", "VM State")
	for _, state in ipairs(VM_STATES) do
		const count = cpu.vmstates[state.code] or 0
		if count > 0 then
			lines[#lines + 1] = "  " .. style(state.color, string.format("%-12s", state.label))
				.. "  " .. bar(count / total, state.color, style)
				.. "  " .. style("gray", string.format("%5.1f%%", count / total * 100))
		end
	end

	lines[#lines + 1] = ""
	lines[#lines + 1] = "  " .. style("bold", "Hotspots")
	lines[#lines + 1] = separator
	for i, hotspot in ipairs(cpu.hotspots) do
		if i > MAX_HOTSPOTS then break end
		const color = i == 1 and "red" or i <= 3 and "yellow" or "white"
		lines[#lines + 1] = "  " .. style(color, string.format("%5.1f%%", hotspot.count / total * 100))
			.. "  " .. style("gray", string.format("%-7s", formatTime(hotspot.count * intervalMs)))
			.. "  " .. locate(hotspot.loc)
			.. (hotspot.label and "  " .. style("gray", hotspot.label) or "")
	end
	lines[#lines + 1] = ""
end

return reportCpu
