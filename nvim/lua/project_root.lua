-- The directory that the file tree and the branch diff show as the root of a
-- project. In a repository from SUBDIRECTORIES it is the subdirectory, for
-- example the directory of the team in awl-monorepo. In other repositories it
-- is the root of the repository.
local M = {}

-- The root of the view below the root of the repository, by the name of the
-- repository on origin.
M.SUBDIRECTORIES = {
    ["awl-monorepo"] = "apps/team-bank-og-regnskap",
}

local subdirectory_cache = {}

local function git(dir, ...)
    local result = vim.system({ "git", "-C", dir, ... }, { text = true }):wait()
    return result.code == 0 and vim.trim(result.stdout) or nil
end

-- The subdirectory of the git repository root that is the root of the view,
-- or nil. The subdirectory must exist, so a sparse checkout without it gives
-- nil.
function M.subdirectory(root)
    if subdirectory_cache[root] == nil then
        local url = git(root, "remote", "get-url", "origin") or root
        local name = vim.fs.basename(url):gsub("%.git$", "")
        local subdirectory = M.SUBDIRECTORIES[name]
        local exists = subdirectory and vim.fn.isdirectory(vim.fs.joinpath(root, subdirectory)) == 1
        subdirectory_cache[root] = exists and subdirectory or false
    end
    return subdirectory_cache[root] or nil
end

local function contains(dir, path)
    return path == dir or vim.startswith(path, dir .. "/")
end

-- The root of the git repository that holds dir. If dir is not in a
-- repository, the only repository directly below dir. A worktree from
-- kickstart-dev is <task>/<repo>, and Claude Code and nvim often run in <task>.
function M.repository_root(dir)
    local root = git(dir, "rev-parse", "--show-toplevel")
    if root then
        return root
    end
    local found = {}
    for name in vim.fs.dir(dir) do
        local child = vim.fs.joinpath(dir, name)
        if vim.uv.fs_stat(vim.fs.joinpath(child, ".git")) then
            table.insert(found, child)
        end
    end
    return #found == 1 and git(found[1], "rev-parse", "--show-toplevel") or nil
end

-- The root of the view for dir. If dir is the repository root, is in the
-- subdirectory, or holds only the repository, the result is the subdirectory.
-- In all other cases it is dir.
function M.for_dir(dir)
    dir = vim.fs.normalize(dir)
    local root = M.repository_root(dir)
    local subdirectory = root and M.subdirectory(root)
    if not subdirectory then
        return dir
    end
    local view_root = vim.fs.joinpath(root, subdirectory)
    if contains(dir, root) or contains(view_root, dir) then
        return view_root
    end
    return dir
end

-- path, a path relative to the repository root, relative to the root of the
-- view. A path outside the subdirectory does not change.
function M.relative(root, path)
    local subdirectory = M.subdirectory(root)
    if subdirectory and vim.startswith(path, subdirectory .. "/") then
        return path:sub(#subdirectory + 2)
    end
    return path
end

return M
