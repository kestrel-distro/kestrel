#!/bin/bash

source "$(dirname "${BASH_SOURCE[0]}")/base-test.sh"

# The menu shortcuts no longer talk to a shell bus: the request becomes a file
# the launcher reads, and the answer comes back through the caller's selection
# file. This pins both halves of that contract down without needing a display.

tmpdir=$(mktemp -d) && [[ -n $tmpdir && -d $tmpdir ]] ||
  fail "the test gets a temporary directory"
trap 'rm -rf "$tmpdir"' EXIT

stub_bin="$tmpdir/bin"
mkdir -p "$stub_bin" "$tmpdir/runtime/kestrel"

cat >"$stub_bin/quickshell" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >>"$QS_LOG"
STUB
chmod +x "$stub_bin/quickshell"

menu_calls="$tmpdir/menu-calls"
export QS_LOG="$menu_calls"

printf '{"options":["alpha"],"prompt":"Pick","selectionFile":"%s","doneFile":"%s"}\n' \
  "$tmpdir/selection" "$tmpdir/done" >"$tmpdir/runtime/kestrel/menu-request.json"

# A menu name opens the launcher surface, whichever name the caller used.
env -i PATH="$stub_bin:$ROOT/bin:$PATH" HOME="$tmpdir" QS_LOG="$menu_calls" \
  XDG_RUNTIME_DIR="$tmpdir/runtime" KESTREL_PATH="$ROOT" \
  kestrel-menu toggle root >/dev/null 2>&1 || true

grep -qE 'ipc call shell openSurface +launcher' "$menu_calls" 2>/dev/null ||
  fail "a menu opens the launcher surface" "$(cat "$menu_calls" 2>/dev/null)"

pass "a menu name opens the launcher surface"

# kestrel-menu-select hands the request over as a file and waits for the pick.
cat >"$stub_bin/kestrel-menu" <<STUB
#!/bin/bash
request="\$XDG_RUNTIME_DIR/kestrel/menu-request.json"
cp "\$request" "$tmpdir/handed-over.json"
selection_file=\$(sed -n 's/.*"selectionFile":"\([^"]*\)".*/\1/p' "\$request")
done_file=\$(sed -n 's/.*"doneFile":"\([^"]*\)".*/\1/p' "\$request")
printf 'beta' >"\$selection_file"
touch "\$done_file"
STUB
chmod +x "$stub_bin/kestrel-menu"

selection=$(env -i PATH="$stub_bin:$ROOT/bin:$PATH" HOME="$tmpdir" \
  XDG_RUNTIME_DIR="$tmpdir/runtime" KESTREL_PATH="$ROOT" \
  kestrel-menu-select "Pick one" alpha beta 2>/dev/null)

[[ $selection == "beta" ]] ||
  fail "the pick comes back to the caller" "selection=[${selection}]"
grep -q '"prompt":"Pick one"' "$tmpdir/handed-over.json" 2>/dev/null ||
  fail "the request reaches the menu with its prompt" "$(cat "$tmpdir/handed-over.json" 2>/dev/null)"
pass "the pick comes back to the caller"
