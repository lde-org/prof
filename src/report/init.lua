--- The profile as text. Each part of it has a module of its own.
const frames = require("prof.frames")
const reportAborts = require("prof.report.aborts")
const reportCpu = require("prof.report.cpu")
const reportMemory = require("prof.report.memory")

---@alias prof.Style "bold"|"gray"|"red"|"yellow"|"green"|"cyan"|"magenta"|"white"

---@class prof.ReportOptions
---@field style (fun(style: prof.Style, text: string): string)? # Colors a text.
---@field highlight (fun(line: string): string)? # Colors a line of Lua.
---@field shorten (fun(location: string): string)? # Makes a location shorter still, once the working directory is off.
---@field cpu boolean? # `false` leaves this part out, as below.
---@field memory boolean?
---@field jit boolean?

---@param _ prof.Style
---@param text string
local function plain(_, text)
	return text
end

---@param line string
local function same(line)
	return line
end

---@param profile prof.Profile
---@param options prof.ReportOptions
---@return string
local function report(profile, options)
	const style = options.style or plain
	const locate = frames.locator(profile.cwd, options.shorten)
	const lines = {}
	if profile.cpu and options.cpu ~= false then
		reportCpu(lines, profile.cpu, profile.intervalMs, style, locate)
	end
	if profile.memory and options.memory ~= false then
		reportMemory(lines, profile.memory, style, locate)
	end
	if profile.jit and options.jit ~= false then
		reportAborts(lines, profile.jit, profile.cwd, locate, style, options.highlight or same)
	end
	if #lines == 0 then return "" end
	return table.concat(lines, "\n") .. "\n"
end

return report
