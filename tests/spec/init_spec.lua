local richclip = require("richclip")
local api = require("richclip.api")
local config = require("richclip.config")

describe("init copy provider tests", function()
    local orig_to_clip
    local orig_has
    local captured

    local function setup_buf(lines)
        vim.o.guifont = ""
        local buf_id = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf_id)
        vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
        return buf_id
    end

    local function find_selection(selections, mime_type)
        for _, sel in ipairs(selections) do
            for _, mt in ipairs(sel.mime_types) do
                if mt == mime_type then
                    return sel
                end
            end
        end
        return nil
    end

    before_each(function()
        captured = nil
        orig_to_clip = api.to_clip
        orig_has = vim.fn.has
        api.to_clip = function(is_primary, selections)
            captured = { is_primary = is_primary, selections = selections }
        end
        config.with_defaults({})
    end)

    after_each(function()
        api.to_clip = orig_to_clip
        vim.fn.has = orig_has
        config.with_defaults({})
    end)

    it("does not leak stale buffer marks on programmatic setreg", function()
        setup_buf({ "hello world" })
        -- Simulate a prior yank leaving '[ and '] on "hello world"
        vim.fn.setpos("'[", { 0, 1, 1, 0 })
        vim.fn.setpos("']", { 0, 1, 11, 0 })

        local copy_fn = richclip.copy("+")
        copy_fn({ "other" }, "v")

        assert.is_not_nil(captured)
        assert.equals(1, #captured.selections)
        assert.same({ "other" }, captured.selections[1].lines)
        assert.is_nil(find_selection(captured.selections, "text/html"))
        assert.is_nil(find_selection(captured.selections, "text/rtf"))
        assert.is_nil(find_selection(captured.selections, "application/rtf"))
    end)

    it("publishes plain text, html, and rtf for matching yank", function()
        setup_buf({ "hello world" })
        vim.fn.setpos("'[", { 0, 1, 7, 0 })
        vim.fn.setpos("']", { 0, 1, 11, 0 })

        local copy_fn = richclip.copy("+")
        copy_fn({ "world" }, "v")

        assert.equals(3, #captured.selections)
        local html_sel = find_selection(captured.selections, "text/html")
        assert.is_not_nil(html_sel)
        assert.equals('<pre style="font-family:monospace">world</pre>', html_sel.lines[7])
    end)

    it("uses application/rtf on macOS and text/rtf elsewhere", function()
        setup_buf({ "abc" })
        vim.fn.setpos("'[", { 0, 1, 1, 0 })
        vim.fn.setpos("']", { 0, 1, 3, 0 })

        vim.fn.has = function(feat)
            if feat == "mac" then
                return 1
            end
            return orig_has(feat)
        end
        richclip.copy("+")({ "abc" }, "v")
        assert.is_not_nil(find_selection(captured.selections, "application/rtf"))
        assert.is_nil(find_selection(captured.selections, "text/rtf"))

        vim.fn.has = function(feat)
            if feat == "mac" then
                return 0
            end
            return orig_has(feat)
        end
        richclip.copy("+")({ "abc" }, "v")
        assert.is_not_nil(find_selection(captured.selections, "text/rtf"))
        assert.is_nil(find_selection(captured.selections, "application/rtf"))
    end)

    it("respects all combinations of enable_html and enable_rtf", function()
        setup_buf({ "abc" })
        vim.fn.setpos("'[", { 0, 1, 1, 0 })
        vim.fn.setpos("']", { 0, 1, 3, 0 })

        local cases = {
            { html = true, rtf = true, count = 3 },
            { html = true, rtf = false, count = 2 },
            { html = false, rtf = true, count = 2 },
            { html = false, rtf = false, count = 1 },
        }
        for _, c in ipairs(cases) do
            config.with_defaults({ enable_html = c.html, enable_rtf = c.rtf })
            richclip.copy("+")({ "abc" }, "v")
            assert.equals(c.count, #captured.selections)
            assert.equals(c.html, find_selection(captured.selections, "text/html") ~= nil)
            local has_rtf = find_selection(captured.selections, "text/rtf") ~= nil
                or find_selection(captured.selections, "application/rtf") ~= nil
            assert.equals(c.rtf, has_rtf)
        end
    end)

    it("falls back to plain text if rich conversion errors", function()
        setup_buf({ "abc" })
        vim.fn.setpos("'[", { 0, 1, 1, 0 })
        vim.fn.setpos("']", { 0, 1, 3, 0 })

        local orig_rich = api.selection_to_rich
        api.selection_to_rich = function()
            error("boom")
        end
        richclip.copy("+")({ "abc" }, "v")
        api.selection_to_rich = orig_rich

        assert.equals(1, #captured.selections)
        assert.same({ "abc" }, captured.selections[1].lines)
    end)

    it("handles linewise yank with trailing newline", function()
        setup_buf({ "hello", "world" })
        vim.fn.setpos("'[", { 0, 1, 1, 0 })
        vim.fn.setpos("']", { 0, 1, 2147483647, 0 })

        richclip.copy("+")({ "hello", "" }, "V")
        assert.equals(3, #captured.selections)
        local html_sel = find_selection(captured.selections, "text/html")
        local rtf_sel = find_selection(captured.selections, "text/rtf")
            or find_selection(captured.selections, "application/rtf")
        assert.equals('<pre style="font-family:monospace">hello<br></pre>', html_sel.lines[7])
        assert.equals("hello\\line", rtf_sel.lines[5])
    end)

    it("handles charwise yank including end-of-line newline (v$)", function()
        setup_buf({ "abcdef", "ghijkl" })
        vim.g.clipboard = {
            name = "richclip_test",
            copy = {
                ["+"] = richclip.copy("+"),
                ["*"] = richclip.copy("*"),
            },
            paste = {
                ["+"] = function() return {}, "v" end,
                ["*"] = function() return {}, "v" end,
            },
        }
        vim.cmd('normal! 1G1|v$"+y')

        assert.is_not_nil(captured)
        assert.equals(3, #captured.selections)
        local html_sel = find_selection(captured.selections, "text/html")
        local rtf_sel = find_selection(captured.selections, "text/rtf")
            or find_selection(captured.selections, "application/rtf")
        assert.equals('<pre style="font-family:monospace">abcdef<br></pre>', html_sel.lines[7])
        assert.equals("abcdef\\line", rtf_sel.lines[5])
    end)
end)
