local api = require("richclip.api")
local utils = require("richclip.utils")
local config = require("richclip.config")

local M = {}

-- This function is supposed to be called explicitly by users to configure this
-- plugin
function M.setup(options)
    if options == nil then
        options = {}
    end
    config.with_defaults(options)

    if config.enable_debug then
        vim.env.RICHCLIP_LOG_FILE = vim.fs.joinpath(vim.fn.stdpath("log"), "richclip.log")
    end

    if config.set_g_clipboard then
        M.set_g_clipboard()
    end
end

---Return the RTF MIME types supported by richclip on the current platform.
---richclip's macOS backend maps "application/rtf" (not "text/rtf") to public.rtf.
local function rtf_mime_types()
    if vim.fn.has("mac") == 1 then
        return { "application/rtf" }
    end
    return { "text/rtf" }
end

---Return the callback to be used by `vim.g.clipboard.copy`.
function M.copy(reg)
    local is_primary = (reg == '*')
    return function(lines, regtype)
        local selections = {
            {
                lines = lines,
                mime_types = utils.common_text_mime_types()
            }
        }
        if config.enable_html or config.enable_rtf then
            local yank_opts = {
                start_pos = vim.fn.getpos("'["),
                end_pos = vim.fn.getpos("']"),
                regtype = regtype,
                exclusive = false,
            }
            local matched, trailing_newline = api.matches_yank(lines, yank_opts)
            if matched then
                yank_opts.trailing_newline = trailing_newline
                local ok, rich = pcall(api.selection_to_rich, {
                    html = config.enable_html,
                    rtf = config.enable_rtf,
                }, yank_opts)
                if ok and rich then
                    if rich.html then
                        table.insert(selections, {
                            lines = rich.html,
                            mime_types = { "text/html" }
                        })
                    end
                    if rich.rtf then
                        table.insert(selections, {
                            lines = rich.rtf,
                            mime_types = rtf_mime_types()
                        })
                    end
                elseif config.enable_debug then
                    utils.notify("richclip.copy", {
                        msg = "Failed to generate rich clipboard formats: " .. tostring(rich),
                        level = "WARN"
                    })
                end
            end
        end
        api.to_clip(is_primary, selections)
    end
end

---Return the callback to be used by `vim.g.clipboard.paste`.
function M.paste(reg)
    return function()
        require("richclip.binary").get_richclip_exe_path()
        local is_primary = (reg == '*')
        return api.from_clip(is_primary, nil)
    end
end

---Takes over the g.clipboard
function M.set_g_clipboard()
    if vim.g.clipboard ~= nil then
        utils.notify("richclip.set_g_clipboard", {
            msg =
                '"g.clipboard" has been set. "richclip" will not overwrite it. ' ..
                'To suppress this warnning and continue using the current "g.clipboard" settings,' ..
                ' set "richclip" option "set_g_clipboard" to "false".',
            level = "WARN"
        })
        return
    end
    vim.g.clipboard = {
        name = 'richclip',
        copy = {
            ['+'] = M.copy('+'),
            ['*'] = M.copy('*'),
        },
        paste = {
            ['+'] = M.paste('+'),
            ['*'] = M.paste('*'),
        }
    }
end

return M
