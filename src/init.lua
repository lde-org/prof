--- Profiles a Lua state of lua-sys: where its CPU time goes, what holds its memory, and why the JIT compiler
--- gave up. Nothing here prints or writes files, everything comes back as data or as a string.
const json = require("json")
const Cpu = require("luaprof.cpu")
const Memory = require("luaprof.memory")
const aborts = require("luaprof.aborts")
const sampler = require("luaprof.sampler")

const JSON_VERSION = 1

const luaprof = {}

---@class luaprof.Options
---@field cpu boolean? # Where the time goes.
---@field memory boolean? # Who allocates, what is still there at the end, and what kept growing.
---@field jit boolean? # Which traces were aborted, and why.
---@field cwd string? # Paths below it are shown without it, and with `jit` its files are shown where a trace was aborted.
---@field guestModule string? # With `memory`, the guest gets `require(guestModule).snapshot(label)`.
---@field onAbort (fun(site: luaprof.AbortSite))? # With `jit`, called at once for each new place.

--- What was measured, as plain data. Only the parts that were asked for are there.
---@class luaprof.Profile
---@field intervalMs number
---@field cwd string?
---@field cpu luaprof.CpuProfile?
---@field memory luaprof.MemoryProfile?
---@field jit luaprof.JitProfile?

---@class luaprof.Session
---@field cwd string?
---@field cpu luaprof.Cpu?
---@field memory luaprof.Memory?
---@field stopSampling (fun(): number)?
---@field finishJit (fun(): luaprof.JitProfile)?
---@field isStopped boolean
const Session = {}
Session.__index = Session

--- A chunk like that of `state:load`, but compiled now. lua-sys compiles when a chunk first runs. The
--- bytecode would then count as memory that the program allocated and kept.
---@param state lua.State
---@param source string
---@param chunkName string?
---@return lua.Chunk? chunk
---@return string? err
function luaprof.compile(state, source, chunkName)
	if not state.L then return nil, "the state is closed" end
	const chunk = state:load(source, chunkName)
	-- Not public in lua-sys, but nothing public compiles without running. The chunk keeps the function.
	const isCompiled, guest, index = pcall(chunk._compile, chunk)
	if not isCompiled then return nil, tostring(guest) end
	const raw = state.rt.raw --[[@as unknown]] --[[@as luaprof.Raw]]
	raw.settop(guest --[[@as lua.raw.State]], index - 1)
	return chunk
end

---@param state lua.State
---@param options luaprof.Options
---@return luaprof.Session
local function startSession(state, options)
	const session = setmetatable({ cwd = options.cwd, isStopped = false }, Session)
	if options.jit then session.finishJit = aborts.watch(state, options.onAbort) end
	if options.cpu then session.cpu = Cpu.new() end
	if options.memory then
		session.memory = Memory.new(state, sampler.INTERVAL_MS, options.guestModule)
		session.memory:takeBaseline()
	end
	if session.cpu or session.memory then
		session.stopSampling = sampler.start(state, session.cpu, session.memory)
	end
	return session
end

--- Profiles what runs in the state from now on. Compile the program before, with `luaprof.compile`.
---@param state lua.State
---@param options luaprof.Options
---@return luaprof.Session? session
---@return string? err
function luaprof.start(state, options)
	if not state.L then return nil, "the state is closed" end
	if not (options.cpu or options.memory or options.jit) then return nil, "nothing to profile was chosen" end
	const isStarted, session = pcall(startSession, state, options)
	if not isStarted then return nil, tostring(session) end
	return session
end

---@param session luaprof.Session
---@return luaprof.Profile
local function finishSession(session)
	const sampledMs = session.stopSampling and session.stopSampling() or 0
	return {
		intervalMs = sampler.INTERVAL_MS,
		cwd = session.cwd,
		cpu = session.cpu and session.cpu:finish(),
		memory = session.memory and session.memory:finish(sampledMs),
		-- After the memory, whose baseline was measured with the hook in place.
		jit = session.finishJit and session.finishJit(),
	}
end

--- Has to be called before the state is closed.
---@return luaprof.Profile? profile
---@return string? err
function Session:stop()
	if self.isStopped then return nil, "the session was stopped before" end
	self.isStopped = true
	const isFinished, profile = pcall(finishSession, self)
	if not isFinished then return nil, tostring(profile) end
	return profile
end

--- The CPU and memory parts as JSON.
---@param profile luaprof.Profile
---@return string? text
---@return string? err
function luaprof.toJson(profile)
	const cpu = profile.cpu
	const text = json.encode({
		version = JSON_VERSION,
		intervalMs = profile.intervalMs,
		total = cpu and cpu.total,
		totalMs = cpu and cpu.total * profile.intervalMs,
		vmstates = cpu and cpu.vmstates,
		hotspots = cpu and cpu.hotspots,
		stacks = cpu and cpu.stacks,
		memory = profile.memory,
	})
	if not text then return nil, "cannot encode the profile" end
	return text
end

--- The profile as text for a terminal.
---@param profile luaprof.Profile
---@param options luaprof.ReportOptions?
---@return string
function luaprof.report(profile, options)
	return require("luaprof.report")(profile, options or {})
end

--- A page which shows the CPU time by call stack.
---@param profile luaprof.Profile
---@param title string?
---@param options { shorten: (fun(location: string): string)? }? # As for `memoryGraph`.
---@return string? html
---@return string? err
function luaprof.flamegraph(profile, title, options)
	return require("luaprof.page.flamegraph")(profile, title, options and options.shorten)
end

--- A page which shows the memory over time, and which call stacks allocated it.
---@param profile luaprof.Profile
---@param title string?
---@param options { shorten: (fun(location: string): string)? }? # `shorten` makes a location shorter still, once the working directory is off.
---@return string? html
---@return string? err
function luaprof.memoryGraph(profile, title, options)
	return require("luaprof.page.memory")(profile, title, options and options.shorten)
end

return luaprof
