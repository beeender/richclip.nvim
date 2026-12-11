local rtf = require("richclip.rtf")

describe("rtf emitter", function()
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
        local out = rtf.emit(doc)
        assert.same({
            "{\\rtf1\\ansi\\ansicpg1252\\deff0\\uc1",
            "{\\fonttbl{\\f0\\fmodern Courier New;}}",
            "{\\colortbl;\\red0\\green0\\blue0;\\red255\\green255\\blue255;}",
            "\\pard\\plain\\f0\\fs24\\cf2\\cb1\\chcbpat1",
            "abc\\line",
            "def",
            "}",
        }, out)
    end)

    it("uses custom font name and font size", function()
        local doc = {
            font = "JetBrains Mono",
            fonts = { "JetBrains Mono", "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = { { { text = "hi" } } },
        }
        local out = rtf.emit(doc, { font_size = 28 })
        assert.equals("{\\fonttbl{\\f0\\fmodern JetBrains Mono;}}", out[2])
        assert.equals("\\pard\\plain\\f0\\fs28\\cf2\\cb1\\chcbpat1", out[4])
    end)

    it("deduplicates colors and emits highlight attributes", function()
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
                    { text = " " },
                    { text = "fn", hl = { fg = "#C678DD" } }, -- same color, different case
                },
            },
        }
        local out = rtf.emit(doc)
        -- 1: #1e1e1e (30,30,30), 2: #ffffff (255,255,255), 3: #c678dd (198,120,221), 4: #2c323c (44,50,60)
        assert.equals(
            "{\\colortbl;\\red30\\green30\\blue30;\\red255\\green255\\blue255;\\red198\\green120\\blue221;\\red44\\green50\\blue60;}",
            out[3]
        )
        assert.equals(
            "{\\cf3\\cb4\\chcbpat4\\b\\i\\ul\\strike local} {\\cf3 fn}",
            out[5]
        )
    end)

    it("escapes rtf special characters", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                { { text = "a\\b{c}d" } },
            },
        }
        local out = rtf.emit(doc)
        assert.equals("a\\\\b\\{c\\}d", out[5])
    end)

    it("encodes unicode BMP and supplementary (emoji) characters", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                -- é (U+00E9 = 233), 中 (U+4E2D = 20013), 😀 (U+1F600 -> surrogate pair D83D=-10179, DE00=-8704)
                { { text = "é中😀" } },
            },
        }
        local out = rtf.emit(doc)
        assert.equals("\\u233?\\u20013?\\u-10179?\\u-8704?", out[5])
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
        local out = rtf.emit(doc)
        assert.equals("a\\line", out[5])
        assert.equals("\\line", out[6])
        assert.equals("b", out[7])
    end)

    it("emits \\ulwave for undercurl", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = { { { text = "err", hl = { undercurl = true } } } },
        }
        local out = rtf.emit(doc)
        assert.equals("{\\ulwave err}", out[5])
    end)

    it("emits trailing \\line for linewise trailing_newline", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            trailing_newline = true,
            lines = { { { text = "hello" } } },
        }
        local out = rtf.emit(doc)
        assert.equals("hello\\line", out[5])
    end)

    it("does not swallow valid bytes after malformed UTF-8", function()
        local doc = {
            font = "monospace",
            fonts = { "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = {
                -- invalid 2-byte lead 0xC2 followed by 'A', overlong 0xC0 0xAF, surrogate 0xED 0xA0 0x80 + 'B'
                { { text = "\194A\192\175\237\160\128B" } },
            },
        }
        local out = rtf.emit(doc)
        assert.equals("\\'c2A\\'c0\\'af\\'ed\\'a0\\'80B", out[5])
    end)

    it("strips semicolons from font names in fonttbl", function()
        local doc = {
            font = "Mono;Evil",
            fonts = { "Mono;Evil", "monospace" },
            fg = "#ffffff",
            bg = "#000000",
            lines = { { { text = "a" } } },
        }
        local out = rtf.emit(doc)
        assert.equals("{\\fonttbl{\\f0\\fmodern MonoEvil;}}", out[2])
    end)
end)
