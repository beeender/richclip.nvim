local M = {}

local DEFAULT_FONT = 'Courier New'
local DEFAULT_FONT_SIZE = 24 -- 12pt in RTF half-points

--- Parse "#rrggbb" hex color into r, g, b integers (0-255).
--- @param hex string
--- @return integer, integer, integer
local function hex_to_rgb(hex)
  local r, g, b = hex:match('^#?(%x%x)(%x%x)(%x%x)$')
  if not r then
    return 0, 0, 0
  end
  return tonumber(r, 16), tonumber(g, 16), tonumber(b, 16)
end

--- Encode a Unicode codepoint as RTF \uN? (using UTF-16 surrogate pairs for > 0xFFFF).
--- @param cp integer
--- @return string
local function encode_unicode(cp)
  if cp <= 0xFFFF then
    local signed = cp > 32767 and (cp - 65536) or cp
    return string.format('\\u%d?', signed)
  end
  local u = cp - 0x10000
  local hi = 0xD800 + math.floor(u / 1024)
  local lo = 0xDC00 + (u % 1024)
  return string.format('\\u%d?\\u%d?', hi - 65536, lo - 65536)
end

--- @param b? integer
--- @return boolean
local function is_utf8_cont(b)
  return b ~= nil and b >= 0x80 and b <= 0xBF
end

--- Escape a UTF-8 string for RTF.
--- @param str string
--- @return string
local function rtf_escape(str)
  local out = {}
  local i = 1
  local n = #str
  while i <= n do
    local b1 = str:byte(i)
    if b1 < 0x80 then
      if b1 == 92 then -- '\'
        table.insert(out, '\\\\')
      elseif b1 == 123 then -- '{'
        table.insert(out, '\\{')
      elseif b1 == 125 then -- '}'
        table.insert(out, '\\}')
      elseif b1 >= 0x20 and b1 <= 0x7E then
        table.insert(out, string.char(b1))
      else
        table.insert(out, string.format("\\'%02x", b1))
      end
      i = i + 1
    elseif b1 >= 0xC2 and b1 <= 0xDF and i + 1 <= n then
      local b2 = str:byte(i + 1)
      if is_utf8_cont(b2) then
        local cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
        table.insert(out, encode_unicode(cp))
        i = i + 2
      else
        table.insert(out, string.format("\\'%02x", b1))
        i = i + 1
      end
    elseif b1 >= 0xE0 and b1 <= 0xEF and i + 2 <= n then
      local b2, b3 = str:byte(i + 1, i + 2)
      local cp = is_utf8_cont(b2) and is_utf8_cont(b3)
        and ((b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80))
        or nil
      if cp and cp >= 0x800 and (cp < 0xD800 or cp > 0xDFFF) then
        table.insert(out, encode_unicode(cp))
        i = i + 3
      else
        table.insert(out, string.format("\\'%02x", b1))
        i = i + 1
      end
    elseif b1 >= 0xF0 and b1 <= 0xF4 and i + 3 <= n then
      local b2, b3, b4 = str:byte(i + 1, i + 3)
      local cp = is_utf8_cont(b2) and is_utf8_cont(b3) and is_utf8_cont(b4)
        and ((b1 - 0xF0) * 262144 + (b2 - 0x80) * 4096 + (b3 - 0x80) * 64 + (b4 - 0x80))
        or nil
      if cp and cp >= 0x10000 and cp <= 0x10FFFF then
        table.insert(out, encode_unicode(cp))
        i = i + 4
      else
        table.insert(out, string.format("\\'%02x", b1))
        i = i + 1
      end
    else
      -- Invalid/incomplete UTF-8 byte fallback
      table.insert(out, string.format("\\'%02x", b1))
      i = i + 1
    end
  end
  return table.concat(out)
end

--- Build a deduplicated RTF color table and hex -> 1-based index map.
--- @param doc richclip.Doc
--- @return string, table<string, integer>
local function build_colortbl(doc)
  local index_map = {}
  local entries = {}

  local function register(hex)
    if not hex then
      return nil
    end
    local key = hex:lower()
    if not index_map[key] then
      local r, g, b = hex_to_rgb(key)
      table.insert(entries, string.format('\\red%d\\green%d\\blue%d;', r, g, b))
      index_map[key] = #entries
    end
    return index_map[key]
  end

  register(doc.bg)
  register(doc.fg)
  for _, spans in ipairs(doc.lines) do
    for _, span in ipairs(spans) do
      if span.hl then
        register(span.hl.fg)
        register(span.hl.bg)
      end
    end
  end

  return '{\\colortbl;' .. table.concat(entries) .. '}', index_map
end

--- @param hl richclip.HlAttrs
--- @param color_index table<string, integer>
--- @return string
local function hl_to_rtf_ctrl(hl, color_index)
  local ctrl = {}
  if hl.fg then
    local idx = color_index[hl.fg:lower()]
    if idx then
      table.insert(ctrl, '\\cf' .. idx)
    end
  end
  if hl.bg then
    local idx = color_index[hl.bg:lower()]
    if idx then
      table.insert(ctrl, '\\cb' .. idx .. '\\chcbpat' .. idx)
    end
  end
  if hl.bold then
    table.insert(ctrl, '\\b')
  end
  if hl.italic then
    table.insert(ctrl, '\\i')
  end
  if hl.undercurl then
    table.insert(ctrl, '\\ulwave')
  elseif hl.underline then
    table.insert(ctrl, '\\ul')
  end
  if hl.strikethrough then
    table.insert(ctrl, '\\strike')
  end
  return table.concat(ctrl)
end

--- Emit RTF lines from a Document IR.
--- @param doc richclip.Doc
--- @param opts? { font_size?: integer }
--- @return string[]
function M.emit(doc, opts)
  opts = opts or {}
  local font_size = opts.font_size or DEFAULT_FONT_SIZE
  local font_name = (doc.font and doc.font ~= '' and doc.font ~= 'monospace')
      and doc.font
      or DEFAULT_FONT
  font_name = font_name:gsub('[;\r\n]', '')
  if font_name == '' then
    font_name = DEFAULT_FONT
  end

  local colortbl, color_index = build_colortbl(doc)
  local bg_idx = color_index[doc.bg:lower()]
  local fg_idx = color_index[doc.fg:lower()]

  local out = {
    '{\\rtf1\\ansi\\ansicpg1252\\deff0\\uc1',
    string.format('{\\fonttbl{\\f0\\fmodern %s;}}', rtf_escape(font_name)),
    colortbl,
    string.format('\\pard\\plain\\f0\\fs%d\\cf%d\\cb%d\\chcbpat%d', font_size, fg_idx, bg_idx, bg_idx),
  }

  local line_count = #doc.lines
  for row, spans in ipairs(doc.lines) do
    local parts = {}
    for _, span in ipairs(spans) do
      local escaped = rtf_escape(span.text)
      if span.hl then
        local ctrl = hl_to_rtf_ctrl(span.hl, color_index)
        if ctrl ~= '' then
          table.insert(parts, '{' .. ctrl .. ' ' .. escaped .. '}')
        else
          table.insert(parts, escaped)
        end
      else
        table.insert(parts, escaped)
      end
    end
    local line_str = table.concat(parts)
    if row < line_count or doc.trailing_newline then
      line_str = line_str .. '\\line'
    end
    table.insert(out, line_str)
  end

  table.insert(out, '}')
  return out
end

return M
