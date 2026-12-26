# prof

Profiles a Lua state of [lua-sys](https://github.com/lde-org/lua-sys): where its CPU time goes, what holds
its memory, and why the JIT compiler gave up. For [lde](https://lde.sh).

```lua
local lua = require("lua-sys")
local prof = require("prof")

local state = lua:lde():new()
local program = assert(prof.compile(state, source, "@main.lua"))

local session = assert(prof.start(state, { cpu = true, memory = true, jit = true }))
program:eval()
local profile = assert(session:stop())
state:close()

print(prof.report(profile))
```

`prof.compile` is like `state:load`, but compiles at once. Otherwise the program's own bytecode counts as
memory that it kept.

`profile` is plain data: `profile.cpu`, `profile.memory` and `profile.jit`. prof prints nothing and writes
no files. These return a string, or nothing and why:

| Function | Returns |
|---|---|
| `prof.report(profile, options)` | text for a terminal |
| `prof.toJson(profile)` | the CPU and memory parts as JSON |
| `prof.flamegraph(profile, title)` | an HTML page of the CPU time by call stack |
| `prof.memoryGraph(profile, title, options)` | an HTML page of the memory over time |

## Options

`prof.start` takes, besides `cpu`, `memory` and `jit`:

- `cwd`: paths below it are shown without it. The report of `jit` shows source lines of the files in it.
- `guestModule`: with `memory`, the program gets `require(guestModule).snapshot(label)`. With two or more
  labeled snapshots, leaks are looked for between them.
- `onAbort(site)`: with `jit`, called at once for each new place where the JIT compiler gave up.

`prof.report` takes:

- `style(style, text)`: colors a text. `style` is a color or `"bold"`.
- `highlight(line)`: colors a line of Lua.
- `shorten(location)`: makes a location like `src/main.lua:3` shorter. `memoryGraph` takes it, too.
- `cpu`, `memory`, `jit`: `false` leaves a part out.
