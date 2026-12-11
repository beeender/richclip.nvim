local M = {}

--- @param str string
--- @return string
local function html_escape(str)
  return (str
    :gsub('&', '&amp;')
    :gsub('<', '&lt;')
    :gsub('>', '&gt;')
    :gsub('"', '&quot;')
    :gsub(' ', '&#32;'))
end

--- @param hl richclip.HlAttrs
--- @return string
local function hl_to_css(hl)
  local attrs = {}
  if hl.fg then
    table.insert(attrs, 'color: ' .. hl.fg)
  end
  if hl.bg then
    table.insert(attrs, 'background-color: ' .. hl.bg)
  end
  if hl.bold then
    table.insert(attrs, 'font-weight: bold')
  end
  if hl.italic then
    table.insert(attrs, 'font-style: italic')
  end

  local decor_line = {}
  if hl.underline or hl.undercurl then
    table.insert(decor_line, 'underline')
  end
  if hl.strikethrough then
    table.insert(decor_line, 'line-through')
  end
  if #decor_line > 0 then
    table.insert(attrs, 'text-decoration-line: ' .. table.concat(decor_line, ' '))
  end
  if hl.undercurl then
    table.insert(attrs, 'text-decoration-style: wavy')
  end

  return table.concat(attrs, '; ')
end

local CSS_GENERIC_FONTS = {
  serif = true,
  ['sans-serif'] = true,
  monospace = true,
  cursive = true,
  fantasy = true,
  ['system-ui'] = true,
}

--- Escape a string for use inside a double-quoted HTML attribute.
--- @param str string
--- @return string
local function html_attr_escape(str)
  return (str:gsub('&', '&amp;'):gsub('"', '&quot;'):gsub('<', '&lt;'):gsub('>', '&gt;'))
end

--- Format a CSS font-family list with proper quoting and HTML attribute escaping.
--- @param fonts string[]
--- @return string
local function format_font_family(fonts)
  local formatted = {}
  for _, name in ipairs(fonts) do
    if CSS_GENERIC_FONTS[name:lower()] then
      table.insert(formatted, name)
    else
      local escaped = name:gsub('\\', '\\\\'):gsub("'", "\\'")
      table.insert(formatted, "'" .. escaped .. "'")
    end
  end
  return html_attr_escape(table.concat(formatted, ', '))
end

--- Emit clipboard-friendly HTML lines from a Document IR.
--- @param doc richclip.Doc
--- @return string[]
function M.emit(doc)
  local rendered_lines = {}
  for _, spans in ipairs(doc.lines) do
    local parts = {}
    for _, span in ipairs(spans) do
      local escaped = html_escape(span.text)
      if span.hl then
        local css = hl_to_css(span.hl)
        if css ~= '' then
          table.insert(parts, '<span style="' .. css .. '">' .. escaped .. '</span>')
        else
          table.insert(parts, escaped)
        end
      else
        table.insert(parts, escaped)
      end
    end
    table.insert(rendered_lines, table.concat(parts))
  end

  if doc.trailing_newline and #rendered_lines > 0 then
    table.insert(rendered_lines, '')
  end

  local pre_open = '<pre>'
  if doc.fonts and #doc.fonts > 0 then
    pre_open = string.format('<pre style="font-family:%s">', format_font_family(doc.fonts))
  end

  return {
    '<html>',
    '<head>',
    '<meta charset="UTF-8">',
    '</head>',
    '<body>',
    string.format('<div style="background-color:%s;color:%s">', doc.bg, doc.fg),
    pre_open .. table.concat(rendered_lines, '<br>') .. '</pre>',
    '</div>',
    '</body>',
    '</html>',
  }
end

return M
