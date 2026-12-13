---Handle richclip binary discovery, execution, and installation
local M = {}

local config = require("richclip.config")
local utils = require("richclip.utils")

M._major_ver = "0"
M._minor_ver = "4"
M._patch_ver = "0"

local current_file = debug.getinfo(1).source:gsub("^@", "")
local root_dir = vim.fs.dirname(vim.fs.dirname(vim.fs.dirname(current_file)))
local legacy_bin_dir = vim.fs.joinpath(root_dir, "bin")

-- Default install location in Neovim's data directory (mockable in tests)
M._bin_dir = vim.fs.joinpath(vim.fn.stdpath("data"), "richclip")
M._exe_path = nil

local function is_windows()
    return vim.fn.has("win32") ~= 0
end

local function exe_name()
    return is_windows() and "richclip.exe" or "richclip"
end

local function richclip_bin_path(dir)
    return vim.fs.joinpath(dir or M._bin_dir, exe_name())
end

local function required_ver_str()
    return string.format("%s.%s.%s", M._major_ver, M._minor_ver, M._patch_ver)
end

---Resolve the GitHub release URL and archive filename for a given version and platform.
---@param ver_str string
---@param sysname? string
---@param machine? string
---@return string? url, string? archive_name, string? err
function M._release_url(ver_str, sysname, machine)
    local uname = vim.uv.os_uname()
    sysname = (sysname or uname.sysname or ""):lower()
    machine = (machine or uname.machine or ""):lower()

    local arch
    if machine == "x86_64" or machine == "amd64" then
        arch = "x86_64"
    elseif machine == "arm64" or machine == "aarch64" then
        arch = "aarch64"
    else
        return nil, nil, string.format("Unsupported CPU architecture: '%s'", machine)
    end

    local target, ext
    if sysname:find("linux", 1, true) then
        if arch ~= "x86_64" then
            return nil, nil, string.format("Unsupported Linux architecture: '%s'", machine)
        end
        target = "x86_64-unknown-linux-musl"
        ext = "tar.gz"
    elseif sysname:find("darwin", 1, true) then
        target = arch .. "-apple-darwin"
        ext = "tar.gz"
    elseif sysname:find("windows", 1, true) or sysname:find("mingw", 1, true) or sysname:find("msys", 1, true) or sysname:find("cygwin", 1, true) then
        target = arch .. "-pc-windows-msvc"
        ext = "zip"
    else
        return nil, nil, string.format("Unsupported operating system: '%s'", sysname)
    end

    local archive = string.format("richclip_v%s_%s.%s", ver_str, target, ext)
    local url = string.format(
        "https://github.com/beeender/richclip/releases/download/v%s/%s",
        ver_str, archive
    )
    return url, archive, nil
end

local function check_richclip_version(path)
    if vim.fn["executable"](path) == 0 then
        return false
    end
    local cmd_line = { path, "version" }
    local ret = vim.system(cmd_line, { text = true }):wait()
    if ret.code ~= 0 then
        local err_msg = "Failed to run '" .. path .. "'. \n" ..
            "Exit code:" .. ret.code .. "\n" ..
            "stdout:\n" .. (ret.stdout or "") .. "\n" ..
            "stderr:\n" .. (ret.stderr or "")
        utils.notify("binary.check_richclip_version", {
            msg = err_msg,
            level = "WARN"
        })
        return false
    end

    local ver_str = (ret.stdout or ""):match("(%d+%.%d+%.[^%s]+)")
    local major, minor, patch
    if ver_str ~= nil then
        major, minor, patch = ver_str:match("(%d+)%.(%d+)%.(%d+)")
    end
    if patch == nil then
        utils.notify("binary.check_richclip_version", {
            msg = string.format('Could not determine the version of "%s" from:\n%s', path, ret.stdout or ""),
            level = "WARN"
        })
        return false
    end

    local installed = { tonumber(major), tonumber(minor), tonumber(patch) }
    local required = { tonumber(M._major_ver), tonumber(M._minor_ver), tonumber(M._patch_ver) }
    local supported = false
    for i = 1, 3 do
        if installed[i] ~= required[i] then
            supported = installed[i] > required[i]
            break
        end
        supported = true
    end
    if not supported then
        utils.notify("binary.check_richclip_version", {
            msg = string.format('"%s" is at version \'%s\', which is lower than the required version \'%s\'',
                path, ver_str, required_ver_str()),
            level = "WARN"
        })
        return false
    end
    return true
end

---Move a file, falling back to copy+remove across filesystems (EXDEV).
---@param src string
---@param dst string
local function move_file(src, dst)
    if is_windows() and vim.uv.fs_stat(dst) then
        vim.uv.fs_unlink(dst)
    end
    local ok, err = vim.uv.fs_rename(src, dst)
    if ok then
        return true, nil
    end
    local tmp_dst = dst .. ".tmp." .. tostring(vim.uv.hrtime())
    local copy_ok, copy_err = vim.uv.fs_copyfile(src, tmp_dst)
    if not copy_ok then
        return false, string.format("rename failed (%s) and copy failed (%s)", tostring(err), tostring(copy_err))
    end
    if not is_windows() then
        vim.uv.fs_chmod(tmp_dst, 493) -- 0755
    end
    local ren_ok, ren_err = vim.uv.fs_rename(tmp_dst, dst)
    if not ren_ok then
        vim.uv.fs_unlink(tmp_dst)
        return false, tostring(ren_err)
    end
    vim.uv.fs_unlink(src)
    return true, nil
end

local SPINNER_FRAMES = { "⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏" }
local BAR_WIDTH = 20

M._installing = false
M._cancel_fn = nil

---Cancel an in-progress richclip binary installation.
---@return boolean cancelled
M.cancel_install = function()
    if M._installing and M._cancel_fn then
        M._cancel_fn()
        return true
    end
    return false
end

---Format a progress bar string like "[████████░░░░░░░░░░░░] 42%".
---@param pct? number
---@return string
function M._format_progress(pct)
    if pct == nil then
        return ""
    end
    local clamped = math.max(0, math.min(100, math.floor(pct + 0.5)))
    local filled = math.floor(clamped * BAR_WIDTH / 100)
    return string.format(
        "[%s%s] %d%%",
        ("█"):rep(filled),
        ("░"):rep(BAR_WIDTH - filled),
        clamped
    )
end

---Extract the latest percentage from a curl `-#` stderr chunk.
---@param chunk? string
---@return number?
function M._parse_curl_percent(chunk)
    if not chunk then
        return nil
    end
    local last_pct
    for p in chunk:gmatch("(%d+%.?%d*)%%") do
        last_pct = tonumber(p)
    end
    return last_pct
end

---Strip curl progress-bar carriage-return noise from stderr for error reporting.
---@param stderr? string
---@return string
local function clean_curl_stderr(stderr)
    if not stderr then
        return ""
    end
    local lines = {}
    for line in stderr:gmatch("[^\r\n]+") do
        if not line:match("^[#%s]*%d+%.?%d*%%$") and not line:match("^[#%s]+$") then
            table.insert(lines, line)
        end
    end
    return table.concat(lines, "\n")
end

---Create a cmdline spinner/progress indicator (no-op in headless mode).
---@param initial_msg string
local function create_progress(initial_msg)
    local has_ui = #vim.api.nvim_list_uis() > 0
    local msg = initial_msg
    local pct = nil
    local frame_idx = 1
    local timer = nil

    local function render()
        if not has_ui then
            return
        end
        local frame = SPINNER_FRAMES[frame_idx]
        frame_idx = (frame_idx % #SPINNER_FRAMES) + 1
        local bar = M._format_progress(pct)
        local text = bar ~= ""
            and string.format("[richclip.nvim] %s %s %s (Ctrl-C to cancel)", frame, msg, bar)
            or string.format("[richclip.nvim] %s %s (Ctrl-C to cancel)", frame, msg)
        vim.api.nvim_echo({ { text, "Normal" } }, false, {})
    end

    if has_ui then
        timer = vim.uv.new_timer()
        timer:start(0, 100, vim.schedule_wrap(render))
    end

    return {
        update = function(new_msg, new_pct)
            if new_msg ~= nil then
                msg = new_msg
            end
            pct = new_pct
        end,
        stop = function()
            if timer then
                timer:stop()
                timer:close()
                timer = nil
            end
            if has_ui then
                vim.schedule(function()
                    vim.api.nvim_echo({ { "", "Normal" } }, false, {})
                end)
            end
        end,
    }
end

---Download and install the richclip binary atomically into M._bin_dir.
---Runs asynchronously with a live spinner/progress bar when a UI is attached,
---or synchronously in headless mode / when `opts.sync = true`.
---@param opts? { sync?: boolean, on_done?: fun(ok: boolean) }
---@return boolean? ok (returned when synchronous; nil when asynchronous)
M.install = function(opts)
    opts = opts or {}
    local sync = opts.sync
    if sync == nil then
        sync = (#vim.api.nvim_list_uis() == 0)
    end

    local function finish_early(ok)
        if opts.on_done then
            opts.on_done(ok)
        end
        return ok
    end

    if M._installing then
        utils.notify("binary.install", {
            msg = '"richclip" installation is already in progress.',
            level = "WARN"
        })
        return finish_early(false)
    end

    local ver_str = required_ver_str()
    local url, archive, url_err = M._release_url(ver_str)
    if not url then
        utils.notify("binary.install", {
            msg = "Failed to determine download URL: " .. tostring(url_err),
            level = "ERROR"
        })
        return finish_early(false)
    end

    if vim.fn.executable("curl") == 0 then
        utils.notify("binary.install", {
            msg = '"curl" is required to download "richclip". Please install curl or install richclip manually.',
            level = "ERROR"
        })
        return finish_early(false)
    end
    local has_tar = vim.fn.executable("tar") == 1
    local has_ps = is_windows() and vim.fn.executable("powershell.exe") == 1
    if not has_tar and not has_ps then
        utils.notify("binary.install", {
            msg = '"tar" is required to extract "richclip". Please install tar or install richclip manually.',
            level = "ERROR"
        })
        return finish_early(false)
    end

    M._installing = true
    local tmp_dir = vim.fn.tempname()
    local extract_dir = vim.fs.joinpath(tmp_dir, "extract")
    local archive_path = vim.fs.joinpath(tmp_dir, archive)
    vim.fn.mkdir(extract_dir, "p")

    local progress = create_progress(string.format("Downloading richclip v%s...", ver_str))
    local cancelled = false
    local finished = false
    local active_proc = nil
    local key_ns = nil
    local leave_au = nil

    local function teardown_hooks()
        if key_ns then
            vim.on_key(nil, key_ns)
            key_ns = nil
        end
        if leave_au then
            pcall(vim.api.nvim_del_autocmd, leave_au)
            leave_au = nil
        end
        M._cancel_fn = nil
        active_proc = nil
    end

    local function finish(ok, notify_msg, level)
        if finished then
            return ok
        end
        finished = true
        M._installing = false
        teardown_hooks()
        progress.stop()
        vim.fn.delete(tmp_dir, "rf")
        if notify_msg then
            utils.notify("binary.install", { msg = notify_msg, level = level })
        end
        if opts.on_done then
            opts.on_done(ok)
        end
        return ok
    end

    M._cancel_fn = function()
        if finished then
            return
        end
        cancelled = true
        if active_proc then
            pcall(function() active_proc:kill("sigterm") end)
        end
        finish(false, '"richclip" installation cancelled.', "WARN")
    end

    local function after_download(dl)
        if cancelled or finished then
            return false
        end
        if dl.code ~= 0 then
            local err_detail = clean_curl_stderr(dl.stderr)
            return finish(
                false,
                string.format(
                    'Failed to download "richclip" v%s from %s.\n%s\n%s',
                    ver_str, url, dl.stdout or "", err_detail
                ),
                "ERROR"
            )
        end

        progress.update(string.format("Extracting richclip v%s...", ver_str), nil)
        local ex
        if has_tar then
            ex = vim.system({ "tar", "-xf", archive_path, "-C", extract_dir }, { text = true }):wait()
        end
        -- On Windows, GNU tar (e.g. from Git Bash/MSYS2) in PATH cannot extract .zip;
        -- fall back to PowerShell Expand-Archive.
        if (not ex or ex.code ~= 0) and has_ps and archive:match("%.zip$") then
            local ps_archive = archive_path:gsub("'", "''")
            local ps_dest = extract_dir:gsub("'", "''")
            ex = vim.system({
                "powershell.exe",
                "-NoProfile",
                "-NonInteractive",
                "-Command",
                string.format(
                    "Expand-Archive -LiteralPath '%s' -DestinationPath '%s' -Force",
                    ps_archive, ps_dest
                ),
            }, { text = true }):wait()
        end
        if not ex or ex.code ~= 0 then
            return finish(
                false,
                string.format(
                    'Failed to extract "richclip" archive.\n%s\n%s',
                    ex and ex.stdout or "", ex and ex.stderr or ""
                ),
                "ERROR"
            )
        end

        local extracted_bin = vim.fs.joinpath(extract_dir, exe_name())
        if not vim.uv.fs_stat(extracted_bin) then
            return finish(
                false,
                string.format('Extracted archive did not contain "%s".', exe_name()),
                "ERROR"
            )
        end

        if not is_windows() then
            vim.uv.fs_chmod(extracted_bin, 493) -- 0755
        end

        progress.update(string.format("Verifying richclip v%s...", ver_str), nil)
        if not check_richclip_version(extracted_bin) then
            return finish(false, 'Downloaded "richclip" binary failed version verification.', "ERROR")
        end

        vim.fn.mkdir(M._bin_dir, "p")
        local target_path = richclip_bin_path(M._bin_dir)
        local moved, move_err = move_file(extracted_bin, target_path)
        if not moved then
            return finish(
                false,
                string.format('Failed to install "richclip" to "%s": %s', target_path, tostring(move_err)),
                "ERROR"
            )
        end

        M._exe_path = target_path
        return finish(
            true,
            string.format('Successfully installed "richclip" v%s to %s', ver_str, target_path),
            "INFO"
        )
    end

    local curl_cmd = {
        "curl", "-fSL", "-#",
        "--retry", "3",
        "--retry-delay", "1",
        "-o", archive_path,
        url,
    }

    if sync then
        local dl = vim.system(curl_cmd, { text = true }):wait()
        return after_download(dl)
    end

    local stderr_chunks = {}
    if #vim.api.nvim_list_uis() > 0 then
        key_ns = vim.api.nvim_create_namespace("richclip_install_cancel")
        vim.on_key(function(key)
            if key == "\003" then -- <C-c>
                vim.schedule(M.cancel_install)
            end
        end, key_ns)
    end
    leave_au = vim.api.nvim_create_autocmd("VimLeavePre", {
        once = true,
        callback = function()
            if active_proc then
                pcall(function() active_proc:kill("sigterm") end)
            end
            vim.fn.delete(tmp_dir, "rf")
        end,
    })

    active_proc = vim.system(curl_cmd, {
        text = true,
        stderr = function(_, data)
            if not data then
                return
            end
            table.insert(stderr_chunks, data)
            local pct = M._parse_curl_percent(data)
            if pct then
                progress.update(nil, pct)
            end
        end,
    }, vim.schedule_wrap(function(dl)
        dl.stderr = table.concat(stderr_chunks)
        after_download(dl)
    end))
    return nil
end

M.download_richclip_binary = M.install

M.get_richclip_exe_path = function()
    if M._exe_path ~= nil then
        return M._exe_path
    end

    if config.richclip_path ~= nil then
        if check_richclip_version(config.richclip_path) then
            M._exe_path = config.richclip_path
        else
            utils.notify("binary.get_richclip_exe_path", {
                msg = config.richclip_path .. ' does not seem to be a valid "richclip" binary. Try other options.',
                level = "WARN"
            })
        end
    end

    if M._exe_path == nil and check_richclip_version("richclip") then
        M._exe_path = "richclip"
    elseif M._exe_path == nil and check_richclip_version(richclip_bin_path(M._bin_dir)) then
        M._exe_path = richclip_bin_path(M._bin_dir)
    elseif M._exe_path == nil and legacy_bin_dir ~= M._bin_dir and check_richclip_version(richclip_bin_path(legacy_bin_dir)) then
        M._exe_path = richclip_bin_path(legacy_bin_dir)
    end

    if M._exe_path == nil then
        utils.notify("binary.get_richclip_exe_path", {
            msg = string.format(
                '"richclip" binary (>= %s) not found. Run ":RichClip install" to download it, or install it manually.',
                required_ver_str()
            ),
            level = "ERROR",
            once = true,
        })
    elseif config.enable_debug then
        utils.notify("binary.get_richclip_exe_path", {
            msg = 'Use "richclip" binary from ' .. M._exe_path,
            level = "DEBUG"
        })
    end
    return M._exe_path
end

---Execute richclip synchronously and return stdout.
---@param sub_cmd_line string[]
M.exec_richclip = function(sub_cmd_line)
    local exe = M.get_richclip_exe_path()
    if not exe then
        error('"richclip" binary not found. Run ":RichClip install" to download it.')
    end

    local cmd_line = { exe }
    for _, v in ipairs(sub_cmd_line) do table.insert(cmd_line, v) end

    if config.enable_debug then
        print("exec_richclip() " .. utils.lines_to_str(cmd_line, " "))
    end

    local ret = vim.system(cmd_line, { text = true }):wait()
    if ret.code ~= 0 then
        local err_msg = "Failed to run '" .. exe .. "'. \n" ..
            "Exit code:" .. ret.code .. "\n" ..
            "stdout:\n" .. (ret.stdout or "") .. "\n" ..
            "stderr:\n" .. (ret.stderr or "")
        error(err_msg)
    end
    return ret.stdout
end

---Execute richclip asynchronously and return the SystemObj.
---@param sub_cmd_line string[]
---@param stdout_callback fun(stdout: string)
---@return vim.SystemObj
M.exec_richclip_async = function(sub_cmd_line, stdout_callback)
    local exe = M.get_richclip_exe_path()
    if not exe then
        error('"richclip" binary not found. Run ":RichClip install" to download it.')
    end

    local cmd_line = { exe }
    for _, v in ipairs(sub_cmd_line) do table.insert(cmd_line, v) end

    if config.enable_debug then
        print("exec_richclip_async() " .. utils.lines_to_str(cmd_line, " "))
    end

    local on_exit = function(ret)
        if ret.code == 0 then
            stdout_callback(ret.stdout)
            return
        end
        local err_msg = "Failed to run '" .. exe .. "'. \n" ..
            "Exit code:" .. ret.code .. "\n" ..
            "stdout:\n" .. (ret.stdout or "") .. "\n" ..
            "stderr:\n" .. (ret.stderr or "")
        error(err_msg)
    end

    return vim.system(cmd_line, { stdin = true, text = true }, on_exit)
end

return M
