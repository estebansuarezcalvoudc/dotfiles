-- Renderiza Markdown en el buffer (headings, código, tablas, callouts, listas…)
-- y ofrece preview en navegador (:FkPreview) con imágenes, LaTeX y diagramas.
-- Las imágenes dentro de Neovim requieren Kitty Graphics Protocol (kitty/ghostty).

-- Herdr (multiplexer) quita KITTY_WINDOW_ID del entorno de los paneles y pone
-- TERM_PROGRAM=herdr, pero reenvía la Kitty Graphics Protocol al kitty exterior.
-- Detectar las variables KITTY_* heredadas para que el plugin renderice imágenes.
local function patch_kitty_detection()
  local kitty = require("fk_markdown.latex.kitty")
  if kitty._fk_herdr_patched then
    return
  end
  kitty._fk_herdr_patched = true
  local original = kitty.is_supported
  function kitty.is_supported()
    if original() then
      return true
    end
    if (vim.env.KITTY_PID and vim.env.KITTY_PID ~= "")
      or (vim.env.KITTY_LISTEN_ON and vim.env.KITTY_LISTEN_ON ~= "")
      or (vim.env.KITTY_PUBLIC_KEY and vim.env.KITTY_PUBLIC_KEY ~= "") then
      return true
    end
    return false
  end
end

-- Factor de supermuestreo para renderizar LaTeX a mayor resolución.
local LATEX_SCALE = 4

-- LaTeX (CodeCogs) devuelve SVG con fill="currentColor", que rsvg-convert
-- resuelve a negro aunque se cambie el fill del <svg>. Sustituimos currentColor
-- por el color de texto del tema activo y regeneramos la conversión SVG->PNG.
local function patch_latex_backend()
  local backend = require("fk_markdown.latex.backend")
  if backend._fk_color_patched then
    return
  end
  backend._fk_color_patched = true

  local function urlencode(s)
    return (s:gsub("([^%w%-_%.~])", function(c)
      return string.format("%%%02X", string.byte(c))
    end))
  end

  local function glyph_color(config)
    local bg = config.image_background or "transparent"
    if type(bg) == "string" and bg:match("^#%x%x%x%x%x%x$") then
      local r = tonumber(bg:sub(2, 3), 16) or 0
      local g = tonumber(bg:sub(4, 5), 16) or 0
      local b = tonumber(bg:sub(6, 7), 16) or 0
      return ((r + g + b) / 3 > 140) and "#000000" or "#ffffff"
    end
    return vim.o.background == "light" and "#000000" or "#ffffff"
  end

  local function fix_svg_fill(svg, fill)
    svg = svg:gsub("currentColor", fill)
    if svg:find("<svg[^>]*fill=", 1, false) then
      svg = svg:gsub('(<svg[^>]*)fill="[^"]*"', '%1fill="' .. fill .. '"', 1)
    else
      svg = svg:gsub("<svg%s", '<svg fill="' .. fill .. '" ', 1)
    end
    return svg
  end

  function backend.render_network(equation, path, config, callback)
    if vim.fn.executable("rsvg-convert") ~= 1 then
      local url = "https://latex.codecogs.com/png.image?"
        .. urlencode("\\dpi{200}" .. equation)
      vim.system({ "curl", "-s", "-L", "--max-time", "15", "-o", path, url }, {}, function(out)
        vim.schedule(function()
          if out.code ~= 0 or vim.fn.getfsize(path) < 100 then
            pcall(vim.fn.delete, path)
            callback(nil, "network")
            return
          end
          callback(path)
        end)
      end)
      return
    end

    local color = glyph_color(config)
    local url = "https://latex.codecogs.com/svg.image?" .. urlencode(equation)
    local svg_path = path:gsub("%.png$", ".svg")

    vim.system({ "curl", "-s", "-L", "--max-time", "15", "-o", svg_path, url }, {}, function(out)
      vim.schedule(function()
        if out.code ~= 0 or vim.fn.getfsize(svg_path) < 80 then
          pcall(vim.fn.delete, svg_path)
          callback(nil, "network")
          return
        end
        local f = io.open(svg_path, "r")
        local svg = f and f:read("*a") or ""
        if f then
          f:close()
        end
        if not svg:find("<svg", 1, true) or svg:lower():find("invalid") then
          pcall(vim.fn.delete, svg_path)
          callback(nil, "invalid")
          return
        end
        svg = fix_svg_fill(svg, color)
        f = io.open(svg_path, "w")
        if not f then
          callback(nil, "io")
          return
        end
        f:write(svg)
        f:close()

        local zoom = LATEX_SCALE * (config.dynamic_scale or 1.0)
        vim.system({
          "rsvg-convert",
          "-b", "none",
          "-z", tostring(zoom),
          "-o", path,
          svg_path,
        }, {}, function(rsvg_out)
          vim.schedule(function()
            pcall(vim.fn.delete, svg_path)
            if rsvg_out.code == 0 and vim.fn.getfsize(path) > 100 then
              callback(path)
            else
              pcall(vim.fn.delete, path)
              callback(nil, "invalid")
            end
          end)
        end)
      end)
    end)
  end
end

-- Reemplaza el handler de LaTeX para: (1) mantener las fórmulas inline en su
-- línea (un solo renglón, sin ocultar el resto de la línea) y (2) calcular el
-- tamaño en celdas a partir de las dimensiones lógicas, ya que el PNG se genera
-- con supermuestreo (LATEX_SCALE) para que se vea nítido.
local function install_latex_image_handler()
  local handlers = require("fk_markdown.core.handlers")
  local original = handlers.builtin.latex
  if handlers.builtin._fk_latex_custom then
    return
  end
  handlers.builtin._fk_latex_custom = true

  local Context = require("fk_markdown.request.context")
  local Marks = require("fk_markdown.lib.marks")
  local Node = require("fk_markdown.lib.node")
  local str = require("fk_markdown.lib.str")
  local latex_state = require("fk_markdown.latex.state")
  local kitty = require("fk_markdown.latex.kitty")
  local backend = require("fk_markdown.latex.backend")

  local function equation_input(node)
    local text = vim.trim(node.text)
    text = text:gsub("^%$+", ""):gsub("%$+$", "")
    return vim.trim(backend.sanitize_tex(text))
  end

  local function is_inline(node)
    return node.start_row == node.end_row and str.chars(node.text, "$") <= 1
  end

  local function invalid_banner(cols)
    local hl = "FkLatexInvalid"
    vim.api.nvim_set_hl(0, hl, {
      fg = "#1e1e2e",
      bg = "#f38ba8",
      bold = true,
      default = true,
    })
    local label = "  \u{26a0}  Invalid Equation  "
    local width = math.max(cols, 48, vim.fn.strdisplaywidth(label) + 4)
    width = math.min(width, math.max(48, vim.o.columns - 4))
    local pad = math.max(0, width - vim.fn.strdisplaywidth(label))
    local left = math.floor(pad / 2)
    return string.rep(" ", left) .. label .. string.rep(" ", pad - left), hl
  end

  local function last_row(node)
    if node.end_col == 0 and node.end_row > node.start_row then
      return node.end_row - 1
    end
    return node.end_row
  end

  local function request_render(equation, config, node_id, min_cols, inline, callback)
    local existing = latex_state.active_images[node_id]
    if existing and existing.equation == equation then
      latex_state.errors[node_id] = nil
      vim.schedule(function()
        callback(existing)
      end)
      return
    end
    local existing_err = latex_state.errors[node_id]
    if existing_err and existing_err.equation == equation then
      vim.schedule(function()
        callback(nil)
      end)
      return
    end
    if latex_state.pending[node_id] then
      return
    end
    if latex_state.timers[node_id] then
      pcall(function()
        latex_state.timers[node_id]:stop()
        latex_state.timers[node_id]:close()
      end)
      latex_state.timers[node_id] = nil
    end

    local uv = vim.uv or vim.loop
    local timer = uv.new_timer()
    latex_state.timers[node_id] = timer
    latex_state.pending[node_id] = true
    min_cols = math.max(1, min_cols or 1)

    timer:start(config.update_interval or 400, 0, vim.schedule_wrap(function()
      latex_state.timers[node_id] = nil
      backend.render(equation, config, function(path, reason)
        latex_state.pending[node_id] = false
        if not path then
          if latex_state.active_images[node_id] then
            kitty.delete_image(latex_state.active_images[node_id].id)
            latex_state.active_images[node_id] = nil
          end
          latex_state.errors[node_id] = { equation = equation, reason = reason or "invalid" }
          callback(nil)
          return
        end
        latex_state.errors[node_id] = nil

        local w, h = kitty.get_png_dimensions(path)
        -- El PNG se generó con supermuestreo; usar dimensiones lógicas para
        -- calcular las celdas que ocupará (nitidez sin agrandar la fórmula).
        w = w / LATEX_SCALE
        h = h / LATEX_SCALE
        if w == 0 or h == 0 then
          latex_state.errors[node_id] = { equation = equation, reason = "invalid" }
          callback(nil)
          return
        end
        if not kitty.is_supported() then
          callback(nil)
          return
        end

        local cell_w, cell_h = kitty.get_cell_size()
        local img_cols, img_rows
        if inline then
          -- Las fórmulas inline siempre ocupan una sola línea: si son más
          -- altas que una celda (integrales, fracciones) se escalan para
          -- caber en una fila, manteniendo la proporción.
          img_rows = 1
          local factor = math.min(1, cell_h / h)
          img_cols = math.max(1, math.ceil((w * factor) / cell_w))
        else
          img_cols = math.max(1, math.ceil(w / cell_w))
          img_rows = math.max(1, math.ceil(h / cell_h))
        end
        img_cols = math.min(img_cols, math.max(1, vim.o.columns - 4))
        img_rows = math.min(img_rows, math.max(1, vim.o.lines - 4))

        if latex_state.active_images[node_id] then
          kitty.delete_image(latex_state.active_images[node_id].id)
          latex_state.active_images[node_id] = nil
        end
        local id = kitty.transmit_image(path, img_rows, img_cols)
        if not id then
          callback(nil)
          return
        end
        latex_state.active_images[node_id] = {
          id = id,
          width = w,
          height = h,
          path = path,
          equation = equation,
          cols = img_cols,
          rows = img_rows,
        }
        callback(latex_state.active_images[node_id])
      end)
    end))
  end

  local custom = {}

  function custom.parse(ctx)
    local context = Context.get(ctx.buf)
    local config = context.config.latex
    if not config.enabled then
      return {}
    end

    local use_image = config.render_method == "image"
      and kitty.is_supported()
      and backend.resolve(config) ~= nil
    if not use_image then
      return original.parse(ctx)
    end

    local node = Node.new(ctx.buf, ctx.root)
    local count = str.chars(node.text, "$")
    local include = (count <= 1 and config.inline) or (count >= 2 and config.block)
    if include then
      context.latex:add(node)
    end
    if not ctx.last then
      return {}
    end

    local marks = Marks.new(context, true)
    local nodes = context.latex:get()
    local mode = vim.fn.mode()
    local in_insert = mode == "i" and config.hide_on_insert
    if in_insert then
      return marks:get()
    end

    local function refresh()
      if vim.api.nvim_buf_is_valid(context.buf) then
        pcall(
          require("fk_markdown.core.ui").update,
          context.buf,
          context.win,
          "UserCommand",
          true
        )
      end
    end

    local function hide_source_tail(n)
      for r = n.start_row + 1, last_row(n) do
        marks:add(config, "latex", r, 0, { conceal_lines = "" })
      end
    end

    for _, n in ipairs(nodes) do
      local node_id = tostring(n.start_row) .. "_" .. tostring(n.start_col)
      local input = equation_input(n)
      local source_cols = math.max(1, vim.fn.strdisplaywidth(n.text))
      local inline = is_inline(n)
      local err = latex_state.errors[node_id]
      local active = latex_state.active_images[node_id]
      local line = vim.api.nvim_buf_get_lines(context.buf, n.start_row, n.start_row + 1, false)[1] or ""
      local inline_end = math.max(n.end_col, n.start_col + 1)

      if err and err.equation == input then
        local text, hl = invalid_banner(source_cols)
        marks:add(config, "latex", n.start_row, n.start_col, {
          virt_text = { { text, hl } },
          virt_text_pos = inline and "inline" or "overlay",
          virt_text_hide = true,
          conceal = "",
          end_row = n.start_row,
          end_col = inline and inline_end or math.max(#line, n.start_col + 1),
        })
        if not inline then
          hide_source_tail(n)
        end
      elseif not active or active.equation ~= input then
        request_render(input, config, node_id, source_cols, inline, refresh)
      else
        local hl = kitty.get_highlight(active.id)
        -- Las filas extra deben alinearse con la columna visual donde inicia
        -- la fórmula; de otro modo la imagen queda "cortada" entre filas.
        local prefix_width = vim.fn.strdisplaywidth(line:sub(1, n.start_col))
        local extra = {}
        for r = 2, active.rows do
          extra[#extra + 1] = {
            { string.rep(" ", prefix_width) .. kitty.build_placeholder_row(r, active.cols), hl },
          }
        end
        if inline then
          -- En línea: placeholder inline (no oculta el resto de la línea) y
          -- solo se oculta el rango de la fórmula original.
          marks:add(config, "latex", n.start_row, n.start_col, {
            virt_text = { { kitty.build_placeholder_row(1, active.cols), hl } },
            virt_text_pos = "inline",
            virt_text_hide = true,
            conceal = "",
            end_row = n.start_row,
            end_col = inline_end,
          })
        else
          marks:add(config, "latex", n.start_row, n.start_col, {
            virt_text = { { kitty.build_placeholder_row(1, active.cols), hl } },
            virt_text_pos = "overlay",
            virt_text_hide = true,
            conceal = "",
            end_row = n.start_row,
            end_col = math.max(#line, n.start_col + 1),
          })
          hide_source_tail(n)
        end
        if #extra > 0 then
          marks:add(config, "virtual_lines", n.start_row, 0, {
            virt_lines = extra,
            virt_lines_above = false,
          })
        end
      end
    end

    return marks:get()
  end

  handlers.builtin.latex = custom
end

-- Permite activar/desactivar las imágenes (Markdown, LaTeX y PlantUML) sin
-- salir del renderizado de texto.
local function install_image_toggle()
  local st = require("fk_markdown.state")
  local kitty = require("fk_markdown.latex.kitty")

  local function set_flags(cfg, enabled)
    if cfg.image then
      cfg.image.enabled = enabled
    end
    if cfg.latex then
      cfg.latex.enabled = enabled
    end
    if cfg.plant_uml then
      cfg.plant_uml.enabled = enabled
    end
  end

  local function clear_states()
    pcall(function()
      require("fk_markdown.latex.state").clear_all()
    end)
    pcall(function()
      require("fk_markdown.plantuml.state").clear_all()
    end)
    local is = require("fk_markdown.image.state")
    for _, timer in pairs(is.timers or {}) do
      pcall(function()
        timer:stop()
        timer:close()
      end)
    end
    for _, img in pairs(is.active or {}) do
      pcall(kitty.delete_image, img.id)
    end
    is.timers = {}
    is.pending = {}
    is.errors = {}
    is.active = {}
  end

  local function refresh()
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
        for _, win in ipairs(vim.fn.win_findbuf(buf)) do
          pcall(require("fk_markdown.core.ui").update, buf, win, "UserCommand", true)
        end
      end
    end
  end

  local function toggle(enable)
    if not st.config then
      return
    end
    if enable == nil then
      enable = not st.config.image.enabled
    end
    set_flags(st.config, enable)
    for _, bcfg in pairs(st.cache or {}) do
      set_flags(bcfg, enable)
    end
    clear_states()
    refresh()
    vim.notify("fk_markdown: images " .. (enable and "enabled" or "disabled"), vim.log.levels.INFO)
  end

  vim.api.nvim_create_user_command("FkImagesToggle", function(opts)
    local arg = opts.args ~= "" and opts.args or nil
    if arg == "on" then
      toggle(true)
    elseif arg == "off" then
      toggle(false)
    else
      toggle()
    end
  end, {
    nargs = "?",
    complete = function()
      return { "on", "off" }
    end,
    desc = "Toggle Markdown images, LaTeX and PlantUML rendering",
  })

  vim.keymap.set("n", "<leader>mi", function()
    toggle()
  end, { desc = "Toggle Markdown images/LaTeX/diagrams" })
end

-- Ajusta los colores de diagramas al tema claro/oscuro activo y refresca los
-- buffers abiertos cuando cambia el tema.
local function apply_theme_mode()
  local ok_state, state = pcall(require, "fk_markdown.state")
  if not ok_state or not state.config then
    return
  end
  local light = vim.o.background == "light"
  local cfg = state.config

  if cfg.plant_uml then
    -- cyborg usa líneas/texto claros sobre fondo transparente (legible en
    -- temas oscuros); default usa texto oscuro (legible en temas claros).
    cfg.plant_uml.theme = light and "default" or "cyborg"
    cfg.plant_uml.styling = cfg.plant_uml.styling or {}
    cfg.plant_uml.styling.background = "transparent"
    -- Los buffer configs ya creados son copias profundas; actualizarlos también.
    for _, bcfg in pairs(state.cache or {}) do
      if bcfg.plant_uml then
        bcfg.plant_uml.theme = cfg.plant_uml.theme
        bcfg.plant_uml.styling = bcfg.plant_uml.styling or {}
        bcfg.plant_uml.styling.background = "transparent"
      end
    end
  end

  if cfg.preview then
    cfg.preview.theme = light and "light" or "dark"
    cfg.preview.plant_uml = cfg.preview.plant_uml or {}
    cfg.preview.plant_uml.theme = light and "default" or "cyborg"
  end

  pcall(function()
    require("fk_markdown.plantuml.state").clear_all()
  end)
  pcall(function()
    require("fk_markdown.latex.state").clear_all()
  end)

  for _, buf in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "markdown" then
      for _, win in ipairs(vim.fn.win_findbuf(buf)) do
        pcall(require("fk_markdown.core.ui").update, buf, win, "ColorScheme", true)
      end
    end
  end
end

return {
  "the-mayankjha/fk_markdown.nvim",
  dependencies = {
    "nvim-treesitter/nvim-treesitter",
    "nvim-tree/nvim-web-devicons",
  },
  ft = { "markdown" },
  opts = {
    heading = {
      enabled = true,
      icon = true,
      background = { enabled = false },
    },
    code = {
      enabled = true,
      style = "wide",
      background = { enabled = false },
      padding = { top = 1, bottom = 1, left = 1, right = 1 },
      border = { enabled = true, type = "dynamic" },
      title = { enabled = true, type = "dynamic" },
      icon = { enabled = true },
    },
    quote = {
      enabled = true,
      style = "boxy",
      border = true,
      bg = "NONE",
    },
    pipe_table = {
      enabled = true,
      preset = "round",
      style = "full",
    },
    image = {
      enabled = true,
    },
    latex = {
      enabled = true,
      render_method = "image",
      backend = "auto",
    },
    -- El plugin no incluye plant_uml en su config por defecto; hay que pasarlo
    -- explícitamente para que los diagramas PlantUML se rendericen en el editor.
    plant_uml = {
      enabled = true,
      render_modes = true,
      server = "https://www.plantuml.com/plantuml",
      format = "png",
      render_method = "image",
      theme = "cyborg",
      hide_on_insert = true,
      styling = {
        background = "transparent",
        border = true,
        dpi = 150,
        scale = 1.0,
      },
      cache_dir = vim.fn.stdpath("cache") .. "/fk_markdown/plantuml",
    },
    preview = {
      enabled = true,
      auto_scroll = true,
    },
  },
  config = function(_, opts)
    require("fk_markdown").setup(opts)
    patch_kitty_detection()
    patch_latex_backend()
    install_latex_image_handler()
    install_image_toggle()
    apply_theme_mode()

    local group = vim.api.nvim_create_augroup("FkMarkdownThemeColors", { clear = true })
    vim.api.nvim_create_autocmd("ColorScheme", {
      group = group,
      callback = function()
        vim.schedule(apply_theme_mode)
      end,
    })
  end,
}
