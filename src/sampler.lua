--- Runs LuaJIT's sampling profiler on a state, and hands each sample to who counts it.
const sampler = { INTERVAL_MS = 1 }

--- What is used of the C API of LuaJIT, which lua-sys has no types for.
---@interface luaprof.Raw
---@field settop fun(thread: lua.raw.State, index: integer)
---@field gc fun(thread: lua.raw.State, what: integer, data: integer): integer
---@field jit_profile_start fun(thread: lua.raw.State, mode: string, onSample: (fun(data: unknown, thread: lua.raw.State, samples: integer, vmstate: integer)), data: nil)
---@field jit_profile_stop fun(thread: lua.raw.State)
---@field jit_profile_dumpstack fun(thread: lua.raw.State, format: string, depth: integer): string

-- 'p' keeps the full path, 'f' writes the name of the function and 'l' the module:line that is running.
const STACK_FORMAT = "pf@l;"
const STACK_DEPTH = 32

-- Line mode ("l"), so that a sample carries the line that was running rather than the line of the
-- function's entry: function mode ("f") delivers at function boundaries, where a one-line function is
-- indistinguishable from its caller and the name can come from a stale call site. The cost is a check on
-- every source line of compiled code: a profiled run is noticeably slower, and its times are no benchmark.
const MODE = "li" .. sampler.INTERVAL_MS

---@param state lua.State
---@param cpu luaprof.Cpu?
---@param memory luaprof.Memory?
---@return fun(): number stop # Returns the CPU time that was sampled, in milliseconds.
function sampler.start(state, cpu, memory)
	const guest, raw = assert(state.L, "the state is closed"), state.rt.raw --[[@as unknown]] --[[@as luaprof.Raw]]
	local total = 0

	---@type fun(data: unknown, thread: lua.raw.State, samples: integer, vmstate: integer)
	const onSample = function(_, thread, samples, vmstateCode)
		if memory then
			samples = memory.heap:discount(samples, sampler.INTERVAL_MS)
			if samples == 0 then return end
		end
		total += samples
		const vmstate = string.char(vmstateCode)
		const dumped = vmstate ~= "G" and raw.jit_profile_dumpstack(thread, STACK_FORMAT, STACK_DEPTH) or ""
		const stack = dumped ~= "" and dumped:sub(1, -2) or nil
		if memory then memory:sample(total * sampler.INTERVAL_MS, stack) end
		if cpu then cpu:add(samples, vmstate, stack) end
	end
	raw.jit_profile_start(guest, MODE, onSample, nil)

	return function()
		raw.jit_profile_stop(guest)
		return total * sampler.INTERVAL_MS
	end
end

return sampler
