-- lua/devtools/panel.lua — the result window at the bottom
--
-- One terminal is reused for every run. Its title line shows the command, then
-- the result (ok / exit code) and the time it took.
--   <CR>  jump to the file:line under the cursor (compiler errors, tracebacks)
--   q     hide the panel

local util = require("devtools.util")

local M = {}

local s = { win = nil, buf = nil, job = nil, title = "", status = "", hl = "Comment", height = 14 }

local function win_ok()
	return s.win ~= nil and vim.api.nvim_win_is_valid(s.win)
end

local function buf_ok()
	return s.buf ~= nil and vim.api.nvim_buf_is_valid(s.buf)
end

local function draw_title()
	if not win_ok() then
		return
	end
	local function esc(text)
		return (text:gsub("[%c]", " "):gsub("%%", "%%%%"))
	end
	vim.wo[s.win].winbar = string.format(
		"%%#%s# %s %%* %s%%<%%=%%#Comment#F5 again  F7 menu  F4 stop  F12 hide ",
		s.hl,
		esc(s.status),
		esc(s.title)
	)
end

-- "src/a.c:12:5", "a.py", line 12", "a.ts(12,5)", "at x (/p/a.js:3:9)"
local function find_location(line)
	local file, row = line:match('File "([^"]+)", line (%d+)')
	if file then
		return file, tonumber(row), 1
	end
	local col
	file, row, col = line:match("([%w%._/~@+-]+%.[%w]+)[:(](%d+)[:,]?(%d*)")
	if file then
		return file, tonumber(row), tonumber(col) or 1
	end
end

local function jump()
	local file, row, col = find_location(vim.api.nvim_get_current_line())
	if not file then
		return
	end
	for _, path in ipairs({ file, (s.cwd or ".") .. "/" .. file }) do
		path = vim.fn.fnamemodify(vim.fs.normalize(path), ":p")
		if vim.fn.filereadable(path) == 1 then
			vim.cmd("wincmd p")
			if vim.api.nvim_get_current_win() == s.win then
				vim.cmd("wincmd k")
			end
			vim.cmd.edit(vim.fn.fnameescape(path))
			pcall(vim.api.nvim_win_set_cursor, 0, { row, col - 1 })
			vim.cmd("normal! zz")
			return
		end
	end
	util.notify("File not found: " .. file, vim.log.levels.WARN)
end

local function open_window()
	if win_ok() then
		return
	end
	vim.cmd("botright " .. s.height .. "split")
	s.win = vim.api.nvim_get_current_win()
	vim.wo[s.win].winfixheight = true
	vim.wo[s.win].number = false
	vim.wo[s.win].relativenumber = false
	vim.wo[s.win].signcolumn = "no"
	vim.wo[s.win].colorcolumn = ""
	vim.wo[s.win].cursorline = false
end

function M.is_running()
	return s.job ~= nil
end

function M.is_open()
	return win_ok()
end

function M.hide()
	if win_ok() then
		s.height = vim.api.nvim_win_get_height(s.win)
		pcall(vim.api.nvim_win_close, s.win, true)
	end
	s.win = nil
end

function M.show()
	if not buf_ok() then
		return false
	end
	open_window()
	vim.api.nvim_win_set_buf(s.win, s.buf)
	draw_title()
	return true
end

function M.stop()
	if not s.job then
		return false
	end
	pcall(vim.fn.jobstop, s.job)
	return true
end

--- opts: cmd (shell text), cwd, title, env, on_exit(code)
function M.run(opts)
	local previous = s.job
	s.job = nil -- the exit of the old program must not touch the new title
	if previous then
		pcall(vim.fn.jobstop, previous)
	end

	open_window()
	vim.api.nvim_set_current_win(s.win)

	local old = s.buf
	s.buf = vim.api.nvim_create_buf(false, true)
	local buf = s.buf
	vim.bo[buf].bufhidden = "hide"
	vim.b[buf].devtools_terminal = true -- init.lua keeps such terminals open
	vim.api.nvim_win_set_buf(s.win, buf)
	if old and vim.api.nvim_buf_is_valid(old) then
		pcall(vim.api.nvim_buf_delete, old, { force = true })
	end

	s.title, s.cwd = opts.title or opts.cmd, opts.cwd
	s.status, s.hl = "● running", "DiagnosticInfo"
	draw_title()

	local started = vim.uv.hrtime()
	local job
	job = vim.fn.jobstart({ "sh", "-c", opts.cmd }, {
		term = true,
		cwd = opts.cwd,
		env = opts.env,
		on_exit = function(_, code)
			if s.job ~= job then
				return -- replaced by a newer run
			end
			s.job = nil
			local secs = (vim.uv.hrtime() - started) / 1e9
			local time = secs < 60 and string.format("%.2f s", secs)
				or string.format("%d min %d s", math.floor(secs / 60), secs % 60)
			if code == 0 then
				s.status, s.hl = "✓ finished in " .. time, "DiagnosticOk"
			elseif code == 143 or code == 129 or code == 130 then
				s.status, s.hl = "■ stopped after " .. time, "DiagnosticWarn"
			else
				s.status, s.hl = "✗ exit code " .. code .. " after " .. time, "DiagnosticError"
			end
			draw_title()
			-- a key typed into a finished terminal would close it
			if vim.api.nvim_get_current_buf() == buf and vim.fn.mode() == "t" then
				vim.cmd.stopinsert()
			end
			if opts.on_exit then
				vim.schedule(function()
					opts.on_exit(code)
				end)
			end
		end,
	})
	if job <= 0 then
		util.err("Could not start: " .. opts.cmd)
		return
	end
	s.job = job

	vim.keymap.set("n", "<CR>", jump, { buffer = buf, desc = "Jump to file:line" })
	vim.keymap.set("n", "q", M.hide, { buffer = buf, desc = "Hide the panel" })
	vim.cmd.startinsert()
end

return M
