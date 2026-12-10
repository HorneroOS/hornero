module hornero_cli

fn desktop_command_help(name string) ?string {
	match name {
		'plugin', 'plugin install', 'plugin remove', 'plugin list', 'plugin validate',
		'plugin catalog' {
			return 'Usage: horneroctl plugin <new|install|install-local|remove|list|validate|enable|disable|trust|catalog|community|composition|action> [value] [options]

  new <id> --name NAME --author AUTHOR --description TEXT --license MIT --dir PATH [--dry-run|--yes]
                      Create a static community plugin scaffold (MIT template)
  catalog [--offline] [--json]
                      Browse the official HorneroOS/plugins catalogue (offline-first when bundled)
  catalog install <id> [--revision COMMIT] [--dry-run|--yes]
                      Install from the official catalogue (SHA-256 verified, pinned revision)
  catalog update <id> [--revision COMMIT] [--dry-run|--yes]
                      Update a catalogue-installed plugin (hash verified, previous payload kept)
  catalog rollback <id> [--dry-run|--yes]
                      Restore the payload kept by the last catalogue update
  composition [--edition NAME] [--json]
                      Show edition-scoped extension composition merged with local receipts
  community list      List entries from the signed community registry
                      (requires the system registry key and minisign; records
                      the highest accepted index version under XDG state)
  install <https-url> [--dry-run|--yes]
                      Validate and install an inert community plugin package
  install-local <dir> [--dry-run|--yes]
                      Validate and install an inert plugin package from a local
                      directory (no network; symlinked path components/entries and any .git refused;
                      receipt revision is the payload SHA-256)
  remove <id> [--dry-run|--yes]
                      Remove a user-owned package or mark a system-bundled plugin removed
  list                List user-installed and system-bundled plugins
  validate <directory>
                      Run the Shell-owned static contract validator
  enable <id> [--dry-run|--yes]
                      Mark an installed or system-bundled plugin runnable (re-validates first;
                      non-official plugins need recorded trust, see trust)
  disable <id> [--dry-run|--yes]
                      Mark a plugin not runnable (payload kept, choice preserved on upgrades)
  trust <id> [--dry-run|--yes]
                      Record explicit trust for the current payload hash of a
                      non-official plugin (never enables; payload changes
                      invalidate it)
  action <list|check|run>
                      Typed plugin action broker (see plugin action --help)

New/install/remove/enable/disable need --yes to mutate; --dry-run never creates files or clones.
User packages live under XDG data, system bundles under \$XDG_DATA_DIRS/hornero/plugins,
and user consent receipts under XDG state. Installation does not load QML. Quickshell
extensions are not sandboxed; validation is not a security certification.

Examples:
  horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run
  horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --yes
  horneroctl plugin list --json
  horneroctl plugin composition --edition desktop --json
  horneroctl plugin catalog --offline --json
  horneroctl plugin community list --json
  horneroctl plugin validate ./my-plugin
  horneroctl plugin install https://github.com/example/my-plugin.git --dry-run
  horneroctl plugin install https://github.com/example/my-plugin.git --yes
  horneroctl plugin install-local ./my-plugin --dry-run
  horneroctl plugin install-local ./my-plugin --yes
  horneroctl plugin remove example-plugin --dry-run
  horneroctl plugin remove example-plugin --yes
'
		}
		'plugin composition' {
			return 'Usage: horneroctl plugin composition [--edition <desktop|studio|gaming|server|agents>] [--json|--quiet]

Read the canonical extension composition manifest (composition.v1.json or
extensions-composition.yaml) and merge it with discovered system-bundled
and user-installed plugin receipts. Defaults to the edition recorded in
/usr/lib/hornero/system-profile.json (or desktop when unrecorded).

Examples:
  horneroctl plugin composition
  horneroctl plugin composition --edition gaming --json
  horneroctl plugin composition --edition server --json
'
		}
		'plugin action' {
			return 'Usage: horneroctl plugin action list [plugin-id] [--json|--quiet]\n       horneroctl plugin action check <plugin-id> <action> [arg] [--json|--quiet]\n       horneroctl plugin action run <plugin-id> <action> [arg] [--dry-run|--yes] [--json|--quiet]\n\nTyped capability broker for installed extensions: a closed\ncatalogue of narrow horneroctl actions, read-only separated from\nmutating. There is no generic or privileged shell action. A call\nruns only when the plugin is receipt-owned, enabled, and trusted,\nits manifest declares the action in capabilities.actions, and the\nABAC policy allows principal "plugin" (read-only preset: observe\nand read inside the plugin\'s own payload; mutations need an\nexplicit user policy rule). list and check never execute;\nmutating run calls also require --yes. Every run decision is\naudit-logged under XDG state (hornero/plugins/action.log).\n\nQML plugins are not sandboxed and manifest capabilities are\ndeclarations, not enforcement; this broker governs only calls\nmade through it.\n\nExamples:\n  horneroctl plugin action list\n  horneroctl plugin action list example-clock\n  horneroctl plugin action check example-clock system_info\n  horneroctl plugin action run example-clock plugin_file_read notes.txt\n  horneroctl plugin action run example-clock theme_set hornero-signal-day --dry-run\n'
		}
		'plugin install-local' {
			return 'Usage: horneroctl plugin install-local <dir> [--dry-run|--yes]\n\nValidate and install an inert plugin package from an existing local\ndirectory. No network is used and no plugin code is executed or\nenabled. Any symlinked path component or entry, and any .git directory at\nany depth, are refused. The receipt\nrecords the absolute local path as source and the payload SHA-256 as\nrevision. Third-party QML is inert data: it is not loaded or sandboxed.\n\nExamples:\n  horneroctl plugin install-local ./my-plugin --dry-run\n  horneroctl plugin install-local ./my-plugin --yes\n'
		}
		'plugin enable' {
			return 'Usage: horneroctl plugin enable <id> [--dry-run|--yes]\n\nMark a receipt-owned, installed plugin as runnable. The installed\npayload must still pass the static contract validator, or enabling\nfails and the plugin stays disabled. Plugins are disabled by\ndefault when installed. Enabled QML runs with your user privileges;\nit is not sandboxed.\n\nExamples:\n  horneroctl plugin enable example-clock --dry-run\n  horneroctl plugin enable example-clock --yes\n'
		}
		'plugin community' {
			return 'Usage: horneroctl plugin community list [--json|--quiet]\n\nFetch the HorneroOS/plugins repository, verify the detached Minisign signature\nagainst /etc/hornero/registry.pub, validate the strict index schema, and reject\nindex versions older than the highest version previously accepted by this user,\nand different index bytes reusing the same version.\nA registry signature proves publication, not code review or safety.\n\nThe command fails closed when the trusted key, signed index, or minisign is\nmissing or invalid. It records the accepted indexVersion and exact index SHA-256\nin XDG state.\n\nExamples:\n  horneroctl plugin community list\n  horneroctl plugin community list --json\n'
		}
		'plugin disable' {
			return 'Usage: horneroctl plugin disable <id> [--dry-run|--yes]\n\nMark a plugin as not runnable. The payload and receipt stay in\nplace; enable it again at any time.\n\nExamples:\n  horneroctl plugin disable example-clock --dry-run\n  horneroctl plugin disable example-clock --yes\n'
		}
		'plugin new' {
			return 'Usage: horneroctl plugin new <id> --name NAME --author AUTHOR --description TEXT --license MIT --dir PATH [--dry-run|--yes]

Create a static package scaffold that follows the Hornero Shell manifest contract.
The first version generates the MIT license text only. It writes files to a new
directory, refuses to overwrite existing paths, and never installs or loads QML.
Review the generated source before distribution; Quickshell QML is not sandboxed.

Examples:
  horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run
  horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --yes
'
		}
		'shell' {
			return 'Usage: horneroctl shell <status|ipc|preset|lock-process|start|stop|restart|logs> [options]

  status              Summarize shell session reachability
  lock-process <status|enable|disable>
                      Standalone supervised lock process (see
                      lock-process --help)
  ipc [--dry-run] -- <qs-args...>
                      Pass arguments through to `qs ipc`
  preset list [--full] List installed shell presets (read-only)
  preset current      Show the active preset (read-only)
  preset apply <name> [--dry-run|--yes]
                      Apply a shell preset (needs --yes)
  start [--dry-run|--yes]
                      Start the quickshell daemon (needs --yes)
  stop [--dry-run|--yes]
                      Stop the quickshell daemon (needs --yes)
  restart [--dry-run|--yes]
                      Restart the quickshell daemon: stop, wait, start
                      (needs --yes)
  logs [--lines N] [--dry-run]
                      Tail the shell log (read-only)

Options:
  --dry-run           Preview without changing anything
  --yes               Confirm a mutating action
  --lines N           Tail line count for logs (default 50)

Lifecycle notes: start refuses when the shell already runs and needs
the quickshell config dir; stop tries `quickshell kill` first, then
SIGKILL. Output goes to the shell log (HORNERO_SHELL_LOG_FILE);
binaries via HORNERO_QUICKSHELL_BIN / HORNERO_QS_BIN.

Preset apply validates the preset, resets owned settings in
shell.json, deep-merges, and updates the active-preset pointer
(atomically); quickshell reloads on shell.json change.

Examples:
  horneroctl shell status
  horneroctl shell lock-process status
  horneroctl shell lock-process enable --dry-run
  horneroctl shell ipc -- show
  horneroctl shell ipc --dry-run -- call bar toggleLauncher
  horneroctl shell preset list
  horneroctl shell preset current --json
  horneroctl shell preset apply cockpit --dry-run
  horneroctl shell preset apply cockpit --yes
  horneroctl shell start --dry-run
  horneroctl shell start --yes
  horneroctl shell restart --yes
  horneroctl shell logs --lines 100
'
		}
		'shell lock-process' {
			return 'Usage: horneroctl shell lock-process <status|enable|disable> [options]

  status              Shipped unit/lock.qml, unit enabled/active
                      state, delegation marker (read-only)
  enable [--dry-run|--yes]
                      Enable hornero-lock.service and set
                      HORNERO_EXTERNAL_LOCK=1 for future shell
                      starts, as one pair (rolls back on failure)
  disable [--dry-run|--yes]
                      Disable the unit and clear the marker

The standalone lock process (HorneroOS/shell#257) owns the session
lock in its own supervised quickshell instance, so a main-shell crash
or restart cannot strand the session without a lock surface. Enable
and disable refuse while the session is locked. The main shell is
never restarted here: it adopts the change at its next start.

Examples:
  horneroctl shell lock-process status
  horneroctl shell lock-process enable --dry-run
  horneroctl shell lock-process enable --yes
  horneroctl shell lock-process disable --yes
'
		}
		'shell preset' {
			return 'Usage: horneroctl shell preset <list|current|apply> [options]

  list [--full]       List installed shell presets (read-only);
                      --full prints the full entry array as JSON
                      (name, display, description, icon, glyph,
                      position, style, active) for the layout picker
  current             Show the active preset (read-only)
  apply <name> [--dry-run|--yes]
                      Apply a shell preset: validate, reset owned
                      settings in shell.json, deep-merge, update the
                      active-preset pointer (needs --yes). Unknown
                      names fail with close matches and write nothing

Preset sources: HORNERO_PRESETS_DIR, else user XDG data, followed by
packaged XDG config/data catalogues. User presets override packaged
presets by name. The active pointer lives under XDG state. Writes go to the canonical
hornero paths only (XDG_CONFIG_HOME/hornero/shell.json plus the state
pointer). Quickshell reloads on shell.json change, so no IPC is needed.

Examples:
  horneroctl shell preset list
  horneroctl shell preset current
  horneroctl shell preset list --full --json
  horneroctl shell preset apply cockpit --dry-run
  horneroctl shell preset apply cockpit --yes
'
		}
		'hypr' {
			return 'Usage: horneroctl hypr <animations|layout|monitors|workspace|plugins|windows|input|cursor> [options]

  animations        Animation profiles (list, current, set, next, restore)
  layout            Layout profiles (current, status, set, toggle, restore)
  monitors          Monitor arrangements (list, status, set)
  workspace         Next/prev workspace cycling (next, prev)
  plugins           Hyprland plugins (list, status, install)
  windows           Window geometry: gaps, border, rounding (status, set, restore)

Reads (list/current/status) never touch the compositor state;
mutations need --yes and --dry-run only previews. Plugin install
runs the idempotent hyprpm bootstrap (update, add, enable, reload)
for ScrollOverview; AUR-helper flows stay manual.

Examples:
  horneroctl hypr animations list
  horneroctl hypr animations set cozy --dry-run
  horneroctl hypr layout toggle --dry-run
  horneroctl hypr monitors status
  horneroctl hypr monitors set extend-right --dry-run
  horneroctl hypr workspace next --dry-run
  horneroctl hypr plugins status
  horneroctl hypr windows status
  horneroctl hypr windows set --gaps-in 5 --dry-run
'
		}
		'hypr animations' {
			return 'Usage: horneroctl hypr animations <list|current|set|next|restore> [options]

  list                List available profiles (read-only)
  current             Print the persisted profile (read-only)
  set <profile> [--dry-run]
                      Apply default|cozy|kawaii|cyberpunk|nature|minimal|vaporwave
                      live via hyprctl keywords (needs --yes)
  next [--dry-run]    Cycle to the next profile (needs --yes)
  restore [--dry-run] Re-apply the persisted profile (needs --yes)

Options:
  --ephemeral         Do not persist the selection to disk
  --dry-run           Preview the hyprctl invocations without running them
  --yes               Confirm a mutating action

Profiles come from hyprland.lua.d/animations[-<profile>].lua (Lua sessions)
or hyprland.conf.d/animations[-<profile>].conf under \$XDG_CONFIG_HOME/hypr
and /etc/xdg/hypr; the selection persists under \$XDG_STATE_HOME
(hornero/hypr/animations/current) and updates appearance-hyprland.lua.

Examples:
  horneroctl hypr animations list
  horneroctl hypr animations current
  horneroctl hypr animations set cozy --dry-run
  horneroctl hypr animations set cozy --yes
  horneroctl hypr animations next --yes
  horneroctl hypr animations restore --yes
'
		}
		'hypr layout' {
			return 'Usage: horneroctl hypr layout <current|status|set|toggle|restore> [options]

  current             Print the live layout, else persisted (read-only)
  status              Live layout, persisted pointer, backend state (read-only)
  set <layout> [--dry-run]
                      Apply scrolling|dwindle|master (needs --yes)
  toggle [--dry-run]  Flip scrolling to dwindle and back (needs --yes)
  restore [--dry-run] Re-apply the persisted layout (needs --yes)

Options:
  --ephemeral         Do not persist the selection to disk
  --dry-run           Preview the hyprctl invocations without running them
  --yes               Confirm a mutating action

The scrolling profile sets general:layout plus the scrolling tunables;
dwindle/master set one keyword. The selection persists under
\$XDG_STATE_HOME (hornero/hypr/layout/current).

Examples:
  horneroctl hypr layout status
  horneroctl hypr layout current
  horneroctl hypr layout set scrolling --dry-run
  horneroctl hypr layout set dwindle --yes
  horneroctl hypr layout toggle --yes
  horneroctl hypr layout restore --yes
'
		}
		'hypr windows' {
			return 'Usage: horneroctl hypr windows <status|set|restore|rules> [options]\n\n  status              Live gaps/border/rounding/blur/shadow/opacity/focus, else persisted (read-only)\n  set [flags] [--dry-run]\n                      Apply any subset (needs --yes); omitted\n                      flags keep their current values\n  restore [--dry-run] Re-apply the persisted settings (needs --yes)\n  rules list          List user window rules (read-only)\n  rules add --match class|title --pattern RE --effect float|pin [--yes]\n                      Add a user window rule (user rules file;\n                      applies on Hyprland reload/restart)\n  rules remove --name NAME [--yes]\n                      Remove a user window rule\n\nOptions:\n  --gaps-in <n>         Inner gap 0-100 (default 5)\n  --gaps-out <n>        Outer gap 0-200 (default 20)\n  --border-size <n>     Border width 0-20 (default 2)\n  --rounding <n>        Corner rounding 0-60 (default 10)\n  --rounding-power <f>  Corner squircle power 1.0-10.0 (default 2.0)\n  --blur <on|off>       Enable or disable blur (on|off|true|false)\n  --blur-size <n>       Blur kernel size 0-30 (default 8)\n  --blur-passes <n>     Blur passes 0-10 (default 3)\n  --shadow <on|off>     Enable or disable shadows (on|off|true|false)\n  --shadow-range <n>    Shadow range 0-100 (default 12)\n  --active-opacity <f>  Active window opacity 0.1-1.0 (default 1.0)\n  --inactive-opacity <f> Inactive window opacity 0.1-1.0 (default 1.0)\n  --follow-mouse <n>    Focus follows mouse 0-2 (default 1)\n  --ephemeral           Do not persist the settings to disk\n  --dry-run             Preview without running\n  --yes                 Confirm a mutating action\n\nGeometry and decoration apply live and persist under \$XDG_STATE_HOME\n(hornero/hypr/windows/current) and appearance-hyprland.lua so reloads\npreserve them. Rules live in the user window-rules overlay.\nHyprland only; Niri uses its own native window configuration.\n\nExamples:\n  horneroctl hypr windows status\n  horneroctl hypr windows set --gaps-in 8 --rounding 14 --blur on --yes\n  horneroctl hypr windows rules add --match class --pattern kitty --effect float --yes\n  horneroctl hypr windows restore --yes\n'
		}
		'hypr cursor' {
			return 'Usage: horneroctl hypr cursor <status|set|restore> [options]\n\n  status              Cursor theme and size with its source (read-only)\n  set --size N [--dry-run] [--yes]\n                      Set the cursor size 8-96 via hyprctl\n                      setcursor; persists for restore\n  restore [--dry-run] [--yes]\n                      Re-apply the persisted cursor size\n\nHyprland does not expose the live cursor size back; status\nreports the persisted size, else XCURSOR_SIZE, else 24, and\nnames the source. Session apps read XCURSOR_SIZE at start.\n\nExamples:\n  horneroctl hypr cursor status\n  horneroctl hypr cursor set --size 32 --yes\n  horneroctl hypr cursor restore --yes\n'
		}
		'hypr input' {
			return 'Usage: horneroctl hypr input <status|set|restore> [options]\n\n  status              Live pointer/keyboard settings, else persisted (read-only)\n  set [flags] [--dry-run]\n                      Apply any subset of the settings (needs --yes);\n                      omitted flags keep their current values\n  restore [--dry-run] Re-apply the persisted settings (needs --yes)\n\nOptions:\n  --sensitivity <f>   Pointer sensitivity -1.0..1.0 (default 0)\n  --accel-profile <p> Acceleration profile: adaptive or flat\n  --repeat-rate <n>   Key repeat rate 1-100 (default 50)\n  --repeat-delay <n>  Key repeat delay ms 100-2000 (default 300)\n  --natural-scroll <b>\n                      Touchpad natural scroll: true or false\n  --tap-to-click <b>  Touchpad tap-to-click: true or false\n  --ephemeral         Do not persist the settings to disk\n  --dry-run           Preview the hyprctl invocations without running them\n  --yes               Confirm a mutating action\n\nApplied through hyprctl keyword and persisted under\n\\$XDG_STATE_HOME (hornero/hypr/input/current) for restore.\nHyprland only; on other compositors status reports the\npersisted values and set fails honestly.\n\nExamples:\n  horneroctl hypr input status\n  horneroctl hypr input set --sensitivity 0.2 --repeat-rate 40 --yes\n  horneroctl hypr input restore --yes\n'
		}
		'hypr monitors' {
			return 'Usage: horneroctl hypr monitors <list|status|set> [options]

  list                List monitors from hyprctl (read-only)
  status              Internal/external split and backend state (read-only)
  set <mode> [--dry-run]
                      Apply one arrangement (needs --yes):
                      internal-only, external-only, extend-right,
                      extend-left, extend-above, extend-below, mirror,
                      disable-external

Options:
  --dry-run           Preview the hyprctl invocations without running them
  --yes               Confirm a mutating action

Internal is the first eDP* monitor (else the first entry); external
is the first non-eDP monitor (else the second entry). Extend modes
place displays using live geometry from `hyprctl monitors -j`.

Examples:
  horneroctl hypr monitors list
  horneroctl hypr monitors status
  horneroctl hypr monitors set extend-right --dry-run
  horneroctl hypr monitors set mirror --yes
  horneroctl hypr monitors set internal-only --yes
'
		}
		'hypr workspace' {
			return 'Usage: horneroctl hypr workspace <next|prev> [--dry-run|--yes]

  next [--dry-run]    Switch to the next workspace, wrapping (needs --yes)
  prev [--dry-run]    Switch to the previous workspace, wrapping (needs --yes)

Options:
  --dry-run           Preview the i3-msg invocation without running it
  --yes               Confirm a mutating action

Backend: i3-msg (HORNERO_I3_MSG_BIN). Order comes from the ordered
`set \$WS` names in the i3 config, the focused workspace from
get_workspaces; the target wraps around at either end.

Examples:
  horneroctl hypr workspace next --dry-run
  horneroctl hypr workspace next --yes
  horneroctl hypr workspace prev --yes
'
		}
		'hypr plugins' {
			return 'Usage: horneroctl hypr plugins <list|status|install> [options]

  list                Print the hyprpm plugin list (read-only)
  status              hyprpm presence plus ScrollOverview installed/enabled
                      (read-only, never fails)
  install [--force|--no-update] [--dry-run|--yes]
                      Idempotent ScrollOverview bootstrap via hyprpm
                      (update, add, enable, reload; needs --yes)

Backend: hyprpm (HORNERO_HYPRPM_BIN). --force rebuilds the hyprpm
headers; --no-update skips the header update for the fast
autostart path (reload still runs).

Examples:
  horneroctl hypr plugins status
  horneroctl hypr windows status
  horneroctl hypr windows set --gaps-in 5 --dry-run
  horneroctl hypr plugins list
  horneroctl hypr plugins status --json
  horneroctl hypr plugins install --dry-run
  horneroctl hypr plugins install --yes
  horneroctl hypr plugins install --yes --no-update
'
		}
		'displays' {
			return 'Usage: horneroctl displays <status|persist|profile> [options]

  status              Inspect live Hyprland/Niri outputs (modes, VRR/HDR, transform),
                      drop-in include state, topology key, and profiles (read-only)
  persist [--spec-json <json> | --spec-file <path>] [--dry-run] [--yes]
                      Write compositor-native drop-in (hyprland.lua.d/monitors-user.lua,
                      hyprland.conf.d/monitors-user.conf, or niri/outputs-user.kdl)
                      non-destructively without mutating config.kdl
  profile <subcmd>    Manage topology-matched named profiles in display-profiles.json
                      (list, show, save, apply, match, delete)

Examples:
  horneroctl displays status --json
  horneroctl displays persist --dry-run
  horneroctl displays profile list --json
  horneroctl displays profile save desk --name "Desk" --dry-run
  horneroctl displays profile apply desk --persist --dry-run
  horneroctl displays profile match --json
'
		}
		'displays persist' {
			return 'Usage: horneroctl displays persist [--spec-json <json> | --spec-file <path>] [--dry-run] [--yes] [--json]

Render and atomically write the compositor-native monitor drop-in:
  - Hyprland Lua:  \$XDG_CONFIG_HOME/hypr/hyprland.lua.d/monitors-user.lua
  - Hyprland Conf: \$XDG_CONFIG_HOME/hypr/hyprland.conf.d/monitors-user.conf
  - Niri KDL:      \$XDG_CONFIG_HOME/niri/outputs-user.kdl (never mutates config.kdl)

Examples:
  horneroctl displays persist --dry-run
  horneroctl displays persist --yes --json
  horneroctl displays persist --spec-file ./outputs.json --dry-run
'
		}
		'displays profile' {
			return 'Usage: horneroctl displays profile <list|show|save|apply|match|delete> [options]

  list                List saved display profiles (read-only)
  show <id>           Show one saved profile JSON (read-only)
  save <id> [--name <label>] [--spec-json <json> | --spec-file <path>] [--dry-run] [--yes]
                      Save live outputs (or spec) and topology key (needs --yes)
  apply <id> [--persist] [--dry-run] [--yes]
                      Apply profile live via Hyprland/Niri + optional drop-in persist (needs --yes)
  match               Find profiles matching current connected topologyKey (read-only)
  delete <id> [--dry-run] [--yes]
                      Remove a saved profile (needs --yes)

Examples:
  horneroctl displays profile list --json
  horneroctl displays profile show desk --json
  horneroctl displays profile save desk --name "Desk Dual" --dry-run
  horneroctl displays profile apply desk --persist --dry-run
  horneroctl displays profile match --json
  horneroctl displays profile delete desk --dry-run
'
		}
		'wallpaper' {
			return 'Usage: horneroctl wallpaper <set|current|discover|download|thumb> [options]

  set <path> [--dry-run]    Set the wallpaper image (needs --yes)
  current [path]            Print the current wallpaper path (read-only)
  discover <query> [opts]   Search optional public wallpaper APIs (wikimedia|wallhaven|aic|nasa|met|all)
  download <url> [opts]     Download an allowlisted HTTPS wallpaper image (needs --yes)
  thumb <url> [opts]        Cache an allowlisted HTTPS thumbnail under \$XDG_CACHE_HOME

Local `set` and `current` are 100% offline and use the canonical Hornero
wallpaper pointer, which the shell watches. `set` replaces it atomically
and refreshes the lock backdrop; it never changes a colour (themes own all
colours). `discover`, `download`, and `thumb` only contact the network when invoked
(cached hits stay offline; `HORNERO_WALLPAPER_OFFLINE=1` blocks remote calls).

Mutations need --yes; --dry-run only previews.

Examples:
  horneroctl wallpaper current
  horneroctl wallpaper current --json
  horneroctl wallpaper set ~/wall.jpg --dry-run
  horneroctl wallpaper set ~/wall.jpg --yes
  horneroctl wallpaper discover "mountain landscape" --json
  horneroctl wallpaper discover "andes" --source all --page 1 --json
  horneroctl wallpaper discover "minimal dark" --source wallhaven --min-width 1920 --json
  horneroctl wallpaper download https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg --dry-run
  horneroctl wallpaper thumb https://www.artic.edu/iiif/2/12345/full/640,/0/default.jpg --dry-run
'
		}
		'wallpaper discover' {
			return 'Usage: horneroctl wallpaper discover <query> [--source wikimedia|wallhaven|aic|nasa|met|all] [--limit N] [--min-width W] [--color HEX] [--page N|--offset N] [--no-cache] [--dry-run] [--json]

Optional, privacy-respecting, zero-API-key wallpaper search. Local wallpaper
commands (`set`, `current`) never touch the network; `discover` only runs
when explicitly invoked and caches fresh results for 300s under
\$XDG_CACHE_HOME/hornero/wallpaper-discover/.

  --source <src>    wikimedia (default), wallhaven (SFW purity=100), aic (CC0),
                    nasa (Public Domain), met (CC0), or all (balanced CC0/open)
  --limit <N>       Maximum results to return (1..50, default 20)
  --min-width <W>   Minimum image width in pixels (dimensionless sources kept)
  --color <HEX>     Optional 6-digit hex colour filter (e.g. ff5500, wallhaven)
  --page <N>        1-based result page (1..1000, mutually exclusive with --offset)
  --offset <N>      0-based result offset (0..10000, mutually exclusive with --page)
  --no-cache        Bypass discovery cache read for this query
  --dry-run         Preview the API query URL without touching the network

Note: Wallhaven search omits per-uploader license metadata (`license: Unknown`);
verify uploader terms at `source_url`. Rate limits (HTTP 429) honour `Retry-After`
inside a 10s aggregate budget.

Examples:
  horneroctl wallpaper discover "andes mountains" --json
  horneroctl wallpaper discover "patagonia" --source all --limit 12 --json
  horneroctl wallpaper discover "starry night" --source aic --page 2 --json
  horneroctl wallpaper discover "nebula" --source nasa --json
  horneroctl wallpaper discover "abstract" --source wallhaven --color 1e1e2e --json
  horneroctl wallpaper discover "night sky" --dry-run
'
		}
		'wallpaper download' {
			return 'Usage: horneroctl wallpaper download <url> [--name <slug>] [--dest <dir>] [--dry-run|--yes] [--json]

Download a discovered wallpaper over HTTPS into \$XDG_DATA_HOME/hornero/wallpapers/discovered/
(falling back to ~/.local/share/hornero/wallpapers/discovered/; override root
with HORNERO_WALLPAPERS_DIR or pass --dest). Enforces strict HTTPS-only URLs,
an allowed-host allowlist (upload.wikimedia.org, w.wallhaven.cc, th.wallhaven.cc,
www.artic.edu, images-assets.nasa.gov, images.metmuseum.org),
a 25 MiB size cap, no automatic redirects, and PNG/JPEG/WebP magic-byte verification.

  --name <slug>     Optional safe filename slug (no path separators or ..)
  --dest <dir>      Destination directory (defaults to \$XDG_DATA_HOME/hornero/wallpapers/discovered)
  --dry-run         Validate URL/paths and preview without downloading
  --yes             Confirm writing the downloaded file to disk

Examples:
  horneroctl wallpaper download https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg --dry-run
  horneroctl wallpaper download https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg --name mountain --yes --json
'
		}
		'wallpaper thumb' {
			return 'Usage: horneroctl wallpaper thumb <url> [--dry-run] [--json]

Fetch and cache an allowlisted HTTPS thumbnail locally under
\$XDG_CACHE_HOME/hornero/wallpaper-thumbs/ (override with HORNERO_WALLPAPER_THUMB_CACHE_DIR).
Cache hits return immediately with zero network calls; cache misses download
without redirects under a 10s timeout, 4 MiB cap, PNG/JPEG/WebP magic-byte check,
and bounded eviction (256 entries / 64 MiB).

  --dry-run         Validate URL and preview cache target without downloading

Examples:
  horneroctl wallpaper thumb https://www.artic.edu/iiif/2/12345/full/640,/0/default.jpg --dry-run
  horneroctl wallpaper thumb https://www.artic.edu/iiif/2/12345/full/640,/0/default.jpg --json
'
		}
		'mode' {
			return "Usage: horneroctl mode <list|get|set|reset|status> [options]

Experience modes (RFC 0001 section 5a): focus, everyday (default),
signal, gaming, studio. The running shell owns the mode and its state;
every verb asks it through `qs ipc call experience`. When the shell is
not running the command explains that, exits 1, and reports nothing:
no state is guessed and no state file is written.

  list                  The five modes, the active one marked [--json]
  get                   Print the active mode id
  set <mode>            Switch mode [--dry-run]; needs no --yes, undo
                        with another set
  reset                 Restore the factory Everyday mode, Cockpit
                        layout and Signal Night theme [--dry-run] [--yes]
  status                Active mode, previous, source, auto-switch flag
                        and the active mode's instrument deck

`reset` keeps per-mode customisations (Control Center > Experience).

Examples:
  horneroctl mode list
  horneroctl mode get --json
  horneroctl mode set signal --dry-run
  horneroctl mode set gaming
  horneroctl mode reset --dry-run
  horneroctl mode status --json
"
		}
		'mode list' {
			return 'Usage: horneroctl mode list [--json]

List focus, everyday, signal, gaming and studio with the active mode
marked and any customised fields. Needs the running shell.

Examples:
  horneroctl mode list
  horneroctl mode list --json
'
		}
		'mode get' {
			return 'Usage: horneroctl mode get [--json]

Print the active experience mode id. Needs the running shell.

Examples:
  horneroctl mode get
  horneroctl mode get --json
'
		}
		'mode set' {
			return 'Usage: horneroctl mode set <focus|everyday|signal|gaming|studio> [--dry-run]

Switch the experience mode through the running shell
(`qs ipc call experience set <mode>`, recorded as source cli).
Unknown names exit 2. The previous mode stays available for a one-step
return; no --yes is needed. --dry-run previews without the shell.

Examples:
  horneroctl mode set signal --dry-run
  horneroctl mode set focus
  horneroctl mode set everyday
'
		}
		'mode reset' {
			return "Usage: horneroctl mode reset [--dry-run] [--yes]

Restore the factory experience: Everyday mode, the Cockpit layout preset
and the Signal Night theme. Per-mode customisations and the user's
shell.json overrides are not deleted. Needs the running shell and --yes
(layout presets rewrite bars); --dry-run previews.

Examples:
  horneroctl mode reset --dry-run
  horneroctl mode reset --yes
"
		}
		'mode status' {
			return "Usage: horneroctl mode status [--json]

Read-only: active mode, previous mode, change source, whether
automatic fullscreen-game switching is enabled, the state file path
and the active mode's instrument deck (as the shell exposes it).
Needs the running shell.

Examples:
  horneroctl mode status
  horneroctl mode status --json
"
		}
		'welcome' {
			return 'Usage: horneroctl welcome <status|set-show-on-login|mark-seen|open|reset|preview-tx> [options]

Hornero-wide first-login onboarding state (docs/PATH_CONTRACT.md).
The state file is the single source of truth every frontend reads;
the Shell never shells out for it at startup.

  status                        Show the current state (read-only)
  set-show-on-login <bool>      Opt in/out of login-time Welcome [--dry-run] [--yes]
  mark-seen [--revision <r>]    Record content revision as seen [--dry-run] [--yes]
  open [page]                   Ask the shell to open Welcome [--dry-run]
  reset                         Restore defaults (show on login) [--dry-run] [--yes]
  preview-tx ...                Manage welcome-preview-tx.json single-writer state

Mutations need --yes; --dry-run only previews. An explicit opt-out
always wins, even when content is updated.

Examples:
  horneroctl welcome status
  horneroctl welcome status --json
  horneroctl welcome set-show-on-login false --dry-run
  horneroctl welcome set-show-on-login false --yes
  horneroctl welcome mark-seen --dry-run
  horneroctl welcome open --dry-run
  horneroctl welcome reset --dry-run
  horneroctl welcome preview-tx status
'
		}
		'welcome status' {
			return 'Usage: horneroctl welcome status [--json]

Show the Welcome state (read-only): whether Welcome opens at login,
which content revision shipped vs was seen, and the state file path.
Missing or malformed state behaves as defaults (first login shows).

Examples:
  horneroctl welcome status
  horneroctl welcome status --json
'
		}
		'welcome set-show-on-login' {
			return 'Usage: horneroctl welcome set-show-on-login <true|false> [--dry-run] [--yes]

Opt in or out of login-time Welcome. Idempotent: setting the current
value succeeds without rewriting the file.

Examples:
  horneroctl welcome set-show-on-login false --dry-run
  horneroctl welcome set-show-on-login false --yes
  horneroctl welcome set-show-on-login true --yes
'
		}
		'welcome mark-seen' {
			return 'Usage: horneroctl welcome mark-seen [--revision <r>] [--dry-run] [--yes]

Record a content revision as seen (defaults to the shipped revision)
and refresh open timestamps. Never flips showOnLogin.

Examples:
  horneroctl welcome mark-seen --dry-run
  horneroctl welcome mark-seen --yes
  horneroctl welcome mark-seen --revision p1 --yes
'
		}
		'welcome open' {
			return 'Usage: horneroctl welcome open [page] [--dry-run]

Ask a running Hornero Shell to open Welcome (optional page id) via
`qs ipc call welcome open`. Needs no --yes; --dry-run previews.

Examples:
  horneroctl welcome open --dry-run
  horneroctl welcome open navigate
'
		}
		'welcome reset' {
			return 'Usage: horneroctl welcome reset [--dry-run] [--yes]

Restore defaults (show on login). The only path back to auto-show;
content updates never flip the flag.

Examples:
  horneroctl welcome reset --dry-run
  horneroctl welcome reset --yes
'
		}
		'welcome preview-tx' {
			return 'Usage: horneroctl welcome preview-tx <status|begin|update|commit|revert|clear|write> [options]

Single-writer contract for \$XDG_STATE_HOME/hornero/welcome-preview-tx.json
(tolerating pre-2.0.0 recovery payloads without personality/experienceMode).

  status                        Read preview-tx state (read-only)
  begin [--theme T ...]         Begin transaction [--dry-run] [--yes]
  update [--personality P ...]  Update staged preview fields [--dry-run] [--yes]
  commit | revert | clear       Finish or clear transaction [--dry-run] [--yes]
  write <json> | --payload J    Validate and write raw tx JSON [--dry-run] [--yes]

Examples:
  horneroctl welcome preview-tx status
  horneroctl welcome preview-tx begin --personality cozy --dry-run
  horneroctl welcome preview-tx update --personality signal --experience signal --yes
  horneroctl welcome preview-tx revert --yes
'
		}
		'nest' {
			return 'Usage: horneroctl nest <list|show|export|apply> [options]

Portable, data-only Hornero Nests (desktop composition presets).
Validates every field against strict allowlists with zero code
execution; `apply` creates an atomic snapshot backup first.

  list                          List starter & user Nests (read-only)
  show <id>                     Inspect one Nest (read-only)
  export <file>                 Export current look as a Nest [--dry-run] [--yes]
  apply <id|file>               Apply a Nest atomically [--dry-run] [--yes]

Examples:
  horneroctl nest list
  horneroctl nest list --json
  horneroctl nest show cozy-desktop
  horneroctl nest export my-nest.json --dry-run
  horneroctl nest apply cozy-desktop --dry-run
'
		}
		'nest list' {
			return 'Usage: horneroctl nest list [--json]

List valid Nests across \$XDG_CONFIG_HOME/hornero/nests,
/usr/share/hornero/nests, and ../config/profiles/nests.

Examples:
  horneroctl nest list
  horneroctl nest list --json
'
		}
		'nest show' {
			return 'Usage: horneroctl nest show <id> [--json]

Validate and display one Nest by id (or file path).

Examples:
  horneroctl nest show cozy-desktop
  horneroctl nest show cozy-desktop --json
'
		}
		'nest export' {
			return 'Usage: horneroctl nest export <file> [--id ID] [--name NAME] [--dry-run] [--yes]

Export the current theme, personality, layout preset, workspace face,
experience mode, and wallpaper as a portable Nest JSON file.

Examples:
  horneroctl nest export my-nest.json --dry-run
  horneroctl nest export my-nest.json --yes
'
		}
		'nest apply' {
			return 'Usage: horneroctl nest apply <id|file> [--dry-run] [--yes]

Strictly validate a Nest against allowlisted fields/values, create an
atomic snapshot backup, and apply theme, layoutPreset, personality,
workspaceFace, and experienceMode.

Examples:
  horneroctl nest apply cozy-desktop --dry-run
  horneroctl nest apply cozy-desktop --yes
'
		}
		else {
			return none
		}
	}
}
