return {
  'smart-splits-nvim/smart-splits.nvim',
  version = '^3.0.0',
  -- Must not be lazy loaded: tmux only learns that a pane is running Neovim
  -- when the backend loads. Until then tmux swallows <C-hjkl>.
  lazy = false,
  dependencies = {
    { 'smart-splits-nvim/backend-tmux', main = 'smart-splits-backend-tmux' },
  },
  opts = {
    -- Ignored buffer types (applies to both resize and move)
    ignored_buftypes = {
      'nofile',
      'quickfix',
      'prompt',
    },
    -- Ignored filetypes (applies to both resize and move)
    ignored_filetypes = { 'NvimTree' },

    resize = {
      -- the default number of lines/columns to resize by at a time
      amount = 3,
      -- ignore these autocmd events (via :h eventignore) while processing
      -- smart-splits.nvim computations, which involve visiting different
      -- buffers and windows. These events will be ignored during processing,
      -- and un-ignored on completion. This only applies to resize events,
      -- not cursor movement events.
      ignored_events = {
        'BufEnter',
        'WinEnter',
      },
    },

    move = {
      -- Desired behavior when your cursor is at an edge and you
      -- are moving towards that same edge:
      -- 'wrap' => Wrap to opposite side
      -- 'split' => Create a new split in the desired direction
      -- 'stop' => Do nothing
      -- function => You handle the behavior yourself, called with a context
      --             object exposing `backend`, `direction`, `split()`, `wrap()`
      -- NOTE: keep this in step with @smart-splits_at_edge in .tmux.conf,
      -- otherwise the same key behaves differently depending on whether
      -- Neovim or tmux handles it.
      at_edge = 'wrap',
      -- when moving cursor between splits left or right,
      -- place the cursor on the same row of the *screen*
      -- regardless of line numbers. False by default.
      -- Can be overridden via function parameter, see Usage.
      same_row = false,
      -- NOTE: the old `float_win_behavior = 'mux'` has no equivalent in v3.0.0;
      -- floating windows always focus the previous window. A `move.float`
      -- option is back on unreleased master if that behavior is wanted again.
    },

    swap = {
      -- whether the cursor should follow the buffer when swapping
      -- buffers by default; it can also be controlled by passing
      -- `{ move_cursor = true }` or `{ move_cursor = false }`
      -- when calling the Lua function.
      move_cursor = false,
    },

    -- Multiplexer support lives in separate backend plugins as of v3.
    -- Accepts a list in priority order if this config travels between machines.
    mux = { backend = 'smart-splits-backend-tmux' },

    -- default logging level, one of: 'trace'|'debug'|'info'|'warn'|'error'|'fatal'
    log = { level = 'info' },
  },
  config = function(_, opts)
    local smart_splits = require 'smart-splits'
    smart_splits.setup(opts)

    -- recommended mappings
    -- resizing splits
    -- these keymaps will also accept a range,
    -- for example `10<A-h>` will `resize_left` by `(10 * resize.amount)`
    vim.keymap.set('n', '<A-h>', smart_splits.resize_left)
    vim.keymap.set('n', '<A-j>', smart_splits.resize_down)
    vim.keymap.set('n', '<A-k>', smart_splits.resize_up)
    vim.keymap.set('n', '<A-l>', smart_splits.resize_right)
    -- moving between splits
    vim.keymap.set('n', '<C-h>', smart_splits.move_cursor_left)
    vim.keymap.set('n', '<C-j>', smart_splits.move_cursor_down)
    vim.keymap.set('n', '<C-k>', smart_splits.move_cursor_up)
    vim.keymap.set('n', '<C-l>', smart_splits.move_cursor_right)
    -- swapping buffers between windows
    vim.keymap.set('n', '<leader><leader>h', smart_splits.swap_buf_left)
    vim.keymap.set('n', '<leader><leader>j', smart_splits.swap_buf_down)
    vim.keymap.set('n', '<leader><leader>k', smart_splits.swap_buf_up)
    vim.keymap.set('n', '<leader><leader>l', smart_splits.swap_buf_right)

    -- terminal mode
    vim.keymap.set('t', '<C-h>', function()
      smart_splits.move_cursor_left()
    end)
    vim.keymap.set('t', '<C-j>', function()
      smart_splits.move_cursor_down()
    end)
    vim.keymap.set('t', '<C-k>', function()
      smart_splits.move_cursor_up()
    end)
    vim.keymap.set('t', '<C-l>', function()
      smart_splits.move_cursor_right()
    end)
  end,
}
