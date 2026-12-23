module hornero_cli

fn hardware_command_help(name string) ?string {
	match name {
		'hardware' {
			return 'Usage: horneroctl hardware <brightness|battery|mic|keyboard|network> ... [--dry-run|--yes]

  brightness    Display brightness (status, set, up, down)
  battery       Battery charge (status, monitor)
  mic           Microphone mute state (status, toggle)
  keyboard      Keyboard layout, settings GUI, keybindings (layout, settings, keys)
  network       Connectivity probe (status)

Reads report backend state; mutating leaves need --yes and preview
with --dry-run. Backends use brightnessctl / xrandr, acpi / upower, wpctl, hyprctl / setxkbmap, and ping, each with a
HORNERO_*_BIN override.

Examples:
  horneroctl hardware brightness status
  horneroctl hardware brightness set 0.8 --dry-run
  horneroctl hardware battery status
  horneroctl hardware mic toggle --dry-run
  horneroctl hardware keyboard layout --current
  horneroctl hardware network status
'
		}
		'hardware brightness' {
			return 'Usage: horneroctl hardware brightness <status|set|up|down> [--display NAME] [--temp] [--dry-run|--yes]

  status [--display NAME]
                Show current brightness (read-only); without --display,
                xrandr lists every connected display
  set <0.0-1.0> [--display NAME] [--temp]
                Set brightness fraction, clamped into range (needs --yes);
                with --temp, set color temperature instead (0.0 = 3000K,
                0.6 = 6500K neutral, 1.0 = 10000K)
  up [--step 0.1] [--display NAME] [--temp]
                Raise brightness by step (needs --yes); with --temp,
                shift color temperature up the ramp by step
  down [--step 0.1] [--display NAME] [--temp]
                Lower brightness by step (needs --yes); with --temp,
                shift color temperature down the ramp by step

Backend precedence (horneroctl hardware brightness): brightnessctl, blight,
xbacklight, xrandr (HORNERO_BRIGHTNESSCTL_BIN and siblings override).
xbacklight/xrandr need a display: --display, else the first connected
output. --temp always drives xrandr --gamma on one display
(HORNERO_XRANDR_BIN override), mirroring the horneroctl hardware brightness gamma
ramps cribbed from redshift.

Examples:
  horneroctl hardware brightness status
  horneroctl hardware brightness status --display eDP-1
  horneroctl hardware brightness set 0.8 --dry-run
  horneroctl hardware brightness set 0.8 --yes
  horneroctl hardware brightness up --step 0.05 --dry-run
  horneroctl hardware brightness down --display eDP-1 --yes
  horneroctl hardware brightness set 0.6 --temp --display eDP-1 --dry-run
  horneroctl hardware brightness up --temp --display eDP-1 --yes
'
		}
		'hardware battery' {
			return 'Usage: horneroctl hardware battery <status|monitor> [options]

  status              Show charge percent and state (read-only)
  monitor [--low 20] [--crit 10] [--interval 120] [--daemon]
                      Poll with low/critical notifications (needs --yes)

Charge source: acpi, else upower (HORNERO_ACPI_BIN /
HORNERO_UPOWER_BIN); machines with no battery report as such instead
of 100%. With poweralertd present the monitor stays idle. --daemon
detaches a background copy via nohup.

Examples:
  horneroctl hardware battery status
  horneroctl hardware battery monitor --dry-run
  horneroctl hardware battery monitor --low=25 --crit=15 --dry-run
  horneroctl hardware battery monitor --yes
  horneroctl hardware battery monitor --interval=60 --daemon --yes
'
		}
		'hardware mic' {
			return 'Usage: horneroctl hardware mic <status|toggle> [--dry-run|--yes]

  status              Show muted/unmuted via wpctl (read-only)
  toggle [--dry-run]  Flip the default-source mute (needs --yes)

Source: HORNERO_MIC_SOURCE, else the wpctl default-source
placeholder (HORNERO_WPCTL_BIN override). The event-driven listen
loop stays in the mic panel (horneroctl hardware mic).

Examples:
  horneroctl hardware mic status
  horneroctl hardware mic toggle --dry-run
  horneroctl hardware mic toggle --yes
'
		}
		'hardware keyboard' {
			return 'Usage: horneroctl hardware keyboard <layout|settings|keys|rebind> [options]

  layout [--current|--get|--toggle] [--dry-run]
                      Toggle the us/latam cycle (needs --yes);
                      --current shows info, --get prints the name
  layout --list [--dry-run]
                      List XKB layouts/variants from evdev.xml
  layout --set LIST [--variant V] [--dry-run] [--yes]
                      Set the layout list (e.g. us,latam) live and
                      persist it for restore
  layout --restore [--dry-run] [--yes]
                      Re-apply the persisted layout list
  settings [--dry-run]
                      Open the LXQt keyboard settings GUI
  keys [--category CAT] [--search TERM] [--dry-run]
                      List Hyprland keybindings, optionally filtered
  keymap        XKB level-1 keysym probe (honest unavailable
                      when libxkbcommon is not linked)
  rebind status
                      Count managed rebinds (JSON: remaps, undo depth)
  rebind list
                      Every active binding with category, action,
                      submap and remap state (JSON: data.entries);
                      live from Hyprland when it runs
  rebind set --old COMBO --new COMBO|none [--swap] [--dry-run] [--yes]
                      Move a binding to a new combo (none disables
                      it). A taken combo is refused and named;
                      --swap exchanges the two. Factory and personal
                      files are never edited
  rebind reset [--dry-run] [--yes]
                      Remove all managed rebinds, restoring defaults
  rebind undo [--dry-run] [--yes]
                      Restore the rebinds saved before the last
                      set/reset (Lua sessions)

Layout backend: hyprctl on Hyprland, else setxkbmap
(HORNERO_HYPRCTL_BIN / HORNERO_SETXKBMAP_BIN). settings opens
lxqt-config-input detached (HORNERO_KEYBOARD_SETTINGS_BIN pin).
keys parses the
Hyprland keybindings file (HORNERO_KEYBINDINGS_FILE override),
rewriting \$mainMod to SUPER; with Hornero Shell running it opens
the keybinding overlay (older shells: System Settings).
HORNERO_BYPASS_QUICKSHELL=1 forces parsing.
On Lua sessions rebinds live in the generated
~/.config/hypr/hornero-keybinds.lua (HORNERO_KEYBINDS_OVERLAY_FILE),
applied by the config keybindings-overlay.lua and made live with
hyprctl reload; undo snapshots live under
~/.local/state/hornero/keybinds/undo (HORNERO_KEYBINDS_UNDO_DIR).

Examples:
  horneroctl hardware keyboard layout --current
  horneroctl hardware keyboard layout --get
  horneroctl hardware keyboard layout --dry-run
  horneroctl hardware keyboard layout --yes
  horneroctl hardware keyboard layout --list
  horneroctl hardware keyboard layout --set us,latam --variant intl, --dry-run
  horneroctl hardware keyboard layout --restore --yes
  horneroctl hardware keyboard settings --dry-run
  horneroctl hardware keyboard keys --search workspace
  horneroctl hardware keyboard keys --category=Window
  horneroctl hardware keyboard keymap --json
  horneroctl hardware keyboard rebind status
  horneroctl hardware keyboard rebind set --old "SUPER + Return" --new "SUPER + X" --dry-run
  horneroctl hardware keyboard rebind list --json
  horneroctl hardware keyboard rebind set --old "SUPER + K" --new "SUPER + J" --swap --yes
  horneroctl hardware keyboard rebind undo --yes
  horneroctl hardware keyboard rebind reset --yes
'
		}
		'hardware bluetooth', 'bluetooth' {
			return 'Usage: horneroctl hardware bluetooth <doctor|status|devices|power|restart> [options]\n\nBluetooth diagnostics and gated power control. doctor is\nread-only and never changes anything; power/restart need --yes\nand preview with --dry-run. Also available as horneroctl bluetooth.\n\n  doctor [--json|--quiet]\n                      Read-only Bluetooth health checks\n  status [--dry-run]    Adapter/service/power summary (read-only)\n  devices [--dry-run]   Known devices from bluetoothctl (read-only)\n  power <on|off> [--dry-run|--yes]\n                      rfkill unblock/block (persisted user choice)\n  restart [--dry-run|--yes]\n                      Restart bluetooth.service via polkit (pkexec)\n\nExamples:\n  horneroctl hardware bluetooth doctor\n  horneroctl hardware bluetooth doctor --json\n  horneroctl bluetooth doctor\n  horneroctl bluetooth doctor --json\n  horneroctl hardware bluetooth status\n  horneroctl hardware bluetooth devices\n  horneroctl hardware bluetooth power on --dry-run\n  horneroctl hardware bluetooth restart --yes\n'
		}
		'bluetooth doctor', 'hardware bluetooth doctor' {
			return 'Usage: horneroctl bluetooth doctor [--json|--quiet]\n\nRead-only checks: adapter presence (/sys/class/bluetooth),\nbluetooth.service state, rfkill soft/hard block, adapter Powered,\nBlueZ version (bluetoothctl), PipeWire and WirePlumber presence,\nWirePlumber BlueZ audio nodes/profiles where detectable,\nmissing-firmware hints, /etc/bluetooth/main.conf AutoEnable, and\npairing-agent registration. Every failure names an actionable\nfix. Never changes anything, never auto-accepts pairing, and\ndiscoverability stays time-limited.\n\nExamples:\n  horneroctl bluetooth doctor\n  horneroctl bluetooth doctor --json\n  horneroctl hardware bluetooth doctor\n  horneroctl hardware bluetooth doctor --json\n'
		}
		'bluetooth status', 'bluetooth devices', 'bluetooth power', 'bluetooth restart' {
			return 'Usage: horneroctl bluetooth <status|devices|power|restart> [options]\n\nstatus and devices are read-only; power on|off uses rfkill\n(block only for off, so systemd-rfkill persists the choice) and\nrestart uses pkexec systemctl (interactive polkit, never\npasswordless). Mutations need --yes; --dry-run previews.\n\nExamples:\n  horneroctl bluetooth status\n  horneroctl bluetooth devices --json\n  horneroctl bluetooth power off --dry-run\n  horneroctl bluetooth power on --yes\n  horneroctl bluetooth restart --yes\n'
		}
		'hardware network' {
			return 'Usage: horneroctl hardware network status [--timeout 5] [--dry-run]

  status              Ping the probe host once and classify the first
                      UP interface as wired/wireless (read-only)

Target: 1.1.1.1; --timeout is the ping deadline
in seconds. The polling loop stays in the network panel (horneroctl hardware network status).

Examples:
  horneroctl hardware network status
  horneroctl hardware network status --timeout=2
  horneroctl hardware network status --dry-run
  horneroctl hardware network status --json
'
		}
		'audio', 'audio eq' {
			return 'Usage: horneroctl audio eq <status|enable|disable|preset|set-band|balance|mono|reset> [options]

User-space PipeWire 10-band parametric DSP equalizer (32Hz–16kHz),
writing ~/.config/pipewire/pipewire.conf.d/99-hornero-eq.conf (and an
EasyEffects preset when EasyEffects is available). Band gains are
safety-clamped to [-12, +12] dB with automatic preamp headroom
compensation.

Studio Pro-Audio Bypass Guard: when Hornero Studio low-latency /
advanced audio mode is active, unintended EQ coloration is refused and
reported with studio_bypass: true unless --force is passed.

  status                  Show EQ state, 10 bands, preamp headroom, and bypass guard
  enable [--force]        Enable EQ drop-in [--dry-run|--yes]
  disable                 Disable EQ and remove Hornero-managed drop-in [--dry-run|--yes]
  preset <name>           Apply preset (flat, warm, vocal, bass-boost, studio-monitor, late-night)
  set-band <idx> <db>     Set band 0..9 gain in dB [-12..+12] [--force] [--dry-run|--yes]
  balance <val>           Set stereo balance [-1.0..+1.0] [--force] [--dry-run|--yes]
  mono <on|off>           Toggle mono downmix [--force] [--dry-run|--yes]
  reset                   Reset bands to flat and disable EQ [--dry-run|--yes]

Examples:
  horneroctl audio eq status --json
  horneroctl audio eq preset warm --dry-run
  horneroctl audio eq preset warm --yes
  horneroctl audio eq set-band 0 4.5 --yes
  horneroctl audio eq balance -0.25 --yes
  horneroctl audio eq mono on --yes
  horneroctl audio eq disable --yes
  horneroctl audio eq reset --yes
'
		}
		'capture' {
			return 'Usage: horneroctl capture <screenshot|record|clipboard|ocr|ocr-langs|color|status> [options]

  screenshot [--fullscreen|--region] [--output PATH] [--dry-run]
                      Take a screenshot (needs --yes; backend follows session)
  record <start|stop|pause> [--region] [--sound] [--sr] [--fps N] [--dry-run]
                      Drive gpu-screen-recorder (needs --yes)
  clipboard [--backend NAME] [--dry-run]
                      Open the clipboard picker view (read-only, no --yes)
  ocr [--file PATH] [--lang CODES] [--region] [--dry-run]
                      Local Tesseract OCR (grim + tesseract -> wl-copy, needs --yes)
  ocr-langs <list|dir>
                      Inspect installed tessdata languages and directories (read-only)
  color [--format hex|rgb] [--dry-run]
                      Pick screen pixel color (hyprpicker or grim+slurp -> wl-copy, needs --yes)
  status
                      Report capture backends, recorder state, and output directories (read-only)

Screenshot defaults to fullscreen (\$XDG_PICTURES_DIR, else ~/Pictures,
screenshot_YYYYMMDD_HHMMSS.png); --region takes an interactive region
instead (--region wins when both are given). Recordings land in
\$CAELESTIA_RECORDINGS_DIR, else \$XDG_VIDEOS_DIR/Recordings, as
recording_YYYYMMDD_HH-MM-SS.mp4; start reuses fps 30 unless --fps sets
it, and --sr selects region plus desktop audio together. start is an
ok no-op while a recording runs; stop and pause are ok no-ops with
none running. Clipboard resolves like horneroctl capture clipboard (Wayland:
copyq, cliphist, minimal; otherwise copyq, minimal): copyq opens the
picker, cliphist lists history (top 25, no interactive pick), minimal
previews the paste. Under Niri, --region opens Niri’s native selection UI
and saves through its configured screenshot path; --output is unsupported.

Mutations (screenshot, every record leaf, ocr, color) need --yes; --dry-run
only previews. Backend overrides: HORNERO_SSS_BIN,
HORNERO_GPU_SCREEN_RECORDER_BIN, HORNERO_RECORDER_MATCH (pgrep/pkill
pattern, default gpu-screen-recorder), HORNERO_COPYQ_BIN,
HORNERO_CLIPHIST_BIN, HORNERO_WL_PASTE_BIN, HORNERO_TESSERACT_BIN,
HORNERO_GRIM_BIN, HORNERO_SLURP_BIN, HORNERO_WL_COPY_BIN,
HORNERO_HYPRPICKER_BIN.

Examples:
  horneroctl capture screenshot --dry-run
  horneroctl capture screenshot --yes
  horneroctl capture screenshot --region --dry-run
  horneroctl capture screenshot --output ~/shot.png --yes
  horneroctl capture record start --dry-run
  horneroctl capture record start --region --sound --yes
  horneroctl capture record start --fps 60 --dry-run
  horneroctl capture record stop --yes
  horneroctl capture record pause --yes
  horneroctl capture clipboard
  horneroctl capture clipboard --backend copyq --dry-run
  horneroctl capture clipboard --backend minimal
  horneroctl capture ocr --lang eng --region --dry-run
  horneroctl capture ocr-langs list --json
  horneroctl capture color --format hex --dry-run
  horneroctl capture status
'
		}
		'capture ocr' {
			return 'Usage: horneroctl capture ocr [--file <path>] [--lang <codes>] [--region] [--dry-run|--yes] [--json|--quiet]

Capture screen (or interactive --region via slurp + grim, or an existing
--file <path> image without --region), run local Tesseract OCR using
installed tessdata (/usr/share/tessdata and ~/.local/share/hornero/tessdata),
and copy recognized text to wl-copy.

Examples:
  horneroctl capture ocr --dry-run
  horneroctl capture ocr --lang eng+spa --region --dry-run
  horneroctl capture ocr --file /tmp/capture.png --lang eng --yes
  horneroctl capture ocr --lang eng --region --yes
'
		}
		'capture ocr-langs' {
			return 'Usage: horneroctl capture ocr-langs <list|dir> [--json|--quiet]

Inspect installed *.traineddata language files across /usr/share/tessdata
and ~/.local/share/hornero/tessdata (or print the tessdata directories).

Examples:
  horneroctl capture ocr-langs list
  horneroctl capture ocr-langs list --json
  horneroctl capture ocr-langs dir
'
		}
		'capture color' {
			return 'Usage: horneroctl capture color [--format hex|rgb] [--dry-run|--yes] [--json|--quiet]

Pick a screen pixel color using hyprpicker (or compositor screencopy
fallback via slurp -p + grim -t ppm) and copy it to the clipboard via
wl-copy.

Examples:
  horneroctl capture color --dry-run
  horneroctl capture color --format rgb --dry-run
  horneroctl capture color --format hex --yes
'
		}
		'apps' {
			return 'Usage: horneroctl apps <files|terminal-file|git-status|audit|launch|toggle|switcher|performance> ... [--dry-run|--yes]

  files [--path PATH] [--info]
                      Open the default file manager (view-open, no --yes)
                      or show it with --info (read-only)
  terminal-file [--path PATH] [--select FILE] [--last-dir]
                      Open yazi, show the cheatsheet, or diagnose previews
                      (view-open and reads, no --yes)
  git-status [watch|jobs|stop] [--branch B] [--repository R]
                      Watch a repo with desktop notifications (needs --yes),
                      list watchers (jobs, read-only), or stop them (needs --yes)
  audit [--permissions|--secrets|--system] [--fix|--report|--json] [--yes]
                      Security checks, fixes, markdown report, JSON summary
  launch [--backend NAME] [--list]
                      Open the app launcher or list backends (no --yes)
  toggle <component>  Toggle a shell component or daemon (needs --yes)
  switcher <leaf>     Drive the window switcher; status is read-only,
                      control leaves need --yes
  performance <leaf>  Shell/memory/benchmark/report reads plus the
                      power-profile mode (set needs --yes)

Reads and view-opens need no --yes; mutations need --yes and preview
with --dry-run. External tools can be selected with HORNERO_*_BIN overrides.

Examples:
  horneroctl apps files --dry-run
  horneroctl apps files --info
  horneroctl apps terminal-file --cheatsheet
  horneroctl apps git-status jobs
  horneroctl apps audit --dry-run
  horneroctl apps launch --list
  horneroctl apps toggle bar --dry-run
  horneroctl apps switcher status
  horneroctl apps performance memory
  horneroctl apps performance mode
'
		}
		'apps files' {
			return 'Usage: horneroctl apps files [--path PATH] [--info] [--dry-run]

  open (default)      Open the default file manager at --path, else the
                      working directory (view-open, no --yes)
  --info              Show the current default file manager (read-only)

Backend chain: exo-open --launch FileManager, handlr open, xdg-open
(HORNERO_EXO_OPEN_BIN / HORNERO_HANDLR_BIN / HORNERO_XDG_OPEN_BIN);
--info reads natively via handlr (else xdg-mime).

Examples:
  horneroctl apps files --dry-run
  horneroctl apps files --path ~/Documents --dry-run
  horneroctl apps files --info
  horneroctl apps files --info --json
'
		}
		'apps terminal-file' {
			return 'Usage: horneroctl apps terminal-file [--path PATH] [--select FILE] [--last-dir] [--new-window] [--cheatsheet] [--fix-previews] [--dry-run]

  open (default)      Open yazi via hornero-yazi (view-open, no --yes)
  --new-window        Open Yazi in the configured Kitty, Alacritty, Ghostty, or Witty terminal
  --cheatsheet        Print the keybinding reference (read-only)
  --fix-previews      Diagnose preview dependencies (read-only)

Launch wraps hornero-yazi (HORNERO_YAZI_HELPER_BIN), falling back to bare
yazi (HORNERO_YAZI_BIN).

Examples:
  horneroctl apps terminal-file --dry-run
  horneroctl apps terminal-file --path ~/Documents --dry-run
  horneroctl apps terminal-file --select ~/notes.txt --dry-run
  horneroctl apps terminal-file --last-dir --dry-run
  horneroctl apps terminal-file --new-window --last-dir --dry-run
  horneroctl apps terminal-file --new-window --path ~/Documents --dry-run
  horneroctl apps terminal-file --cheatsheet
  horneroctl apps terminal-file --fix-previews
'
		}
		'apps git-status' {
			return 'Usage: horneroctl apps git-status [watch|jobs|stop] [--branch B] [--repository R] [--interval N] [--async] [--verbose] [--dry-run|--yes]

  watch (default)     Notify on new commits in this repo (needs --yes)
  jobs                List running watcher jobs (read-only)
  stop                Kill running watcher jobs (needs --yes)

Options:
  --branch B          Branch to watch (default origin/main)
  --repository R      Revision to watch (default origin/main)
  --interval N        Poll seconds (default 60)
  --async             Detach the watcher into the background
  --verbose           Timestamped logging

Backend: horneroctl apps git-status (HORNERO_GIT_NOTIFY_BIN); watch runs inside
the current git repository.

Examples:
  horneroctl apps git-status jobs
  horneroctl apps git-status watch --dry-run
  horneroctl apps git-status watch --interval 30 --async --yes
  horneroctl apps git-status stop --dry-run
  horneroctl apps git-status stop --yes
'
		}
		'apps audit' {
			return 'Usage: horneroctl apps audit [--permissions|--secrets|--system] [--fix|--report|--json] [--yes] [--dry-run]

  audit (default)     Full read-only security audit
  --permissions       File permission checks only (read-only)
  --secrets           Exposed-secret scan only (read-only)
  --system            Firewall, updates, SSH, MAC checks only (read-only)
  --fix               Apply permission fixes, scrub shell history (needs --yes)
  --report            Write a markdown report under $XDG_CACHE_HOME/hornero/security
  --json              Machine-readable summary (exit non-zero on findings)

At most one check and one mode per invocation. Backend: native
(stat/find HOME scan, system leaf checks, os.chmod fixes).

Examples:
  horneroctl apps audit
  horneroctl apps audit --dry-run
  horneroctl apps audit --permissions
  horneroctl apps audit --system --json
'
		}
		'apps launch' {
			return 'Usage: horneroctl apps launch [--backend NAME] [--list] [--dry-run]

  launch (default)    Open the app launcher (view-open, no --yes)
  --list              Print detected backends in priority order (read-only)

Backends: quickshell, minimal (else auto). Backend: native
(quickshell ipc, else a minimal stdin prompt).

Examples:
  horneroctl apps launch --dry-run
  horneroctl apps launch --backend quickshell --dry-run
  horneroctl apps launch --list
'
		}
		'apps toggle' {
			return 'Usage: horneroctl apps toggle <bar|launcher|dashboard|sidebar|session|utilities|redshift|caffeine> [--dry-run|--yes]

  bar launcher dashboard sidebar session utilities
                      Toggle one quickshell component via ipc (needs --yes)
  redshift caffeine   Toggle the daemon once (needs --yes); the monitor
                      loops stay in horneroctl apps toggle

Backend: native (quickshell ipc; pidof + pkill/killall for daemons).

Examples:
  horneroctl apps toggle bar --dry-run
  horneroctl apps toggle bar --yes
  horneroctl apps toggle launcher --yes
  horneroctl apps toggle redshift --dry-run
  horneroctl apps toggle caffeine --yes
'
		}
		'apps switcher' {
			return 'Usage: horneroctl apps switcher [daemon|next|prev|toggle|hide|select|quit|status|apply-theme|apply-theme-pack] [arg] [--dry-run|--yes]

  status              Show whether the daemon runs (read-only)
  daemon next prev toggle hide select quit
                      Drive the switcher (needs --yes)
  apply-theme <file>  Apply an explicit theme file (needs --yes)
  apply-theme-pack [id]
                      Apply a theme from the appearance pack (needs --yes)

Default leaf is toggle. Backend: native snappy-switcher control
(HORNERO_SNAPPY_SWITCHER_BIN); apply-theme* still delegate to
hornero-snappy-switcher (HORNERO_SNAPPY_BIN).

Examples:
  horneroctl apps switcher status
  horneroctl apps switcher next --dry-run
  horneroctl apps switcher toggle --yes
  horneroctl apps switcher apply-theme nord.ini --dry-run
  horneroctl apps switcher apply-theme-pack --dry-run
'
		}
		'apps performance' {
			return 'Usage: horneroctl apps performance <startup|memory|benchmark|report|mode> [set <profile>] [--dry-run|--yes]

  startup             Measure shell startup (read-only)
  memory              Wayland stack memory readout (read-only)
  benchmark           Full benchmark suite (read-only)
  report              Generate the markdown report (read-only)
  mode                Show the power profile and available ones (read-only)
  mode set <profile>  Switch the power profile via powerprofilesctl
                      (needs --yes)

Reads run natively (ps/zsh/free seams); mode
uses powerprofilesctl get/list/set
(HORNERO_POWERPROFILESCTL_BIN). The interactive menu, quickshell
pane, and auto-cpufreq GUI stay in horneroctl apps performance mode.

Examples:
  horneroctl apps performance memory
  horneroctl apps performance startup --dry-run
  horneroctl apps performance mode
  horneroctl apps performance mode set balanced --dry-run
  horneroctl apps performance mode set balanced --yes
'
		}
		'kernel' {
			return 'Usage: horneroctl kernel <list|status|recommend|plan|install|switch|remove|migrate> [options]

Canonical multi-provider kernel manager (Arch Official + opt-in CachyOS Level 1).
Never removes the currently running kernel or the last bootable kernel.

  list                        List installed & catalogued kernels
  status                      Show running kernel, bootloader, fallback, NVIDIA & recovery mode
  recommend [--mode MODE]     Hardware-aware kernel recommendation
  plan <install|switch|remove> <id> [--next-boot]
                              Preview full transaction plan (NVIDIA ABI & ESP checks)
  install <id> [--dry-run|--yes]
                              Full sync install (pacman -Syu --needed)
  switch <id> [--next-boot] [--dry-run|--yes]
                              Set default or one-shot next-boot kernel
  remove <id> [--dry-run|--yes]
                              Safely remove a non-running fallback kernel
  migrate [--target <id>] [--dry-run|--yes]
                              Reversible existing-install migration plan

Examples:
  horneroctl kernel list --json
  horneroctl kernel status --json
  horneroctl kernel recommend --mode gaming --json
  horneroctl kernel plan install linux-cachyos-eac --json
  horneroctl kernel install linux-lts --dry-run
  horneroctl kernel switch linux-lts --next-boot --dry-run
  horneroctl kernel remove linux-lts --dry-run
  horneroctl kernel migrate --target linux-cachyos --dry-run
'
		}
		'kernel list' {
			return 'Usage: horneroctl kernel list [--json]\n\nList installed and catalogued Arch/CachyOS kernels.\n\nExamples:\n  horneroctl kernel list\n  horneroctl kernel list --json\n'
		}
		'kernel status' {
			return 'Usage: horneroctl kernel status [--json]\n\nShow running kernel, bootloader, fallback presence, and NVIDIA coherence.\n\nExamples:\n  horneroctl kernel status\n  horneroctl kernel status --json\n'
		}
		'kernel recommend' {
			return 'Usage: horneroctl kernel recommend [--mode <balanced|performance|development|studio|gaming|competitive-gaming|battery>] [--json]\n\nRecommend a kernel based on hardware and workload mode.\n\nExamples:\n  horneroctl kernel recommend --mode gaming\n  horneroctl kernel recommend --mode competitive-gaming --json\n'
		}
		'kernel plan' {
			return 'Usage: horneroctl kernel plan <install|switch|remove> <kernel-id> [--next-boot] [--json]\n\nPreview full kernel transaction plan including NVIDIA ABI coherence and ESP space.\n\nExamples:\n  horneroctl kernel plan install linux-lts\n  horneroctl kernel plan remove linux-lts --json\n'
		}
		'kernel install' {
			return 'Usage: horneroctl kernel install <kernel-id> [--dry-run|--yes] [--json]\n\nFull sync install via pkexec pacman -Syu --needed.\n\nExamples:\n  horneroctl kernel install linux-lts --dry-run\n'
		}
		'kernel switch' {
			return 'Usage: horneroctl kernel switch <kernel-id> [--next-boot] [--dry-run|--yes] [--json]\n\nSwitch default or one-shot next-boot kernel.\n\nExamples:\n  horneroctl kernel switch linux-lts --next-boot --dry-run\n'
		}
		'kernel remove' {
			return 'Usage: horneroctl kernel remove <kernel-id> [--dry-run|--yes] [--json]\n\nSafely remove a kernel (refuses running or last bootable kernel).\n\nExamples:\n  horneroctl kernel remove linux-lts --dry-run\n'
		}
		'kernel migrate' {
			return 'Usage: horneroctl kernel migrate [--target <kernel-id>] [--dry-run|--yes] [--json]\n\nReversible migration plan preserving mkinitcpio hooks and fallback kernels.\n\nExamples:\n  horneroctl kernel migrate --target linux-cachyos --dry-run\n'
		}
		'repo' {
			return 'Usage: horneroctl repo <status|plan|apply|remove-provider> [options]

3-level CachyOS repository integration with SigLevel enforcement,
cachyos-keyring trust verification, and [chaotic-aur] overlap detection.

  status                                 Inspect pacman.conf, SigLevel, CPU ISA & overlaps
  plan <level1|level2|level3|disable> [--isa auto|base|v3|v4|znver4]
                                         Preview repository integration plan
  apply <level1|level2|level3> [--isa ...] [--dry-run|--yes]
                                         Apply repository integration & full sync
  remove-provider cachyos [--dry-run|--yes]
                                         Safely remove CachyOS provider after Arch fallback check

Examples:
  horneroctl repo status --json
  horneroctl repo plan level1 --json
  horneroctl repo apply level1 --dry-run
  horneroctl repo remove-provider cachyos --dry-run
'
		}
		'repo status' {
			return 'Usage: horneroctl repo status [--json]\n\nInspect pacman.conf, SigLevel, CPU ISA, and repository overlaps.\n\nExamples:\n  horneroctl repo status --json\n'
		}
		'repo plan' {
			return 'Usage: horneroctl repo plan <level1|level2|level3|disable> [--isa auto|base|v3|v4|znver4] [--json]\n\nPreview 3-level CachyOS repository plan.\n\nExamples:\n  horneroctl repo plan level1 --isa auto\n'
		}
		'repo apply' {
			return 'Usage: horneroctl repo apply <level1|level2|level3> [--isa auto|base|v3|v4|znver4] [--dry-run|--yes] [--json]\n\nApply repository integration with full pacman -Syu.\n\nExamples:\n  horneroctl repo apply level1 --dry-run\n'
		}
		'repo remove-provider' {
			return 'Usage: horneroctl repo remove-provider cachyos [--dry-run|--yes] [--json]\n\nSafely remove CachyOS provider after verifying Arch fallback kernel.\n\nExamples:\n  horneroctl repo remove-provider cachyos --dry-run\n'
		}
		'perf' {
			return 'Usage: horneroctl perf <status|list|set|scheduler> [options]

Hardware-aware performance profiles (balanced, performance, development,
studio, gaming, competitive-gaming, battery) and sched-ext/SCX control
with single-scheduler exclusivity and native EEVDF fallback.

  status                                   Show active profile, SCX state, power profile & conflicts
  list                                     List all 7 performance profiles
  set <profile> [--dry-run|--yes]          Apply profile (separating runtime vs reboot-required)
  scheduler <list|status|set|disable> ...  Manage SCX scheduler or restore native EEVDF

Examples:
  horneroctl perf status --json
  horneroctl perf list --json
  horneroctl perf set gaming --dry-run
  horneroctl perf scheduler disable --dry-run
'
		}
		'perf status' {
			return 'Usage: horneroctl perf status [--json]\n\nShow active performance profile, SCX scheduler state, and daemon exclusivity.\n\nExamples:\n  horneroctl perf status --json\n'
		}
		'perf list' {
			return 'Usage: horneroctl perf list [--json]\n\nList all 7 canonical Hornero performance profiles.\n\nExamples:\n  horneroctl perf list --json\n'
		}
		'perf set' {
			return 'Usage: horneroctl perf set <balanced|performance|development|studio|gaming|competitive-gaming|battery> [--dry-run|--yes] [--json]\n\nApply runtime profile changes and report any reboot-required kernel steps.\n\nExamples:\n  horneroctl perf set gaming --dry-run\n'
		}
		'perf scheduler' {
			return 'Usage: horneroctl perf scheduler <list|status|set|disable> [name] [--dry-run|--yes] [--json]\n\nManage sched-ext (SCX) scheduler or fall back to native Linux EEVDF.\n\nExamples:\n  horneroctl perf scheduler list\n  horneroctl perf scheduler disable --dry-run\n'
		}
		'security' {
			return 'Usage: horneroctl security <status|probe|eac-check|plan> [options]

Read-only Secure Boot, TPM 2.0, LUKS PCR 7 recovery preflight, and
upstream CachyOS EAC Linux v2 signature diagnostics. Never clears TPM,
never wipes firmware keys, and enforces strict no-resign policy.

  status                    Classify readiness (ready|unsupported|firmware-action|reboot-required|unverified)
  probe                     Alias for read-only security probe
  eac-check                 Verify EAC Linux v2 artifacts and strict no-resign sbctl DB check
  plan [--mode M]           Read-only Secure Boot & EAC configuration plan (standard|eac|dual-boot)

Examples:
  horneroctl security status --json
  horneroctl security eac-check --json
  horneroctl security plan --mode eac --json
'
		}
		'security status' {
			return 'Usage: horneroctl security status [--json]\n\nRead-only Secure Boot, TPM 2.0, LUKS PCR 7, and EAC readiness probe.\n\nExamples:\n  horneroctl security status --json\n'
		}
		'security probe' {
			return 'Usage: horneroctl security probe [--json]\n\nRead-only Secure Boot and TPM 2.0 probe.\n\nExamples:\n  horneroctl security probe --json\n'
		}
		'security eac-check' {
			return 'Usage: horneroctl security eac-check [--json]\n\nFail-closed verification of EAC Linux v2 artifacts and sbctl no-resign policy.\n\nExamples:\n  horneroctl security eac-check --json\n'
		}
		'security plan' {
			return 'Usage: horneroctl security plan [--mode <standard|eac|dual-boot>] [--json]\n\nBuild read-only Secure Boot & EAC plan preserving Microsoft/OEM/user keys.\n\nExamples:\n  horneroctl security plan --mode eac --json\n'
		}
		'boot' {
			return 'Usage: horneroctl boot <status|entries|eac-plan> [--dry-run] [--json]

UEFI bootloader inspection and isolated Competitive Gaming EAC boot entry plan.
Never chainloads systemd-boot-cachyos-signed from unsigned GRUB and never
overwrites BOOTX64.EFI, GRUB, or Windows Boot Manager.

  status      Show bootloader, UEFI/Secure Boot state, and dual-boot status
  entries     List readable loader entries
  eac-plan    Build isolated UEFI NVRAM entry plan for HorneroOS Competitive Gaming (EAC Linux v2)

Examples:
  horneroctl boot status --json
  horneroctl boot entries --json
  horneroctl boot eac-plan --dry-run --json
'
		}
		'boot status' {
			return 'Usage: horneroctl boot status [--json]\n\nShow bootloader and UEFI Secure Boot status.\n\nExamples:\n  horneroctl boot status --json\n'
		}
		'boot entries' {
			return 'Usage: horneroctl boot entries [--json]\n\nList systemd-boot loader entries.\n\nExamples:\n  horneroctl boot entries --json\n'
		}
		'boot eac-plan' {
			return 'Usage: horneroctl boot eac-plan [--dry-run] [--json]\n\nPlan isolated Competitive Gaming (EAC Linux v2) UEFI NVRAM boot entry.\n\nExamples:\n  horneroctl boot eac-plan --dry-run --json\n'
		}
		else {
			return none
		}
	}
}
