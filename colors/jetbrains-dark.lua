-- JetBrains "New UI" dark. tokyonight paints it, because it already covers every
-- plugin here; this only swaps the palette and the syntax colours that JetBrains
-- assigns differently.
local palette = vim.tbl_deep_extend("force", vim.deepcopy(require("tokyonight.colors.storm")), {
  bg = "#1e1f22",
  bg_dark = "#2b2d30", -- tool windows, popups and bars are lighter than the editor
  bg_dark1 = "#191a1c",
  bg_highlight = "#26282e",
  blue = "#56a8f5",
  blue0 = "#2e436e",
  blue1 = "#3574f0",
  blue2 = "#56a8f5",
  blue5 = "#bcbec4",
  blue6 = "#42c3d4",
  blue7 = "#375fad",
  comment = "#7a7e85",
  cyan = "#2aacb8",
  dark3 = "#6f737a",
  dark5 = "#868a91",
  fg = "#bcbec4",
  fg_dark = "#a8adbd",
  fg_gutter = "#4b5059",
  green = "#6aab73",
  green1 = "#c77dbb",
  green2 = "#549159",
  magenta = "#cf8e6d",
  magenta2 = "#de6a66",
  orange = "#cf8e6d",
  purple = "#c77dbb",
  red = "#f75464",
  red1 = "#db5c5c",
  teal = "#24a394",
  terminal_black = "#393b40",
  yellow = "#f2c55c",
  git = { add = "#549159", change = "#375fad", delete = "#868a91" },
})

require("tokyonight.colors").styles.jetbrains = palette
require("tokyonight").load({
  style = "jetbrains",
  styles = { comments = { italic = false }, keywords = { italic = false } },
  on_highlights = function(hl, c)
    local keyword = { fg = c.orange }
    for _, group in ipairs({ "Keyword", "Statement", "Conditional", "Repeat", "Include", "Boolean", "StorageClass" }) do
      hl[group] = keyword
    end
    hl["@keyword"] = keyword
    hl["@keyword.function"] = keyword
    hl["@keyword.operator"] = keyword
    hl["@constant.builtin"] = keyword
    hl["@variable.builtin"] = keyword
    hl["@variable.parameter"] = { fg = c.fg }
    hl["@constructor"] = { fg = c.fg }
    hl["@module"] = { fg = c.fg }
    hl["@function.builtin"] = { fg = "#8888c6" }
    hl["@attribute"] = { fg = "#b3ae60" }
    hl["@string.documentation"] = { fg = "#5f826b", italic = true }
    hl["@type.builtin"] = { fg = "#8888c6" }
    hl["@tag"] = { fg = "#d5b778" }
    hl["@tag.tsx"] = { fg = "#d5b778" }
    hl["@tag.javascript"] = { fg = "#d5b778" }
    hl["@tag.attribute"] = { fg = c.fg }
    hl.Type = { fg = c.fg }
    hl.Number = { fg = c.cyan }
    hl.Float = { fg = c.cyan }
    hl.Constant = { fg = c.purple }
    hl.CursorLineNr = { fg = c.fg_dark }
    hl.Visual = { bg = "#214283" }
    hl.WinSeparator = { fg = "#393b40" }
  end,
})
vim.g.colors_name = "jetbrains-dark"
