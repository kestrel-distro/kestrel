source "$KESTREL_PATH/install/helpers/browser-policy.sh"
browser_policy_setup_dir /etc/chromium/policies/managed

# Firefox/Zen: install distribution policies + autoconfig, but only where the
# browser itself already exists (never create a managed root for a browser
# that is not installed).
for dir in "${BROWSER_POLICY_FIREFOX_DIRS[@]}"; do
  app_dir="$(dirname "$dir")"
  [[ -d $app_dir ]] || continue
  browser_policy_setup_firefox_distribution "$dir"
done
