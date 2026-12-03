run_logged "$KESTREL_INSTALL/user/theme.sh"
run_logged "$KESTREL_INSTALL/user/foot-workers.sh"
run_logged "$KESTREL_INSTALL/user/chromium.sh"
run_logged "$KESTREL_INSTALL/user/git.sh"
run_logged "$KESTREL_INSTALL/user/xcompose.sh"
run_logged "$KESTREL_INSTALL/user/mise-work.sh"

run_logged "$KESTREL_INSTALL/user/hardware/asus/fix-audio-mixer.sh"
run_logged "$KESTREL_INSTALL/user/hardware/asus/fix-mic.sh"
run_logged "$KESTREL_INSTALL/user/hardware/framework/fix-f13-amd-audio-input.sh"
run_logged "$KESTREL_INSTALL/user/hardware/dell/xps13-text-scaling.sh"
run_logged "$KESTREL_INSTALL/user/hardware/fix-nouveau-cursor.sh"
# Virtual machines used to start with animations, blur and shadows off. That
# also forced every window opaque, so a translucent terminal lost its frost the
# moment it covered the screen. The toggle still exists for anyone who wants the
# old behaviour: kestrel-toggle-animations off

run_logged "$KESTREL_INSTALL/user/default-keyring.sh"
run_logged "$KESTREL_INSTALL/user/mise.sh"
