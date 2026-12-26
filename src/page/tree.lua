---@class luaprof.TreeNode
---@field n string # Name.
---@field v number # Value, with that of the children.
---@field c luaprof.TreeNode[]

--- A tree of { "outer;…;inner" = count }.
---@param stacks table<string, number>
---@param rootName string
---@return luaprof.TreeNode
local function buildTree(stacks, rootName)
	---@type luaprof.TreeNode
	const root = { n = rootName, v = 0, c = {} }
	for stack, count in pairs(stacks) do
		root.v += count
		local node = root
		for name in stack:gmatch("[^;]+") do
			local child
			for _, candidate in ipairs(node.c) do
				if candidate.n == name then
					child = candidate
					break
				end
			end
			if not child then
				child = { n = name, v = 0, c = {} }
				node.c[#node.c + 1] = child
			end
			child.v += count
			node = child
		end
	end
	return root
end

return buildTree
