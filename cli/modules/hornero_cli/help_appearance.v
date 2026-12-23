module hornero_cli

fn appearance_command_help(name string) ?string {
	match name {
		'appearance' {
			return 'Usage: horneroctl appearance <status|sync|doctor|set-*|theme|personality|fonts|chromatic|scheme|colors|night-mode|gtk|hyprlock|hyprland> [options]

  status              Show the selected theme, mode, wallpaper and GTK (read-only)
  sync [--dry-run]    Migrate retired theme selections once, then rewrite
                      the live scheme and derived files (needs --yes)
  doctor              Check scheme validity, IBM Plex fonts and derived
                      files (read-only)
  set-wallpaper <path> [--dry-run]
                      Set the wallpaper; colours never change (needs --yes)
  set-gtk <theme> [--dry-run]
                      Set the GTK theme, keep live policy (needs --yes)
  set-icons <theme> [--dry-run]
                      Set the icon theme (needs --yes)
  set-gtk-color-scheme <policy> [--dry-run]
                      Set the GTK color-scheme policy (needs --yes)
  sync-qt [--dry-run] Re-render the live theme into qt6ct/qt5ct and the KDE
                      colour scheme (needs --yes); backs up stale configs
  set-qt <toolkit>=<follow|force|off> [--dry-run]
                      toolkit: qt6ct|qt5ct|kde. Policy: follow (default), force (take
                      over a custom palette), off (never touch) (needs --yes)
  theme ...           Hornero Signal theme packs (list, show, get, apply, set)
  personality ...     Visual personality layer & full-stack propagation (get, set)
  fonts ...           Unified UI/monospace font sync across GTK, gsettings, Qt (status, set)
  chromatic ...       Hornero Chromatic: palettes generated from a wallpaper,
                      image or seed colours (status, preview, apply, follow,
                      rollback, off, save, ...)
  scheme ...          Live scheme state (status, current)
  colors ...          Smart-color files from the live scheme (status,
                      generate, concept, export)
  night-mode ...      Display temperature (status, toggle, on, off,
                      status-icon, status-text, backends)
  gtk ...             GTK themes (list, current, apply, set-icons,
                      color-scheme, sync-color-scheme, theme, auto,
                      icons, info)
  hyprlock [--dry-run] Regenerate colors-hyprlock.conf (needs --yes)
  hyprland [--dry-run] Regenerate colors-hyprland.lua (needs --yes)

Colours come only from the selected schema-v2 theme. Applying one
atomically writes \$XDG_STATE_HOME/hornero/signal/scheme.json (the
file the shell watches) plus the Hyprland, hyprlock, Alacritty,
Ghostty, Witty, btop and Cava colour files, and switches the kitty theme
include. Wallpapers never recolour. External tools (gsettings,
hyprctl, quickshell IPC, night-mode tools) keep HORNERO_*_BIN
overrides.

Options:
  --dry-run           Preview without changing anything
  --yes               Confirm a mutating action

Examples:
  horneroctl appearance status
  horneroctl appearance sync --dry-run
  horneroctl appearance sync --yes
  horneroctl appearance doctor
  horneroctl appearance sync-qt --dry-run
  horneroctl appearance set-qt qt6ct=off --yes
  horneroctl appearance theme list
  horneroctl appearance theme apply hornero-signal-night --yes
  horneroctl appearance personality get
  horneroctl appearance personality set cozy --yes
  horneroctl appearance scheme status
  horneroctl appearance colors status --dry-run
  horneroctl appearance night-mode status
  horneroctl appearance gtk list
  horneroctl appearance hyprlock --dry-run
  horneroctl appearance hyprland --dry-run
'
		}
		'appearance theme' {
			return 'Usage: horneroctl appearance theme <list|show|get|apply|set> [options]

  list [--full]       List installed Hornero Signal themes (read-only);
                      --full prints every pack manifest as a JSON
                      array (id, name, mode, wallpapers, gtk…)
                      for the launcher
  show <id>           Show one theme pack (read-only)
  get [--dry-run]     Show the selected theme and where it comes from
                      (read-only)
  apply <id> [--wallpaper <path>] [--dry-run]
                      Apply a schema-v2 theme pack (needs --yes)
  set <hornero-signal-night|hornero-signal-day|hornero-signal-contrast> [--dry-run]
                      Switch the built-in theme atomically (needs --yes)

Pack source: HORNERO_THEMES_DIR, else the XDG data catalogue
(hornero/themes). Only schema-v2 packs (palette roles + 16-colour
terminal) are listed or applied. apply writes the live scheme
(\$XDG_STATE_HOME/hornero/signal/scheme.json) atomically, then the
Hyprland/hyprlock/terminal colours, persists the selection in the
appearance state and shell.json, and applies GTK. Retired ids (hornero-dark,
hornero-light, hornero-199x, neon-city, vapor-dreams, soft-morning,
warm-sunset) are rejected with their replacement; persisted selections migrate once via
`appearance sync --yes`. set verifies scheme and GTK agree
(best-effort rollback to the previous built-in theme on failure).

Examples:
  horneroctl appearance theme list
  horneroctl appearance theme list --full --json
  horneroctl appearance theme show hornero-signal-night
  horneroctl appearance theme get
  horneroctl appearance theme apply hornero-signal-day --dry-run
  horneroctl appearance theme apply hornero-signal-day --yes
  horneroctl appearance theme set hornero-signal-night --dry-run
  horneroctl appearance theme set hornero-signal-contrast --yes
'
		}
		'appearance personality' {
			return 'Usage: horneroctl appearance personality <get|set> [<id>] [--shell-only] [--dry-run] [--yes] [--json]

Manage the visual personality layer in shell.json (`appearance.personality`)
and propagate full-stack atmosphere, Hyprland geometry/blur/shadow/animations,
GTK3/GTK4 personality CSS, Hyprlock rounding, and Kitty padding.
Supported IDs: cozy, signal, kawaii, quiet, neo, arcade.

  get                 Read the active personality (read-only)
  set <id>            Write shell.json and propagate full-stack (needs --yes)

Options:
  --shell-only        Only update appearance.personality in shell.json
  --dry-run           Preview without changing anything
  --yes               Confirm mutation

Examples:
  horneroctl appearance personality get
  horneroctl appearance personality get --json
  horneroctl appearance personality set signal --dry-run
  horneroctl appearance personality set kawaii --yes
  horneroctl appearance personality set cozy --shell-only --yes
'
		}
		'appearance fonts' {
			return 'Usage: horneroctl appearance fonts <status|set> [--sans <name>] [--mono <name>] [--size <pt>] [--dry-run] [--yes] [--json]

Synchronize UI sans-serif and monospace fonts across gsettings,
GTK3/GTK4 settings.ini, and qt6ct/qt5ct [Fonts].

  status              Show the active sans, mono, and point size (read-only)
  set                 Update fonts across GTK, gsettings, and Qt (needs --yes)

Options:
  --sans <name>       UI sans-serif font family (e.g. "IBM Plex Sans")
  --mono <name>       Monospace font family (e.g. "IBM Plex Mono")
  --size <pt>         Font size in points (6-72)
  --dry-run           Preview without changing anything
  --yes               Confirm mutation

Examples:
  horneroctl appearance fonts status
  horneroctl appearance fonts set --sans "IBM Plex Sans" --mono "IBM Plex Mono" --size 11 --dry-run
  horneroctl appearance fonts set --sans "Inter" --size 10 --yes
'
		}
		'appearance scheme' {
			return 'Usage: horneroctl appearance scheme <status|current> [options]

  status              Show the selected theme, live mode, scheme file
                      validity and GTK policy (read-only)
  current             Print the theme id and mode, one per line (read-only)

State source: \$XDG_STATE_HOME/hornero/signal/scheme.json (live
scheme) and \$XDG_STATE_HOME/hornero/scheme/state.json (selection
and GTK policy).

Examples:
  horneroctl appearance scheme status
  horneroctl appearance scheme status --json
  horneroctl appearance scheme current
'
		}
		'appearance colors' {
			return 'Usage: horneroctl appearance colors <status|generate|concept|export> [options]

  status [--dry-run]  Preview the smart concepts of the live scheme (read-only)
  generate [--dry-run]
                      Rewrite the smart-color files from the live
                      scheme (needs --yes)
  concept <name>      Resolve one concept to a hex colour (read-only)
  export              Print shell variables for every concept (read-only)

Every concept maps to a Hornero Signal role (error=alert,
accent=signal, info=cue, success=phosphor, …) or the theme terminal
palette; nothing is synthesised.

Examples:
  horneroctl appearance colors status
  horneroctl appearance colors status --dry-run
  horneroctl appearance colors generate --dry-run
  horneroctl appearance colors generate --yes
  horneroctl appearance colors concept error
  horneroctl appearance colors export
'
		}
		'appearance chromatic' {
			return 'Usage: horneroctl appearance chromatic <verb> [options]

Hornero Chromatic derives a complete Hornero Signal palette from the wallpaper,
an image or seed colours (engine: hornero-chromatic, shipped with hornero-shell).
Every palette is re-validated against the contrast gates before anything is
written; apply is transactional (snapshot, atomic writes, restore on failure).

  status                 Active palette, follow policy, helper, snapshots (read-only)
  analyze [--source image:PATH]
                         What the engine sees in the image (read-only)
  preview [request]      Generate and validate; writes nothing
  apply [request] [--no-persist] [--dry-run] [--yes]
                         Apply Chromatic; --no-persist keeps appearance.chromatic
  follow [--dry-run] [--yes]
                         Regenerate for the current wallpaper when Chromatic is
                         active and follow is auto (no-op otherwise)
  rollback [--steps N] [--dry-run] [--yes]
                         Restore the state N applies back (default 1)
  history                Snapshots (newest 10)
  off [--dry-run] [--yes]
                         Leave Chromatic: apply the fallback theme for the mode
  variants               Variants the engine offers
  doctor                 Helper, ffmpeg, templates, state, lock (read-only)
  list                   Saved palettes
  save --id ID --name NAME [--force] [--dry-run] [--yes]
                         Save the live palette as a user theme
  rename ID --name NAME [--yes]   Rename a saved palette
  delete ID [--yes]               Delete a saved palette
  export [--id ID] [--name NAME] [--output FILE]
                         Print or write the live palette as a theme document
  import FILE [--id ID] [--force] [--dry-run] [--yes]
                         Install a theme document as a saved palette (gated)
  templates list | render [--name N | --all] | check FILE
                         Config-owned app templates (GTK, Qt, kitty, foot, ...)

Request flags (override shell.json appearance.chromatic):
  --source wallpaper|image:PATH|seed|house   --seed #RRGGBB (up to 2)
  --variant V  --mode auto|dark|light  --contrast auto|standard|boosted|maximum
  --depth standard|deep  --chroma 0.5..1.5  --hue-shift -180..180

Error codes (--json): chromatic.engine-missing, .source-unreadable, .gates-failed,
.locked, .write-failed, .state-corrupt, .template-invalid.

Examples:
  horneroctl appearance chromatic preview --seed "#D98A3A"
  horneroctl appearance chromatic apply --variant vibrant --dry-run
  horneroctl appearance chromatic apply --yes
  horneroctl appearance chromatic rollback --yes
  horneroctl appearance chromatic save --id amber-dusk --name "Amber dusk" --yes
'
		}
		'appearance night-mode' {
			return 'Usage: horneroctl appearance night-mode <status|toggle|on|off|set|schedule|override|sync|status-icon|status-text|backends> [options]

  status [--dry-run]  Show whether the temperature backend is active, solar phase, and override state (read-only)
  toggle [--dry-run]  Toggle night mode; sets overrideUntilMs when a schedule is active (needs --yes)
  on [--dry-run] [--temperature <K>] [--scheduled]
                      Force enable night mode (needs --yes)
  off [--dry-run] [--scheduled]
                      Force disable night mode (needs --yes)
  set [--temperature <K>] [--day-temp <K>] [--night-temp <K>] [--dry-run]
                      Store Kelvin temperatures (1000-6500); reapplies immediately (needs --yes)
  schedule [status]   Show the stored schedule (read-only)
  schedule set --from <HH:MM> --to <HH:MM> [--dry-run]
                      Enforce fixed window with systemd user timers and apply now (needs --yes)
  schedule solar [--lat <deg> --lon <deg>] [--day-temp <K>] [--night-temp <K>] [--dry-run]
                      Enable pure-V NOAA solar circadian schedule with zero network calls (needs --yes)
  schedule clear [--dry-run]
                      Remove the schedule and its timers (needs --yes)
  override [status]   Show manual override state (read-only)
  override resume [--dry-run]
                      Clear manual override and re-apply active schedule (needs --yes)
  sync [--scheduled] [--dry-run]
                      Evaluate and apply current schedule (honors override when --scheduled) (needs --yes)
  status-icon         Bar icon for the current state (read-only)
  status-text         Bar tooltip for the current state (read-only)
  backends            List available backends (read-only)

Native: pure-V NOAA solar ephemeris, XDG state night_mode.json, plus
redshift/gammastep/wlsunset/xrandr backends (HORNERO_REDSHIFT_BIN and friends).

Examples:
  horneroctl appearance night-mode status --json
  horneroctl appearance night-mode status --dry-run
  horneroctl appearance night-mode toggle --dry-run
  horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --dry-run
  horneroctl appearance night-mode override resume --dry-run
  horneroctl appearance night-mode sync --scheduled --dry-run
  horneroctl appearance night-mode backends
'
		}
		'appearance gtk' {
			return 'Usage: horneroctl appearance gtk <verb> [options]

  list                List installed GTK themes (read-only)
  current             Show the current GTK theme (read-only)
  current-icon        Show the current icon theme (read-only)
  current-color-scheme
                      Show the persisted color-scheme policy (read-only)
  apply <theme> [icon] [policy] [--dry-run]
                      Apply GTK + icon theme (needs --yes)
  set-icons <icon> [--dry-run]
                      Update the icon theme in place (needs --yes)
  color-scheme <policy> [--dry-run]
                      Set the GTK color-scheme policy (needs --yes)
  sync-color-scheme [--dry-run]
                      Re-apply the persisted policy (needs --yes)
  theme [id]          Apply GTK settings from a theme pack (needs --yes)
  auto [--dry-run]    Apply GTK for the current theme (needs --yes)
  icons               List installed icon themes (read-only)
  info <theme>        Show theme components and metadata (read-only)
  select [--dry-run]  Numbered menu to pick and apply a theme
                      (needs --yes; pipe the choice on stdin)

Native: INI edits and policy decisions run in V; gsettings stays
a backend (HORNERO_GSETTINGS_BIN).

Examples:
  horneroctl appearance gtk list
  horneroctl appearance gtk current
  horneroctl appearance gtk apply Orchis-Dark --dry-run
  horneroctl appearance gtk color-scheme prefer-light --dry-run
  horneroctl appearance gtk sync-color-scheme --dry-run
'
		}
		'appearance hyprlock' {
			return 'Usage: horneroctl appearance hyprlock [--wallpaper <path>] [options]

  Regenerate colors-hyprlock.conf (hyprlang colour variables
  only, sourced by hyprlock.conf) from the live Signal scheme
  (needs --yes); --dry-run only previews.

Examples:
  horneroctl appearance hyprlock --dry-run
  horneroctl appearance hyprlock --yes
'
		}
		'appearance hyprland' {
			return 'Usage: horneroctl appearance hyprland [options]

  Regenerate colors-hyprland.lua from the live Signal scheme
  (active border = signal, inactive = rule, locked groups = cue;
  needs --yes); --dry-run only previews.

Examples:
  horneroctl appearance hyprland --dry-run
  horneroctl appearance hyprland --yes
'
		}
		'config' {
			return 'Usage: horneroctl config <paths|validate|show|snapshot|default-apps|materialize|refresh-hypr|gui> [key]

  paths               Print the resolved XDG path contract
  refresh-hypr [--dry-run|--yes]
                      Additively refresh the user Hyprland
                      entrypoint from the packaged factory one
  validate            Check materialized config (read-only)
  show [key]          Show materialized shell.json values (read-only);
                      with a dot-notation key (bar.position) show one value
  snapshot ...        Configuration snapshots (create, list, restore)
  default-apps ...    Default applications (list, set)
  materialize ...     Install curated defaults into --dest (needs --yes)
  export [--file F]   Export customisation as a look pack (read-only)
  import <file>       Apply a look pack to shell.json (needs --yes)
  gui [--pane <name>] Open the settings hub

Examples:
  horneroctl config paths
  horneroctl config validate --json
  horneroctl config show
  horneroctl config show bar.position
  horneroctl config show --json
  horneroctl config snapshot list
  horneroctl config default-apps list
  horneroctl config materialize --dest /tmp/hx-dest --dry-run
  horneroctl config refresh-hypr --dry-run
  horneroctl config gui --pane appearance
'
		}
		'config refresh-hypr' {
			return 'Usage: horneroctl config refresh-hypr [--dry-run|--yes]

Additively refresh the user Hyprland entrypoint
(~/.config/hypr/hyprland.lua) from the packaged factory one
(HorneroOS/config#124). Existing users keep a skel-seeded
entrypoint, so new factory module lines (e.g. monitors-user.lua)
never reach them and personal *-user.lua overrides stay ignored
until the entrypoint learns to load them.

Only missing factory `dofile` lines are inserted, in factory
order; existing lines are preserved byte-for-byte and *-user.lua
files are never touched. --dry-run prints the diff and writes
nothing; --yes writes atomically and keeps a .pre-refresh backup.
A restructured entrypoint is refused, not guessed at.

Examples:
  horneroctl config refresh-hypr --dry-run
  horneroctl config refresh-hypr --yes
'
		}
		'config default-apps' {
			return 'Usage: horneroctl config default-apps <list|set> [options]

  list [--dry-run]  List current default applications (read-only)
  set <mime> <app> [--dry-run|--yes]
                    Set the default .desktop app for a MIME type
                    via xdg-mime (needs --yes)
  set terminal <kitty|alacritty|ghostty|witty> [--dry-run|--yes]
                    Set the installed terminal in Exo, XDG, and Shell

List source: handlr MIME associations and installed desktop names;
terminal sources include the Exo helper, generic XDG preference, and
Hornero Shell config. Selecting a terminal removes its matching fallback
exclusion. MIME backend:
xdg-mime (HORNERO_XDG_MIME_BIN). Terminal changes write only
\$XDG_CONFIG_HOME/xfce4/helpers.rc, xdg-terminals.list, and
hornero/shell.json (or ~/.config when unset). xdg-terminal-exec reads the
preference list; Hornero Shell reloads its updated terminal choice.

Examples:
  horneroctl config default-apps list
  horneroctl config default-apps list --dry-run
  horneroctl config default-apps list --json
  horneroctl config default-apps set text/plain nvim.desktop --dry-run
  horneroctl config default-apps set text/plain nvim.desktop --yes
  horneroctl config default-apps set terminal ghostty --dry-run
  horneroctl config default-apps set terminal ghostty --yes
'
		}
		'config materialize' {
			return 'Usage: horneroctl config materialize --dest <dir> [--dry-run|--yes]

  Install the curated config defaults into <dir> via the config
  repo materialize.sh (HORNERO_MATERIALIZE_BIN). Mutating: needs
  --yes; --dry-run previews (passed through to the backend, which
  stays hermetic for --dest outside the real HOME).

Examples:
  horneroctl config materialize --dest /tmp/hx-dest --dry-run
  horneroctl config materialize --dest /tmp/hx-dest --yes
  horneroctl config materialize --dest /tmp/hx-dest --dry-run --json
'
		}
		'config export' {
			return 'Usage: horneroctl config export [--file <path>] [--name <label>] [--factory <shell.default.json>]

  Write the settings you changed from the HorneroOS defaults (looks, sizes,
  behaviour; never apps, paths, favourites or layouts) as a look pack,
  schema hornero/look-pack@1, the same format as Control Center >
  Customisation. Without --file the pack is printed. Read-only.

Examples:
  horneroctl config export --file my-look.json
  horneroctl config export --name Cozy --json
'
		}
		'config import' {
			return 'Usage: horneroctl config import <look-pack.json> [--factory <shell.default.json>] [--dry-run|--yes]

  Apply a look pack to shell.json. Every entry is validated against the
  factory defaults (known setting, same type, numbers clamped); unknown or
  user-data entries are skipped and reported. Mutating: needs --yes;
  --dry-run previews. The write is atomic and the shell reloads on change.

Examples:
  horneroctl config import my-look.json --dry-run
  horneroctl config import my-look.json --yes
'
		}
		'config gui' {
			return 'Usage: horneroctl config gui [--pane <name>] [--dry-run]

  Open Hornero Settings through the running shell.
  `--pane` is validated by the Hornero Shell pane registry. With no shell,
  the command reports that the desktop session is unavailable.

Examples:
  horneroctl config gui --dry-run
  horneroctl config gui --pane appearance
  horneroctl config gui --pane launcher --json
'
		}
		'config snapshot' {
			return 'Usage: horneroctl config snapshot <create|list|restore> [options]

  create [--dry-run]  Create a configuration snapshot (needs --yes)
  list                List materialized snapshots (read-only)
  restore <id> [--dry-run]
                      Restore one snapshot (needs --yes)

Snapshots live under HORNERO_SNAPSHOTS_DIR or the XDG data catalogue
(hornero/snapshots). They archive only Hornero configuration and record
package inventory and host metadata; restore creates a safety snapshot first.

Examples:
  horneroctl config snapshot list
  horneroctl config snapshot create --dry-run
  horneroctl config snapshot create --yes
  horneroctl config snapshot restore config_20260101_020000 --dry-run
  horneroctl config snapshot list --json
'
		}
		else {
			return none
		}
	}
}
