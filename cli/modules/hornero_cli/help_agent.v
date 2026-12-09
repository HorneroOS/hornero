module hornero_cli

fn agent_command_help(name string) ?string {
	match name {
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
		else {
			return none
		}
	}
}
