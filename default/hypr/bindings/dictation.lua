-- Dictation runs inside the session shell, so these chords reach the shell's
-- global shortcuts instead of spawning a command. They bind straight through
-- hl.bind: the helper that wraps commands would read the dispatcher table as a
-- launcher request.

-- With no backend chosen the chords stay free for whatever the user binds
-- there, so they only exist once dictation has something to run.
local function configured_backend()
  local handle = io.popen("kestrel-default-dictation 2>/dev/null")
  if not handle then
    return ""
  end
  local out = handle:read("*a") or ""
  handle:close()
  return (out:gsub("%s+$", ""))
end

if configured_backend() == "" then
  return
end
hl.bind("SUPER + CTRL + X", hl.dsp.global("dictationToggle"),
  { description = "Toggle dictation" })

hl.bind("F9", hl.dsp.global("dictationToggle"),
  { description = "Start dictation (push-to-talk)" })
hl.bind("F9", hl.dsp.global("dictationStop"),
  { description = "Stop dictation (push-to-talk)", release = true })

hl.bind("ALT + Alt_R", hl.dsp.global("dictationToggle"),
  { description = "Start dictation (push-to-talk)" })
hl.bind("ALT + Alt_R", hl.dsp.global("dictationStop"),
  { description = "Stop dictation (push-to-talk)", release = true })
