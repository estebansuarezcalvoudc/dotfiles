-- Renderiza Markdown directamente en el buffer (headings, código, tablas, listas…)
-- Comandos: :RenderMarkdown [enable|disable|toggle|buf_toggle|preview]
return {
  "MeanderingProgrammer/render-markdown.nvim",
  dependencies = {
    "nvim-treesitter/nvim-treesitter",
    "nvim-tree/nvim-web-devicons",
  },
  ft = { "markdown" },
  opts = {},
}
