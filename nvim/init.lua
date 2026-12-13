require("config.lazy")

-- Sync clipboard with system
vim.opt.clipboard = "unnamedplus"

-- Mouse drags are handled by the terminal (native selection, like zsh)
vim.o.mouse = ""

-- Copy via OSC 52 (through the terminal) when on a remote machine.
-- Remote panes may lack SSH_* variables, so also honour PI_CLIPBOARD_OSC52=1.
local remote = os.getenv("SSH_CONNECTION") ~= nil or os.getenv("SSH_TTY") ~= nil
  or os.getenv("PI_CLIPBOARD_OSC52") == "1"
if remote then
  -- Copy goes through the terminal (OSC 52): herdr relays writes, so copies reach
  -- the laptop clipboard.
  -- Paste cannot query the terminal (herdr does not relay OSC 52 reads, which made
  -- "p" hang), so it reads the laptop clipboard over SSH instead, as a remote
  -- wl-paste. This runs on the laptop, reached from the desktop as CLIPBOARD_HOST.
  -- If that fails (laptop asleep, no network), it falls back to nvim's own register.
  local CLIPBOARD_HOST = "g14"
  local osc52 = require("vim.ui.clipboard.osc52")

  local function paste_from_register()
    return { vim.fn.getreg('"', 1, true), vim.fn.getregtype('"') }
  end

  local function paste_from_laptop()
    local res = vim.system({
      "ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=3", CLIPBOARD_HOST,
      "WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/run/user/1000 wl-paste -n -t text/plain",
    }, { text = true }):wait(5000)
    if res.code ~= 0 or res.stdout == nil then
      return paste_from_register()
    end
    -- A trailing newline in the clipboard means the copy was linewise.
    local text = res.stdout
    local linewise = text:sub(-1) == "\n"
    if linewise then text = text:sub(1, -2) end
    return { vim.split(text, "\n", { plain = true }), linewise and "V" or "v" }
  end

  vim.g.clipboard = {
    name = "OSC 52 copy, SSH paste",
    copy = { ["+"] = osc52.copy("+"), ["*"] = osc52.copy("*") },
    paste = { ["+"] = paste_from_laptop, ["*"] = paste_from_laptop },
    cache_enabled = 0,
  }
end

-- Mantener signcolumn siempre invisible (evita el desplazamiento)
vim.opt.signcolumn = "no"  -- Opciones: "yes", "no", "auto", "yes:1", "yes:2"

-- Global defaults: 4 spaces
vim.o.expandtab = true
vim.o.tabstop = 4
vim.o.shiftwidth = 4
vim.o.softtabstop = 4

-- Specific overrides
vim.api.nvim_create_autocmd("FileType", {
  pattern = { "lua", "javascript", "typescript", "javascriptreact", "typescriptreact" },
  callback = function()
    vim.bo.expandtab = true -- use spaces
    vim.bo.tabstop = 2    -- number of spaces per tab
    vim.bo.shiftwidth = 2 -- number of spaces for auto-indent
    vim.bo.softtabstop = 2
  end,
})

-- Show line numbers
vim.opt.number = true
vim.opt.relativenumber = true

-- Move current line up/down with Alt+Arrow
vim.keymap.set("n", "<A-j>", ":m .+1<CR>==", { silent = true })
vim.keymap.set("n", "<A-k>", ":m .-2<CR>==", { silent = true })

-- Move selected lines up/down in visual mode
vim.keymap.set("v", "<A-j>", ":m '>+1<CR>gv=gv", { silent = true })
vim.keymap.set("v", "<A-k>", ":m '<-2<CR>gv=gv", { silent = true })

-- Tab out (esto se maneja ahora en completions.lua para evitar conflictos con nvim-cmp)
-- El mapping de Tab en completions.lua tiene prioridad

-- NORMAL mode
vim.keymap.set("n", "<Tab>", ">>", { noremap = true, silent = true })
vim.keymap.set("n", "<S-Tab>", "<<", { noremap = true, silent = true })

-- VISUAL mode (keep selection after indent/de-indent)
vim.keymap.set("v", "<Tab>", ">gv", { noremap = true, silent = true })
vim.keymap.set("v", "<S-Tab>", "<gv", { noremap = true, silent = true })

-- INSERT mode
-- Shift-Tab de-indents
vim.keymap.set("i", "<S-Tab>", function()
  return "<C-d>"
end, { expr = true, noremap = true })

-- Toggle relative line numbers
vim.keymap.set("n", "<leader>n", function()
  vim.opt.relativenumber = not vim.opt.relativenumber:get()
end, { noremap = true, silent = true, desc = "Toggle relative line numbers" })

-- Comando :Keymaps para buscar atajos
vim.api.nvim_create_user_command('Keymaps', function()
  require('telescope.builtin').keymaps()
end, { desc = "Search keymaps with Telescope" })
