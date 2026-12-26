const test = require("lde-test")
const frames = require("luaprof.frames")

test.it("shortens Windows and POSIX locations the same way", function()
	test.equal(frames.locator([[C:\work\app]])([[C:\work\app\src\main.lua:3]]), [[src\main.lua:3]])
	test.equal(frames.locator("C:/work/app")([[C:\work\app\src\main.lua:3]]), [[src\main.lua:3]],
		"the directory can come with forward slashes while LuaJIT reports backslashes")
	test.equal(frames.locator("/work/app")("/work/app/main.lua:3"), "main.lua:3")
end)

test.it("a sibling directory that shares the prefix is not inside", function()
	test.equal(frames.locator("/work/app")("/work/application/main.lua:3"), "/work/application/main.lua:3")
end)

test.it("the caller can shorten further", function()
	const locate = frames.locator("/work", location -> (location:gsub("^build/", "")))
	test.equal(locate("/work/build/main.lua:3"), "main.lua:3")
end)

test.it("nameless functions and main chunks get a name, builtins are dropped", function()
	const parsed = frames.parse("/a.lua:7@/a.lua:8;pcall@[builtin#20];/a.lua:0@/a.lua:12", location -> location)
	test.equal(#parsed, 2)
	test.equal(frames.label(assert(parsed[1])), "function /a.lua:8")
	test.equal(frames.label(assert(parsed[2])), "main chunk /a.lua:12")
end)
