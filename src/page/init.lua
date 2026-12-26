--- Puts data and text into a page, and what the pages have in common.
const json = require("json")
const script = require("luaprof.page.script")
const style = require("luaprof.page.style")

const page = {}

---@param text string
local function escape(text)
	return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
end

---@param template string # Has __TITLE__, __DATA__, __STYLE__ and __SCRIPT__ in it.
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
		STYLE = style,
		SCRIPT = script,
	}))
end

return page
