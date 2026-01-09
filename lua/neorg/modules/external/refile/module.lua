local neorg = require('neorg.core')
local module = neorg.modules.create("external.refile")

-- Setup logging
local log_file = vim.fn.stdpath("data") .. "/neorg-refile.log"
local function log(msg)
	local file = io.open(log_file, "a")
	if file then
		file:write(string.format("[%s] %s\n", os.date("%Y-%m-%d %H:%M:%S"), msg))
		file:close()
	end
end

module.setup = function()
	return {
		success = true,
		requires = {
			"core.neorgcmd",
			"core.dirman",
			"core.integrations.treesitter",
		},
	}
end

module.config.public = {
	destinations = nil,     -- or table of named destinations: { todo = "roam/todo.norg", inbox = "inbox.norg" }
	fuzzy_finder = "Telescope", -- or FZF
	continue_to_refiled_note = {
		to = false,
		defined = false
	}
}


module.load = function()
	module.required["core.neorgcmd"].add_commands_from_table({
		["refile"] = {
			min_args = 0,
			max_args = 1,
			subcommands = {
				["defined"] = {
					min_args = 0,
					max_args = 1,  -- Allow optional destination name
					name = "external.refile.defined",
				},
				["to"] = {
					min_args = 0,
					max_args = 0,
					name = "external.refile.to",
				},
			}
		},
		["move"] = {
			min_args = 0,
			max_args = 0,
			subcommands = {
				["up"] = {
					min_args = 0,
					max_args = 0,
					name = "external.refile.move.up",
				},
				["down"] = {
					min_args = 0,
					max_args = 0,
					name = "external.refile.move.down",
				},
				["repeat"] = {
					min_args = 0,
					max_args = 0,
					name = "external.refile.move.repeat",
				},
			}
		},
		["pull"] = {
			min_args = 0,
			max_args = 0,
			name = "external.refile.pull"
		}
	})
end

module.events.subscribed = {
	["core.neorgcmd"] = {
		["external.refile.defined"] = true,
		["external.refile.to"] = true,
		["external.refile.move.up"] = true,
		["external.refile.move.down"] = true,
		["external.refile.move.repeat"] = true,
		["external.refile.pull"] = true
	}
}

---@param filename string
---@param lineno number?
---@return string|nil, table|nil Returns heading text and heading node
local get_heading_text = function(filename, lineno)
	local file = io.open(filename, "r")
	if not file then
		print("Cannot open file:", filename)
		return nil
	end

	local file_content = file:read("*all")
	file:close()

	local tree = vim.treesitter.get_string_parser(file_content, "norg"):parse()[1]
	local heading_query_string = [[
        (heading1
          title: (paragraph_segment) @paragraph_segment
        ) @heading1

        (heading2
          title: (paragraph_segment) @paragraph_segment
        ) @heading2

        (heading3
          title: (paragraph_segment) @paragraph_segment
        ) @heading3

        (heading4
          title: (paragraph_segment) @paragraph_segment
        ) @heading4

        (heading5
          title: (paragraph_segment) @paragraph_segment
        ) @heading5

        (heading6
          title: (paragraph_segment) @paragraph_segment
        ) @heading6
        ]]

	local heading_query = vim.treesitter.query.parse("norg", heading_query_string)
	local target_line = lineno - 1
	for _, node, _, _ in heading_query:iter_captures(tree:root(), file_content, 0, -1) do
		local row1, _, row2, _ = node:range()
		if row1 < lineno and row2 >= target_line then
			for child in node:iter_children() do
				local crow1, _, crow2, _ = child:range()
				if child:type() == "paragraph_segment" and (crow1 < lineno and crow2 >= target_line) then
					return vim.treesitter.get_node_text(child, file_content), node
				end
			end
		end
	end
	return nil, nil
end

---@param filename string
---@param lineno number?
---@return string|nil, string|nil, table|nil, string|nil, number|nil Returns heading text, section content, heading node, full heading line, and end row
local get_section_content = function(filename, lineno)
	local file = io.open(filename, "r")
	if not file then
		vim.notify("Cannot open file: " .. filename, vim.log.levels.ERROR)
		return nil, nil, nil, nil, nil
	end

	local file_content = file:read("*all")
	file:close()

	local tree = vim.treesitter.get_string_parser(file_content, "norg"):parse()[1]
	local root = tree:root()

	-- Query to find all headings
	local heading_query_string = [[
        (heading1) @heading
        (heading2) @heading
        (heading3) @heading
        (heading4) @heading
        (heading5) @heading
        (heading6) @heading
    ]]

	local heading_query = vim.treesitter.query.parse("norg", heading_query_string)
	local target_line = lineno - 1  -- Convert to 0-indexed

	log(string.format("\n=== FINDING HEADING at line %d (0-indexed: %d) ===", lineno, target_line))

	-- Find the most specific (deepest/smallest) heading at the cursor
	local current_heading = nil
	local smallest_range = math.huge

	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, row2, _ = node:range()
		if row1 <= target_line and row2 >= target_line then
			-- Cursor is within this heading's range
			-- Calculate the range size (smaller = more specific)
			local range_size = row2 - row1
			log(string.format("  Found containing heading: %s at rows %d-%d (range: %d)", node:type(), row1, row2, range_size))

			-- If cursor is exactly on a heading line, prefer the one that starts there
			if row1 == target_line then
				current_heading = node
				smallest_range = range_size
				log(string.format("    -> EXACT MATCH! Cursor is on heading start line. Selected %s", node:type()))
			elseif range_size < smallest_range then
				current_heading = node
				smallest_range = range_size
				log(string.format("    -> New smallest! Selected %s", node:type()))
			end
		end
	end

	if not current_heading then
		log("ERROR: No current heading found")
		return nil, nil, nil, nil, nil
	end

	-- Get the heading level and position
	local current_heading_type = current_heading:type()
	local current_level = tonumber(current_heading_type:match("heading(%d+)"))
	local start_row, _, _, _ = current_heading:range()

	log("=== GET_SECTION_CONTENT ===")
	log(string.format("Current heading type: %s, level: %d, start_row: %d", current_heading_type, current_level, start_row))

	-- Find the next heading at same or higher level to determine where this section ends
	local end_row = nil
	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, _, _ = node:range()
		if row1 > start_row then
			local level = tonumber(node:type():match("heading(%d+)"))
			log(string.format("  Checking heading at row %d, type: %s, level: %d", row1, node:type(), level))
			if level <= current_level then
				-- Found next heading at same or higher level
				end_row = row1 - 1  -- End just before this heading
				log(string.format("  FOUND boundary heading at row %d (level %d <= current level %d)", row1, level, current_level))
				log(string.format("  Setting end_row to %d", end_row))
				break
			else
				log(string.format("  Skipping (level %d > current level %d)", level, current_level))
			end
		end
	end

	-- If no next heading found, go to end of file
	if not end_row then
		end_row = root:end_() - 1
		log(string.format("No boundary heading found, using EOF at row %d", end_row))
	end

	-- Extract lines from start to end
	local lines = vim.split(file_content, "\n")
	local heading_line = lines[start_row + 1]  -- Convert 0-indexed to 1-indexed
	log(string.format("Heading line (row %d): %s", start_row, heading_line))

	-- Get content lines (everything after the heading line, up to end_row)
	local content_lines = {}
	for i = start_row + 2, end_row + 1 do
		if lines[i] then
			table.insert(content_lines, lines[i])
		end
	end
	local section_content = table.concat(content_lines, "\n")
	log(string.format("Extracted %d lines of content (from row %d to row %d)", #content_lines, start_row + 2, end_row + 1))
	log(string.format("Content preview (first 100 chars): %s", section_content:sub(1, 100)))

	-- Extract just the title for display purposes
	local heading_title = nil
	for child in current_heading:iter_children() do
		if child:type() == "paragraph_segment" and not heading_title then
			heading_title = vim.treesitter.get_node_text(child, file_content)
			break
		end
	end

	if not heading_title then
		heading_title = "Untitled"
	end

	log(string.format("RESULT: heading_title='%s', end_row=%d", heading_title, end_row))
	log("=== END GET_SECTION_CONTENT ===\n")

	return heading_title, section_content, current_heading, heading_line, end_row
end

---@param options table Table of options to display
---@param callback function Function to call with selected option
---@param prompt_name string|nil Optional prompt title/name (defaults to "Refile Destination")
---@return function|nil picker Returns a picker function or nil if fuzzy finder not available
local get_fuzzy_finder = function()
	if module.config.public.fuzzy_finder == "Telescope" then
		local success, _ = pcall(require, "telescope")
		if not success then
			return nil
		end

		local pickers = require("telescope.pickers")
		local finders = require("telescope.finders")
		local conf = require("telescope.config").values
		local actions = require("telescope.actions")
		local state = require("telescope.actions.state")

		return function(options, callback, prompt_name)
			pickers.new({}, {
				prompt_title = prompt_name or "Refile Destination",
				finder = finders.new_table({
					results = options,
					entry_maker = function(entry)
						-- Convert to string if needed
						local display_str = type(entry) == "string" and entry or vim.inspect(entry)
						return {
							value = entry,
							display = display_str,
							ordinal = display_str,
						}
					end,
				}),
				sorter = conf.generic_sorter({}),
				attach_mappings = function(prompt_bufnr, map)
					actions.select_default:replace(function()
						actions.close(prompt_bufnr)
						local selection = state.get_selected_entry()
						if selection then
							callback(selection.value)
						end
					end)
					return true
				end,
			}):find()
		end
	elseif module.config.public.fuzzy_finder == "Fzf" then
		local success, fzf_lua = pcall(require, "fzf-lua")
		if not success then
			return nil
		end

		return function(options, callback, prompt_name)
			fzf_lua.fzf_exec(options, {
				prompt = (prompt_name or "Refile Destination") .. "> ",
				actions = {
					['default'] = function(selected)
						if selected and selected[1] then
							callback(selected[1])
						end
					end,
				}
			})
		end
	elseif module.config.public.fuzzy_finder == "Snacks" then
		local success, snacks = pcall(require, "snacks")
		if not success then
			return nil
		end

		local picker = require("snacks.picker")

		return function(options, callback, prompt_name)
			picker.pick({
				source = options,
				prompt = prompt_name or "Refile Destination",
				on_select = function(selected)
					if selected then
						callback(selected)
					end
				end,
			})
		end
	else
		return nil
	end
end

module.private = {
	get_heading_text = get_heading_text,
	get_section_content = get_section_content,
	fuzzy_finder = get_fuzzy_finder,
	last_move_action = nil  -- Store the last move action for repeat
}

local refile_to_location = function(filename, lineno)
	local heading_text, section_content = get_section_content(filename, lineno)
	if heading_text then
		local message = string.format("Heading: %s\n\nContent:\n%s", heading_text, section_content or "(empty)")
		vim.notify(message, vim.log.levels.INFO)
	else
		vim.notify("No heading found at current position", vim.log.levels.WARN)
	end
end

---Perform the actual refiling operation
---@param target_file string Full path to target file
---@param heading_text string Display name of the heading
---@param heading_line string Full first line of heading (with task status, etc.)
---@param section_content string All content under the heading
---@param heading_node table The treesitter node for the heading
---@param end_row number The last row to delete (0-indexed)
---@param continue_to_note boolean Whether to open the target file after refiling
local perform_refile = function(target_file, heading_text, heading_line, section_content, heading_node, end_row, continue_to_note)
	vim.notify(string.format("Moving '%s' to:\n%s", heading_text, target_file), vim.log.levels.INFO)

	-- Build the content to insert (use full heading line to preserve task status, etc.)
	local content_to_insert = heading_line .. "\n" .. section_content .. "\n"

	-- Read target file if it exists
	local target_content = ""
	local target_handle = io.open(target_file, "r")
	if target_handle then
		target_content = target_handle:read("*all")
		target_handle:close()
	end

	-- Find where to insert: after metadata block or at the top
	local insert_position = 1
	local lines = vim.split(target_content, "\n", { plain = true })

	-- Check if file starts with metadata
	local in_metadata = false
	for i, line in ipairs(lines) do
		if line:match("^@document%.meta") then
			in_metadata = true
		elseif in_metadata and line:match("^@end") then
			-- Insert after the @end line
			insert_position = i + 1
			break
		end
	end

	-- Insert content at the determined position
	if insert_position > #lines then
		-- Append at end if position is beyond file length
		table.insert(lines, "")
		table.insert(lines, content_to_insert)
	else
		-- Insert after metadata (or at top if no metadata)
		table.insert(lines, insert_position, "")
		table.insert(lines, insert_position + 1, content_to_insert)
	end

	-- Write back to target file
	local write_handle = io.open(target_file, "w")
	if not write_handle then
		vim.notify("Cannot write to target file: " .. target_file, vim.log.levels.ERROR)
		return
	end
	write_handle:write(table.concat(lines, "\n"))
	write_handle:close()

	-- Delete from current buffer
	local start_row, _, _, _ = heading_node:range()
	local bufnr = vim.api.nvim_get_current_buf()

	log(string.format("=== PERFORM_REFILE DELETE ==="))
	log(string.format("Deleting from buffer: start_row=%d, end_row=%d", start_row, end_row))
	log(string.format("Will delete lines %d to %d (0-indexed)", start_row, end_row))

	-- Convert to 1-indexed for nvim_buf_set_lines (end_row is already 0-indexed)
	vim.api.nvim_buf_set_lines(bufnr, start_row, end_row + 1, false, {})

	log(string.format("Successfully refiled '%s' to %s", heading_text, target_file))
	vim.notify(string.format("Refiled '%s' to %s", heading_text, target_file), vim.log.levels.INFO)

	-- Open the target file if configured to do so
	if continue_to_note then
		vim.cmd.edit(target_file)
		log(string.format("Opened target file: %s", target_file))
	end
end

local refile_defined = function(destination_name)
	-- Get current file and cursor position
	local current_file = vim.api.nvim_buf_get_name(0)
	local current_line = vim.api.nvim_win_get_cursor(0)[1]

	-- Extract heading and content at current position
	local heading_text, section_content, heading_node, heading_line, end_row = get_section_content(current_file, current_line)

	if not heading_text then
		vim.notify("No heading found at current position", vim.log.levels.WARN)
		return
	end

	-- Get workspace path
	local workspace_info = module.required["core.dirman"].get_current_workspace()
	local workspace_path = tostring(workspace_info[2])

	-- If destination name provided, use it directly
	if destination_name and destination_name ~= "" then
		if not module.config.public.destinations then
			vim.notify("No destinations configured", vim.log.levels.ERROR)
			return
		end

		local dest_path = module.config.public.destinations[destination_name]
		if not dest_path then
			vim.notify(string.format("Destination '%s' not found in config", destination_name), vim.log.levels.ERROR)
			return
		end

		local target_file = workspace_path .. "/" .. dest_path
		perform_refile(target_file, heading_text, heading_line, section_content, heading_node, end_row, module.config.public.continue_to_refiled_note.defined)
		return
	end

	-- No destination name provided, show picker
	-- Build list of available destinations (names as display, paths as values)
	local destinations = {}

	if module.config.public.destinations then
		for name, path in pairs(module.config.public.destinations) do
			table.insert(destinations, { name = name, path = path })
		end
	end

	-- Check if we have any destinations
	if #destinations == 0 then
		vim.notify("No refile destinations configured", vim.log.levels.WARN)
		return
	end

	-- Sort destinations by name
	table.sort(destinations, function(a, b) return a.name < b.name end)

	-- Create display options (just the names)
	local display_options = {}
	for _, dest in ipairs(destinations) do
		table.insert(display_options, dest.name)
	end

	-- Get the picker function
	local picker = get_fuzzy_finder()

	if not picker then
		vim.notify("No fuzzy finder available", vim.log.levels.ERROR)
		return
	end

	-- Show picker with destination names
	picker(display_options, function(selected_name)
		-- Find the path for the selected name
		local selected_path = nil
		for _, dest in ipairs(destinations) do
			if dest.name == selected_name then
				selected_path = dest.path
				break
			end
		end

		if not selected_path then
			vim.notify("Selected destination not found", vim.log.levels.ERROR)
			return
		end

		local target_file = workspace_path .. "/" .. selected_path

		-- Perform the refile operation
		perform_refile(target_file, heading_text, heading_line, section_content, heading_node, end_row, module.config.public.continue_to_refiled_note.defined)
	end, "Refile to Destination")
end

local refile_to = function()
	-- Get current workspace
	local workspace_info = module.required["core.dirman"].get_current_workspace()
	local workspace_path = tostring(workspace_info[2])

	-- Get current file and cursor position
	local current_file = vim.api.nvim_buf_get_name(0)
	local current_line = vim.api.nvim_win_get_cursor(0)[1]

	-- Extract heading and content at current position
	local heading_text, section_content, heading_node, heading_line, end_row = get_section_content(current_file, current_line)

	if not heading_text then
		vim.notify("No heading found at current position", vim.log.levels.WARN)
		return
	end

	-- Find all .norg files in the workspace
	local handle = io.popen(string.format("find %s -type f -name '*.norg'", vim.fn.shellescape(workspace_path)))
	if not handle then
		vim.notify("Failed to search workspace for .norg files", vim.log.levels.ERROR)
		return
	end

	local result = handle:read("*all")
	handle:close()

	-- Parse the file list and make them relative to workspace
	local files = {}
	for file in result:gmatch("[^\r\n]+") do
		-- Make path relative to workspace
		local relative = file:gsub("^" .. vim.pesc(workspace_path) .. "/", "")
		table.insert(files, relative)
	end

	-- Sort files alphabetically
	table.sort(files)

	if #files == 0 then
		vim.notify("No .norg files found in workspace", vim.log.levels.WARN)
		return
	end

	-- Get the picker function
	local picker = get_fuzzy_finder()

	if not picker then
		vim.notify("No fuzzy finder available", vim.log.levels.ERROR)
		return
	end

	-- Show picker with all workspace files
	picker(files, function(selected)
		local target_file = workspace_path .. "/" .. selected

		-- Perform the refile operation
		perform_refile(target_file, heading_text, heading_line, section_content, heading_node, end_row, module.config.public.continue_to_refiled_note.to)
	end, "Refile to File")
end

local move_up = function()
	-- Get current file and cursor position
	local current_file = vim.api.nvim_buf_get_name(0)
	local current_line = vim.api.nvim_win_get_cursor(0)[1]
	local bufnr = vim.api.nvim_get_current_buf()

	-- Get current buffer content (use buffer, not file on disk)
	local buffer_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	local file_content = table.concat(buffer_lines, "\n")

	-- Parse buffer content with treesitter
	local tree = vim.treesitter.get_string_parser(file_content, "norg"):parse()[1]
	local root = tree:root()

	local heading_query_string = [[
        (heading1) @heading
        (heading2) @heading
        (heading3) @heading
        (heading4) @heading
        (heading5) @heading
        (heading6) @heading
    ]]
	local heading_query = vim.treesitter.query.parse("norg", heading_query_string)

	-- Find the heading at cursor position
	local target_line = current_line - 1  -- Convert to 0-indexed
	local current_heading = nil
	local smallest_range = math.huge

	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, row2, _ = node:range()
		if row1 <= target_line and row2 >= target_line then
			local range_size = row2 - row1
			if row1 == target_line then
				current_heading = node
				smallest_range = range_size
			elseif range_size < smallest_range then
				current_heading = node
				smallest_range = range_size
			end
		end
	end

	if not current_heading then
		vim.notify("No heading found at current position", vim.log.levels.WARN)
		return
	end

	-- Get the current heading level and position
	local current_level = tonumber(current_heading:type():match("heading(%d+)"))
	local start_row, _, _, _ = current_heading:range()

	-- Find where this heading's content ends
	local end_row = root:end_() - 1
	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, _, _ = node:range()
		if row1 > start_row then
			local level = tonumber(node:type():match("heading(%d+)"))
			if level <= current_level then
				end_row = row1 - 1
				break
			end
		end
	end

	log(string.format("\n=== MOVE UP ==="))
	log(string.format("Current heading: level %d, rows: %d-%d", current_level, start_row, end_row))

	-- Find the previous heading at the same level
	local previous_heading_row = nil
	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, _, _ = node:range()
		local level = tonumber(node:type():match("heading(%d+)"))

		if level == current_level and row1 < start_row then
			-- This is a same-level heading before the current one
			previous_heading_row = row1
			log(string.format("Found previous same-level heading at row %d", row1))
		end
	end

	if not previous_heading_row then
		vim.notify("No previous heading at the same level", vim.log.levels.WARN)
		log("No previous heading found at same level")
		return
	end

	-- Extract the lines to move (from start_row to end_row inclusive)
	local lines_to_move = vim.api.nvim_buf_get_lines(bufnr, start_row, end_row + 1, false)

	-- Delete the current heading from buffer
	log(string.format("Deleting rows %d to %d (%d lines)", start_row, end_row, #lines_to_move))
	vim.api.nvim_buf_set_lines(bufnr, start_row, end_row + 1, false, {})

	-- Insert before the previous heading
	-- Note: After deletion, line numbers shift, so we need to insert at previous_heading_row
	log(string.format("Inserting %d lines at row %d", #lines_to_move, previous_heading_row))
	vim.api.nvim_buf_set_lines(bufnr, previous_heading_row, previous_heading_row, false, lines_to_move)

	log(string.format("Successfully moved heading up"))
	vim.notify("Moved heading up", vim.log.levels.INFO)

	-- Move cursor to the new position of the heading
	vim.api.nvim_win_set_cursor(0, {previous_heading_row + 1, 0})

	-- Store last action for built-in repeat functionality
	module.private.last_move_action = "up"
end

local move_down = function()
	-- Get current file and cursor position
	local current_file = vim.api.nvim_buf_get_name(0)
	local current_line = vim.api.nvim_win_get_cursor(0)[1]
	local bufnr = vim.api.nvim_get_current_buf()

	-- Get current buffer content (use buffer, not file on disk)
	local buffer_lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
	local file_content = table.concat(buffer_lines, "\n")

	-- Parse buffer content with treesitter
	local tree = vim.treesitter.get_string_parser(file_content, "norg"):parse()[1]
	local root = tree:root()

	local heading_query_string = [[
        (heading1) @heading
        (heading2) @heading
        (heading3) @heading
        (heading4) @heading
        (heading5) @heading
        (heading6) @heading
    ]]
	local heading_query = vim.treesitter.query.parse("norg", heading_query_string)

	-- Find the heading at cursor position
	local target_line = current_line - 1  -- Convert to 0-indexed
	local current_heading = nil
	local smallest_range = math.huge

	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, row2, _ = node:range()
		if row1 <= target_line and row2 >= target_line then
			local range_size = row2 - row1
			if row1 == target_line then
				current_heading = node
				smallest_range = range_size
			elseif range_size < smallest_range then
				current_heading = node
				smallest_range = range_size
			end
		end
	end

	if not current_heading then
		vim.notify("No heading found at current position", vim.log.levels.WARN)
		return
	end

	-- Get the current heading level and position
	local current_level = tonumber(current_heading:type():match("heading(%d+)"))
	local start_row, _, _, _ = current_heading:range()

	-- Find where this heading's content ends
	local end_row = root:end_() - 1
	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, _, _ = node:range()
		if row1 > start_row then
			local level = tonumber(node:type():match("heading(%d+)"))
			if level <= current_level then
				end_row = row1 - 1
				break
			end
		end
	end

	log(string.format("\n=== MOVE DOWN ==="))
	log(string.format("Current heading: level %d, rows: %d-%d", current_level, start_row, end_row))

	-- Find the next heading at the same level and where it ends
	local next_heading_row = nil
	local next_heading_end_row = nil
	local found_next = false

	for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
		local row1, _, _, _ = node:range()
		local level = tonumber(node:type():match("heading(%d+)"))

		if level == current_level and row1 > start_row and not found_next then
			-- This is the next same-level heading
			next_heading_row = row1
			found_next = true
			log(string.format("Found next same-level heading at row %d", row1))

			-- Find where this next heading ends
			next_heading_end_row = root:end_() - 1  -- Default to end of file
			for _, node2 in heading_query:iter_captures(root, file_content, 0, -1) do
				local row2, _, _, _ = node2:range()
				local level2 = tonumber(node2:type():match("heading(%d+)"))
				if row2 > row1 and level2 <= current_level then
					next_heading_end_row = row2 - 1
					log(string.format("Next heading ends at row %d", next_heading_end_row))
					break
				end
			end
			break
		end
	end

	if not next_heading_row then
		vim.notify("No next heading at the same level", vim.log.levels.WARN)
		log("No next heading found at same level")
		return
	end

	-- Extract the lines to move (from start_row to end_row inclusive)
	local lines_to_move = vim.api.nvim_buf_get_lines(bufnr, start_row, end_row + 1, false)

	-- Delete the current heading from buffer
	log(string.format("Deleting rows %d to %d (%d lines)", start_row, end_row, #lines_to_move))
	vim.api.nvim_buf_set_lines(bufnr, start_row, end_row + 1, false, {})

	-- After deletion, the line numbers shift
	-- The next heading is now at: next_heading_row - (number of lines deleted)
	local lines_deleted = end_row - start_row + 1
	local adjusted_next_heading_row = next_heading_row - lines_deleted
	local adjusted_next_heading_end_row = next_heading_end_row - lines_deleted

	-- Insert after the next heading's content
	local insert_position = adjusted_next_heading_end_row + 1
	log(string.format("Inserting %d lines at row %d (after next heading)", #lines_to_move, insert_position))
	vim.api.nvim_buf_set_lines(bufnr, insert_position, insert_position, false, lines_to_move)

	log(string.format("Successfully moved heading down"))
	vim.notify("Moved heading down", vim.log.levels.INFO)

	-- Move cursor to the new position of the heading
	vim.api.nvim_win_set_cursor(0, {insert_position + 1, 0})

	-- Store last action for built-in repeat functionality
	module.private.last_move_action = "down"
end

local move_repeat = function()
	if not module.private.last_move_action then
		vim.notify("No previous move action to repeat", vim.log.levels.WARN)
		return
	end

	if module.private.last_move_action == "up" then
		move_up()
	elseif module.private.last_move_action == "down" then
		move_down()
	end
end

local pull = function()
	-- Get current workspace and buffer
	local workspace_info = module.required["core.dirman"].get_current_workspace()
	local workspace_path = tostring(workspace_info[2])
	local current_bufnr = vim.api.nvim_get_current_buf()

	-- Find all .norg files in the workspace
	local handle = io.popen(string.format("find %s -type f -name '*.norg'", vim.fn.shellescape(workspace_path)))
	if not handle then
		vim.notify("Failed to search workspace for .norg files", vim.log.levels.ERROR)
		return
	end

	local result = handle:read("*all")
	handle:close()

	-- Parse the file list and make them relative to workspace
	local files = {}
	for file in result:gmatch("[^\r\n]+") do
		-- Make path relative to workspace
		local relative = file:gsub("^" .. vim.pesc(workspace_path) .. "/", "")
		table.insert(files, relative)
	end

	-- Sort files alphabetically
	table.sort(files)

	if #files == 0 then
		vim.notify("No .norg files found in workspace", vim.log.levels.WARN)
		return
	end

	-- Get the picker function
	local picker = get_fuzzy_finder()

	if not picker then
		vim.notify("No fuzzy finder available", vim.log.levels.ERROR)
		return
	end

	-- First picker: select source file
	picker(files, function(selected_file)
		local source_file = workspace_path .. "/" .. selected_file

		-- Read and parse the source file to get all headings
		local file = io.open(source_file, "r")
		if not file then
			vim.notify("Cannot open file: " .. source_file, vim.log.levels.ERROR)
			return
		end

		local file_content = file:read("*all")
		file:close()

		-- Parse with treesitter to find all headings
		local tree = vim.treesitter.get_string_parser(file_content, "norg"):parse()[1]
		local root = tree:root()

		local heading_query_string = [[
			(heading1) @heading
			(heading2) @heading
			(heading3) @heading
			(heading4) @heading
			(heading5) @heading
			(heading6) @heading
		]]

		local heading_query = vim.treesitter.query.parse("norg", heading_query_string)

		-- Collect all headings with their positions
		local headings = {}
		for _, node in heading_query:iter_captures(root, file_content, 0, -1) do
			local row, _, _, _ = node:range()

			-- Get heading title
			local title = nil
			for child in node:iter_children() do
				if child:type() == "paragraph_segment" then
					title = vim.treesitter.get_node_text(child, file_content)
					break
				end
			end

			if title then
				local level = tonumber(node:type():match("heading(%d+)"))
				local indent = string.rep("  ", level - 1)  -- Visual indent for display
				table.insert(headings, {
					title = title,
					display = indent .. title,
					line = row + 1,  -- Convert to 1-indexed
				})
			end
		end

		if #headings == 0 then
			vim.notify("No headings found in " .. selected_file, vim.log.levels.WARN)
			return
		end

		-- Create display options
		local heading_displays = {}
		for _, h in ipairs(headings) do
			table.insert(heading_displays, h.display)
		end

		-- Second picker: select heading to pull
		picker(heading_displays, function(selected_display)
			-- Find the selected heading
			local selected_heading = nil
			for _, h in ipairs(headings) do
				if h.display == selected_display then
					selected_heading = h
					break
				end
			end

			if not selected_heading then
				vim.notify("Selected heading not found", vim.log.levels.ERROR)
				return
			end

			-- Extract the section content from source file
			local heading_text, section_content, heading_node, heading_line, end_row =
				get_section_content(source_file, selected_heading.line)

			if not heading_text then
				vim.notify("Failed to extract section content", vim.log.levels.ERROR)
				return
			end

			-- Build content to insert
			local content_to_insert = heading_line .. "\n" .. section_content

			-- Get current buffer content
			local current_lines = vim.api.nvim_buf_get_lines(current_bufnr, 0, -1, false)

			-- Find insert position (after metadata, before other headings)
			local insert_position = 0
			local in_metadata = false

			for i, line in ipairs(current_lines) do
				if line:match("^@document%.meta") then
					in_metadata = true
				elseif in_metadata and line:match("^@end") then
					insert_position = i
					break
				end
			end

			-- Insert the content
			local lines_to_insert = vim.split(content_to_insert, "\n")
			table.insert(lines_to_insert, "")  -- Add blank line after

			vim.api.nvim_buf_set_lines(current_bufnr, insert_position, insert_position, false, lines_to_insert)

			vim.notify(string.format("Pulled '%s' from %s", heading_text, selected_file), vim.log.levels.INFO)
		end, "Select Section to Pull")
	end, "Pull from File")
end

module.public = {
	defined = refile_defined,
	to = refile_to,
	refile_to_location = refile_to_location,
	move_up = move_up,
	move_down = move_down,
	move_repeat = move_repeat,
	pull = pull,
}

module.on_event = function(event)
	if event.split_type[2] == "external.refile.defined" then
		-- Pass the first argument (destination name) if provided
		local destination_name = event.content and event.content[1] or nil
		module.public.defined(destination_name)
	elseif event.split_type[2] == "external.refile.to" then
		module.public.to()
	elseif event.split_type[2] == "external.refile.move.up" then
		module.public.move_up()
	elseif event.split_type[2] == "external.refile.move.down" then
		module.public.move_down()
	elseif event.split_type[2] == "external.refile.move.repeat" then
		module.public.move_repeat()
	elseif event.split_type[2] == "external.refile.pull" then
		module.public.pull()
	end
end

return module
