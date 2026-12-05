-- Key bindings migrated from ~/.tmux.conf, whose prefix is ctrl+space.

-- Pressing the prefix twice sends ctrl+space to the program in the pane.
rex.bind("ctrl+space>ctrl+space", "pane.send_key", { key = "ctrl+space" })

-- The prefix and s open the session picker, as in tmux. cmd+k still does too.
rex.bind("ctrl+space>s", "session.switch")

-- Panes
rex.bind("ctrl+space>h", "pane.focus", { direction = "left" })
rex.bind("ctrl+space>j", "pane.focus", { direction = "down" })
rex.bind("ctrl+space>k", "pane.focus", { direction = "up" })
rex.bind("ctrl+space>l", "pane.focus", { direction = "right" })
rex.bind("ctrl+space>shift+.", "pane.move", { direction = "down" })
rex.bind("ctrl+space>shift+,", "pane.move", { direction = "up" })
rex.bind("ctrl+space>-", "pane.split", { direction = "down" })
rex.bind("ctrl+space>shift+\\", "pane.split", { direction = "right" })

-- Tabs
rex.bind("ctrl+space>c", "client.tab.new")
rex.bind("ctrl+space>ctrl+h", "client.tab.previous")
rex.bind("ctrl+space>ctrl+l", "client.tab.next")

-- The repeat mode stands in for tmux's bind -r, since Rex has no repeat timer.
-- The prefix and r enter it, and enter or escape leave it.
rex.mode("repeat", { exclusive = true })
rex.bind("ctrl+space>r", "client.mode.enter", { name = "repeat" })
rex.bind("repeat/enter", "client.mode.exit")
rex.bind("repeat/escape", "client.mode.exit")
rex.bind("repeat/h", "pane.focus", { direction = "left" })
rex.bind("repeat/j", "pane.focus", { direction = "down" })
rex.bind("repeat/k", "pane.focus", { direction = "up" })
rex.bind("repeat/l", "pane.focus", { direction = "right" })
rex.bind("repeat/ctrl+h", "client.tab.previous")
rex.bind("repeat/ctrl+l", "client.tab.next")
