--- Why the JIT compiler gave up: a hook in the guest counts the traces, and keeps where and why one was
--- aborted.
const aborts = {}

-- Trace compiler error codes in order from the bundled LuaJIT fork's src/lj_traceerr.h; the callback passes the code as an integer, %s/%d filled from errinfo.
---@type table<integer, string>
const TRACE_ERRORS = {
	[0]  = "error thrown or hook called during recording",
	[1]  = "trace too short",
	[2]  = "trace too long",
	[3]  = "trace too deep",
	[4]  = "too many snapshots",
	[5]  = "blacklisted",
	[6]  = "retry recording",
	[7]  = "NYI: bytecode %s",
	[8]  = "leaving loop in root trace",
	[9]  = "inner loop in root trace",
	[10] = "loop unroll limit reached",
	[11] = "bad argument type",
	[12] = "JIT compilation disabled for function",
	[13] = "call unroll limit reached",
	[14] = "down-recursion, restarting",
	[15] = "NYI: unsupported variant of FastFunc %s",
	[16] = "NYI: return to lower frame",
	[17] = "store with nil or NaN key",
	[18] = "missing metamethod",
	[19] = "looping index lookup",
	[20] = "NYI: mixed sparse/dense table",
	[21] = "symbol not in cache",
	[22] = "NYI: unsupported C type conversion",
	[23] = "NYI: unsupported C function type",
	[24] = "guard would always fail",
	[25] = "too many PHIs",
	[26] = "persistent type instability",
	[27] = "failed to allocate mcode memory",
	[28] = "machine code too long",
	[29] = "hit mcode limit (retrying)",
	[30] = "too many spill slots",
	[31] = "inconsistent register allocation",
	[32] = "NYI: cannot assemble IR instruction %d",
	[33] = "NYI: PHI shuffling too complex",
	[34] = "NYI: register coalescing too complex",
}

-- Bytecode opcode names in order from the fork's src/lj_bc.h; the NYIBC abort's errinfo is the opcode number, decoded to a name here.
---@type string[]
const BC_NAMES = {
	"ISLT", "ISGE", "ISLE", "ISGT", "ISEQV", "ISNEV", "ISEQS", "ISNES",
	"ISEQN", "ISNEN", "ISEQP", "ISNEP", "ISTC", "ISFC", "IST", "ISF",
	"ISTYPE", "ISNUM", "MOV", "NOT", "UNM", "LEN", "ADDVN", "SUBVN",
	"MULVN", "DIVVN", "MODVN", "ADDNV", "SUBNV", "MULNV", "DIVNV", "MODNV",
	"ADDVV", "SUBVV", "MULVV", "DIVVV", "MODVV", "POW", "CAT", "KSTR",
	"KCDATA", "KSHORT", "KNUM", "KPRI", "KNIL", "UGET", "USETV", "USETS",
	"USETN", "USETP", "UCLO", "FNEW", "TNEW", "TDUP", "GGET", "GSET",
	"TGETV", "TGETS", "TGETB", "TGETR", "TSETV", "TSETS", "TSETB", "TSETM",
	"TSETR", "CALLM", "CALL", "CALLMT", "CALLT", "ITERC", "ITERN", "VARG",
	"ISNEXT", "RETM", "RET", "RET0", "RET1", "FORI", "JFORI", "FORL", "IFORL", "JFORL",
	"ITERL", "IITERL", "JITERL", "LOOP", "ILOOP", "JLOOP", "JMP", "BNOT",
	"BAND", "BOR", "BXOR", "BSHL", "BSHR", "BSAR", "FUNCF", "IFUNCF",
	"JFUNCF", "FUNCV", "IFUNCV", "JFUNCV", "FUNCC", "FUNCCW",
}

const NYI_BYTECODE = 7

---@class luaprof.AbortSite
---@field count integer
---@field reason string
---@field file string # Its name alone: LuaJIT does not tell the directory here.
---@field line integer

---@class luaprof.JitProfile
---@field compiled integer
---@field aborted integer
---@field sites luaprof.AbortSite[] # The most frequent first.
---@field error string? # Why nothing was recorded, as in a LuaJIT without the JIT compiler.

---@param code integer
---@param detail string? # What the compiler adds to some errors.
---@return string
function aborts.reason(code, detail)
	const template = TRACE_ERRORS[code]
	if not template then return "unknown trace error " .. tostring(code) end
	if code == NYI_BYTECODE then
		const opcode = tonumber(detail or "")
		return (opcode and BC_NAMES[opcode + 1] or detail or "?") .. " is NYI"
	end
	if template:find("%%") then return (template:gsub("%%[sd]", || -> detail or "?")) end
	return template
end

const HOOK = [==[
const report = ...
const util = require("jit.util")

local function onTrace(event, trace, func, pos, reason, detail)
	if event == "stop" then
		report.compiled()
		return
	end
	if event ~= "abort" then return end

	-- The exact aborting location: funcinfo(func, pc) reports the function's
	-- source plus the line of the bytecode position — the same trick jit.v
	-- uses.
	local file, line = "?", -1
	const info = util.funcinfo(func, pos)
	if type(info) == "table" and info.loc then
		const locFile, locLine = tostring(info.loc):match("^(.-):(%d+)$")
		if locFile then
			file, line = locFile, tonumber(locLine) or -1
		else
			file = tostring(info.loc)
		end
	end
	report.aborted(file, line, reason, tostring(detail))
end

jit.attach(onTrace, "trace")
return function() jit.attach(onTrace) end
]==]

---@param state lua.State
---@param onAbort (fun(site: luaprof.AbortSite))? # Called the first time at each site.
---@return fun(): luaprof.JitProfile finish
function aborts.watch(state, onAbort)
	---@type luaprof.JitProfile
	const profile = { compiled = 0, aborted = 0, sites = {} }
	---@type table<string, luaprof.AbortSite>
	const known = {}

	---@param file string
	---@param line integer
	---@param code integer
	---@param detail string
	local function onAborted(file, line, code, detail)
		profile.aborted += 1
		const reason = aborts.reason(code, detail)
		const key = file .. ":" .. line .. " " .. reason
		local site = known[key]
		if site then
			site.count += 1
			return
		end
		site = { count = 1, reason = reason, file = file, line = line }
		known[key] = site
		profile.sites[#profile.sites + 1] = site
		if onAbort then onAbort(site) end
	end

	const isAttached, detach = state:load(HOOK, "@luaprof"):pcall({
		compiled = function() profile.compiled += 1 end,
		aborted = onAborted,
	})
	if not isAttached then profile.error = tostring(detach) end

	return function()
		if isAttached then (detach --[[@as fun()]])() end
		table.sort(profile.sites, |left, right| -> left.count > right.count)
		return profile
	end
end

return aborts
