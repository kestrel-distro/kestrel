-- Personal keybindings, carried over from the Omarchy session: the same chords,
-- Kestrel commands. Loaded after Kestrel's defaults, so these win.
--
-- o.rebind replaces a default binding; hl.unbind retires one entirely.

local terminal = "kestrel-launch-terminal"


-- Retire packaged defaults whose chords are rebound below, so nothing
-- double-fires.

-- Media control: Super+Alt+Left Click = prev, Super+Alt+Right Click = next.
o.rebind("SUPER + ALT + mouse:272", "Spotify previous track", "playerctl --player=spotify,spotify_player,Orchard previous", { mouse = true })
o.rebind("SUPER + ALT + mouse:273", "Spotify next track", "playerctl --player=spotify,spotify_player,Orchard next", { mouse = true })

-- Media keys direct to playerctl (bypasses crashed swayosd-server).
o.rebind("XF86AudioNext", "Next track", "playerctl --player=spotify,spotify_player,Orchard next", { locked = true })
o.rebind("XF86AudioPlay", "Play/Pause", "playerctl --player=spotify,spotify_player,Orchard play-pause", { locked = true })
o.rebind("XF86AudioPause", "Pause", "playerctl --player=spotify,spotify_player,Orchard play-pause", { locked = true })
o.rebind("XF86AudioPrev", "Previous track", "playerctl --player=spotify,spotify_player,Orchard previous", { locked = true })

-- Audio keys direct to PipeWire via wpctl (bypasses crashed swayosd-server).
o.rebind("XF86AudioRaiseVolume", "Volume up", "wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+", { locked = true, release = true })
o.rebind("XF86AudioLowerVolume", "Volume down", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-", { locked = true, release = true })
o.rebind("XF86AudioMute", "Mute", "wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle", { locked = true, release = true })
o.rebind("XF86AudioMicMute", "Mute microphone", "wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle", { locked = true, release = true })
o.rebind("ALT + XF86AudioRaiseVolume", "Volume up precise", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%+", { locked = true, release = true })
o.rebind("ALT + XF86AudioLowerVolume", "Volume down precise", "wpctl set-volume @DEFAULT_AUDIO_SINK@ 1%-", { locked = true, release = true })

-- Mail key: cycle which Zen tab the volume wheel controls (handled by evision-volume daemon).
o.rebind("code:163", "Cycle evision volume target", "$HOME/.config/hypr/scripts/evision-cycle.sh")

-- Application bindings ($TERMINAL expands in the exec shell).
local terminal = "uwsm app -- $TERMINAL"
local browser = "kestrel-launch-browser"

o.rebind("SUPER + return", "Terminal", terminal .. ' --working-directory="$(kestrel-cmd-terminal-cwd)"')
o.rebind("SUPER + E", "File manager", "uwsm app -- nautilus --new-window")
o.rebind("SUPER + B", "Browser", browser)
o.rebind("SUPER + SHIFT + B", "Browser (private)", browser .. " --private")
o.rebind("SUPER + ALT + M", "Orchard", { launch = "/home/eclipse/Applications/Orchard-Linux-x86_64.AppImage" })
o.rebind("SUPER + N", "Editor", "kestrel-launch-editor")
o.rebind("SUPER + T", "Activity", terminal .. " -e btop")

-- Window management (defaults for these were removed in the quattro checkout).
o.rebind("SUPER + W", "Toggle floating", hl.dsp.window.float({ action = "toggle" }))
o.rebind("SUPER + SHIFT + Q", "Close active window", hl.dsp.window.close())

-- Omarchy menu replaces walker.
o.rebind("SUPER + D", "Launch apps", "kestrel-menu toggle")

-- Clipboard history via the shell plugin (clipse retired).
o.rebind("SUPER + V", "Clipboard history", "kestrel-menu-clipboard")

-- Calculator via omacalc (rofi-calc retired).
o.rebind("SUPER + C", "Calculator", "omacalc")

-- HDR profile toggle for DP-3 (LG).
o.rebind("SUPER + H", "Toggle HDR", "$HOME/.config/hypr/scripts/toggle-hdr.sh")

-- Named special workspaces.
o.rebind("SUPER + S", "Toggle myspace workspace", hl.dsp.workspace.toggle_special("myspace"))
o.rebind("SUPER + SHIFT + S", "Move window to myspace", hl.dsp.window.move({ workspace = "special:myspace", follow = false }))
o.rebind("SUPER + M", "Toggle music workspace", hl.dsp.workspace.toggle_special("music"))
o.rebind("SUPER + SHIFT + M", "Move window to music", hl.dsp.window.move({ workspace = "special:music", follow = false }))
o.rebind("SUPER + A", "Toggle random workspace", hl.dsp.workspace.toggle_special("random"))
o.rebind("SUPER + SHIFT + A", "Move window to random", hl.dsp.window.move({ workspace = "special:random", follow = false }))
o.rebind("SUPER + R", "Toggle devdocs workspace", hl.dsp.workspace.toggle_special("devdocs"))
o.rebind("SUPER + SHIFT + R", "Devdocs webapp", "kestrel-launch-webapp https://devdocs.io/")

-- Scratchpad / Quake console: remap from grave to Y.
hl.unbind("SUPER + grave")
hl.unbind("SUPER + SHIFT + grave")
o.rebind("SUPER + Y", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
o.rebind("SUPER + SHIFT + Y", "Move window to scratchpad", hl.dsp.window.move({ workspace = "special:scratchpad", follow = false }))

-- F13 (191) → Ctrl+Z, F14 (192) → Ctrl+Y.
o.rebind("code:191", "F13 to Ctrl+Z", "wtype -M ctrl z -m ctrl")
o.rebind("code:192", "F14 to Ctrl+Y", "wtype -M ctrl y -m ctrl")

-- F15 (193) → open or focus Xournal++.
o.rebind("code:193", "Focus or launch Xournal++", [[sh -c 'hyprctl clients | grep -q "class: com.github.xournalpp.xournalpp" && hyprctl dispatch focuswindow class:com.github.xournalpp.xournalpp || uwsm app -- xournalpp']])

-- F16 (194) → highlighter in Xournal++, F17 (195) → hand tool.
o.rebind("code:194", "Xournal++ highlighter", [[sh -c 'hyprctl dispatch focuswindow class:com.github.xournalpp.xournalpp; sleep 0.05; wtype h']])
o.rebind("code:195", "Xournal++ hand tool", [[sh -c 'hyprctl dispatch focuswindow class:com.github.xournalpp.xournalpp; sleep 0.05; wtype s']])

-- URL typing scripts, previously behind a SUPER+ALT+T submap. Bound directly
-- now (one keypress shorter); restore the submap if the Lua API grows support.
o.rebind("SUPER + ALT + H", "Type personal URL", "$HOME/.config/hypr/scripts/type-url-personal.sh")
o.rebind("SUPER + ALT + G", "Type GitHub URL", "$HOME/.config/hypr/scripts/type-url-github.sh")
o.rebind("SUPER + ALT + W", "Type WhatsApp URL", "$HOME/.config/hypr/scripts/type-url-whatsapp.sh")
o.rebind("SUPER + ALT + K", "Type PGP URL", "$HOME/.config/hypr/scripts/type-url-pgp.sh")

-- (heard push-to-talk retired in favor of voxtype F9 dictation.)

-- Guard F9: suppress recording while Helldivers 2 is running.
hl.unbind("F9")
o.rebind("F9", "Start dictation (push-to-talk)", "$HOME/.config/hypr/scripts/voxtype-record-guard.sh")
o.rebind("F9", "Stop dictation (push-to-talk)", "voxtype record stop", { release = true })

-- Voxtype dictation submaps (compositor integration).
hl.define_submap("voxtype_recording", function()
  o.rebind("F12", "Cancel dictation", "voxtype record cancel")
end)

hl.define_submap("voxtype_suppress", function()
  -- Swallow modifiers while voxtype types, so chords don't fire.
  for _, key in ipairs({ "SUPER_L", "SUPER_R", "Control_L", "Control_R",
                         "Alt_L", "Alt_R", "Shift_L", "Shift_R" }) do
    o.rebind(key, nil, "true")
  end
  o.rebind("F12", "Escape stuck output phase", 'hyprctl dispatch \'hl.dsp.submap("")\'')
end)
