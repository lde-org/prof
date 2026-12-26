const fs = require("fs")
const path = require("path")

---@param text string
---@return string[]
local function splitLines(text)
	const lines = {}
	for line in (text .. "\n"):gmatch("(.-)\r?\n") do lines[#lines + 1] = line end
	return lines
end

---@param lines string[]
---@param site luaprof.AbortSite
---@param source string[]
---@param style fun(style: luaprof.Style, text: string): string
---@param highlight fun(line: string): string
local function addSnippet(lines, site, source, style, highlight)
	const lastLine = math.min(#source, site.line + 1)
	const width = #tostring(lastLine)
	for number = math.max(1, site.line - 1), lastLine do
		const code = (source[number] or ""):gsub("\t", "    ")
		lines[#lines + 1] = style("gray", string.format("%" .. width .. "d | ", number)) .. highlight(code)
		if number == site.line then
			const first = code:find("%S") or 1
			lines[#lines + 1] = style("gray", string.rep(" ", width) .. " | ") .. string.rep(" ", first - 1)
				.. style("yellow", style("bold", string.rep("^", math.max(1, #code - first + 1))))
				.. " " .. style("yellow", site.reason)
		end
	end
end

---@param lines string[]
---@param profile luaprof.JitProfile
---@param cwd string?
---@param locate fun(location: string): string
---@param style fun(style: luaprof.Style, text: string): string
---@param highlight fun(line: string): string
local function reportAborts(lines, profile, cwd, locate, style, highlight)
	if profile.error then
		lines[#lines + 1] = style("yellow", "jit") .. ": " .. style("red", "not available: " .. profile.error)
		return
	end
	const sites = profile.sites
	lines[#lines + 1] = style("yellow", "jit") .. ": " .. style("gray", string.format(
		"%d traces compiled, %d aborted (%d site%s)",
		profile.compiled, profile.aborted, #sites, #sites == 1 and "" or "s"))

	---@type table<string, string[]>
	const sources = {}
	---@param file string
	local function sourceOf(file)
		if not sources[file] then
			sources[file] = splitLines(fs.read(cwd and path.resolve(cwd, file) or file) or "")
		end
		return sources[file]
	end

	for _, site in ipairs(sites) do
		const place = locate(string.format("%s:%d", site.file, site.line))
		const count = style("yellow", string.format("%d×", site.count))
		const source = sourceOf(site.file)
		if source[site.line] then
			addSnippet(lines, site, source, style, highlight)
			lines[#lines + 1] = "  " .. style("gray", place) .. " " .. count
		else
			lines[#lines + 1] = "  " .. style("gray", place .. " - " .. site.reason) .. " " .. count
		end
	end
end

return reportAborts
