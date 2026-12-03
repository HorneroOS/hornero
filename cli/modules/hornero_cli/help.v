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
		'studio mode' {
			return 'Usage: horneroctl studio mode <show|audio|performance|restore> [options]\n\nAudio modes follow the HorneroOS/hornero#287 contract: Balanced\nis the device-default, Low Latency and Advanced are explicit\nopt-ins that require --yes. horneroctl records the mode and the\nprevious mode for exact restore; PipeWire values stay owned by\nHorneroOS/config desktop/studio-audio drop-ins, so nothing writes\nPipeWire config or restarts services here, and quantum is never\npresented as physical latency. Temporary Performance switches via\npower-profiles-daemon only, records the exact previous profile,\nand restores it with mode restore. No RT kernel, IRQ, governor,\nGPU, I/O scheduler, or privilege change is ever made.\n\nExamples:\n  horneroctl studio mode\n  horneroctl studio mode audio low-latency --yes\n  horneroctl studio mode performance --yes --timeout-minutes 120\n  horneroctl studio mode restore\n'
		}
		'studio' {
			return 'Usage: horneroctl studio <doctor|selection|jobs|mode|audio|routing|app> [options]\n\nStudio workload selection state, audio routing kits, and diagnostics.\nThe canonical specialization/application model lives in\neditions/catalogue.yaml; this command validates stable IDs and\nrecords user selection intent. It never installs packages: recording\na selection is not an install, and package lifecycle is a separate,\nlater step.\n\n  doctor              Read-only Studio health checks\n  jobs                Render jobs: submit, list, status, run, cancel, log\n  mode                Audio mode + Temporary Performance: show, audio, performance, restore\n  audio               PipeWire Low Latency profile: status, apply, revert\n  routing             Reversible virtual audio kits & live stream routing: status, enable, disable, move-stream, fix-volume\n  selection show      Show the recorded selection (default)\n  selection set       Record a selection (--specialization/--application, --dry-run)\n  app show <id>       Read-only install state for a manual opt-in application\n\nExamples:\n  horneroctl studio doctor\n  horneroctl studio routing status --json\n  horneroctl studio routing enable live-call --dry-run\n  horneroctl studio selection show --json\n  horneroctl studio selection set --specialization audio-music-production --application reaper\n  horneroctl studio app show artcraft-launcher --json\n'
		}
		'studio routing' {
			return 'Usage: horneroctl studio routing <status|enable|disable|move-stream|fix-volume> [options]\n\nReversible Hornero-managed PipeWire/JACK virtual routing kits plus\nlive stream routing and volume recovery. Kits write opt-in drop-ins\nmarked with `# Managed by horneroctl studio routing` so personal\ndotfiles are never overwritten or deleted; external user-owned\ndrop-ins are detected honestly in status.\n\n  status              Show kit status, sinks, and active streams (default)\n  enable <kit>        Enable kit (live-call | browser-backing | reaper-low-latency) [--no-restart] [--dry-run] [--yes]\n  disable <kit>       Disable Hornero-managed kit [--no-restart] [--dry-run] [--yes]\n  move-stream <id> <sink>\n                      Move an active stream to a target sink [--dry-run] [--yes]\n  fix-volume <id> [percent]\n                      Unmute stream and set volume (default 100, clamped 0..150) [--dry-run] [--yes]\n\nExamples:\n  horneroctl studio routing status --json\n  horneroctl studio routing enable live-call --dry-run\n  horneroctl studio routing enable browser-backing --yes\n  horneroctl studio routing disable reaper-low-latency --yes\n  horneroctl studio routing move-stream 42 discord_call --yes\n  horneroctl studio routing fix-volume 42 100 --yes\n'
		}
		'profile' {
			return 'Usage: horneroctl profile <list|show|capture|diff|apply|revert|delete|launch-apps|export|import> [options]\n\nUniversal 5-domain workspace profiles and snapshots covering\nexperience, audio, power, extensions, and companion apps. First\ncapture or apply automatically records an immutable `baseline`\nsnapshot; every apply or revert saves `previous` first.\n\n  list                List all profiles and baseline/previous status\n  show <id>           Show full profile details + live hardware and app state\n  capture <id>        Capture live workspace [--name NAME] [--description DESC] [--domains D] [--app CMD] [--no-apps] [--activate] [--dry-run] [--yes]\n  diff <id>           Compare profile against live system state\n  apply <id>          Apply profile domains best-effort [--domains D] [--no-restart-pipewire] [--launch-apps] [--dry-run] [--yes]\n  revert              Revert to previous (default) or baseline [--to previous|baseline] [--no-restart-pipewire] [--dry-run] [--yes]\n  delete <id>         Delete a user profile (refuses baseline) [--dry-run] [--yes]\n  launch-apps <id>    Launch missing installed companion apps detached [--app ID] [--dry-run] [--yes]\n  export <id> <file>  Export self-contained JSON bundle [--portable] [--dry-run] [--yes]\n  import <file>       Import a JSON bundle [--id NEW_ID] [--dry-run] [--yes]\n\nExamples:\n  horneroctl profile list --json\n  horneroctl profile capture music-prod --name "Music Production" --yes\n  horneroctl profile show music-prod --json\n  horneroctl profile diff music-prod --json\n  horneroctl profile apply music-prod --dry-run\n  horneroctl profile apply music-prod --yes\n  horneroctl profile revert --to previous --yes\n  horneroctl profile launch-apps music-prod --dry-run\n  horneroctl profile export music-prod ./music-prod.json --portable --yes\n  horneroctl profile import ./music-prod.json --id studio-rig --yes\n'
		}
		'profile list' {
			return 'Usage: horneroctl profile list [--json|--quiet]\n\nList all captured workspace profiles (including baseline when present)\nwith active state, domains, companion app counts, and hardware status.\n\nExamples:\n  horneroctl profile list\n  horneroctl profile list --json\n'
		}
		'profile show' {
			return 'Usage: horneroctl profile show <id> [--json|--quiet]\n\nShow full details of a profile or snapshot (`baseline`, `previous`) plus\nlive hardware presence and companion app installed/running state.\n\nExamples:\n  horneroctl profile show music-prod\n  horneroctl profile show baseline --json\n'
		}
		'profile capture' {
			return 'Usage: horneroctl profile capture <id> [--name NAME] [--description DESC] [--domains DOMAINS] [--app CMD] [--no-apps] [--activate] [--dry-run] [--yes]\n\nCapture live workspace state into a profile. Auto-creates an immutable\n`baseline` snapshot first if none exists yet.\n\nExamples:\n  horneroctl profile capture music-prod --dry-run\n  horneroctl profile capture music-prod --name "Music" --domains experience,audio,apps --yes\n'
		}
		'profile diff' {
			return 'Usage: horneroctl profile diff <id> [--json|--quiet]\n\nCompare a saved profile against live system state across its domains\nand report whether PipeWire will restart and any missing hardware/apps.\n\nExamples:\n  horneroctl profile diff music-prod\n  horneroctl profile diff music-prod --json\n'
		}
		'profile apply' {
			return 'Usage: horneroctl profile apply <id> [--domains DOMAINS] [--no-restart-pipewire] [--launch-apps] [--dry-run] [--yes]\n\nSave live state to `previous` (and `baseline` if missing), then apply\nprofile domains best-effort.\n\nExamples:\n  horneroctl profile apply music-prod --dry-run\n  horneroctl profile apply music-prod --yes\n  horneroctl profile apply music-prod --launch-apps --yes\n'
		}
		'profile revert' {
			return 'Usage: horneroctl profile revert [--to previous|baseline] [--no-restart-pipewire] [--dry-run] [--yes]\n\nRestore the `previous` (default) or `baseline` snapshot.\n\nExamples:\n  horneroctl profile revert --dry-run\n  horneroctl profile revert --to baseline --yes\n'
		}
		'profile delete' {
			return 'Usage: horneroctl profile delete <id> [--dry-run] [--yes]\n\nDelete a user workspace profile. Refuses to delete `baseline`.\n\nExamples:\n  horneroctl profile delete music-prod --dry-run\n  horneroctl profile delete music-prod --yes\n'
		}
		'profile launch-apps' {
			return 'Usage: horneroctl profile launch-apps <id> [--app APP_ID] [--dry-run] [--yes]\n\nLaunch missing installed companion applications detached.\n\nExamples:\n  horneroctl profile launch-apps music-prod --dry-run\n  horneroctl profile launch-apps music-prod --app reaper --yes\n'
		}
		'profile export' {
			return 'Usage: horneroctl profile export <id> <file> [--portable] [--dry-run] [--yes]\n\nExport a profile and its PipeWire/JACK drop-ins into one self-contained\nJSON bundle. Use --portable to strip machine hostname.\n\nExamples:\n  horneroctl profile export music-prod ./music-prod.json --dry-run\n  horneroctl profile export music-prod ./music-prod.json --portable --yes\n'
		}
		'profile import' {
			return 'Usage: horneroctl profile import <file> [--id NEW_ID] [--dry-run] [--yes]\n\nImport a self-contained JSON profile bundle and materialize its\nPipeWire/JACK drop-ins into the profile directory.\n\nExamples:\n  horneroctl profile import ./music-prod.json --dry-run\n  horneroctl profile import ./music-prod.json --id studio-rig --yes\n'
		}
		'gaming' {
			return 'Usage: horneroctl gaming <doctor|selection|launch-options> [options]\n\nGaming readiness diagnostics and selection state. The canonical\nspecialization and application model lives in\neditions/catalogue.yaml; this command validates stable IDs and\nrecords user selection intent. It never installs packages, never\nreports game compatibility, hardware qualification, or measured\nperformance. Gaming remains planned.\n\n  doctor              Read-only Gaming readiness checks\n  selection show      Show the recorded selection (default)\n  selection set       Record a selection (--specialization/--application, --dry-run)\n  launch-options      Print a Steam launch-options string for the installed tools\n\nExamples:\n  horneroctl gaming doctor\n  horneroctl gaming launch-options --gamemode --mangohud\n  horneroctl gaming doctor --json\n  horneroctl gaming selection set --specialization desktop-gaming --application steam\n'
		}
		'agent' {
			return 'Usage: horneroctl agent <list|status|doctor|usage|default|launch|run|config> [options]\n\nDeclarative registry of agent CLIs (javi-hermes, codex,\nclaude-code, muse, cursor, opencode, veasel) as data: executable,\ndiscovery, install source, config/instruction/skills paths, MCP\nformat, ACP, session, approval, sandbox, usage and uninstall\nsemantics. list/status/doctor/usage/default show/config status|check\nare read-only; auth is reported only when a verified signal exists\n(otherwise unknown), and credential contents are never read. Veasel\nauthentication is not detectable by Hornero. Nothing here installs or\nuninstalls an agent, and no auto-approval (YOLO) flag is ever added;\n`run --sandbox` executes an agent inside a bubblewrap workspace cage.\n\n  list                All registered agents and probe state\n  status [id]         One agent (all when id omitted)\n  doctor              Read-only registry/default health checks\n  usage [id]          Normalized local usage records (all when id omitted)\n  default show        Recorded default agent (default)\n  default set <id>    Record a default (--dry-run, or --yes to write)\n  launch <id>         Dry-run launch proposal only (never executes)\n  run <id> --sandbox  Run inside a bubblewrap workspace cage (--dry-run to preview)\n  config status       Canonical registry projection state\n  config check        Fail on projection drift, duplicates, or unsupported formats\n  config apply        Render/apply projections (--dry-run, or --yes)\n\nProjection scope: only skills are written to native, auto-discovered\nagent skill paths. Instruction, MCP, and ACP outputs are Hornero-owned\ncompanion fragments that the agents do not load automatically; ACP is\ninspection-only. Apply never merges into the primary config of an agent.\n\nExamples:\n  horneroctl agent list\n  horneroctl agent status codex --json\n  horneroctl agent doctor\n  horneroctl agent usage --json\n  horneroctl agent default set codex --dry-run\n  horneroctl agent launch codex\n  horneroctl agent run codex --sandbox --dry-run\n  horneroctl agent config status\n  horneroctl agent config apply --dry-run\n'
		}
		'agent run' {
			return "Usage: horneroctl agent run <id> --sandbox [--workspace <dir>] [--no-net] [--allow-git-auth] [--dry-run] [-- <args>...]\n\nRun a registered coding agent inside a bubblewrap (bwrap) workspace\ncage. Mounts /usr, /lib, /lib64, /bin, /sbin, and /etc read-only,\nisolates \$HOME with tmpfs (excluding ~/.ssh, ~/.gnupg, ~/.aws,\n~/.config/gh, and browser profiles), binds only the target workspace\nand the agent's own config directory (when present) read-write, and\nsets --chdir to the workspace. Never uses shell interpolation and\nnever adds auto-approve/YOLO flags.\n\n  --sandbox           Required: enable bubblewrap confinement\n  --workspace <dir>   Target workspace bound read-write (default: cwd)\n  --no-net            Isolate networking (--unshare-net)\n  --allow-git-auth    Mount ~/.ssh, ~/.config/gh, git config read-only (and SSH_AUTH_SOCK)\n  --dry-run           Print/return the exact bwrap argv without executing\n\nExamples:\n  horneroctl agent run codex --sandbox --dry-run\n  horneroctl agent run claude-code --sandbox --workspace . --no-net --dry-run\n  horneroctl agent run opencode --sandbox -- --help\n"
		}
		'agent config' {
			return 'Usage: horneroctl agent config <status|check|apply> [--agent <id>] [--dry-run|--yes] [--json|--quiet]\n\nCanonical instructions/skills/MCP/ACP registry projection for the\nknown external agents. status/check are read-only: they render projection\ntargets, detect duplicates and unsupported formats, and report\ndrift/unmanaged/missing files against Hornero ownership receipts.\napply writes Hornero-owned rendered files idempotently, backs up\nunmanaged existing files before replacing them, and records ownership\nreceipts. Nothing installs or executes an agent, and no\nauto-approval flag is ever added.\n\n  status              Read-only projection state (default)\n  check               Read-only; fails on issues\n  apply               Apply projections (--dry-run, or --yes to write)\n\nOnly skills are projected to native, auto-discovered agent skill paths.\nInstruction, MCP, and ACP files are Hornero-owned companion fragments\nthat the agents do not load automatically (ACP is inspection-only);\napply never merges into the primary config of an agent. Veasel has no\nverified native projection target; Veasel-targeted entries are unsupported.\nApply refuses before writing anything when an unsupported/error target is present.\n\nExamples:\n  horneroctl agent config status\n  horneroctl agent config check --json\n  horneroctl agent config status --agent codex\n  horneroctl agent config apply --dry-run\n  horneroctl agent config apply --yes\n'
		}
		'agent list' {
			return 'Usage: horneroctl agent list [--json|--quiet]\n\nRead-only: list every registered agent with its executable probe\nstate. Nothing is installed or launched.\n\nExamples:\n  horneroctl agent list\n  horneroctl agent list --json\n'
		}
		'agent status' {
			return 'Usage: horneroctl agent status [id] [--json|--quiet]\n\nRead-only: show one registered agent as data (executable,\ndiscovery, install source, config/instruction/skills paths, MCP\nformat, ACP, session, approval, sandbox, usage, uninstall) plus\nlive PATH/config probes and auth status when verifiable (unknown\notherwise). Veasel auth is not detectable by Hornero. Credential\ncontents are never read.\n\nExamples:\n  horneroctl agent status\n  horneroctl agent status codex --json\n'
		}
		'agent doctor' {
			return 'Usage: horneroctl agent doctor [--json|--quiet]\n\nRead-only checks: probe every registered agent and verify the\nrecorded default (if any) resolves to an installed executable. A\nmissing optional agent is reported, not failed; only an unusable\nrecorded default fails. Nothing is changed.\n\nExamples:\n  horneroctl agent doctor\n  horneroctl agent doctor --json\n'
		}
		'agent default' {
			return 'Usage: horneroctl agent default <show|set> [id] [options]\n\nshow (default) prints the recorded default from\n~/.config/hornero/agent-default.json. set records a new default\nafter validating the id against the registry; it needs --yes\n(--dry-run previews without writing). Recording a default installs\nand launches nothing.\n\nExamples:\n  horneroctl agent default show\n  horneroctl agent default set codex --dry-run\n  horneroctl agent default set codex --yes\n'
		}
		'agent launch' {
			return 'Usage: horneroctl agent launch <id> [--json|--quiet]\n\nDry-run proposal only: prints the exact command line that would\nlaunch the agent and executes nothing. No approval is granted and\nno auto-approve/YOLO flag is ever added. Run the printed command\nyourself when you want the agent.\n\nExamples:\n  horneroctl agent launch codex\n  horneroctl agent launch opencode --json\n'
		}
		'agent usage' {
			return 'Usage: horneroctl agent usage [id] [--force-refresh] [--json|--quiet]\n\nRead-only normalized AI-agent usage records (schemaVersion 2,\ndocs/agent-usage-contract.md): one provider-independent record per\ndiscovered agent — local activity plus provider-reported quota\nwindows (percent used + reset) when the provider itself reports\nthem, else quota "unknown" (never 0%); there is no cost field.\nFor Claude Code and Cursor the backend reuses the stored sign-in\nread-only in memory to ask that provider about its own account\n(credential scope B): tokens are never printed, stored, refreshed\nor used to switch accounts, and no model request is made to probe\nquota. Quota answers are cached briefly; --force-refresh re-asks\nnow. Errors are explicit per-provider states, never zeroed counters.\nWithout an id, every collector runs; exit 1 when none produced data.\n\nExamples:\n  horneroctl agent usage\n  horneroctl agent usage codex --json\n  horneroctl agent usage --force-refresh --json\n'
		}
		'github' {
			return 'Usage: horneroctl github <status|stats|inbox|refresh|export> [options]\n\nRead-only GitHub development activity (Dev Pulse, docs/github-contract.md)\nthrough the official gh CLI: gh owns authentication, no token is\never requested, printed, logged or cached, and nothing on GitHub\nis mutated. status discovers the authenticated account; stats\nreports contributions, PR/issue totals and streaks over a window;\ninbox lists open authored PRs, review requests, assigned issues\nand failing checks; refresh re-fetches past the short cache;\nexport writes a local json|csv|markdown report (--public-only\ndrops private repositories). Unknown metrics are omitted, never\nzero-filled; search totals come from total_count, not item counts.\n\n  status              Authenticated account via gh (or how to log in)\n  stats [--days N] [--org O] [--repo owner/name] [--visibility all|public|private]\n  inbox               Actionable open items with GitHub URLs\n  refresh [--clear-cache]  Re-fetch (or clear the local cache)\n  export [--format json|csv|markdown] [--output FILE] [--public-only]\n\nExamples:\n  horneroctl github status --json\n  horneroctl github stats --days 30 --json\n  horneroctl github inbox --json\n  horneroctl github refresh --json\n  horneroctl github export --format markdown --output report.md\n'
		}
		'github status' {
			return 'Usage: horneroctl github status [--json|--quiet]\n\nRead-only: the GitHub account gh is authenticated as, or an\nunavailable record explaining how to install gh and log in.\nNo token is ever shown.\n\nExamples:\n  horneroctl github status\n  horneroctl github status --json\n'
		}
		'github stats' {
			return 'Usage: horneroctl github stats [--days N] [--org O] [--repo owner/name] [--visibility all|public|private] [--force-refresh] [--json|--quiet]\n\nRead-only normalized GitHub activity records (schemaVersion 1):\ncontribution calendar totals, streaks, per-repo commit\ncontributions, and search-partitioned PR/issue totals over the\nwindow. Dates are actual event dates; missing data is an error\nentry, never a zero.\n\nExamples:\n  horneroctl github stats --json\n  horneroctl github stats --days 365 --org HorneroOS --json\n'
		}
		'github inbox' {
			return 'Usage: horneroctl github inbox [--org O] [--repo owner/name] [--json|--quiet]\n\nRead-only actionable items: my open PRs (with check state),\nreview requests, assigned open issues and failing checks, each\nwith its real GitHub URL. Summaries flag truncation honestly.\n\nExamples:\n  horneroctl github inbox --json\n'
		}
		'github refresh' {
			return 'Usage: horneroctl github refresh [--clear-cache] [--json|--quiet]\n\nRe-fetch stats and inbox past the local cache (or clear the\ncache with --clear-cache). Writes only Hornero cache files.\n\nExamples:\n  horneroctl github refresh --json\n  horneroctl github refresh --clear-cache\n'
		}
		'github export' {
			return 'Usage: horneroctl github export [--format json|csv|markdown] [--output FILE] [--public-only] [--days N] [--json|--quiet]\n\nWrite a local Dev Pulse report. --public-only drops private\nrepository names. Exports stay local unless you share them.\n\nExamples:\n  horneroctl github export --format markdown --output report.md\n  horneroctl github export --format csv --public-only\n'
		}
		'recovery' {
			return 'Usage: horneroctl recovery <doctor> [options]\n\nOS recovery readiness diagnostics for the contracted Btrfs\nsnapshot backend (docs/SNAPSHOT_BACKEND_CONTRACT.md). This is\nabout operating-system rollback readiness only; configuration\nsnapshots under `horneroctl config` are settings archives and\nare never OS rollback. Nothing here creates or restores a\nsnapshot, and readiness is not proof that a restore works.\n\n  doctor              Read-only recovery readiness checks\n\nExamples:\n  horneroctl recovery doctor\n  horneroctl recovery doctor --json\n'
		}
		'recovery doctor' {
			return 'Usage: horneroctl recovery doctor [--json|--quiet]\n\nRead-only checks: shipped snapshot backend, root filesystem\ntype (non-Btrfs installs are plainly unsupported), the\ntop-level /.snapshots store, snapper presence and root config,\nand retention timer units. Detection is not proof of a\nvalidated restore, and config snapshots are not OS rollback.\n\nExamples:\n  horneroctl recovery doctor\n  horneroctl recovery doctor --json\n'
		}
		'gaming doctor' {
			return 'Usage: horneroctl gaming doctor [--json|--quiet]\n\nRead-only checks: recorded selection validity, Vulkan loader and\nICD registration (64-bit loader plus 32-bit loader presence),\nSteam, Proton builds, Feral GameMode and its client libraries,\nvm.max_map_count, NVIDIA DRM modeset and 32-bit userspace,\nGamescope and MangoHud (optional: reported as WARN when absent,\nnever as a failure), PipeWire/WirePlumber and portal presence,\ncontroller visibility, and recovery readiness.\nDetection is not hardware qualification, and nothing here claims a game will run.\n\nExamples:\n  horneroctl gaming doctor\n  horneroctl gaming doctor --json\n'
		}
		'gaming launch-options' {
			return 'Usage: horneroctl gaming launch-options [--gamemode] [--mangohud] [--gamescope] [--width N --height N --refresh N] [--fullscreen]\n\nPrints one Steam launch-options string composed from the tools that\nare installed; a missing tool is omitted and reported. Default is\n--gamemode. It is printed only: horneroctl never edits Steam\nconfiguration. The result is a launch composition template, not a\nclaim that it improves a given game or driver; measure with\nMangoHud frametimes.\n\nExamples:\n  horneroctl gaming launch-options\n  horneroctl gaming launch-options --gamemode --mangohud\n  horneroctl gaming launch-options --gamescope --width 2560 --height 1440 --refresh 144 --fullscreen\n'
		}
		'gaming selection' {
			return 'Usage: horneroctl gaming selection <show|set> [options]\n\nshow (default) prints the recorded Gaming selection from\n~/.config/hornero/gaming-selection.json. set records a new selection\natomically after validating every specialization/application ID\nagainst the canonical catalogue IDs; --dry-run validates without\nwriting. Recording a selection installs nothing, and Steam stays an\nexplicit application opt-in.\n\nExamples:\n  horneroctl gaming selection show\n  horneroctl gaming selection set --specialization desktop-gaming\n  horneroctl gaming selection set --application steam --dry-run\n'
		}
		'studio audio' {
			return 'Usage: horneroctl studio audio <status|apply|revert> [options]\n\nstatus (default) is read-only: whether the Low Latency drop-in is\npresent, the live PipeWire clock settings (pw-metadata), xruns and\nDSP load as pw-top reports them, and the RealtimeKit daemon.\nAnything that cannot be read is printed as unavailable, never\nguessed. apply (--yes, --dry-run to preview) writes one user-scope\ndrop-in, ~/.config/pipewire/pipewire.conf.d/50-hornero-studio-low-latency.conf\n(rate 48000, quantum 128, min 64, max 256: a proposal, not measured\nsupport for your interface) and sets the same values in the running\nPipeWire, saving the previous ones. revert removes only that drop-in\nand restores the saved values. No service restart, no root, no\nrealtime-privilege, kernel, IRQ or governor change; an existing\npersonal file of the same name is never overwritten. Quantum is a\nscheduling period, not physical round-trip latency.\n\nExamples:\n  horneroctl studio audio status\n  horneroctl studio audio apply --dry-run\n  horneroctl studio audio apply --yes\n  horneroctl studio audio revert\n'
		}
		'studio doctor' {
			return 'Usage: horneroctl studio doctor [--json|--quiet]\n\nRead-only checks: recorded selection validity, PipeWire and\nWirePlumber presence, the safe Balanced audio default, and\noptional creative tooling (ffmpeg, ffprobe, melt, kdenlive,\nblender) reported as warn when absent. Never changes anything\nand never reports quantum as measured latency.\n\nExamples:\n  horneroctl studio doctor\n  horneroctl studio doctor --json\n'
		}
		'studio jobs' {
			return 'Usage: horneroctl studio jobs <submit|list|status|run|cancel|log> [options]\n\nUser-scoped Studio render jobs with allow-listed adapters\n(blender-render, ffmpeg-export, kdenlive-render, melt-render).\nJobs are explicit typed records; no arbitrary command or shell\nstring is accepted, and nothing runs in the background without\nyour submission. Submitting queues a job; --execute --yes runs\nit now, synchronously. Cancellation is a state transition, not a\nprocess kill: a queued job never runs once cancelled, and a job\ncancelled while executing keeps the cancelled state. Existing\noutput is never overwritten and source files are never modified.\nLogs are redacted on read.\n\nExamples:\n  horneroctl studio jobs submit --adapter ffmpeg-export --input in.mov --output out.mp4\n  horneroctl studio jobs submit --adapter kdenlive-render --input edit.kdenlive --output final.mp4 --execute --yes\n  horneroctl studio jobs submit --adapter melt-render --input edit.kdenlive --output preview.mp4\n  horneroctl studio jobs submit --adapter blender-render --input scene.blend --output render/frame_ --execute --yes\n  horneroctl studio jobs list\n  horneroctl studio jobs status <job-id>\n  horneroctl studio jobs log <job-id>\n  horneroctl studio jobs cancel <job-id>\n'
		}
		'studio selection' {
			return 'Usage: horneroctl studio selection <show|set> [options]\n\nshow (default) prints the recorded Studio selection from\n~/.config/hornero/studio-selection.json. set records a new selection\natomically after validating every specialization/application ID\nagainst the canonical catalogue IDs; --dry-run validates without\nwriting. Recording a selection installs nothing.\n\nExamples:\n  horneroctl studio selection show\n  horneroctl studio selection set --specialization streaming-content-creation\n  horneroctl studio selection set --application krita --dry-run\n'
		}
		'studio app' {
			return 'Usage: horneroctl studio app show <application-id> [--json]\n\nRead-only install state for a manual opt-in Studio application.\nFor artcraft-launcher it reports whether the upstream desktop file\nai.storyteller.artcraft-launcher is present, whether the application\nis recorded in the Studio selection, and that the launcher version\nand update state are reported by ArtCraft Launcher itself (unknown\nhere). It never installs, updates or removes anything.\n\nExamples:\n  horneroctl studio app show artcraft-launcher\n  horneroctl studio app show artcraft-launcher --json\n'
		}
		'system info' {
			return 'Usage: horneroctl system info [--json|--quiet]\n\nReport the installed edition, its package-set composition, configured compositor and maturity, the source revision, and the compositor active in this session. If this installation has no profile record, the command says so explicitly.\n\nExamples:\n  horneroctl system info\n  horneroctl system info --json\n'
		}
		'assistant' {
			return 'Usage: horneroctl assistant <status|health|enable|disable|setup|gateway|tools|knowledge|sessions|model|usage|ask|stop|approve|clarify|events|log|policy|workspace|profile|prompt|tool|shell-proposal|delegate> [value] [options]\n\n  status              Enabled state, Hermes presence, gateway reachability\n  health              Full diagnosis: Hermes version, loopback endpoint, gateway, protocol, key permissions\n  enable [--dry-run|--yes]\n                      Explicitly enable the optional Hermes assistant\n  disable [--dry-run|--yes]\n                      Disable it again (desktop unchanged)\n  setup [--dry-run|--yes|--remove]\n                      Hornero-owned Hermes setup (unit, key, skill)\n  gateway [status]    Hermes gateway lifecycle state (user unit)\n  gateway start [--dry-run|--yes]\n                      Start the gateway via the user unit\n  gateway stop [--dry-run|--yes]\n                      Stop the gateway Hornero manages\n  tools               List the read-only tools the assistant may call\n  knowledge           Dated live knowledge snapshot for agents without shell access\n  sessions <list|new|use>\n                      Named chat sessions (Hermes owns the conversations)\n  model list          Models the gateway reports\n  usage               Token usage totals from Hermes local state (read-only aggregates)\n  ask "<prompt>"      Start a Hermes run and print its streamed answer\n  stop <run-id>       Cancel a running Hermes run\n  log                 Local audit log of assistant activity\n  policy              ABAC policy: show, presets, check, revoke-all\n  workspace           Javi workspaces (agent write scope)\n  shell-proposal --command "<cmd>"\n                      Proposal only: classify risk, execute nothing\n  delegate <id> --workspace <dir> "<task>"\n                      Handoff proposal only: execute nothing\n\nThe assistant is disabled by default and never required. It talks to the\nHermes Agent gateway on http://127.0.0.1:8642 with a local Bearer key\n(0600, user config). Slice 1 exposes read-only tools only; nothing is\nauto-approved and nothing runs as root.\n\nExamples:\n  horneroctl assistant status\n  horneroctl assistant enable --dry-run\n  horneroctl assistant enable --yes\n  horneroctl assistant tools --json\n  horneroctl assistant ask "what updates are available?"\n  horneroctl assistant stop run_abc123\n  horneroctl assistant disable --yes\n  horneroctl assistant shell-proposal --command "ls -la"\n  horneroctl assistant delegate codex --workspace /tmp "review the parser"\n'
		}
		'assistant status' {
			return 'Usage: horneroctl assistant status [--json|--quiet]\n\nReport the enabled state, Hermes presence on PATH, and whether the\nHermes gateway answers at the configured loopback endpoint.\n\nExamples:\n  horneroctl assistant status\n  horneroctl assistant status --json\n'
		}
		'assistant enable' {
			return 'Usage: horneroctl assistant enable [--dry-run|--yes]\n\nExplicitly enable the optional Hermes assistant. Writes settings and a\nlocal Bearer key (0600) under the user config directory. Fails honestly\nwhen Hermes is not installed.\n\nExamples:\n  horneroctl assistant enable --dry-run\n  horneroctl assistant enable --yes\n'
		}
		'assistant disable' {
			return 'Usage: horneroctl assistant disable [--dry-run|--yes]\n\nDisable the assistant. The Hermes installation and the desktop are\nleft untouched.\n\nExamples:\n  horneroctl assistant disable --dry-run\n  horneroctl assistant disable --yes\n'
		}
		'assistant setup' {
			return 'Usage: horneroctl assistant setup [--dry-run|--yes] [--remove|--adopt-dotfiles] [--json|--quiet]\n\nPerform the Hornero-owned half of standing Hermes up:\nenablement with the 0600 local key, the hornero-hermes\nuser unit, and the Hornero skill installed into the Hermes\nhome. Hermes itself is never downloaded: when it is missing,\nsetup prints the pinned source contract (repo + commit +\nexpected layout) and changes nothing. Conflicting unowned files\nare preserved and block setup. --remove stops or removes only\nunchanged files with Hornero ownership receipts; modified or\nexternally managed files stay untouched. The Hermes installation\nstays untouched.\n\nFor legacy dotfiles installations, --adopt-dotfiles records\nreceipts only for exact recognized files; it never rewrites the\nfiles or changes assistant settings or systemd state. Preview it\nfirst, then pass --yes to record ownership. Adopted files remain\npreserved by setup and --remove.\n\nExamples:\n  horneroctl assistant setup --dry-run\n  horneroctl assistant setup --yes\n  horneroctl assistant setup --adopt-dotfiles --dry-run\n  horneroctl assistant setup --adopt-dotfiles --yes\n  horneroctl assistant setup --remove --yes\n'
		}
		'assistant gateway' {
			return 'Usage: horneroctl assistant gateway [status|start|stop] [--dry-run|--yes] [--json|--quiet]\n\nManage the user-level Hermes gateway through the\nhornero-hermes.service systemd user unit (created under\n~/.config/systemd/user when missing). A matching Hornero\nownership receipt is required before Hornero starts or stops\nan existing unit; external units are preserved. Never root,\nnever enabled at login by Hornero, loopback endpoint only.\nWithout systemd user sessions the commands explain how to run\nHermes manually.\n\nExamples:\n  horneroctl assistant gateway status\n  horneroctl assistant gateway start --dry-run\n  horneroctl assistant gateway start --yes\n  horneroctl assistant gateway stop --yes\n'
		}
		'assistant tools' {
			return 'Usage: horneroctl assistant tools [--json|--quiet]\n\nList the read-only tools the assistant may call in slice 1. Mutations\nare not listed and cannot be invoked through the assistant yet.\n\nExamples:\n  horneroctl assistant tools\n  horneroctl assistant tools --json\n'
		}
		'assistant knowledge' {
			return 'Usage: horneroctl assistant knowledge [--json|--quiet]\n       horneroctl assistant knowledge vault [check] [--json|--quiet]\n       horneroctl assistant knowledge vault generate [--dry-run|--yes]\n\nRender the live read-only catalogue as a dated, provenance-stamped\nsnapshot for agents that cannot execute commands. Generated from\nthe same allowlist as `assistant tools`; regenerate it instead of\ncopying stale knowledge by hand. Contains no secrets.\n\nThe vault form persists a bounded snapshot (system, desktop,\npackages, services, capabilities, agents) under the user XDG data\ndir with a provenance manifest and sha256 change detection. It is\nregenerated only explicitly with --yes; user notes and edited\ngenerated files under the vault notes/ dir are preserved.\n\nExamples:\n  horneroctl assistant knowledge\n  horneroctl assistant knowledge --json\n  horneroctl assistant knowledge vault check\n  horneroctl assistant knowledge vault generate --dry-run\n  horneroctl assistant knowledge vault generate --yes\n'
		}
		'assistant tool' {
			return 'Usage: horneroctl assistant tool <name> [arg] [--yes] [--dry-run] [--json|--quiet]\n\nRun one typed broker tool through the ABAC policy: theme_set\n<hornero-signal-night|hornero-signal-day|hornero-signal-contrast>, window_list, window_focus\n<0xaddress>, notify <text>, plus the read-only tools. Denied or\napproval-gated calls execute nothing; --yes approves exactly\nthis one call and every outcome is audit-logged. There is no\ngeneric command tool.\n\nExamples:\n  horneroctl assistant tool theme_set hornero-signal-day --dry-run\n  horneroctl assistant tool theme_set hornero-signal-day --yes\n  horneroctl assistant tool window_list\n'
		}
		'assistant shell-proposal' {
			return 'Usage: horneroctl assistant shell-proposal --command "<cmd>" [--json|--quiet]\n\nProposal only: classify the command risk (read-only, mutating,\nprivileged, protected) and execute nothing. Inspect, edit, or\ncopy the returned command and run it yourself, or use the\nexisting typed broker (assistant tool). Requires an explicit\nmanual run or existing typed broker approval.\n\nExamples:\n  horneroctl assistant shell-proposal --command "ls -la"\n  horneroctl assistant shell-proposal --command "sudo pacman -S vim" --json\n'
		}
		'assistant delegate' {
			return 'Usage: horneroctl assistant delegate <agent-id> --workspace <dir> "<task>" [--json|--quiet]\n\nHandoff proposal only, built on the dry-run agent launch\nproposal: nothing is executed or launched. The external runtime\nkeeps its OWN security model and does NOT inherit Hornero\nABAC/bubblewrap/workspace policy; you launch it in a terminal\nyourself and its own approvals and sandbox apply.\n\nExamples:\n  horneroctl assistant delegate codex --workspace /tmp "review the parser"\n  horneroctl assistant delegate opencode --workspace /tmp "fix the test" --json\n'
		}
		'assistant profile' {
			return 'Usage: horneroctl assistant profile [fix [--dry-run|--yes]] [--json|--quiet]\n\nReport Hermes secure-profile drift (approvals.mode=manual,\nprotected instruction files). fix backs up config.yaml, then\napplies the minimal fail-closed edits. Settings are defence\nin depth; the kernel boundary is the sandboxed gateway unit.\n\nExamples:\n  horneroctl assistant profile\n  horneroctl assistant profile fix --dry-run\n  horneroctl assistant profile fix --yes\n'
		}
		'assistant prompt' {
			return 'Usage: horneroctl assistant prompt [show|set <file.md> --yes|set-text "<prompt>" --yes|history|rollback <version> --yes] [--json|--quiet]\n\nShow or replace the user-configurable system prompt (Hermes\nSOUL.md, its supported identity slot). Every set snapshots\nthe previous version for rollback. Behaviour only: the prompt\ncan never widen ABAC policy or the sandbox.\n\nExamples:\n  horneroctl assistant prompt\n  horneroctl assistant prompt set ~/my-javi.md --dry-run\n  horneroctl assistant prompt set ~/my-javi.md --yes\n  horneroctl assistant prompt history\n'
		}
		'assistant policy' {
			return 'Usage: horneroctl assistant policy [show|preset <read-only|workspace-agent|desktop-assistant> [--dry-run|--yes]|check <action> <resource>|revoke-all --yes] [--json|--quiet]\n\nShow or change the Javi ABAC policy enforced by horneroctl,\noutside Hermes: default deny, explicit deny wins, hard denies\nfor protected paths, unattended shell and package removal can\nnever be overridden by a preset or by the agent. check simulates\none Principal+Action+Resource decision against the active\nworkspace. revoke-all restores the read-only preset at once.\n\nExamples:\n  horneroctl assistant policy\n  horneroctl assistant policy preset workspace-agent --dry-run\n  horneroctl assistant policy preset workspace-agent --yes\n  horneroctl assistant policy check filesystem.write /tmp/file\n  horneroctl assistant policy revoke-all --yes\n'
		}
		'assistant workspace' {
			return 'Usage: horneroctl assistant workspace [list|create \"<name>\" --yes|use <id> --yes|reveal] [--json|--quiet]\n\nManage Javi workspaces: the only filesystem scope the agent\nmay write by default, under the XDG data dir (never \$HOME).\nThe registry lives outside the agent sandbox, so the agent\ncannot widen its own scope.\n\nExamples:\n  horneroctl assistant workspace list\n  horneroctl assistant workspace create "Research" --yes\n  horneroctl assistant workspace use ws-abc123 --yes\n  horneroctl assistant workspace reveal\n'
		}
		'assistant log' {
			return 'Usage: horneroctl assistant log [--filter <text>] [--json|--quiet]\n\nShow the newest entries of the local assistant audit log\n(0600, under the assistant config dir). Entries record the\naction, run id, approval choice and result status — never\nprompts, answers, response bodies or the Bearer [REDACTED] The log\nrotates at 256 KiB, keeping the newest half. --filter keeps\nonly lines containing the text (case-insensitive).\n\nExamples:\n  horneroctl assistant log\n  horneroctl assistant log --filter deny\n  horneroctl assistant log --json\n'
		}
		'assistant sessions' {
			return 'Usage: horneroctl assistant sessions [list|new "<title>" [--mode ask|agent|chat]|use <id>] [--json|--quiet]\n\nNamed chat sessions with an interaction mode: ask (read-only,\nnever escalates approvals), agent (approvals surface to you),\nchat (no machine authority). Hermes owns the real\nconversations; this registry names the continuity keys and the\nmode, so switching chats never invents a fake server-side\nsession. New chats are selected immediately and bound to the\nactive workspace: their continuity key is workspace-scoped, so\nhistory does not silently follow you into another workspace.\nLegacy chats keep their original unscoped key.\n\nExamples:\n  horneroctl assistant sessions\n  horneroctl assistant sessions new "Trip planning"\n  horneroctl assistant sessions use s123\n  horneroctl assistant ask "continue" --session s123\n'
		}
		'assistant model' {
			return 'Usage: horneroctl assistant model [list|show|set <id> [--dry-run|--yes]] [--json|--quiet]\n\nList the models the Hermes gateway reports at /v1/models, show\nthe configured model, or set model.default in Hermes config\n(backup-first; applies to new sessions, like `hermes model`).\nFails honestly when the gateway does not answer.\n\nExamples:\n  horneroctl assistant model list\n  horneroctl assistant model list --json\n'
		}
		'assistant ask' {
			return 'Usage: horneroctl assistant ask "<prompt>" [--mode ask|agent|chat] [--session <id>] [--attach <file>] [--stream] [--json|--quiet]\n\nStart a Hermes run and print its answer. With --stream (human\noutput only), answer deltas print live as Hermes emits them.\nRequires the assistant to be enabled and the Hermes gateway\nto be running.\n\nModes (same modes as assistant sessions): ask is read-only,\nchat has no machine authority, agent may act under policy.\n--mode ask/chat auto-deny approvals, and horneroctl stops and\nfails a run whose events show tool execution. Without --mode\nthe selected session mode applies, else the legacy agent\ndefault, so existing callers are unchanged. Note: the Hermes\ngateway has no per-run tool-suppression field yet, so a tool\nHermes executes without an approval gate cannot be prevented\nclient-side (hornero#414); ask/chat runs are contained by\napproval denial plus stop-on-tool, not by prompt wording.\n\nExamples:\n  horneroctl assistant ask "what updates are available?"\n  horneroctl assistant ask "what is 2+2?" --mode ask\n  horneroctl assistant ask "why is memory usage high?" --stream\n'
		}
		'assistant events' {
			return "Usage: horneroctl assistant events <run-id> [--stream|--enforce]\n\nShow a Hermes run's collected answer, or the approval /\nclarification it is waiting on. Plain events is read-only: it\nnever denies or stops anything. An Ask/Chat run's open approval\nis reported as needs-deny; --enforce applies the run's mode\n(denies each such request once, stops a run that ran tools).\nWith --stream, deltas print live and the run's mode is always\nenforced, each request denied at most once. Agent approvals are\nnever answered automatically; use assistant approve / clarify.\n\nExamples:\n  horneroctl assistant events run_abc123\n  horneroctl assistant events run_abc123 --enforce\n  horneroctl assistant events run_abc123 --stream\n"
		}
		'assistant approve' {
			return 'Usage: horneroctl assistant approve <run-id> <approve|deny> [--request <prompt-id[@generation]>] [--presence <token>]\n\nAnswer a Hermes approval request for a running run. Nothing is\never auto-approved; this records exactly the decision you type.\nWith --request the decision is refused unless that exact request is\nstill the pending one (a UI passes the request it displayed).\n\nUser presence (assistant.json approvals.requirePresence, default\non): approve needs proof a human acted. The Hornero approval card\npasses a single-use --presence token bound to --request. In an\ninteractive terminal horneroctl instead shows the pending request\nand asks you to type approve. Scripts without either are refused.\nDeny never needs presence. Limits: same-user code can still forge\nthe proof; this stops tools that only run commands.\n\nExamples:\n  horneroctl assistant approve run_abc123 approve\n  horneroctl assistant approve run_abc123 approve --request p1@2\n  horneroctl assistant approve run_abc123 deny\n'
		}
		'assistant clarify' {
			return 'Usage: horneroctl assistant clarify <run-id> "<answer>"\n\nAnswer a Hermes clarification question for a running run.\n\nExamples:\n  horneroctl assistant clarify run_abc123 "use the dark theme"\n'
		}
		'assistant stop' {
			return 'Usage: horneroctl assistant stop <run-id> [--json|--quiet]\n\nCancel a running Hermes run by id (returned by assistant ask).\n\nExamples:\n  horneroctl assistant stop run_abc123\n'
		}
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
		'appearance' {
			return 'Usage: horneroctl appearance <status|sync|doctor|set-*|theme|personality|chromatic|scheme|colors|night-mode|gtk|hyprlock|hyprland> [options]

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
  personality ...     Visual personality layer in shell.json (get, set)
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
Ghostty, btop and Cava colour files, and switches the kitty theme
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
			return 'Usage: horneroctl appearance personality <get|set> [<id>] [--dry-run] [--yes] [--json]

Manage the orthogonal visual personality layer in shell.json
(`appearance.personality`). Supported IDs: cozy, signal, kawaii, quiet,
neo, arcade.

  get                 Read the active personality (read-only)
  set <id>            Write appearance.personality atomically (needs --yes)

Examples:
  horneroctl appearance personality get
  horneroctl appearance personality get --json
  horneroctl appearance personality set signal --dry-run
  horneroctl appearance personality set kawaii --yes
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
  set terminal <kitty|alacritty|ghostty> [--dry-run|--yes]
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
                      Apply default|cozy|cyberpunk|nature|minimal|vaporwave
                      live via hyprctl keywords (needs --yes)
  next [--dry-run]    Cycle to the next profile (needs --yes)
  restore [--dry-run] Re-apply the persisted profile (needs --yes)

Options:
  --ephemeral         Do not persist the selection to disk
  --dry-run           Preview the hyprctl invocations without running them
  --yes               Confirm a mutating action

Profiles come from hyprland.conf.d/animations[-<profile>].conf under
\$XDG_CONFIG_HOME/hypr; the selection persists under \$XDG_STATE_HOME
(hornero/hypr/animations/current).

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
			return 'Usage: horneroctl hypr windows <status|set|restore|rules> [options]\n\n  status              Live gaps/border/rounding/focus, else persisted (read-only)\n  set [flags] [--dry-run]\n                      Apply any subset (needs --yes); omitted\n                      flags keep their current values\n  restore [--dry-run] Re-apply the persisted settings (needs --yes)\n  rules list          List user window rules (read-only)\n  rules add --match class|title --pattern RE --effect float|pin [--yes]\n                      Add a user window rule (user rules file;\n                      applies on Hyprland reload/restart)\n  rules remove --name NAME [--yes]\n                      Remove a user window rule\n\nOptions:\n  --gaps-in <n>       Inner gap 0-100 (default 5)\n  --gaps-out <n>      Outer gap 0-200 (default 20)\n  --border-size <n>   Border width 0-20 (default 2)\n  --rounding <n>      Corner rounding 0-60 (default 10)\n  --follow-mouse <n>  Focus follows mouse 0-2 (default 1)\n  --ephemeral         Do not persist the settings to disk\n  --dry-run           Preview without running\n  --yes               Confirm a mutating action\n\nGeometry and focus apply through hyprctl keyword and persist\nunder \$XDG_STATE_HOME (hornero/hypr/windows/current). Rules live\nin the user window-rules overlay and never edit factory rules.\nHyprland only; Niri uses its own native window configuration and is\nnever faked through this command.\n\nExamples:\n  horneroctl hypr windows status\n  horneroctl hypr windows set --gaps-in 8 --follow-mouse 2 --yes\n  horneroctl hypr windows rules add --match class --pattern kitty --effect float --yes\n  horneroctl hypr windows restore --yes\n'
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
  --new-window        Open Yazi in the configured Kitty, Alacritty, or Ghostty terminal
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
		'completion' {
			return 'Usage: horneroctl completion <bash|zsh|fish>

Print a shell completion script to stdout.

Examples:
  horneroctl completion bash > /etc/bash_completion.d/horneroctl
  horneroctl completion zsh > ~/.zsh/completions/_horneroctl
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
		'store' {
			return 'Usage: horneroctl store <subcommand> [options]

Canonical Verified Application Store engine backed by catalog/apps.v1.json
(arch_native, flatpak, appimage, webapp, vendor_repo, aur, guided).

  search <query>      Search verified catalog [--category C] [--backend B] [--verified-only] [--open-source-only]
  list                List apps [--category C] [--collection COL] [--profile P] [--featured] [--limit N]
  show <id>           Inspect app metadata, provenance, policy, and install status
  categories          List all 12 catalog categories with counts
  collections         List all 10 curated collections
  profiles            List all 9 optional application profiles
  profile-show <id>   Inspect a profile and its open-source vs proprietaryOptIn apps
  installed           List installed catalog and external apps [--backend B]
  install <id>        Install app [--source B] [--scope user|system] [--accept-proprietary] [--allow-aur] [--dry-run] [--yes]
  remove <id>         Remove installed app (preserves user config) [--source B] [--dry-run] [--yes]
  update [id]         Update Flatpak apps or full pacman system [--all] [--backend B] [--dry-run] [--yes]
  launch <id>         Launch an installed app detached [--dry-run]
  sources             Show backend capability matrix
  permissions <id>    Inspect Flatpak permissions [--open-flatseal] [--dry-run]
  appimage            Manage user-space AppImages (list|import|remove)
  webapp              Manage isolated WebApps via webapp.v (list|add|remove)
  policy              Inspect or update store policy (show|set|reset)
  manifest            Declarative app manifests (export|import|apply)
  queue               Onboarding install queue (list|add|remove|run|clear)
  gui [app-id]        Open Hornero Apps UI via Quickshell IPC [--dry-run]
  doctor              Verify catalog, Flatpak, Flathub, AppStream, FUSE2, polkit, and portals

Examples:
  horneroctl store categories --json
  horneroctl store search chatgpt --json
  horneroctl store show claude-desktop --json
  horneroctl store install firefox --dry-run
  horneroctl store doctor --json
'
		}
		'store search' {
			return 'Usage: horneroctl store search <query> [--category C] [--backend B] [--verified-only] [--open-source-only] [--json]

Examples:
  horneroctl store search firefox --json
  horneroctl store search chatgpt --verified-only --json
'
		}
		'store list' {
			return 'Usage: horneroctl store list [--category C] [--collection COL] [--profile P] [--featured] [--limit N] [--json]

Examples:
  horneroctl store list --featured --limit 10 --json
  horneroctl store list --collection ai-workstation --json
'
		}
		'store show' {
			return 'Usage: horneroctl store show <id> [--json]

Examples:
  horneroctl store show claude-desktop --json
  horneroctl store show firefox
'
		}
		'store categories' {
			return 'Usage: horneroctl store categories [--json]

Examples:
  horneroctl store categories --json
'
		}
		'store collections' {
			return 'Usage: horneroctl store collections [--json]

Examples:
  horneroctl store collections --json
'
		}
		'store profiles' {
			return 'Usage: horneroctl store profiles [--json]

Examples:
  horneroctl store profiles --json
'
		}
		'store profile-show' {
			return 'Usage: horneroctl store profile-show <id> [--json]

Examples:
  horneroctl store profile-show ai-native-workstation --json
'
		}
		'store installed' {
			return 'Usage: horneroctl store installed [--backend B] [--json]

Examples:
  horneroctl store installed --json
  horneroctl store installed --backend flatpak --json
'
		}
		'store install' {
			return 'Usage: horneroctl store install <id> [--source BACKEND] [--scope user|system] [--accept-proprietary] [--allow-aur] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store install firefox --dry-run
  horneroctl store install firefox --yes
  horneroctl store install spotify --accept-proprietary --yes
'
		}
		'store remove' {
			return 'Usage: horneroctl store remove <id> [--source BACKEND] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store remove firefox --dry-run
  horneroctl store remove firefox --yes
'
		}
		'store update' {
			return 'Usage: horneroctl store update [id] [--all] [--backend B] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store update --all --dry-run
  horneroctl store update --backend flatpak --yes
'
		}
		'store launch' {
			return 'Usage: horneroctl store launch <id> [--dry-run] [--json]

Examples:
  horneroctl store launch firefox --dry-run
'
		}
		'store sources' {
			return 'Usage: horneroctl store sources [--json]

Examples:
  horneroctl store sources --json
'
		}
		'store permissions' {
			return 'Usage: horneroctl store permissions <id> [--open-flatseal] [--dry-run] [--json]

Examples:
  horneroctl store permissions org.mozilla.firefox --dry-run
  horneroctl store permissions flatseal --open-flatseal --dry-run
'
		}
		'store appimage' {
			return 'Usage: horneroctl store appimage <list|import|remove> ... [--dry-run] [--yes] [--json]

Manage user-space AppImages under \$XDG_DATA_HOME/hornero/appimages/.

Examples:
  horneroctl store appimage list --json
  horneroctl store appimage import ./MyApp.AppImage --id my-app --dry-run
  horneroctl store appimage remove my-app --yes
'
		}
		'store webapp' {
			return 'Usage: horneroctl store webapp <list|add|remove> ... [--profile-dir DIR] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store webapp list --json
  horneroctl store webapp add claude-web --name Claude --url https://claude.ai --dry-run
  horneroctl store webapp remove claude-web --yes
'
		}
		'store policy' {
			return 'Usage: horneroctl store policy <show|set|reset> [--verified-only BOOL] [--open-source-only BOOL] [--aur-policy MODE] [--allowed-sources CSV] [--proprietary-policy MODE] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store policy show --json
  horneroctl store policy set --verified-only true --yes
  horneroctl store policy reset --yes
'
		}
		'store manifest' {
			return 'Usage: horneroctl store manifest <export|import|apply> <file> [--accept-proprietary] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store manifest export ./apps.json --dry-run
  horneroctl store manifest import ./apps.json --json
  horneroctl store manifest apply ./apps.json --dry-run
'
		}
		'store queue' {
			return 'Usage: horneroctl store queue <list|add|remove|run|clear> [id] [--dry-run] [--yes] [--json]

Examples:
  horneroctl store queue list --json
  horneroctl store queue add firefox --yes
  horneroctl store queue run --dry-run
'
		}
		'store gui' {
			return 'Usage: horneroctl store gui [app-id] [--dry-run]

Examples:
  horneroctl store gui --dry-run
  horneroctl store gui firefox --dry-run
'
		}
		'store doctor' {
			return 'Usage: horneroctl store doctor [--json]

Examples:
  horneroctl store doctor
  horneroctl store doctor --json
'
		}
		'playground' {
			return 'Usage: horneroctl playground <doctor|profiles|scenarios|status|up|down> [options]

Hornero Playground host diagnostics, canonical Display/Image profiles,
Demo Studio scenarios, and local VM lifecycle orchestration
(HorneroOS/playground#1).

  doctor              Read-only host KVM/VirGL/OVMF/FFmpeg/Kdenlive/RAM/CPU checks
  profiles            List the 7 Display Profiles and 6 Image Profiles
  scenarios           List the 10 Demo Studio / YouTube Scenarios
  status              Read-only playground & presenter state summary
  up                  Launch a local ephemeral VM (--provider local [--dry-run] [--yes])
  down                Stop an active local playground session ([--dry-run] [--yes])

Non-local paid cloud providers (hetzner, gcp, aws) are refused by default and
point to HorneroOS/playground Terraform IaC docs.

Examples:
  horneroctl playground doctor --json
  horneroctl playground profiles --json
  horneroctl playground scenarios --json
  horneroctl playground status --json
  horneroctl playground up --provider local --dry-run
  horneroctl playground down --dry-run
'
		}
		'playground doctor' {
			return 'Usage: horneroctl playground doctor [--json|--quiet]

Strictly read-only checks with zero external calls: /dev/kvm,
/dev/dri/renderD*, qemu-system-x86_64, qemu-img, ffmpeg, ffprobe,
kdenlive, systemd-run, OVMF 4M firmware paths, and host RAM/CPU.

Examples:
  horneroctl playground doctor
  horneroctl playground doctor --json
'
		}
		'playground profiles' {
			return 'Usage: horneroctl playground profiles [--kind all|display|image] [--json|--quiet]

List the 7 Display Profiles (hd 1280x720, fhd 1920x1080 [default],
qhd 2560x1440, uhd4k 3840x2160, ultrawide 3440x1440, vertical 1080x1920,
custom) and 6 Image Profiles (standard-vm, public-playground, presenter,
qa, screenshot, video).

Examples:
  horneroctl playground profiles
  horneroctl playground profiles --json
  horneroctl playground profiles --kind display --json
'
		}
		'playground scenarios' {
			return 'Usage: horneroctl playground scenarios [--json|--quiet]

List the 10 canonical Demo Studio / YouTube Scenarios:
introducing-horneroos, installing-and-exploring, first-flight,
personalize-desktop, hornero-apps, ai-native-workstation,
meet-companion, creative-studio, extensions-marketplace,
release-highlights.

Examples:
  horneroctl playground scenarios
  horneroctl playground scenarios --json
'
		}
		'playground status' {
			return 'Usage: horneroctl playground status [--json|--quiet]

Read-only summary of local playground state, active presenter status,
and host KVM/VirGL readiness.

Examples:
  horneroctl playground status
  horneroctl playground status --json
'
		}
		'playground up' {
			return 'Usage: horneroctl playground up [--provider local] [--profile <id>] [--resolution <WxH|profile>] [--image <qcow2>] [--iso <iso>] [--ram <size>] [--cpus <n>] [--dry-run] [--yes] [--json]

Preview or launch a local ephemeral QEMU/KVM Playground VM. Non-local paid
cloud providers (e.g. hetzner, gcp, aws) are refused with a pointer to
HorneroOS/playground Terraform IaC docs.

Examples:
  horneroctl playground up --provider local --dry-run
  horneroctl playground up --provider local --profile presenter --resolution 1920x1080 --dry-run
  horneroctl playground up --provider local --image ./horneroos.qcow2 --yes
'
		}
		'playground down' {
			return 'Usage: horneroctl playground down [--dry-run] [--yes] [--json]

Preview or stop an active local Playground VM session.

Examples:
  horneroctl playground down --dry-run
  horneroctl playground down --yes
'
		}
		'presenter' {
			return 'Usage: horneroctl presenter <status|start|stop|record|stop-recording|export> [--resolution 1920x1080] [--scenario <id>] [--fps <30|60>] [--output <dir>] [--dry-run] [--yes] [--json]

Presenter mode and YouTube studio workflow. Reads/writes
\$XDG_STATE_HOME/hornero-presenter/state.json safely (refusing symlinks)
and delegates live DND control to hornero-presenter / qs ipc call notifs.

Canonical YouTube export bundle structure:
  hornero-<scenario>/{recordings/{desktop-master.mkv,desktop-preview.mp4},audio/{system.flac,narration.flac},screenshots/,thumbnails/,chapters.json,subtitles.srt,project.kdenlive,manifest.json}

Examples:
  horneroctl presenter status --json
  horneroctl presenter start --resolution 1920x1080 --dry-run
  horneroctl presenter start --scenario first-flight --resolution 3840x2160 --fps 60 --dry-run
  horneroctl presenter record --scenario first-flight --resolution 1920x1080 --fps 60 --dry-run
  horneroctl presenter stop-recording --dry-run
  horneroctl presenter export --scenario first-flight --resolution 3840x2160 --fps 60 --dry-run
  horneroctl presenter stop --dry-run
'
		}
		'presenter status' {
			return 'Usage: horneroctl presenter status [--json|--quiet]

Read-only presenter status from \$XDG_STATE_HOME/hornero-presenter/state.json
(refusing symlinks) plus live Quickshell DND probe when available.

Examples:
  horneroctl presenter status
  horneroctl presenter status --json
'
		}
		'presenter start' {
			return 'Usage: horneroctl presenter start [--resolution <WxH|profile>] [--scenario <id>] [--fps <30|60>] [--dry-run] [--yes] [--json]

Validate display resolution (hd|fhd|qhd|uhd4k|ultrawide|vertical or WxH),
FPS (30|60), and optional scenario ID, then build/execute the presenter
startup plan (delegating to hornero-presenter / qs ipc call notifs enableDnd).

Examples:
  horneroctl presenter start --resolution 1920x1080 --dry-run
  horneroctl presenter start --scenario first-flight --resolution 3840x2160 --fps 60 --dry-run
  horneroctl presenter start --resolution fhd --yes
'
		}
		'presenter stop' {
			return 'Usage: horneroctl presenter stop [--dry-run] [--yes] [--json]

Disable Presenter Mode and restore prior Quickshell notification DND state.

Examples:
  horneroctl presenter stop --dry-run
  horneroctl presenter stop --yes
'
		}
		'presenter record' {
			return 'Usage: horneroctl presenter record [--resolution <WxH|profile>] [--scenario <id>] [--fps <30|60>] [--output <dir>] [--dry-run] [--yes] [--json]

Plan or start presenter screen + PipeWire audio capture targeting the
canonical recordings/desktop-master.mkv path.

Examples:
  horneroctl presenter record --scenario first-flight --resolution 1920x1080 --fps 60 --dry-run
  horneroctl presenter record --scenario introducing-horneroos --resolution uhd4k --yes
'
		}
		'presenter stop-recording' {
			return 'Usage: horneroctl presenter stop-recording [--resolution <WxH|profile>] [--scenario <id>] [--fps <30|60>] [--dry-run] [--yes] [--json]

Plan or finalize an active presenter recording and generate preview MP4.

Examples:
  horneroctl presenter stop-recording --dry-run
  horneroctl presenter stop-recording --yes
'
		}
		'presenter export' {
			return 'Usage: horneroctl presenter export [--scenario <id>] [--resolution <WxH|profile>] [--fps <30|60>] [--output <dir>] [--dry-run] [--yes] [--json]

Emit or scaffold the canonical YouTube bundle structure:
  hornero-<scenario>/{recordings/{desktop-master.mkv,desktop-preview.mp4},audio/{system.flac,narration.flac},screenshots/,thumbnails/,chapters.json,subtitles.srt,project.kdenlive,manifest.json}

Examples:
  horneroctl presenter export --scenario first-flight --resolution 3840x2160 --fps 60 --dry-run
  horneroctl presenter export --scenario introducing-horneroos --output ./bundles --yes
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
			return ''
		}
	}
}

pub fn bash_completion() string {
	return '# horneroctl bash completion
_horneroctl_completions() {
  local cur cmds="version doctor compositor shell appearance config package update backup power lock hypr displays plugin hardware audio bluetooth completion welcome mode wallpaper capture apps store system assistant studio gaming recovery kernel repo perf security boot agent github profile nest playground presenter help"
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
	cmds=(version doctor compositor shell appearance config package update backup power lock hypr displays plugin hardware audio bluetooth completion welcome mode wallpaper capture apps store system assistant studio gaming recovery kernel repo perf security boot agent github profile nest playground presenter help)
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
complete -c horneroctl -f -n __fish_use_subcommand -a plugin -d "Plugins"
complete -c horneroctl -f -n __fish_use_subcommand -a assistant -d "Assistant"
complete -c horneroctl -f -n __fish_use_subcommand -a bluetooth -d "Bluetooth"
complete -c horneroctl -f -n __fish_use_subcommand -a help -d "Help"
'
}
