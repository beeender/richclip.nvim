local html = require("richclip.html")

describe("html emitter", function()
    it("emits plain multi-line document", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                { { text = "abc" } },
                { { text = "def" } },
            },
        }
        local out = html.emit(doc)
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
        }, out)
    end)

    it("escapes html special characters and spaces", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                { { text = '<a href="x">& b' } },
            },
        }
        local out = html.emit(doc)
        assert.equals('<pre style="font-family:monospace">&lt;a&#32;href=&quot;x&quot;&gt;&amp;&#32;b</pre>', out[7])
    end)

    it("emits inline styles for highlights", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#1e1e1e",
            lines = {
                {
                    {
                        text = "local",
                        hl = {
                            fg = "#c678dd",
                            bg = "#2c323c",
                            bold = true,
                            italic = true,
                            underline = true,
                            strikethrough = true,
                        },
                    },
                    { text = " x" },
                },
            },
        }
        local out = html.emit(doc)
        assert.equals(
            '<pre style="font-family:monospace"><span style="color: #c678dd; background-color: #2c323c; font-weight: bold; font-style: italic; text-decoration-line: underline line-through">local</span>&#32;x</pre>',
            out[7]
        )
    end)

    it("emits wavy underline for undercurl", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                { { text = "err", hl = { undercurl = true } } },
            },
        }
        local out = html.emit(doc)
        assert.equals(
            '<pre style="font-family:monospace"><span style="text-decoration-line: underline; text-decoration-style: wavy">err</span></pre>',
            out[7]
        )
    end)

    it("preserves empty lines", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                { { text = "a" } },
                {},
                { { text = "b" } },
            },
        }
        local out = html.emit(doc)
        assert.equals('<pre style="font-family:monospace">a<br><br>b</pre>', out[7])
    end)

    it("emits trailing <br> for linewise trailing_newline", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            trailing_newline = true,
            lines = {
                { { text = "hello" } },
            },
        }
        local out = html.emit(doc)
        assert.equals('<pre style="font-family:monospace">hello<br></pre>', out[7])
    end)

    it("quotes and escapes font-family names on pre", function()
        local doc = {
            font = 'My "Mono" Font',
            fonts = { 'My "Mono" Font', "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = { { { text = "x" } } },
        }
        local out = html.emit(doc)
        assert.equals(
            '<pre style="font-family:\'My &quot;Mono&quot; Font\', monospace">x</pre>',
            out[7]
        )
    end)
end)
