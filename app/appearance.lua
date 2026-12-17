local wezterm = require 'wezterm'
return function(config)
  local home = os.getenv('USERPROFILE')
  if home then
    config.font_dirs = {
      home .. '\\scoop\\apps\\JetBrainsMono-NF\\current',
      home .. '\\.local\\share\\fonts\\JetBrainsMono-NerdFont',
    }
  end

  config.font = wezterm.font_with_fallback({
    'JetBrains Mono',
    'JetBrainsMono Nerd Font',
    'Symbols Nerd Font Mono',
    'Segoe UI Emoji',
    'Noto Color Emoji',
  })
  config.font_size = 19
  config.harfbuzz_features = { 'calt=1', 'clig=1', 'liga=1' }
  config.color_scheme = 'nightfox'
  config.window_decorations = 'TITLE | RESIZE'
  config.enable_tab_bar = true
  config.scrollback_lines = 10000
  config.enable_scroll_bar = false
  config.window_padding = { left = 6, right = 6, top = 6, bottom = 6 }
  config.default_cursor_style = 'SteadyBar'
  config.inactive_pane_hsb = { saturation = 0.85, brightness = 0.78 }
  config.window_background_opacity = 0.95
  config.canonicalize_pasted_newlines = 'LineFeed'
  config.status_update_interval = 1500
  config.window_close_confirmation = 'AlwaysPrompt'
  -- The terminal-drawn bar uses the same font and cell widths as the panes.
  config.use_fancy_tab_bar = false
  config.show_tab_index_in_tab_bar = false
  config.tab_max_width = 32
  config.colors = {tab_bar={background='#131a24'}}
end
