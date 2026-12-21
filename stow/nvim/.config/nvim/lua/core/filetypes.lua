-- Filetype detection for files Neovim does not recognise on its own.

-- A project's `.frostline` environment profile is YAML, but the bare dotfile
-- name makes Neovim fall back to `conf`. Mapping it to `yaml` picks up the
-- treesitter grammar and yamlls, both already configured.
vim.filetype.add {
  filename = {
    ['.frostline'] = 'yaml',
  },
}
