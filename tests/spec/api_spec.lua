local api = require("richclip.api")

describe("api tests", function()
    local function setup_buf(lines)
        vim.o.guifont = ""
        local buf_id = vim.api.nvim_create_buf(false, true)
        vim.api.nvim_set_current_buf(buf_id)
        vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
        vim.fn.setpos("'<", { 0, 1, 1 })
        vim.fn.setpos("'>", { 0, #lines, #lines[#lines] })
        return buf_id
    end

    it("selection_to_html", function()
        setup_buf({ "abc", "def" })

        local html_lines = api.selection_to_html()
        assert.same({
            "<html>",
            "<head>",
            '<meta charset="UTF-8">',
            "</head>",
            "<body>",
            '<div style="background-color:#000000;color:#ffffff">',
            '<pre style="font-family:monospace">abc<br>def</pre>',
            "</div>",
            "</body>",
            "</html>",
        }, html_lines)
    end)

    it("selection_to_rtf", function()
        setup_buf({ "abc", "def" })

        local rtf_lines = api.selection_to_rtf()
        assert.same({
            "{\\rtf1\\ansi\\ansicpg1252\\deff0\\uc1",
            "{\\fonttbl{\\f0\\fmodern Courier New;}}",
            "{\\colortbl;\\red0\\green0\\blue0;\\red255\\green255\\blue255;}",
            "\\pard\\plain\\f0\\fs24\\cf2\\cb1\\chcbpat1",
            "abc\\line",
            "def",
            "}",
        }, rtf_lines)
    end)

    it("selection_to_rich emits both html and rtf with highlights", function()
        vim.o.termguicolors = true
        vim.api.nvim_set_hl(0, "TestKw", { fg = "#ff0000", bold = true })
        local buf_id = setup_buf({ "local x" })
        local ns = vim.api.nvim_create_namespace("richclip_test")
        vim.api.nvim_buf_set_extmark(buf_id, ns, 0, 0, {
            end_col = 5,
            hl_group = "TestKw",
        })

        local rich = api.selection_to_rich({ html = true, rtf = true })
        assert.equals(
            '<pre style="font-family:monospace"><span style="color: #ff0000; font-weight: bold">local</span>&#32;x</pre>',
            rich.html[7]
        )
        assert.equals("{\\cf3\\b local} x", rich.rtf[5])
        assert.is_truthy(rich.rtf[3]:find("\\red255\\green0\\blue0;", 1, true))
    end)

    it("copies only selected columns for single-line charwise selection", function()
        vim.o.termguicolors = true
        vim.api.nvim_set_hl(0, "TestWord", { fg = "#00ff00" })
        local buf_id = setup_buf({ "hello world foo" })
        local ns = vim.api.nvim_create_namespace("richclip_test_partial")
        vim.api.nvim_buf_set_extmark(buf_id, ns, 0, 6, {
            end_col = 11,
            hl_group = "TestWord",
        })

        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 7, 0 },
            end_pos = { 0, 1, 11, 0 },
            regtype = "v",
        })
        assert.equals('<pre style="font-family:monospace"><span style="color: #00ff00">world</span></pre>', rich.html[7])
        assert.equals("{\\cf3 world}", rich.rtf[5])
    end)

    it("copies only selected columns for multi-line charwise selection", function()
        setup_buf({ "hello world", "second line", "third line" })

        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 7, 0 },
            end_pos = { 0, 3, 5, 0 },
            regtype = "v",
        })
        assert.equals('<pre style="font-family:monospace">world<br>second&#32;line<br>third</pre>', rich.html[7])
        assert.equals("world\\line", rich.rtf[5])
        assert.equals("second line\\line", rich.rtf[6])
        assert.equals("third", rich.rtf[7])
    end)

    it("copies only selected columns for blockwise selection", function()
        setup_buf({ "abcdef", "123456" })

        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 2, 0 },
            end_pos = { 0, 2, 4, 0 },
            regtype = "b",
        })
        assert.equals('<pre style="font-family:monospace">bcd<br>234</pre>', rich.html[7])
        assert.equals("bcd\\line", rich.rtf[5])
        assert.equals("234", rich.rtf[6])
    end)

    it("handles multibyte UTF-8 at end of charwise selection", function()
        setup_buf({ "a中b" })

        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 1, 0 },
            end_pos = { 0, 1, 2, 0 }, -- first byte of '中' (as in getpos("'>"))
            regtype = "v",
        })
        assert.equals('<pre style="font-family:monospace">a中</pre>', rich.html[7])
        assert.equals("a\\u20013?", rich.rtf[5])
    end)

    it("handles blockwise selection with multibyte characters using display columns", function()
        setup_buf({ "a中bc", "123456" })
        -- 'a'=col1, '中'=vcol2-3 (bytes 2..4), 'b'=vcol4 (byte 5), 'c'=vcol5 (byte 6)
        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 5, 0 },
            end_pos = { 0, 2, 5, 0 },
            regtype = "b",
        })
        assert.equals('<pre style="font-family:monospace">bc<br>45</pre>', rich.html[7])
        assert.equals("bc\\line", rich.rtf[5])
        assert.equals("45", rich.rtf[6])
    end)

    it("handles blockwise selection with short lines", function()
        setup_buf({ "abcdef", "12", "uvwxyz" })
        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 3, 0 },
            end_pos = { 0, 3, 5, 0 },
            regtype = "b",
        })
        assert.equals('<pre style="font-family:monospace">cde<br><br>wxy</pre>', rich.html[7])
        assert.equals("cde\\line", rich.rtf[5])
        assert.equals("\\line", rich.rtf[6])
        assert.equals("wxy", rich.rtf[7])
    end)

    it("trims partially selected tabs in blockwise selection", function()
        local buf_id = setup_buf({ "12345678x", "\tx", "abcdefghi" })
        vim.bo[buf_id].tabstop = 8
        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 3, 0 },
            end_pos = { 0, 3, 5, 0 },
            regtype = "b",
        })
        assert.equals('<pre style="font-family:monospace">345<br>&#32;&#32;&#32;<br>cde</pre>', rich.html[7])
        assert.equals("345\\line", rich.rtf[5])
        assert.equals("   \\line", rich.rtf[6])
        assert.equals("cde", rich.rtf[7])
    end)

    it("preserves combining marks at charwise endpoint", function()
        setup_buf({ "e\204\129x" })
        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 1, 0 },
            end_pos = { 0, 1, 1, 0 },
            regtype = "v",
        })
        assert.equals('<pre style="font-family:monospace">e\204\129</pre>', rich.html[7])
        assert.equals("e\\u769?", rich.rtf[5])
    end)

    it("respects selection=exclusive for no-arg visual marks", function()
        local orig_sel = vim.o.selection
        vim.o.selection = "exclusive"
        setup_buf({ "hello" })
        vim.cmd("normal! 1G1|v3|\27") -- visual select 'he' with exclusive end at col 3

        local html_lines = api.selection_to_html()
        vim.o.selection = orig_sel
        assert.equals('<pre style="font-family:monospace">he</pre>', html_lines[7])
    end)

    it("expands tabs relative to display column, combining marks, and vartabstop", function()
        local buf_id = setup_buf({ "e\204\129\tb" })
        vim.bo[buf_id].tabstop = 8

        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 1, 0 },
            end_pos = { 0, 1, 5, 0 },
            regtype = "v",
        })
        -- 'e' + U+0301 occupies 1 display column -> next tabstop at 8 requires 7 spaces
        assert.equals('<pre style="font-family:monospace">e\204\129' .. ("&#32;"):rep(7) .. "b</pre>", rich.html[7])
        assert.equals("e\\u769?" .. (" "):rep(7) .. "b", rich.rtf[5])

        vim.bo[buf_id].vartabstop = "4,8"
        local rich_vts = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 1, 0 },
            end_pos = { 0, 1, 5, 0 },
            regtype = "v",
        })
        -- With vartabstop=4,8: display col 1 -> next stop at 4 requires 3 spaces
        assert.equals('<pre style="font-family:monospace">e\204\129&#32;&#32;&#32;b</pre>', rich_vts.html[7])
        assert.equals("e\\u769?   b", rich_vts.rtf[5])
    end)

    it("preserves trailing newline for linewise selection", function()
        setup_buf({ "hello", "world" })
        local rich = api.selection_to_rich({ html = true, rtf = true }, {
            start_pos = { 0, 1, 1, 0 },
            end_pos = { 0, 1, 2147483647, 0 },
            regtype = "V",
        })
        assert.equals('<pre style="font-family:monospace">hello<br></pre>', rich.html[7])
        assert.equals("hello\\line", rich.rtf[5])
    end)
end)
