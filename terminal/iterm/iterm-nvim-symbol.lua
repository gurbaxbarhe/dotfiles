-- Sourced by iterm-nvim: jumps to the definition named by $ITERM_NVIM_SYMBOL,
-- a dotted qualified name such as `Class.method` or `my_func`.
local symbol = vim.env.ITERM_NVIM_SYMBOL
vim.env.ITERM_NVIM_SYMBOL = nil
if not symbol or symbol == "" then
	return
end

local parts = vim.split(symbol, ".", { plain = true })
local buf = vim.api.nvim_get_current_buf()

local function is_definition(node)
	local t = node:type()
	return t:find("definition") or t:find("declaration") or t:find("declarator")
end

local function definition_name(node)
	if not is_definition(node) then
		return nil
	end
	local name = node:field("name")[1]
	return name and vim.treesitter.get_node_text(name, buf)
end

-- Depth-first search for parts[i], then parts[i + 1] inside the match, and so on.
local function find(node, i)
	for child in node:iter_children() do
		if definition_name(child) == parts[i] then
			if i == #parts then
				return child
			end
			local found = find(child, i + 1)
			if found then
				return found
			end
		end
		local found = find(child, i)
		if found then
			return found
		end
	end
end

local function treesitter_lookup()
	local ok, parser = pcall(vim.treesitter.get_parser, buf)
	if not ok or not parser then
		return nil
	end
	local root = parser:parse()[1]:root()
	local node = find(root, 1)
	if not node and #parts > 1 then
		parts = { parts[#parts] }
		node = find(root, 1)
	end
	if node then
		local name = node:field("name")[1] or node
		local row, col = name:range()
		return row + 1, col
	end
end

local function regex_lookup()
	local name = parts[#parts]
	for _, pattern in ipairs({ [[\v<]] .. name .. [[>\s*[:=]], [[\V\<]] .. name .. [[\>]] }) do
		local row = vim.fn.search(pattern, "cnw")
		if row > 0 then
			local col = vim.fn.match(vim.fn.getline(row), pattern)
			return row, math.max(col, 0)
		end
	end
end

local row, col = treesitter_lookup()
if not row then
	row, col = regex_lookup()
end
if row then
	vim.api.nvim_win_set_cursor(0, { row, col })
	vim.cmd("normal! zz")
end

