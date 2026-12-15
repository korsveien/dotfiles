-- Show the changes of a branch as the review view in Zed: a panel on the right
-- lists the changed files, and the window on the left shows one file with an
-- inline diff from unified.nvim. The diff goes from the merge base with the
-- base branch to the worktree, with uncommitted and untracked files.
--
-- <leader>gd and <C-0> open the view for the current directory, or go back to
-- the open view. /vimdiff in Claude Code
-- runs ~/.config/tmux/open-in-nvim.py --review, which calls M.open over RPC.
--
-- The window on the left shows the file under the cursor in the panel.
--
-- In the panel:  j and k        next and previous file in the list
--                Enter or o     go to the file
--                ]f and [f      next and previous file in the list
--                -              git add an untracked file, or make a new file
--                               untracked again (also in visual mode)
--                R              read the changes and the PR comments again
--                q              close the view and its tab
-- Everywhere:    ]h and [h      next and previous hunk
--                ]f and [f      next and previous changed file, from the open file
-- In the view:   ]c and [c      next and previous hunk. After the last hunk, ]c
--                               goes to the first hunk of the next file. Before
--                               the first hunk, [c goes to the last hunk of the
--                               previous file. In the panel, ]c and [c move in
--                               the file on the left, and the cursor stays in
--                               the panel. Outside the view, ]c and [c do what
--                               they did before.
--                gx             open the PR on GitHub. On a line with a thread,
--                               gx opens the thread, and on a URL the URL
--                               (pr_comments.lua).
--
-- The panel follows the worktree: a change of a file on disk, for example by
-- Claude Code, a change of the git index, and an unsaved change in a buffer
-- update the list and the counts. The open file loads again when it changes on
-- disk, and its inline diff follows.
--
-- The panel shows the number of open review threads of the PR for each file.
-- The view reads the threads from GitHub again each COMMENTS_INTERVAL.
-- pr_comments.lua reads them and shows them in the file.
local M = {}

local PANEL_WIDTH = 50

-- Milliseconds from the last cursor movement in the panel to the diff.
local PREVIEW_DELAY = 50

-- Milliseconds from the last change of a file, on disk or in a buffer, to the
-- refresh of the panel.
local REFRESH_DELAY = 200

-- Milliseconds between two reads of the PR comments while the view is open.
local COMMENTS_INTERVAL = 60000

-- Changes in these directories do not change the list in the panel. A build
-- or a test run writes many files there.
local IGNORED_DIRS = { "node_modules", "target", "dist", "coverage", ".vite", "test-results", "playwright-report" }

local ns = vim.api.nvim_create_namespace("branch_diff_panel")

local configured = false

-- The open view: root, base, tab, panel_buf, panel_win, main_win, files (in
-- panel order), rows (line number to file) and current (path of the open file).
local view = nil

local function valid_win(win)
    return win and vim.api.nvim_win_is_valid(win)
end

local function panel_is_open()
    return view ~= nil and valid_win(view.panel_win) and vim.api.nvim_buf_is_valid(view.panel_buf)
end

local function set_highlights()
    local links = {
        BranchDiffTitle = "Title",
        BranchDiffGroup = "Comment",
        BranchDiffDir = "Comment",
        BranchDiffApp = "Directory",
        BranchDiffAdded = "Added",
        BranchDiffRemoved = "Removed",
        BranchDiffNew = "Added",
        BranchDiffDeleted = "Removed",
        BranchDiffCurrent = "Special",
    }
    for name, target in pairs(links) do
        vim.api.nvim_set_hl(0, name, { link = target, default = true })
    end
end

-- Stop the file watchers and the refresh timer of v.
local function stop_watch(v)
    for _, handle in ipairs(v.handles or {}) do
        if not handle:is_closing() then
            handle:stop()
            handle:close()
        end
    end
    v.handles = {}
end

-- Close the view and the tabs that M.open made. The tab variable branch_diff
-- marks these tabs.
local function close()
    if view then
        stop_watch(view)
    end
    pcall(function() require("unified.command").reset() end)
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
        -- unified.nvim fills a buffer for a deleted file with the old content.
        if vim.api.nvim_buf_is_valid(buf) and vim.b[buf].unified_deleted_view then
            pcall(vim.api.nvim_buf_delete, buf, { force = true })
        end
    end
    for _, tab in ipairs(vim.api.nvim_list_tabpages()) do
        if vim.t[tab].branch_diff and #vim.api.nvim_list_tabpages() > 1 then
            vim.cmd.tabclose(vim.api.nvim_tabpage_get_number(tab))
        end
    end
    view = nil
end

local function git_command(root, args)
    return vim.list_extend({ "git", "--no-optional-locks", "-c", "core.quotePath=false", "-C", root }, args)
end

local function git(root, ...)
    local result = vim.system(git_command(root, { ... }), { text = true }):wait()
    return result.code == 0 and vim.trim(result.stdout) or nil
end

-- Run git with args in root, without blocking. on_done gets stdout, or nil
-- and stderr when git fails, in the main loop.
local function git_async(root, args, on_done)
    vim.system(git_command(root, args), { text = true }, function(result)
        vim.schedule(function()
            on_done(result.code == 0 and result.stdout or nil, result.stderr)
        end)
    end)
end

-- Run the git commands at the same time. on_done gets their stdout in order.
local function git_all(root, commands, on_done)
    local results, left = {}, #commands
    for i, args in ipairs(commands) do
        git_async(root, args, function(out)
            results[i] = out
            left = left - 1
            if left == 0 then
                on_done(results)
            end
        end)
    end
end

local function lines(text)
    return vim.split(text or "", "\n", { trimempty = true })
end

-- The number of lines in a file, or nil for a binary file.
local function count_lines(file)
    local handle = io.open(file, "rb")
    if not handle then
        return nil
    end
    local text = handle:read("*a")
    handle:close()
    if text:find("\0", 1, true) then
        return nil
    end
    local _, count = text:gsub("\n", "")
    if #text > 0 and text:sub(-1) ~= "\n" then
        count = count + 1
    end
    return count
end

local function by_path(a, b)
    return a.path < b.path
end

local function split_nul(text)
    return vim.split(text or "", "\0", { plain = true, trimempty = true })
end

-- Find the tracked files that differ from base, and the untracked files, and
-- give them to on_done. A file has path, status (A, D, M or ? for untracked),
-- added and deleted. Binary files have no counts.
--
-- git status -unormal shows an untracked directory as one entry, and then
-- ls-files --others lists the files in only these directories. git status
-- -uall and ls-files --others for the full worktree do not use the untracked
-- cache, and take 6 seconds in awl-monorepo.
local function changed_files(root, base, on_done)
    git_all(root, {
        { "diff", "--name-status", "--no-renames", base },
        { "diff", "--numstat", "--no-renames", base },
        { "status", "--porcelain=v1", "-z", "--untracked-files=normal", "--no-renames" },
    }, function(results)
        local status = {}
        for _, line in ipairs(lines(results[1])) do
            local code, path = line:match("^(%a)%a*\t(.+)$")
            if code then
                status[path] = code
            end
        end
        local tracked = {}
        for _, line in ipairs(lines(results[2])) do
            local added, deleted, path = line:match("^(%S+)\t(%S+)\t(.+)$")
            if path then
                table.insert(tracked, {
                    path = path,
                    status = status[path] or "M",
                    added = tonumber(added),
                    deleted = tonumber(deleted),
                })
            end
        end
        local paths, dirs = {}, {}
        for _, entry in ipairs(split_nul(results[3])) do
            local path = entry:match("^%?%? (.+)$")
            if path then
                table.insert(path:sub(-1) == "/" and dirs or paths, path)
            end
        end

        local function finish()
            local untracked = {}
            for _, path in ipairs(paths) do
                local added = count_lines(vim.fs.joinpath(root, path))
                table.insert(untracked, { path = path, status = "?", added = added, deleted = added and 0 })
            end
            table.sort(tracked, by_path)
            table.sort(untracked, by_path)
            on_done(tracked, untracked)
        end
        if #dirs == 0 then
            finish()
            return
        end
        git_async(root, vim.list_extend({ "ls-files", "-z", "--others", "--exclude-standard", "--" }, dirs),
            function(out)
                vim.list_extend(paths, split_nul(out))
                finish()
            end)
    end)
end

-- The base versions of the files, for each base commit: path to text. The
-- content of a commit does not change, so the cache stays.
local blobs = {}

-- The last list of changes for each root and base. M.open shows it at once,
-- and refresh then reads the changes again.
local last = {}

-- Read the base versions of the modified files that are not in blobs, with one
-- git cat-file --batch. show then makes the diff without git.
local function prefetch_blobs()
    local base, cache = view.base, blobs[view.base] or {}
    blobs[base] = cache
    local paths = {}
    for _, file in ipairs(view.files) do
        if file.status == "M" and file.added and cache[file.path] == nil then
            table.insert(paths, file.path)
        end
    end
    if #paths == 0 then
        return
    end
    local input = {}
    for i, path in ipairs(paths) do
        input[i] = base .. ":" .. path .. "\n"
    end
    vim.system(git_command(view.root, { "cat-file", "--batch" }), { stdin = table.concat(input) }, function(result)
        if result.code ~= 0 then
            return
        end
        -- Each object is "<oid> blob <size>\n<content>\n", or "<name> missing\n".
        local out, pos = result.stdout, 1
        for _, path in ipairs(paths) do
            local eol = out:find("\n", pos, true)
            if not eol then
                break
            end
            local size = tonumber(out:sub(pos, eol - 1):match("^%x+ blob (%d+)$"))
            if size then
                cache[path] = out:sub(eol + 1, eol + size)
                pos = eol + size + 2
            else
                pos = eol + 1
            end
        end
    end)
end

local width = vim.api.nvim_strwidth

-- Make dir fit in the given width. Remove directories from the start, so the
-- reader sees the directory nearest to the file. If the nearest directory does
-- not fit, show no directory.
local function shorten_dir(dir, max)
    if dir == "" or max < 4 then
        return ""
    end
    if width(dir) <= max then
        return dir
    end
    local parts = vim.split(dir, "/", { plain = true })
    for i = 2, #parts do
        local tail = "…/" .. table.concat(parts, "/", i)
        if width(tail) <= max then
            return tail
        end
    end
    return ""
end

local function counts(added, deleted)
    if not added then
        return { { "binary", "BranchDiffDir" }, { " " } }
    end
    return {
        { "+" .. added, "BranchDiffAdded" },
        { " " },
        { "−" .. deleted, "BranchDiffRemoved" },
        { " " },
    }
end

local function chunks_width(chunks)
    local total = 0
    for _, chunk in ipairs(chunks) do
        total = total + width(chunk[1])
    end
    return total
end

local function icon_for(name)
    local ok, devicons = pcall(require, "nvim-web-devicons")
    if not ok then
        return "", nil
    end
    local icon, hl = devicons.get_icon(name, vim.fn.fnamemodify(name, ":e"), { default = true })
    return icon or "", hl
end

local NAME_HIGHLIGHT = { A = "BranchDiffNew", ["?"] = "BranchDiffNew", D = "BranchDiffDeleted" }

local function dirname(path)
    local dir = vim.fs.dirname(path)
    return dir == "." and "" or dir
end

-- The rows of a group in the panel: { file, dir } for a file, and { label }
-- for a header. In a repository with a root subdirectory (see project_root.lua)
-- the files are in sections, one for each directory directly below the
-- subdirectory, which is an app in awl-monorepo. dir is then relative to that
-- directory. Files outside the subdirectory are in a section with the name of
-- the repository, and dir is relative to the repository root.
local function sections_of(files)
    local project_root = require("project_root")
    local subdirectory = project_root.subdirectory(view.root)
    if not subdirectory then
        return vim.tbl_map(function(file) return { file = file, dir = dirname(file.path) } end, files)
    end
    local sections = {}
    for _, file in ipairs(files) do
        local label, rest
        local relative = project_root.relative(view.root, file.path)
        if relative == file.path then
            label, rest = vim.fs.basename(view.root), file.path
        else
            label, rest = relative:match("^([^/]+)/(.+)$")
            if not label then
                label, rest = vim.fs.basename(subdirectory), relative
            end
        end
        sections[label] = sections[label] or {}
        table.insert(sections[label], { file = file, dir = dirname(rest) })
    end
    local labels = vim.tbl_keys(sections)
    table.sort(labels)
    local entries = {}
    for _, label in ipairs(labels) do
        table.insert(entries, { label = label })
        vim.list_extend(entries, sections[label])
    end
    return entries
end

-- Write the panel again from view.files. Each line gets its highlights and its
-- counts as extmarks, with the counts at the right edge of the window.
local function render()
    local buf = view.panel_buf
    local max = valid_win(view.panel_win) and vim.api.nvim_win_get_width(view.panel_win) or PANEL_WIDTH
    local text, marks = {}, {}
    view.rows = {}

    local function add(line, highlights, right)
        table.insert(text, line)
        table.insert(marks, { highlights = highlights or {}, right = right })
    end

    local total_added, total_deleted = 0, 0
    for _, group in ipairs(view.groups) do
        for _, file in ipairs(group.files) do
            total_added = total_added + (file.added or 0)
            total_deleted = total_deleted + (file.deleted or 0)
        end
    end
    local pr_comments = require("pr_comments")
    local pr = pr_comments.pr(view.root)
    local title = " Changes" .. (view.loaded and " (" .. #view.files .. ")" or "")
    local title_hl = { { 0, #title, "BranchDiffTitle" } }
    if pr then
        local number = "  #" .. pr.number
        table.insert(title_hl, { #title, #title + #number, "BranchDiffGroup" })
        title = title .. number
    end
    add(title, title_hl,
        vim.list_extend(pr_comments.count_chunks(view.root), counts(total_added, total_deleted)))

    for _, group in ipairs(view.groups) do
        if #group.files > 0 then
            add("")
            local label = " " .. group.name .. " (" .. #group.files .. ")"
            add(label, { { 0, #label, "BranchDiffGroup" } })
            for _, entry in ipairs(sections_of(group.files)) do
                if entry.label then
                    local app = "  " .. entry.label
                    add(app, { { 0, #app, "BranchDiffApp" } })
                    goto continue
                end
                local file, dir = entry.file, entry.dir
                local name = vim.fs.basename(file.path)
                local icon, icon_hl = icon_for(name)
                local right = vim.list_extend(pr_comments.count_chunks(view.root, file.path),
                    counts(file.added, file.deleted))
                local prefix = "   " .. (icon ~= "" and icon .. " " or "")
                local room = max - width(prefix) - width(name) - 2 - chunks_width(right) - 1
                local short = shorten_dir(dir, room)
                local line = prefix .. name .. (short ~= "" and "  " .. short or "")
                local name_start = #prefix
                local highlights = {}
                if icon_hl then
                    table.insert(highlights, { 3, 3 + #icon, icon_hl })
                end
                if NAME_HIGHLIGHT[file.status] then
                    table.insert(highlights, { name_start, name_start + #name, NAME_HIGHLIGHT[file.status] })
                end
                if short ~= "" then
                    table.insert(highlights, { name_start + #name + 2, #line, "BranchDiffDir" })
                end
                add(line, highlights, right)
                marks[#marks].current = file.path == view.current
                view.rows[#text] = file
                ::continue::
            end
        end
    end
    if not view.loaded then
        add("")
        add(" Loading…", { { 0, #" Loading…", "BranchDiffGroup" } })
    elseif #view.files == 0 then
        add("")
        add(" No changes", { { 0, 11, "BranchDiffGroup" } })
    end

    vim.bo[buf].modifiable = true
    vim.api.nvim_buf_set_lines(buf, 0, -1, false, text)
    vim.bo[buf].modifiable = false
    vim.api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    for row, mark in ipairs(marks) do
        for _, highlight in ipairs(mark.highlights) do
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, highlight[1],
                { end_col = highlight[2], hl_group = highlight[3] })
        end
        if mark.current then
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0,
                { virt_text = { { "▎", "BranchDiffCurrent" } }, virt_text_pos = "overlay" })
        end
        if mark.right then
            vim.api.nvim_buf_set_extmark(buf, ns, row - 1, 0,
                { virt_text = mark.right, virt_text_pos = "right_align" })
        end
    end
end

local function set_files(tracked, untracked)
    view.groups = { { name = "Tracked", files = tracked }, { name = "Untracked", files = untracked } }
    view.files = vim.list_extend(vim.list_extend({}, tracked), untracked)
    view.loaded = true
    prefetch_blobs()
end

-- The text of buf as git sees the file. This is the same as buffer_text in
-- unified.nvim: an empty buffer is an empty file, and 'endofline' adds "\n".
local function buffer_text(buf)
    local text_lines = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
    if #text_lines == 1 and text_lines[1] == "" then
        return ""
    end
    local text = table.concat(text_lines, "\n")
    return vim.bo[buf].endofline and text .. "\n" or text
end

-- The base version of file as text, or nil when blobs does not have it.
local function base_text_of(file)
    if file.status == "A" or file.status == "?" then
        return ""
    elseif file.status == "M" then
        return (blobs[view.base] or {})[file.path]
    end
end

-- Set the counts of the files with unsaved changes from their buffers, so
-- that the panel shows the changes before a write. git sees only the disk.
local function apply_buffer_counts()
    for _, file in ipairs(view.files) do
        local buf = vim.fn.bufnr(vim.fs.joinpath(view.root, file.path))
        local base_text = file.added and base_text_of(file)
        if buf > 0 and vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].modified and base_text then
            local added, deleted = 0, 0
            for _, hunk in ipairs(vim.text.diff(base_text, buffer_text(buf), { result_type = "indices" }) or {}) do
                deleted = deleted + hunk[2]
                added = added + hunk[4]
            end
            file.added, file.deleted = added, deleted
        end
    end
end

local schedule_refresh, redraw_diff

-- Read the changes from git again, without blocking, and write the panel.
-- on_done runs after the panel shows the changes. A result that comes after
-- the result of a later refresh, or after the view closed, is not used. A
-- change during the refresh starts one more refresh when it is done.
local function refresh(on_done)
    if not panel_is_open() then
        return
    end
    local current = view
    current.generation = (current.generation or 0) + 1
    local generation = current.generation
    current.refreshing = generation
    changed_files(current.root, current.base, function(tracked, untracked)
        if current.refreshing == generation then
            current.refreshing = nil
        end
        if view ~= current or current.generation ~= generation or not panel_is_open() then
            return
        end
        last[current.root .. "\0" .. current.base] = { tracked = tracked, untracked = untracked }
        set_files(tracked, untracked)
        apply_buffer_counts()
        render()
        if type(on_done) == "function" then
            on_done()
        end
        if current.dirty then
            current.dirty = false
            schedule_refresh()
        end
    end)
end

-- Refresh the panel REFRESH_DELAY after the last call. Changes during a
-- refresh wait for it. With buffer_only, only the counts of the buffers with
-- unsaved changes are new, and the panel does not read git again. A call
-- without buffer_only in the delay reads git.
schedule_refresh = function(buffer_only)
    if not panel_is_open() then
        return
    end
    local current = view
    if not current.refresh_timer then
        current.refresh_timer = vim.uv.new_timer()
        table.insert(current.handles, current.refresh_timer)
    end
    current.read_git = current.read_git or not buffer_only
    current.refresh_timer:stop()
    current.refresh_timer:start(REFRESH_DELAY, 0, vim.schedule_wrap(function()
        if view ~= current or not panel_is_open() then
            return
        end
        if not current.read_git then
            apply_buffer_counts()
            render()
            return
        end
        current.read_git = false
        if current.refreshing then
            current.dirty = true
            return
        end
        -- autoread loads the open file again when it changed on disk. The
        -- reload starts no autocmd of unified.nvim, so the diff is made here.
        if valid_win(current.main_win) then
            pcall(vim.cmd.checktime, vim.api.nvim_win_get_buf(current.main_win))
        end
        refresh(function()
            if not valid_win(view.main_win) then
                return
            end
            local buf = vim.api.nvim_win_get_buf(view.main_win)
            if vim.b[buf].branch_diff_tick == vim.b[buf].changedtick then
                return
            end
            for _, file in ipairs(view.files) do
                if file.path == view.current then
                    redraw_diff(buf, file)
                end
            end
        end)
    end))
end

local function ignored(path)
    if path:match("^%.git/") or path:match("/%.git/") then
        return not (path:match("%.git/index$") or path:match("%.git/HEAD$"))
    end
    for part in path:gmatch("[^/]+") do
        if vim.tbl_contains(IGNORED_DIRS, part) then
            return true
        end
    end
    return false
end

-- Watch the files of the worktree and the index, and refresh the panel when
-- they change. In a linked worktree the index is in the git directory of the
-- main repository, outside root.
local function watch(current)
    local function on_change(names)
        return function(err, filename)
            if err or (filename and names and not names[vim.fs.basename(filename)])
                or (filename and not names and ignored(filename)) then
                return
            end
            vim.schedule(function()
                if view == current then
                    schedule_refresh()
                end
            end)
        end
    end
    local files = vim.uv.new_fs_event()
    if files and files:start(current.root, { recursive = true }, on_change(nil)) == 0 then
        table.insert(current.handles, files)
    end
    git_async(current.root, { "rev-parse", "--absolute-git-dir" }, function(out)
        local git_dir = out and vim.trim(out)
        if view ~= current or not git_dir or vim.startswith(git_dir, current.root .. "/") then
            return
        end
        local index = vim.uv.new_fs_event()
        if index and index:start(git_dir, {}, on_change({ index = true, HEAD = true })) == 0 then
            table.insert(current.handles, index)
        end
    end)
end

-- Move the cursor in win to the first hunk of buf, or to the last hunk when
-- last is true.
local function jump_to_hunk(win, buf, last)
    if not last then
        require("unified.navigation").jump_to_first_hunk(win, buf)
        return
    end
    local hunks = require("unified.hunk_store").get(buf)
    if not hunks or #hunks == 0 then
        return
    end
    local target = math.min(math.max(unpack(hunks)), vim.api.nvim_buf_line_count(buf))
    pcall(vim.api.nvim_win_set_cursor, win, { target, 0 })
    pcall(vim.api.nvim_win_call, win, function()
        vim.cmd.normal({ "zz", bang = true })
    end)
end

-- Show the inline diff of buf against view.base, and go to the first hunk, or
-- to the last hunk when last is true. With the base version in blobs, nvim
-- makes the diff with vim.text.diff and no git command. Else unified.nvim
-- makes the diff in a coroutine, so that its git commands do not block.
-- unified.nvim also shows deleted and binary files.
-- Show the inline diff of buf against view.base, and run on_done when it is
-- shown. on_done can run before the function returns. The buffer variable
-- branch_diff_tick is the changedtick of the text in the diff.
local function draw_diff(buf, file, on_done)
    vim.b[buf].branch_diff_tick = vim.b[buf].changedtick
    local base_text = base_text_of(file)
    if base_text and file.added then
        local diff = require("unified.diff")
        local text = vim.text.diff(base_text, buffer_text(buf), { ctxlen = 3, indent_heuristic = true }) or ""
        diff.display_inline_diff(buf, diff.parse_diff(text))
        on_done()
        return
    end
    local base = view.base
    require("unified.utils.async").run(function()
        require("unified.git").show_git_diff_against_commit(base, buf)
        vim.schedule(on_done)
    end)
end

redraw_diff = function(buf, file)
    draw_diff(buf, file, function() end)
end

local function show_diff(buf, file, win, last)
    draw_diff(buf, file, function()
        if valid_win(win) and vim.api.nvim_win_get_buf(win) == buf then
            jump_to_hunk(win, buf, last)
        end
    end)
end

local function row_of(path)
    for row, file in pairs(view.rows) do
        if file.path == path then
            return row
        end
    end
end

-- Show file in the window on the left with the inline diff against view.base.
-- With last, the cursor goes to the last hunk and not to the first.
local function show(file, focus, last)
    if not valid_win(view.main_win) then
        vim.api.nvim_set_current_win(view.panel_win)
        vim.cmd("leftabove vnew")
        view.main_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_width(view.panel_win, PANEL_WIDTH)
    end
    local state = require("unified.state")
    state.main_win = view.main_win
    local path = vim.fs.joinpath(view.root, file.path)
    vim.api.nvim_win_call(view.main_win, function()
        vim.cmd.edit(vim.fn.fnameescape(path))
    end)
    local buf = vim.api.nvim_win_get_buf(view.main_win)
    show_diff(buf, file, view.main_win, last)
    require("unified.auto_refresh").setup(buf)

    view.current = file.path
    render()
    local row = row_of(file.path)
    if row then
        vim.api.nvim_win_set_cursor(view.panel_win, { row, 0 })
    end
    vim.api.nvim_set_current_win(focus and view.main_win or view.panel_win)
end

local function file_under_cursor()
    return view.rows[vim.api.nvim_win_get_cursor(0)[1]]
end

-- The panel row of the next (step 1) or the previous (step -1) file from row.
local function next_row(row, step)
    local rows = vim.tbl_keys(view.rows)
    table.sort(rows)
    if step > 0 then
        for _, candidate in ipairs(rows) do
            if candidate > row then
                return candidate
            end
        end
    else
        for i = #rows, 1, -1 do
            if rows[i] < row then
                return rows[i]
            end
        end
    end
end

-- Show the next (step 1) or the previous (step -1) file. In the panel, start
-- at the cursor and stay in the panel. In another window, start at the open
-- file and go to the file. With last, the cursor goes to the last hunk.
local function step_file(step, last)
    if not panel_is_open() or #view.files == 0 then
        return
    end
    local in_panel = vim.api.nvim_get_current_win() == view.panel_win
    local from = in_panel and vim.api.nvim_win_get_cursor(view.panel_win)[1] or row_of(view.current)
    from = from or (step > 0 and 0 or math.huge)
    for _ = 2, vim.v.count1 do
        from = next_row(from, step) or from
    end
    local row = next_row(from, step)
    if row then
        show(view.rows[row], not in_panel, last)
    end
end

-- Move the cursor in the panel to the next (step 1) or the previous (step -1)
-- file. Headers and empty lines have no file, so the cursor does not stop there.
local function move_cursor(step)
    local row = vim.api.nvim_win_get_cursor(0)[1]
    for _ = 1, vim.v.count1 do
        row = next_row(row, step) or row
    end
    vim.api.nvim_win_set_cursor(0, { row, 0 })
end

-- The files on the row under the cursor, or in the visual selection. Stops
-- the visual mode.
local function selected_files()
    local first, last = vim.fn.line("v"), vim.fn.line(".")
    if vim.fn.mode():find("^[vV\22]") then
        vim.cmd("normal! \27")
    else
        first = last
    end
    local files = {}
    for row = math.min(first, last), math.max(first, last) do
        table.insert(files, view.rows[row])
    end
    return files
end

-- Run git with args on paths without blocking, then run on_done. Without
-- paths, run only on_done.
local function run_git(args, paths, on_done)
    if #paths == 0 then
        on_done()
        return
    end
    local command = vim.list_extend(vim.list_extend({}, args), { "--" })
    git_async(view.root, vim.list_extend(command, paths), function(out, err)
        if not out then
            vim.notify(vim.trim(err or ""), vim.log.levels.ERROR)
        end
        on_done()
    end)
end

-- Add the untracked files to git, and make the new files untracked again, as
-- - in fugitive and lazygit. git reset does not change a file that a commit
-- on the branch adds, because the index is the same as HEAD. The cursor stays
-- on the first file.
local function toggle_tracked()
    local untracked, added = {}, {}
    local files = selected_files()
    for _, file in ipairs(files) do
        if file.status == "?" then
            table.insert(untracked, file.path)
        elseif file.status == "A" then
            table.insert(added, file.path)
        end
    end
    local first = files[1] and files[1].path
    run_git({ "add" }, untracked, function()
        run_git({ "reset", "-q" }, added, function()
            refresh(function()
                local row = first and row_of(first)
                if row and valid_win(view.panel_win) then
                    vim.api.nvim_win_set_cursor(view.panel_win, { row, 0 })
                end
            end)
        end)
    end)
end

local function map_panel(buf)
    local function map(keys, fn, desc)
        for _, key in ipairs(keys) do
            vim.keymap.set("n", key, fn, { buffer = buf, nowait = true, desc = desc })
        end
    end
    -- Enter is <C-m>, and picker.lua maps <C-m> to the document symbols. The
    -- buffer mapping takes priority.
    map({ "<CR>", "o" }, function()
        local file = file_under_cursor()
        if not file then
            return
        end
        if file.path == view.current and valid_win(view.main_win) then
            vim.api.nvim_set_current_win(view.main_win)
        else
            show(file, true)
        end
    end, "Go to the file")
    map({ "j", "<Down>" }, function() move_cursor(1) end, "Next file in the list")
    map({ "k", "<Up>" }, function() move_cursor(-1) end, "Previous file in the list")
    vim.keymap.set({ "n", "x" }, "-", toggle_tracked,
        { buffer = buf, nowait = true, desc = "Add or remove the files in git" })
    map({ "R" }, function()
        refresh()
        require("pr_comments").refresh(view.root)
    end, "Read the changes and the PR comments again")
    map({ "q" }, close, "Close the diff")

    -- Show the file under the cursor when the cursor stops. The delay prevents
    -- a diff for each line when j is held down.
    local timer
    vim.api.nvim_create_autocmd("CursorMoved", {
        buffer = buf,
        callback = function()
            if timer and not timer:is_closing() then
                timer:stop()
                timer:close()
            end
            timer = vim.defer_fn(function()
                timer = nil
                if not panel_is_open() or vim.api.nvim_get_current_win() ~= view.panel_win then
                    return
                end
                local file = file_under_cursor()
                if file and file.path ~= view.current then
                    show(file, false)
                end
            end, PREVIEW_DELAY)
        end,
    })
end

local function setup()
    if configured then
        return true
    end
    -- An nvim that started before init.lua had unified.nvim does not have it
    -- in runtimepath.
    pcall(vim.cmd.packadd, "unified.nvim")
    local ok, unified = pcall(require, "unified")
    if not ok then
        vim.notify("unified.nvim is not installed. Add axkirillov/unified.nvim to vim.pack.add in init.lua "
            .. "and start nvim again.", vim.log.levels.ERROR)
        return false
    end
    -- A reload of this module must not add the autocmds of unified.nvim again.
    if vim.fn.exists(":Unified") ~= 2 then
        unified.setup({ file_tree = { enabled = false } })
    end
    -- The panel replaces the tree of unified.nvim.
    require("unified.config").values.file_tree.enabled = false

    -- The debounce of unified.nvim stops the timer from vim.defer_fn with
    -- vim.fn.timer_stop. That timer is a libuv timer, so the call fails when a
    -- buffer changes two times within the delay.
    require("unified.utils.async").debounce = function(func, delay)
        local timer
        return function(...)
            local args = { ... }
            if timer and not timer:is_closing() then
                timer:stop()
                timer:close()
            end
            timer = vim.defer_fn(function()
                timer = nil
                func(unpack(args))
            end, delay)
        end
    end

    set_highlights()
    local group = vim.api.nvim_create_augroup("branch_diff", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", { group = group, callback = set_highlights })
    -- The file watcher sees the writes. TextChanged and InsertLeave update the
    -- counts of a file with unsaved changes, without git.
    vim.api.nvim_create_autocmd({ "BufWritePost", "TextChanged", "InsertLeave" }, {
        group = group,
        callback = function(event)
            if panel_is_open() and event.buf ~= view.panel_buf
                and vim.startswith(vim.api.nvim_buf_get_name(event.buf), view.root .. "/") then
                schedule_refresh(event.event ~= "BufWritePost")
            end
        end,
    })
    vim.api.nvim_create_autocmd("User", {
        group = group,
        pattern = "PrCommentsChanged",
        callback = function(event)
            if panel_is_open() and event.data.root == view.root then
                render()
            end
        end,
    })
    vim.api.nvim_create_autocmd("WinResized", {
        group = group,
        callback = function()
            if panel_is_open() and vim.tbl_contains(vim.v.event.windows, view.panel_win) then
                render()
            end
        end,
    })

    vim.keymap.set("n", "]h", function() require("unified.navigation").next_hunk() end,
        { desc = "Next hunk in the inline diff" })
    vim.keymap.set("n", "[h", function() require("unified.navigation").previous_hunk() end,
        { desc = "Previous hunk in the inline diff" })
    vim.keymap.set("n", "]f", function() step_file(1) end, { desc = "Next changed file" })
    vim.keymap.set("n", "[f", function() step_file(-1) end, { desc = "Previous changed file" })
    -- gitsigns maps ]c and [c in each file buffer (vcs.lua), and these buffer
    -- mappings come first. vcs.lua calls M.step_hunk for them. These global
    -- mappings are for buffers without gitsigns, for example the panel and a
    -- deleted file.
    for keys, step in pairs({ ["]c"] = 1, ["[c"] = -1 }) do
        vim.keymap.set("n", keys, function()
            if vim.wo.diff or not vim.t.branch_diff then
                return keys
            end
            vim.schedule(function() M.step_hunk(step) end)
            return "<Ignore>"
        end, { expr = true, desc = step > 0 and "Next hunk" or "Previous hunk" })
    end
    configured = true
    return true
end

-- The merge base with the default branch of origin. A PR with another base
-- branch needs the base as an argument.
local function merge_base(root)
    local default_branch = git(root, "symbolic-ref", "--short", "refs/remotes/origin/HEAD") or "origin/main"
    return git(root, "merge-base", default_branch, "HEAD")
end

-- merge_base without blocking. on_done gets the merge base, or nil.
local function merge_base_async(root, on_done)
    git_async(root, { "symbolic-ref", "--short", "refs/remotes/origin/HEAD" }, function(out)
        local default_branch = out and vim.trim(out) or "origin/main"
        git_async(root, { "merge-base", default_branch, "HEAD" }, function(base)
            on_done(base and vim.trim(base))
        end)
    end)
end

-- The last merge base for each root. M.open uses it at once and then reads the
-- merge base again without blocking. It changes only after a rebase, or after
-- a merge of the default branch.
local merge_bases = {}

local function statusline(root, base)
    return " " .. vim.fs.basename(require("project_root").for_dir(root)) .. " against " .. base:sub(1, 8)
end

-- Compare the open view with a new base, and show the open file again.
local function set_base(base)
    view.base = base
    require("unified.state").set_commit_base(base)
    vim.wo[view.panel_win].statusline = statusline(view.root, base)
    local current, focus = view.current, vim.api.nvim_get_current_win() == view.main_win
    refresh(function()
        for _, file in ipairs(view.files) do
            if file.path == current then
                show(file, focus)
                return
            end
        end
        local first = next_row(0, 1)
        if first then
            show(view.rows[first], false)
        end
    end)
end

-- The repository root of the view when the current tab is the tab of the view,
-- or nil.
function M.root()
    return vim.t.branch_diff and view and view.root or nil
end

-- The file window has a hunk after (step 1) or before (step -1) the cursor.
local function has_hunk_beyond_cursor(step)
    local cursor = vim.api.nvim_win_get_cursor(0)[1]
    for _, line in ipairs(require("unified.hunk_store").get(vim.api.nvim_get_current_buf()) or {}) do
        if (step > 0 and line > cursor) or (step < 0 and line < cursor) then
            return true
        end
    end
    return false
end

-- Go to the next (step 1) or the previous (step -1) hunk in the current window.
local function jump_hunk(step)
    local navigation = require("unified.navigation")
    if step > 0 then
        navigation.next_hunk()
    else
        navigation.previous_hunk()
    end
end

-- Go to the next (step 1) or the previous (step -1) hunk of the inline diff in
-- the current buffer. In the file window, after the last hunk the next file
-- opens at its first hunk, and before the first hunk the previous file opens
-- at its last hunk. In the panel, the same occurs in the file window, and the
-- cursor stays in the panel. The result is false outside a tab of the view.
function M.step_hunk(step)
    if not vim.t.branch_diff then
        return false
    end
    if not panel_is_open() then
        jump_hunk(step)
        return true
    end
    local win = vim.api.nvim_get_current_win()
    if win == view.panel_win then
        if not valid_win(view.main_win) then
            return true
        end
        local in_file = vim.api.nvim_win_call(view.main_win, function()
            if not has_hunk_beyond_cursor(step) then
                return false
            end
            jump_hunk(step)
            return true
        end)
        if not in_file then
            step_file(step, step < 0)
        end
        return true
    end
    if win == view.main_win and not has_hunk_beyond_cursor(step) then
        step_file(step, step < 0)
        return true
    end
    jump_hunk(step)
    return true
end

-- Show path, a path in the repository at root, in the open view and go to the
-- file. The view must be for root, and the cursor must be in the view. The
-- result is false when the view does not show the file.
function M.show_path(root, path)
    if not panel_is_open() or view.root ~= root then
        return false
    end
    local win = vim.api.nvim_get_current_win()
    if win ~= view.panel_win and win ~= view.main_win then
        return false
    end
    for _, file in ipairs(view.files) do
        if file.path == path then
            show(file, true)
            return true
        end
    end
    return false
end

-- Open the view for the git repository that holds dir, from base to the
-- worktree, in a new tab. An empty base gives the merge base with the default
-- branch.
function M.open(dir, base)
    vim.schedule(function()
        if not setup() then
            return
        end
        local root = require("project_root").repository_root(dir)
        if not root then
            vim.notify(dir .. " is not in a git repository and has no single repository below it.",
                vim.log.levels.ERROR)
            return
        end
        -- A second open for the same repository goes back to the open view.
        if panel_is_open() and view.root == root and (not base or base == "" or base == view.base) then
            vim.api.nvim_set_current_win(view.panel_win)
            refresh()
            return
        end
        local explicit = base and base ~= ""
        local cached_base = not explicit and merge_bases[root]
        base = explicit and base or cached_base or merge_base(root)
        if not base then
            vim.notify("Found no merge base with the default branch of origin.", vim.log.levels.ERROR)
            return
        end
        if not explicit then
            merge_bases[root] = base
        end
        vim.cmd.stopinsert()
        close()
        vim.cmd.tabnew()
        vim.t.branch_diff = true
        vim.cmd.tcd(vim.fn.fnameescape(root))
        local main_win = vim.api.nvim_get_current_win()

        -- unified.nvim refreshes the diff while the file changes only when its
        -- state is active and has a base.
        local state = require("unified.state")
        state.set_active(true)
        state.set_commit_base(base)
        state.main_win = main_win

        local buf = vim.api.nvim_create_buf(false, true)
        vim.bo[buf].bufhidden = "wipe"
        vim.bo[buf].filetype = "branch_diff"
        pcall(vim.api.nvim_buf_set_name, buf, "Changes")
        vim.cmd("botright vsplit")
        local panel_win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(panel_win, buf)
        vim.api.nvim_win_set_width(panel_win, PANEL_WIDTH)
        local options = {
            winfixwidth = true, cursorline = true, number = false, relativenumber = false,
            signcolumn = "no", foldenable = false, list = false, wrap = false,
            statusline = statusline(root, base),
        }
        for name, value in pairs(options) do
            vim.wo[panel_win][name] = value
        end

        view = {
            root = root, base = base, panel_buf = buf, panel_win = panel_win, main_win = main_win,
            loaded = false, groups = {}, files = {}, rows = {}, handles = {},
        }
        local current = view
        watch(current)
        local comments_timer = vim.uv.new_timer()
        if comments_timer then
            table.insert(current.handles, comments_timer)
            comments_timer:start(COMMENTS_INTERVAL, COMMENTS_INTERVAL, vim.schedule_wrap(function()
                if view == current and panel_is_open() then
                    require("pr_comments").refresh(current.root)
                end
            end))
        end
        -- :tabclose wipes the panel without close().
        vim.api.nvim_create_autocmd("BufWipeout", {
            buffer = buf,
            once = true,
            callback = function() stop_watch(current) end,
        })
        map_panel(buf)
        require("pr_comments").ensure(root)

        -- Show the last list of changes at once, and the new list when git is done.
        local function show_first()
            local first = not view.current and next_row(0, 1)
            if first then
                show(view.rows[first], false)
            end
        end
        local cached = last[root .. "\0" .. base]
        if cached then
            set_files(cached.tracked, cached.untracked)
        end
        render()
        show_first()
        refresh(show_first)

        if cached_base then
            merge_base_async(root, function(new_base)
                if new_base and new_base ~= cached_base then
                    merge_bases[root] = new_base
                    if panel_is_open() and view.root == root and view.base == cached_base then
                        set_base(new_base)
                    end
                end
            end)
        end
    end)
    return 0
end

-- <C-0> as cmd-0 in Zed. If the view is open, go back to it.
for _, keys in ipairs({ "<leader>gd", "<C-0>" }) do
    vim.keymap.set("n", keys, function() M.open(vim.fn.getcwd()) end,
        { desc = "Show the changes of this branch" })
end

return M
