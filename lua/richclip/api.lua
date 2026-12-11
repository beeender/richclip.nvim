local API = {}

local ser = require("richclip.ser")
local utils = require("richclip.utils")
local binary = require("richclip.binary")

local function use_primary(is_primary)
    return is_primary and vim.fn.has("win32") == 0
end

---Copy the selections to the clipboard.
---The {SELECTION} should be a table like:
---{
---    lines = {"line1", "line2"},
---    mime_types = {"STRING", "text/plain"},
---}
---@param is_primary boolean
---@generic SELECTION
---@param selections SELECTION[]
API.to_clip = function(is_primary, selections)
    local args = { "copy" }
    if use_primary(is_primary) then
        table.insert(args, "--primary")
    end

    local sys_obj = binary.exec_richclip_async(args, function(_) end)
    ser._write_header(sys_obj)

    for _, sel in ipairs(selections) do
        for _, type in ipairs(sel.mime_types) do
            ser._write_mime_type(sys_obj, type)
        end
        ser._write_lines(sys_obj, sel.lines)
    end
    sys_obj:write(nil)
end

---Get the content from the clipboard.
---@param is_primary boolean
---@param mime_type? string the preferred mime-type. nil value means the basic text types.
---@return [string]
API.from_clip = function(is_primary, mime_type)
    local args = { "paste" }
    if use_primary(is_primary) then
        table.insert(args, "--primary")
    end

    if mime_type ~= nil then
        table.insert(args, "--type")
        table.insert(args, mime_type)
    end
    local output = binary.exec_richclip(args)
    --- TODO: How to handle binary content?
    return utils.str_to_lines(output)
end

---Normalize clipboard provider regtype ('b' -> '\22') for getregion/getregionpos.
---@param regtype? string
---@return string
local function normalize_regtype(regtype)
    if regtype == 'b' then
        return '\22'
    end
    return regtype or 'v'
end

---Verify that the current buffer region at opts.start_pos..opts.end_pos matches
---the plain-text lines passed to vim.g.clipboard.copy (prevents leaking stale
---yank marks on programmatic setreg() writes).
---Returns (matched, trailing_newline).
---@param lines string[]
---@param opts { start_pos?: integer[], end_pos?: integer[], regtype?: string }
---@return boolean, boolean
API.matches_yank = function(lines, opts)
    if not opts or not opts.start_pos or not opts.end_pos then
        return false, false
    end
    local s_row, e_row = opts.start_pos[2], opts.end_pos[2]
    local line_count = vim.api.nvim_buf_line_count(0)
    if not s_row or not e_row or s_row < 1 or e_row < 1 or s_row > line_count or e_row > line_count then
        return false, false
    end

    local rtype = normalize_regtype(opts.regtype)
    local ok, reg = pcall(vim.fn.getregion, opts.start_pos, opts.end_pos, {
        type = rtype,
        exclusive = false,
    })
    if not ok or type(reg) ~= "table" then
        return false, false
    end

    local function matches_with_trailing_empty()
        if #lines ~= #reg + 1 or lines[#lines] ~= "" then
            return false
        end
        for i = 1, #reg do
            if lines[i] ~= reg[i] then
                return false
            end
        end
        return true
    end

    if rtype == 'V' then
        local m = matches_with_trailing_empty()
        return m, m
    end
    if rtype:sub(1, 1) == '\22' then
        return matches_with_trailing_empty(), false
    end

    if vim.deep_equal(lines, reg) then
        return true, false
    end
    -- Charwise yank extending to end-of-line (e.g. `v$"+y` on a non-final line)
    -- includes the trailing newline in `lines` as a final empty string.
    if matches_with_trailing_empty() then
        local end_line = vim.api.nvim_buf_get_lines(0, e_row - 1, e_row, false)[1] or ""
        if (opts.end_pos[3] or 0) >= #end_line then
            return true, true
        end
    end
    return false, false
end

---Collect the current selection (or specified range) into a format-agnostic Document IR.
---@param opts? { start_pos?: integer[], end_pos?: integer[], regtype?: string, exclusive?: boolean, trailing_newline?: boolean }
---@return richclip.Doc
API.selection_to_doc = function(opts)
    opts = opts or {}
    local start_pos = opts.start_pos
    local end_pos = opts.end_pos
    local regtype = opts.regtype
    local exclusive = opts.exclusive

    if not start_pos or not end_pos then
        start_pos = start_pos or vim.fn.getpos("'<")
        end_pos = end_pos or vim.fn.getpos("'>")
        if not regtype then
            local vmode = vim.fn.visualmode()
            if vmode ~= "" then
                regtype = vmode
            else
                regtype = (end_pos[3] >= 2147483647) and 'V' or 'v'
            end
        end
        if exclusive == nil then
            exclusive = (vim.o.selection == "exclusive")
        end
    else
        regtype = regtype or 'v'
        if exclusive == nil then
            exclusive = false
        end
    end

    local opt = {
        start_pos = start_pos,
        end_pos = end_pos,
        regtype = regtype,
        exclusive = exclusive,
        trailing_newline = opts.trailing_newline,
    }
    return require("richclip.collector").collect(0, opt)
end

---Convert the current visual selection to html format based on the current color scheme, and
---return the html lines.
---@param opts? { start_pos?: integer[], end_pos?: integer[], regtype?: string, exclusive?: boolean }
---@return string[]
API.selection_to_html = function(opts)
    return require("richclip.html").emit(API.selection_to_doc(opts))
end

---Convert the current visual selection to rtf format based on the current color scheme, and
---return the rtf lines.
---@param opts? { start_pos?: integer[], end_pos?: integer[], regtype?: string, exclusive?: boolean }
---@return string[]
API.selection_to_rtf = function(opts)
    return require("richclip.rtf").emit(API.selection_to_doc(opts))
end

---Convert the current visual selection to requested rich formats in a single pass.
---@param formats { html?: boolean, rtf?: boolean }
---@param opts? { start_pos?: integer[], end_pos?: integer[], regtype?: string, exclusive?: boolean }
---@return { html?: string[], rtf?: string[] }
API.selection_to_rich = function(formats, opts)
    local result = {}
    if not formats.html and not formats.rtf then
        return result
    end
    local doc = API.selection_to_doc(opts)
    if formats.html then
        result.html = require("richclip.html").emit(doc)
    end
    if formats.rtf then
        result.rtf = require("richclip.rtf").emit(doc)
    end
    return result
end

return API
