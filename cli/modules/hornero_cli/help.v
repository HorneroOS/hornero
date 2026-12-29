module hornero_cli

import hornero_core

pub fn root_help() string {
	ver := hornero_core.cli_version()
	return 'horneroctl — Hornero OS system CLI (${ver})

Usage: horneroctl [--json|--quiet] <command> [options]

Commands:
  version       Print version
  doctor        Read-only environment health checks
  compositor    Wayland compositor detection (detect)
  shell         Desktop shell integration (status, ipc, preset, lifecycle, logs)
  appearance    Hornero Signal appearance (status, sync, doctor, theme, personality, scheme, colors, night-mode, gtk, hyprlock)
  config        Configuration paths, values, validation, snapshots
  package       System packages (check, updates, status, upgrade, repair, deps)
  update        Unified system update orchestrator (repo, AUR, Flatpak, Btrfs snapshots)
  backup        Config backups (list, schedule, create, restore)
  power         Session power actions (lock, suspend, reboot, shutdown, logout, status)
  lock          Screen lock (now, status)
  hypr          Hyprland controls (animations, layout, monitors, workspace, plugins)
  displays      Display inspection, drop-in persistence, VRR/HDR & named profiles (status, persist, profile)
  plugin        Community Shell plugin packages (new, install, remove, list, validate, enable, disable, composition, action)
  hardware      Hardware controls (brightness, battery, mic, keyboard, network, bluetooth)
  audio         PipeWire DSP equalizer (eq)
  bluetooth     Bluetooth diagnostics (doctor, status, devices, power, restart)
  welcome       First-login onboarding state (status, set-show-on-login, mark-seen, open, reset, preview-tx)
  mode          Experience modes via the running shell (list, get, set, reset, status)
  wallpaper     Wallpaper image and optional discovery (set, current, discover, download)
  capture       Screenshot, recording, clipboard, OCR, color picker (screenshot, record, clipboard, ocr, ocr-langs, color, status)
  apps          Everyday apps (files, terminal-file, git-status, audit, launch, toggle, switcher, performance)
  store         Verified Application Store (search, list, show, categories, collections, profiles, install, remove, update, policy, manifest, queue, doctor)
  system        Installed edition and active compositor information
  profile       Universal 5-domain workspace profiles & snapshots (list, show, capture, diff, apply, revert, delete, launch-apps, export, import)
  nest          Data-only desktop composition presets (list, show, export, apply)
  studio        Studio selection state and read-only diagnostics (doctor, selection, routing)
  gaming        Gaming readiness diagnostics (doctor, launch-options)
  recovery      OS recovery readiness diagnostics (doctor)
  kernel        Kernel provider manager (list, status, recommend, plan, install, switch, remove, migrate)
  repo          3-level CachyOS repository integration & SigLevel verification (status, plan, apply, remove-provider)
  perf          Performance profiles & sched-ext/SCX scheduler controls (status, list, set, scheduler)
  security      Read-only Secure Boot, TPM 2.0, LUKS PCR 7 & EAC Linux v2 diagnostics (status, probe, eac-check, plan)
  boot          UEFI boot status, loader entries & isolated EAC entry planning (status, entries, eac-plan)
  assistant     Optional Hermes AI assistant (status, enable, disable, tools, knowledge, ask, stop)
  agent         Agent registry (list, status, doctor, default, launch proposal)
  github        GitHub activity via gh (status, stats, inbox, refresh, export)
  playground    Playground VM diagnostics, profiles, scenarios, and local session control (doctor, profiles, scenarios, status, up, down)
  presenter     Presenter mode & YouTube recording studio (status, start, stop, record, stop-recording, export)
  devbox        Declarative rootless Podman developer environments (doctor, list, status, create, enter, remove)
  completion    Print shell completions
  help          Show help for a command

Global flags:
  --json        Structured JSON output
  --quiet       Exit code only, no output
  -h, --help    Show help
  -V, --version Print version

Examples:
  horneroctl doctor
  horneroctl shell status --json
  horneroctl appearance sync --dry-run
  horneroctl config validate
  horneroctl package check --dry-run
  horneroctl backup list
  horneroctl system info --json
'
}

pub fn command_help(name string) string {
	if msg := appearance_command_help(name) {
		return msg
	}
	if msg := desktop_command_help(name) {
		return msg
	}
	if msg := hardware_command_help(name) {
		return msg
	}
	if msg := agent_command_help(name) {
		return msg
	}
	if msg := devbox_command_help(name) {
		return msg
	}
	match name {
		'version' {
			return 'Usage: horneroctl version [--json]

Print the horneroctl version, build commit, and release provenance
(shell/config pins, manifest, release name; each baked in at build time
via make.vsh from HX_SHELL_SHA/HX_CONFIG_SHA/HX_MANIFEST/HX_RELEASE,
defaulting to unknown).

Examples:
  horneroctl version
  horneroctl version --json
'
		}
		'compositor' {
			return 'Usage: horneroctl compositor <detect|rules|keybinds> [--json]

Wayland compositor detection for hyprland, niri, mango, sway,
scroll, miracle and labwc. detect is read-only; rules list is
read-only, rules add/remove need --dry-run or --yes and back up
the target file before an atomic replace. labwc rules/keybinds
write through the rc.xml writer; miracle is list-only.

  detect      Socket-owner probe (/proc/net/unix) with a
              liveness-verified environment fallback
  rules list|add|remove [--compositor KIND] [--file PATH]
              [--match M] [--effect E] [--index N]
              [--dry-run|--yes]
  keybinds list|add|remove [--compositor KIND] [--file PATH]
              [--combo C] [--command CMD] [--index N]
              [--dry-run|--yes]

Examples:
  horneroctl compositor detect
  horneroctl compositor detect --json
  horneroctl compositor rules list --compositor niri --json
  horneroctl compositor rules add --compositor sway --match app_id=kitty --effect floating enable --dry-run
'
		}
		'compositor detect' {
			return 'Usage: horneroctl compositor detect [--json]

Detect the active compositor: primary /proc/net/unix socket-owner
probe, then a liveness-verified env fallback (stale variables are
skipped). Reports backend, socket, pid, comm, env_fallback and
honest wlr-* protocol status (not-implemented). Exit 0 even when
the backend is unknown; use doctor --compositors for a verdict.

Examples:
  horneroctl compositor detect
  horneroctl compositor detect --json
'
		}
		'compositor rules' {
			return 'Usage: horneroctl compositor rules <list|add|remove> [--compositor KIND] [--file PATH] [--match M] [--effect E] [--index N] [--dry-run|--yes] [--json]

List window rules for niri, mango, sway, scroll, labwc and
miracle (read-only). add/remove are supported for niri, sway,
scroll, mango and labwc (rc.xml writer) only, require --dry-run
or --yes, create a backup beside the target, then replace
atomically. Hyprland rules live under horneroctl hypr windows rules.

Examples:
  horneroctl compositor rules list --compositor niri
  horneroctl compositor rules list --compositor sway --json
  horneroctl compositor rules add --compositor niri --match app-id=kitty --effect open-floating=true --dry-run
  horneroctl compositor rules remove --compositor sway --index 0 --yes
'
		}
		'compositor keybinds' {
			return 'Usage: horneroctl compositor keybinds <list|add|remove> [--compositor KIND] [--file PATH] [--combo C] [--command CMD] [--index N] [--dry-run|--yes] [--json]\n\nList keybinds for niri, mango, sway, scroll, labwc and\nmiracle (read-only). add/remove are supported for niri, sway,\nscroll, mango and labwc (rc.xml writer) only, require\n--dry-run or --yes, create a backup beside the target, then\nreplace atomically. Miracle stays list-only (no verified YAML\nschema fixture in this repo). Hyprland keybinds live under\nhorneroctl hardware keyboard keys.\n\nExamples:\n  horneroctl compositor keybinds list --compositor niri\n  horneroctl compositor keybinds add --compositor sway --combo $mod+Return --command exec kitty --dry-run\n  horneroctl compositor keybinds add --compositor labwc --combo W-Return --command kitty --yes\n  horneroctl compositor keybinds remove --compositor mango --index 0 --yes\n'
		}
		'doctor' {
			return 'Usage: horneroctl doctor [--all|--compositors] [--fix [--dry-run|--yes]] [--json]

Read-only health checks: a recognized Wayland compositor session
(Hyprland or Niri), required binaries, shell configuration, installed terminal
choices, and whether the selected Hornero Shell terminal is available. Never
changes anything unless --fix --yes is explicitly passed.

  --compositors  Per-compositor readiness across all 7 backends
                 (wlr-* protocols reported honestly as not-implemented)
  --all       Aggregate core desktop checks with recovery, store, bluetooth,
              and gaming/studio domain doctors (when applicable)
  --fix       Repair deterministic user-space papercuts (seed user config,
              apply hornero-signal-night when scheme.json is missing/corrupt,
              ensure flathub remote when flatpak is installed)
  --dry-run   Preview planned --fix remediations without mutating
  --yes       Apply planned --fix remediations

Exit codes:
  0  all checks passed (or dry-run/fixes succeeded)
  1  one or more checks failed, or --fix refused without --yes
  2  invalid flags or arguments

Examples:
  horneroctl doctor
  horneroctl doctor --all --json
  horneroctl doctor --compositors --json
  horneroctl doctor --fix --dry-run
  horneroctl doctor --fix --yes
'
		}
		'update' {
			return 'Usage: horneroctl update [--check|--dry-run|--yes] [--no-aur] [--no-flatpak] [--no-snapshot] [--json]

Unified system update orchestrator across Hornero-owned packages, Arch
repository packages (pacman -Syu), optional AUR updates (yay/paru -Sua),
optional Flatpak updates (flatpak update -y), and optional Btrfs/Snapper
pre/post checkpoints when recovery_probe() confirms Btrfs + /.snapshots +
/etc/snapper/configs/root.

Reuses pacman lock and 512 MiB disk-space preflight guards before mutating.

  --check        Probe pending updates across lanes and snapshot plan (read-only)
  --dry-run      Preview the exact update commands and snapshot plan without running them
  --yes          Execute the system update
  --no-aur       Skip AUR check/upgrade
  --no-flatpak   Skip Flatpak check/upgrade
  --no-snapshot  Skip Btrfs/Snapper pre/post checkpoint creation

Examples:
  horneroctl update --check
  horneroctl update --check --json
  horneroctl update --dry-run
  horneroctl update --yes
  horneroctl update --yes --no-aur --no-snapshot
'
		}
		'system' {
			return 'Usage: horneroctl system info [--json|--quiet]\n\nRead the installed HorneroOS edition profile and report the active supported compositor. A profile is recorded by the Hornero installer; other installation methods report the edition as unrecorded rather than guessing from installed packages.\n\nExamples:\n  horneroctl system info\n  horneroctl system info --json\n'
		}
		'system info' {
			return 'Usage: horneroctl system info [--json|--quiet]\n\nReport the installed edition, its package-set composition, configured compositor and maturity, the source revision, and the compositor active in this session. If this installation has no profile record, the command says so explicitly.\n\nExamples:\n  horneroctl system info\n  horneroctl system info --json\n'
		}
		'package' {
			return 'Usage: horneroctl package <check|updates|status|upgrade|repair|deps|history> [options]

  check [--dry-run]   List repository and AUR updates (read-only)
  updates [--dry-run] Count repository and AUR updates (read-only)
  upgrade [--dry-run|--yes]
                      Full system upgrade via polkit (needs --yes)
  repair [--dry-run|--yes]
                      Coherent full-upgrade sync + mkinitcpio + bootloader sync (needs --yes)
  deps [--compositor <hyprland|niri>] [--optional]
                      Check the selected compositor and common dependencies
  deps --install [--compositor <hyprland|niri>] [--optional] [--dry-run|--yes]
                      Install missing dependencies (needs --yes)

Update sources: checkupdates on PATH for repository packages and
yay -Qua (or paru -Qua) for AUR packages when an AUR helper is installed.
Set HORNERO_CHECKUPDATES_BIN or HORNERO_AUR_HELPER_BIN to override either
backend. `pacman-conf` reports configured IgnorePkg, IgnoreGroup, and HoldPkg
values. HoldPkg only adds a confirmation before removal; it does not block
upgrades.
set HORNERO_PACMAN_CONF_BIN to override that read-only source. AUR checks are read-only
and time out after 30 seconds; without a helper, repository results remain
available and AUR status is marked unchecked. Missing pacman-conf is
reported as unavailable, never as an empty ignore list.
Upgrade runs
`pkexec pacman -Syu` (HORNERO_PKEXEC_BIN/HORNERO_PACMAN_BIN);
without pkexec it fails with guidance: installs need polkit.
Deps checks common core and shell tools, one compositor backend, and its portal backends.
It follows the installed Hornero profile, then the active session; on an
unprofiled system with no active Wayland session it preserves Hyprland as the
default. Select `--compositor hyprland` or `--compositor niri` explicitly;
both Hyprland and Niri are supported. Development, media, and AI tools are included with
--optional; repo packages install via pacman and AUR-only packages via paru.

Examples:
  horneroctl package check
  horneroctl package check --dry-run
  horneroctl package updates
  horneroctl package updates --json
  horneroctl package status
  horneroctl package status --json
  horneroctl package upgrade --dry-run
  horneroctl package upgrade --yes
  horneroctl package history
  horneroctl package deps
  horneroctl package deps --optional
  horneroctl package deps --compositor niri
  horneroctl package deps --compositor hyprland --install --dry-run
  horneroctl package deps --install --dry-run
  horneroctl package deps --install --yes
'
		}
		'backup' {
			return 'Usage: horneroctl backup <list|schedule|create|restore> [options]

  list                List materialized backups (read-only)
  schedule            Print the cron/systemd recipe (documented, not installed)
  create [--name <name>] [--dry-run|--yes]
                      Archive Hornero configuration into a timestamped
                      tarball (needs --yes)
  restore <id> [--dry-run|--yes]
                      Restore one archive into the Hornero configuration directory
                      (needs --yes)

Archives live under HORNERO_BACKUP_DIR or XDG state
(hornero/backups). The source defaults to XDG config/hornero; set
HORNERO_BACKUP_SOURCE to choose another directory explicitly. Only .tar.gz
Hornero archives are listed.
Scheduling is never installed by horneroctl: copy-paste the
printed recipe instead.

Examples:
  horneroctl backup list
  horneroctl backup list --json
  horneroctl backup schedule
  horneroctl backup create --dry-run
  horneroctl backup create --yes
  horneroctl backup create --name pre_upgrade --yes
  horneroctl backup restore pre_upgrade --dry-run
'
		}
		'power' {
			return 'Usage: horneroctl power <lock|suspend|reboot|shutdown|logout|status> [--dry-run|--yes]

  lock                Lock the screen via the shared lock plan (needs --yes)
  suspend             Suspend the machine via systemctl (needs --yes)
  reboot              Reboot the machine via systemctl (needs --yes)
  shutdown            Power off the machine via systemctl (needs --yes)
  logout              End the current login session via loginctl (needs --yes)
  status              Show session and power backend state (read-only)

Mutating actions need --yes; --dry-run only previews. The lock plan
prefers horneroctl lock now (HORNERO_LOCKSCREEN_BIN), then bare
hyprlock (HORNERO_HYPRLOCK_BIN), then loginctl lock-session;
suspend/reboot/shutdown use systemctl (HORNERO_SYSTEMCTL_BIN) and
logout uses loginctl (HORNERO_LOGINCTL_BIN).

Examples:
  horneroctl power status
  horneroctl power lock --dry-run
  horneroctl power lock --yes
  horneroctl power suspend --dry-run
  horneroctl power reboot --yes
  horneroctl power shutdown --yes
  horneroctl power logout --yes
'
		}
		'lock' {
			return 'Usage: horneroctl lock <now|status|update> [--dry-run|--yes]

  now [--effect NAME] [--dry-run]
                      Lock the screen now (needs --yes)
                      Skips a duplicate request while Hyprlock is running
  status              Show lock backend and active Hyprlock process state
  update [path] [--dim N] [--blur N] [--pixel N] [--dry-run]
                      Rebuild cached effect images (needs --yes)

Effects: dim, blur, dimblur, pixel (default blur). With no lockscreen
backend configured, `now` uses the native effect flow when an effect
is requested or cached images exist, else bare hyprlock
(HORNERO_HYPRLOCK_BIN), else loginctl lock-session
(HORNERO_LOGINCTL_BIN). Images live in \$XDG_CACHE_HOME/hornero/lockscreen.

Examples:
  horneroctl lock status
  horneroctl lock now --dry-run
  horneroctl lock now --effect pixel --dry-run
  horneroctl lock update --dry-run
  horneroctl lock update ~/wall.jpg --yes
'
		}
		'completion' {
			return 'Usage: horneroctl completion <bash|zsh|fish>

Print a shell completion script to stdout.

Examples:
  horneroctl completion bash > /etc/bash_completion.d/horneroctl
  horneroctl completion zsh > ~/.zsh/completions/_horneroctl
'
		}
		else {
			return ''
		}
	}
}

pub fn bash_completion() string {
	return '# horneroctl bash completion
_horneroctl_completions() {
  local cur cmds="version doctor compositor shell appearance config package update backup power lock hypr displays plugin hardware audio bluetooth completion welcome mode wallpaper capture apps store system assistant studio gaming recovery kernel repo perf security boot agent github profile nest playground presenter devbox help"
  cur="\${COMP_WORDS[COMP_CWORD]}"
  if [ \$COMP_CWORD -eq 1 ]; then
    COMPREPLY=(\$(compgen -W "\$cmds" -- "\$cur"))
  fi
}
complete -F _horneroctl_completions horneroctl
'
}

pub fn zsh_completion() string {
	return '#compdef horneroctl
_horneroctl() {
  local -a cmds
	cmds=(version doctor compositor shell appearance config package update backup power lock hypr displays plugin hardware audio bluetooth completion welcome mode wallpaper capture apps store system assistant studio gaming recovery kernel repo perf security boot agent github profile nest playground presenter devbox help)
  _describe "command" cmds
}
_horneroctl
'
}

pub fn fish_completion() string {
	return '# horneroctl fish completion
complete -c horneroctl -f -n __fish_use_subcommand -a version -d "Print version"
complete -c horneroctl -f -n __fish_use_subcommand -a doctor -d "Health checks"
complete -c horneroctl -f -n __fish_use_subcommand -a compositor -d "Compositor detection"
complete -c horneroctl -f -n __fish_use_subcommand -a shell -d "Shell integration"
complete -c horneroctl -f -n __fish_use_subcommand -a appearance -d "Appearance controls"
complete -c horneroctl -f -n __fish_use_subcommand -a config -d "Configuration"
complete -c horneroctl -f -n __fish_use_subcommand -a package -d "Package updates"
complete -c horneroctl -f -n __fish_use_subcommand -a update -d "Unified system update"
complete -c horneroctl -f -n __fish_use_subcommand -a backup -d "Backups"
complete -c horneroctl -f -n __fish_use_subcommand -a power -d "Power actions"
complete -c horneroctl -f -n __fish_use_subcommand -a lock -d "Screen lock"
complete -c horneroctl -f -n __fish_use_subcommand -a hypr -d "Hyprland controls"
complete -c horneroctl -f -n __fish_use_subcommand -a displays -d "Display persistence and profiles"
complete -c horneroctl -f -n __fish_use_subcommand -a hardware -d "Hardware controls"
complete -c horneroctl -f -n __fish_use_subcommand -a audio -d "PipeWire DSP equalizer"
complete -c horneroctl -f -n __fish_use_subcommand -a completion -d "Completions"
complete -c horneroctl -f -n __fish_use_subcommand -a welcome -d "First-run guidance"
complete -c horneroctl -f -n __fish_use_subcommand -a mode -d "Experience modes"
complete -c horneroctl -f -n __fish_use_subcommand -a wallpaper -d "Wallpaper image"
complete -c horneroctl -f -n __fish_use_subcommand -a capture -d "Screenshot, recording, clipboard"
complete -c horneroctl -f -n __fish_use_subcommand -a apps -d "Everyday apps"
complete -c horneroctl -f -n __fish_use_subcommand -a store -d "Verified application store"
complete -c horneroctl -f -n __fish_use_subcommand -a system -d "Installed edition and compositor"
complete -c horneroctl -f -n __fish_use_subcommand -a studio -d "Studio selection and diagnostics"
complete -c horneroctl -f -n __fish_use_subcommand -a gaming -d "Gaming readiness diagnostics"
complete -c horneroctl -f -n __fish_use_subcommand -a recovery -d "OS recovery readiness diagnostics"
complete -c horneroctl -f -n __fish_use_subcommand -a kernel -d "Kernel provider manager"
complete -c horneroctl -f -n __fish_use_subcommand -a repo -d "3-level CachyOS repository integration"
complete -c horneroctl -f -n __fish_use_subcommand -a perf -d "Performance profiles and sched-ext/SCX"
complete -c horneroctl -f -n __fish_use_subcommand -a security -d "Secure Boot, TPM 2.0, and EAC diagnostics"
complete -c horneroctl -f -n __fish_use_subcommand -a boot -d "UEFI boot and isolated EAC entry planning"
complete -c horneroctl -f -n __fish_use_subcommand -a agent -d "Agent registry"
complete -c horneroctl -f -n __fish_use_subcommand -a github -d "GitHub activity via gh"
complete -c horneroctl -f -n __fish_use_subcommand -a profile -d "Workspace profiles and snapshots"
complete -c horneroctl -f -n __fish_use_subcommand -a nest -d "Data-only desktop composition presets"
complete -c horneroctl -f -n __fish_use_subcommand -a playground -d "Playground VM diagnostics, profiles, scenarios, and local sessions"
complete -c horneroctl -f -n __fish_use_subcommand -a presenter -d "Presenter mode and YouTube bundle studio"
complete -c horneroctl -f -n __fish_use_subcommand -a devbox -d "Declarative rootless Podman developer environments"
complete -c horneroctl -f -n __fish_use_subcommand -a plugin -d "Plugins"
complete -c horneroctl -f -n __fish_use_subcommand -a assistant -d "Assistant"
complete -c horneroctl -f -n __fish_use_subcommand -a bluetooth -d "Bluetooth"
complete -c horneroctl -f -n __fish_use_subcommand -a help -d "Help"
'
}
