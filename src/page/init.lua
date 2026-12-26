--- Puts data and text into a page, and what the pages have in common.
const json = require("json")
const flame = require("luaprof.page.flame")

const page = {}

const STYLE = [==[
*{box-sizing:border-box;margin:0;padding:0}
body{background:#111;color:#ccc;font:13px/1.4 monospace;display:flex;flex-direction:column;height:100vh;overflow:hidden}
#bar{display:flex;gap:18px;align-items:baseline;padding:8px 14px;background:#1c1c1c;border-bottom:1px solid #2a2a2a;user-select:none}
#bar h1{font-size:13px;color:#eee}
canvas{display:block;width:100%}
#fg{flex:1;min-height:100px;cursor:pointer}
#tt{position:fixed;background:#222;border:1px solid #444;padding:6px 10px;font-size:12px;pointer-events:none;
    display:none;white-space:nowrap;color:#eee;border-radius:3px;box-shadow:0 2px 8px #0008}
]==]

---@param text string
local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

---@param template string # Has __TITLE__, __DATA__, __STYLE__ and __FLAME__ in it.
---@param title string
---@param data table<string, unknown>
---@return string? html
---@return string? err
function page.render(template, title, data)
	const encoded = json.encode(data)
	if not encoded then return nil, "cannot encode the data of the page" end
	return (template:gsub("__(%u+)__", {
		TITLE = escape(title),
		-- A name with "</script>" or "<!--" in it must not end the script. A "<" is only ever inside of strings.
		DATA = encoded:gsub("<", "\\u003c"),
		STYLE = STYLE,
		FLAME = flame,
	}))
end

return page
