# Richclip

Clipboard provider for Neovim with rich features.

The plugin can be used as the normal provider like [xclip](https://github.com/astrand/xclip),
[xsel](https://github.com/astrand/xclip) or [wl-clipboard](https://github.com/bugaevc/wl-clipboard)
with extra features:

- Copy highlighted source code with Neovim color scheme to the clipboard.
- Copy text from Neovim buffer with specific mime-type into the clipboard.
- Paste content with all kinds of mime-types, not only `text/plain`, from
  clipboard to Neovim.
  
 ![screenshot](images/demo_0.png)
 
## Installing

The plugin requires **Neovim >= 0.11** and the
[richclip](https://github.com/beeender/richclip) command line utility.
Run `:RichClip install` in Neovim to download the binary (Linux, macOS, and
Windows), or install it separately.
See [richclip#install](https://github.com/beeender/richclip?tab=readme-ov-file#installing).

### lazy.nvim

```lua
{
    'beeender/richclip.nvim',
    build = ":RichClip install",
    config = function() require("richclip").setup() end
}
```

## Options:

```lua
require("richclip").setup({
    --- Specify the richclip executable path.
    --- The plugin searches for the executable in:
    --- 'richclip_path' if set, '$PATH', 'stdpath("data")/richclip'.
    --- Run ':RichClip install' to download the binary into 'stdpath("data")/richclip'.
    richclip_path = nil,
    --- Set g:clipboard to let richclip take over the clipboard.
    set_g_clipboard = true,
    --- Copy highlighted selection as text/html.
    enable_html = true,
    --- Copy highlighted selection as RTF (application/rtf on macOS, text/rtf elsewhere).
    enable_rtf = true,
    --- To print debug logs
    enable_debug = false
})
```

## Usage

### Copy the highlighted code

By default, `richclip.nvim` will set itself as the Neovim clipboard provider,
`"+y` (or other hotkeys set by users) will copy the current selection to the
clipboard in plain text, HTML (`text/html`), and RTF (`application/rtf` on
macOS / `text/rtf` on Linux). Paste clients (web apps, Keynote, Word, etc.)
automatically choose their preferred format. To use `richclip.nvim` as a
plain-text-only clipboard provider, set both `enable_html = false` and
`enable_rtf = false`.

### Copy the content with specific mime-type

`RichClip copy <mime-type>` can copy the give range of text, of the whole
current buffer into the clipboard with the give mime-type. So the paste client
can treat it differently than `text/plain`. For example:

```
:'<,'>RichClip copy text/html
```

### Paste different types content from clipboard

`RichClip paste <mime-type>` can paste the specific type of content from
clipboard into the current buffer location. For example, the copy operation on a
browser page could lead to two contents in the clipboard, one is in plain text,
the other with the HTML code. `RichClip paste`'s completion list can indicate
what types are existing in the clipboard, and paste it into the current buffer.

```
:RichClip paste text/html
```
