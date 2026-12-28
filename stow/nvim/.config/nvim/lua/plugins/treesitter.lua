-- Highlight, edit, and navigate code.
--
-- This is the `main` branch of nvim-treesitter, a full rewrite of the frozen
-- `master` branch. The plugin now only installs parsers and ships queries;
-- highlighting, folding and indentation are Neovim features that have to be
-- switched on per buffer. See `:help nvim-treesitter`.
--
-- Requires the `tree-sitter` CLI (>= 0.26.1) on PATH to build parsers.

local ensure_installed = {
  'lua',
  'python',
  'javascript',
  'typescript',
  'vimdoc',
  'vim',
  'regex',
  'terraform',
  'sql',
  'dockerfile',
  'toml',
  'json',
  'java',
  'groovy',
  'go',
  'gitignore',
  'graphql',
  'yaml',
  'make',
  'cmake',
  'markdown',
  'markdown_inline',
  'bash',
  'tsx',
  'css',
  'html',
  'ruby',
  'embedded_template',
  'rust',
  'ocaml',
  'ocaml_interface',
  -- Previously picked up implicitly by `auto_install`, which the main branch
  -- does not have. Listed explicitly so they survive a parser rebuild.
  'asm',
  'diff',
  'gitcommit',
  'git_config',
  'git_rebase',
  'gomod',
  'gosum',
  'http',
  'ini',
  'kotlin',
  'nix',
  'properties',
  'proto',
  'robots_txt',
  'ssh_config',
  'udev',
  'xml',
}

-- Ruby's indent rules depend on vim's regex highlighting, so it keeps the
-- legacy syntax engine alongside treesitter and opts out of treesitter indent.
local legacy_syntax = { ruby = true }
local no_treesitter_indent = { ruby = true }

return {
  'nvim-treesitter/nvim-treesitter',
  branch = 'main',
  -- The main branch does not support lazy-loading.
  lazy = false,
  -- Parsers are pinned to plugin revisions, so they must be rebuilt on update.
  build = ':TSUpdate',
  config = function()
    require('nvim-treesitter').install(ensure_installed)

    vim.api.nvim_create_autocmd('FileType', {
      desc = 'Enable treesitter highlighting and indentation where a parser exists',
      group = vim.api.nvim_create_augroup('user_treesitter', { clear = true }),
      callback = function(ev)
        local lang = vim.treesitter.language.get_lang(ev.match)
        -- `language.add` returns false when no parser is installed for `lang`,
        -- which is how filetypes without a parser fall back to vim syntax.
        if not lang or not vim.treesitter.language.add(lang) then
          return
        end

        vim.treesitter.start(ev.buf, lang)

        if legacy_syntax[ev.match] then
          vim.bo[ev.buf].syntax = 'on'
        end

        if not no_treesitter_indent[ev.match] then
          vim.bo[ev.buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
        end
      end,
    })
  end,
}
