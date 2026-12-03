module hornero_cli

import hornero_core

// split_globals extracts --json/--quiet anywhere before a `--` separator.
// Everything after `--` is passthrough and left untouched.
pub fn split_globals(argv []string) (hornero_core.RenderMode, []string) {
	mut mode := hornero_core.RenderMode.human
	mut rest := []string{}
	mut passthrough := false
	for a in argv {
		if passthrough {
			rest << a
			continue
		}
		if a == '--' {
			passthrough = true
			rest << a
			continue
		}
		if a == '--json' {
			mode = .json
			continue
		}
		if a == '--quiet' {
			mode = .quiet
			continue
		}
		rest << a
	}
	return mode, rest
}

pub fn wants_help(args []string) bool {
	for a in args {
		if a in ['-h', '--help'] {
			return true
		}
		if a == '--' {
			return false
		}
	}
	return false
}

pub struct ShellCmdOptions {
pub:
	sub         string
	dry_run     bool
	yes         bool
	lines       int
	passthrough []string
}

pub fn parse_shell_cmd(args []string) !ShellCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl shell status')
	}
	sub := args[0]
	if sub !in ['status', 'ipc', 'start', 'stop', 'restart', 'logs'] {
		return error('unknown shell subcommand: ${sub}.\nRun: horneroctl shell --help')
	}
	mut dry_run := false
	mut yes := false
	mut lines := 0
	mut passthrough := []string{}
	mut i := 1
	mut sep := false
	for i < args.len {
		a := args[i]
		if sep {
			passthrough << a
			i++
			continue
		}
		if a == '--' {
			sep = true
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--lines' {
			if sub != 'logs' {
				return error('--lines belongs to shell logs.\nExample: horneroctl shell logs --lines 100')
			}
			if i + 1 >= args.len || args[i + 1].starts_with('-') || args[i + 1].len == 0 {
				return error('missing value for --lines.\nExample: horneroctl shell logs --lines 100')
			}
			lines = args[i + 1].int()
			if lines <= 0 {
				return error('invalid value for --lines: ${args[i + 1]}.\nExample: horneroctl shell logs --lines 100')
			}
			i += 2
			continue
		}
		if a.starts_with('--lines=') {
			if sub != 'logs' {
				return error('--lines belongs to shell logs.\nExample: horneroctl shell logs --lines 100')
			}
			lines = a.all_after('=').int()
			if lines <= 0 {
				return error('invalid value for --lines: ${a}.\nExample: horneroctl shell logs --lines 100')
			}
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl shell ipc --dry-run -- show')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl shell --help')
	}
	if sub == 'ipc' && (yes || lines > 0) {
		return error('shell ipc takes no --yes/--lines.\nExample: horneroctl shell ipc --dry-run -- show')
	}
	if sub == 'status' && (dry_run || yes || lines > 0 || passthrough.len > 0) {
		return error('shell status takes no arguments.\nExample: horneroctl shell status')
	}
	if sub in ['start', 'stop', 'restart'] && passthrough.len > 0 {
		return error('unexpected argument: ${passthrough[0]}.\nRun: horneroctl shell --help')
	}
	if sub == 'logs' && (yes || passthrough.len > 0) {
		return error('shell logs takes no --yes or passthrough arguments.\nExample: horneroctl shell logs --lines 100')
	}
	return ShellCmdOptions{
		sub:         sub
		dry_run:     dry_run
		yes:         yes
		lines:       lines
		passthrough: passthrough
	}
}

pub struct AgentRunCmdOptions {
pub:
	id             string
	sandbox        bool
	workspace      string
	no_net         bool
	allow_git_auth bool
	dry_run        bool
	passthrough    []string
}

pub fn parse_agent_run(args []string) !AgentRunCmdOptions {
	mut id := ''
	mut sandbox := false
	mut workspace := ''
	mut no_net := false
	mut allow_git_auth := false
	mut dry_run := false
	mut passthrough := []string{}
	mut sep := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if sep {
			passthrough << a
			i++
			continue
		}
		if a == '--' {
			sep = true
			i++
			continue
		}
		if a == '--sandbox' {
			sandbox = true
			i++
			continue
		}
		if a == '--no-net' {
			no_net = true
			i++
			continue
		}
		if a == '--allow-git-auth' {
			allow_git_auth = true
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--workspace' {
			if i + 1 >= args.len || args[i + 1].len == 0 {
				return error('missing value for --workspace.\nExample: horneroctl agent run codex --sandbox --workspace . --dry-run')
			}
			workspace = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('--workspace=') {
			workspace = a.all_after('=')
			if workspace.len == 0 {
				return error('missing value for --workspace.\nExample: horneroctl agent run codex --sandbox --workspace . --dry-run')
			}
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl agent run codex --sandbox --dry-run')
		}
		if id.len > 0 {
			return error('unexpected argument: ${a}.\nExample: horneroctl agent run codex --sandbox --dry-run')
		}
		id = a
		i++
	}
	if id.len == 0 {
		return error('expected an agent id.\nExample: horneroctl agent run codex --sandbox --dry-run')
	}
	hornero_core.agent_by_id(id) or {
		return error('unknown agent id: ${id}.\nExample: horneroctl agent run codex --sandbox --dry-run')
	}
	if !sandbox {
		return error('agent run requires --sandbox.\nExample: horneroctl agent run ${id} --sandbox --dry-run')
	}
	return AgentRunCmdOptions{
		id:             id
		sandbox:        sandbox
		workspace:      workspace
		no_net:         no_net
		allow_git_auth: allow_git_auth
		dry_run:        dry_run
		passthrough:    passthrough
	}
}

pub struct AppearanceCmdOptions {
pub:
	sub     string
	value   string
	dry_run bool
	yes     bool
}

// parse_appearance_cmd parses `appearance <status|sync|doctor|
// set-wallpaper|set-gtk|set-icons|set-gtk-color-scheme>` arguments.
pub fn parse_appearance_cmd(args []string) !AppearanceCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance status')
	}
	sub := args[0]
	if sub !in ['status', 'sync', 'doctor', 'set-wallpaper', 'set-gtk', 'set-icons',
		'set-gtk-color-scheme', 'sync-qt', 'set-qt'] {
		return error('unknown appearance subcommand: ${sub}.\nRun: horneroctl appearance --help')
	}
	mut value := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance sync --dry-run')
		}
		if value.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl appearance --help')
		}
		value = a
		i++
	}
	if sub in ['status', 'sync', 'doctor'] && value.len > 0 {
		return error('appearance ${sub} takes no value.\nExample: horneroctl appearance ${sub} --dry-run')
	}
	if sub.starts_with('set-') && value.len == 0 {
		return error('missing value.\nExample: horneroctl appearance ${sub} <value> --dry-run')
	}
	return AppearanceCmdOptions{
		sub:     sub
		value:   value
		dry_run: dry_run
		yes:     yes
	}
}

// ThemeCmdOptions covers `appearance theme <list|show|get|apply|set>`.
pub struct ThemeCmdOptions {
pub:
	leaf      string // list | show | get | apply | set
	id        string
	wallpaper string
	full      bool // list --full: full manifest array as JSON
	dry_run   bool
	yes       bool
}

pub fn parse_appearance_theme(args []string) !ThemeCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance theme list')
	}
	leaf := args[0]
	if leaf !in ['list', 'show', 'get', 'apply', 'set'] {
		return error('unknown theme subcommand: ${leaf}.\nRun: horneroctl appearance theme --help')
	}
	mut id := ''
	mut wallpaper := ''
	mut full := false
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--full' && leaf == 'list' {
			full = true
			i++
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--wallpaper' {
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --wallpaper.\nExample: horneroctl appearance theme apply hornero-signal-night --wallpaper ~/wall.jpg --dry-run')
			}
			wallpaper = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance theme list')
		}
		if id.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl appearance theme --help')
		}
		id = a
		i++
	}
	if leaf in ['show', 'apply', 'set'] && id.len == 0 {
		if leaf == 'set' {
			return error('missing theme id.\nExample: horneroctl appearance theme set hornero-signal-night --dry-run')
		}
		return error('missing theme id.\nExample: horneroctl appearance theme ${leaf} hornero-signal-night')
	}
	if leaf == 'list' && (dry_run || yes || wallpaper.len > 0 || id.len > 0) {
		return error('theme list takes no flags except --full.\nExample: horneroctl appearance theme list --full')
	}
	if leaf == 'show' && (dry_run || yes || wallpaper.len > 0) {
		return error('theme show takes no flags.\nExample: horneroctl appearance theme show hornero-signal-night')
	}
	if leaf == 'get' && (id.len > 0 || yes || wallpaper.len > 0) {
		return error('theme get takes no arguments.\nExample: horneroctl appearance theme get')
	}
	if leaf == 'set' && wallpaper.len > 0 {
		return error('theme set applies the official pack as-is; custom wallpaper needs apply.\nExample: horneroctl appearance theme apply ${id} --wallpaper ~/wall.jpg --dry-run')
	}
	return ThemeCmdOptions{
		leaf:      leaf
		id:        id
		wallpaper: wallpaper
		full:      full
		dry_run:   dry_run
		yes:       yes
	}
}

// SchemeCmdOptions covers `appearance scheme <status|current>` (both
// read-only views of the live Hornero Signal scheme).
pub struct SchemeCmdOptions {
pub:
	leaf string // status | current
}

pub fn parse_appearance_scheme(args []string) !SchemeCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance scheme status')
	}
	leaf := args[0]
	if leaf !in ['status', 'current'] {
		return error('unknown scheme subcommand: ${leaf}.\nRun: horneroctl appearance scheme --help')
	}
	for a in args[1..] {
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance scheme ${leaf}')
		}
		return error('scheme ${leaf} takes no arguments.\nExample: horneroctl appearance scheme ${leaf}')
	}
	return SchemeCmdOptions{
		leaf: leaf
	}
}

// ColorsCmdOptions covers `appearance colors <status|generate|concept|
// export>`. `status` previews the smart concepts (read-only); `generate`
// rewrites the smart-color files from the live scheme (needs --yes);
// `concept <name>` resolves one concept; `export` prints shell variables.
pub struct ColorsCmdOptions {
pub:
	leaf    string // status | generate | concept | export
	value   string // concept name for `concept`
	dry_run bool
	yes     bool
}

// parse_appearance_colors parses `appearance colors <...>` arguments.
pub fn parse_appearance_colors(args []string) !ColorsCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance colors status')
	}
	leaf := args[0]
	if leaf !in ['status', 'generate', 'concept', 'export'] {
		return error('unknown colors subcommand: ${leaf}.\nRun: horneroctl appearance colors --help')
	}
	mut value := ''
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance colors ${leaf} --dry-run')
		}
		if leaf != 'concept' || value.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl appearance colors --help')
		}
		value = a
	}
	if leaf == 'status' && yes {
		return error('colors status takes no arguments.\nExample: horneroctl appearance colors status --dry-run')
	}
	if leaf == 'concept' && value.len == 0 {
		return error('missing concept.\nExample: horneroctl appearance colors concept error')
	}
	return ColorsCmdOptions{
		leaf:    leaf
		value:   value
		dry_run: dry_run
		yes:     yes
	}
}

// NightModeCmdOptions covers `appearance night-mode <verb>`: status and
// the bar helpers are read-only; toggle/on/off/set/schedule/override resume/sync mutate (need --yes).
pub struct NightModeCmdOptions {
pub:
	leaf            string // status | toggle | auto | on | enable | off | disable | set | schedule | override | sync | status-icon | status-text | backends
	dry_run         bool
	yes             bool
	temperature     int
	day_temp        int
	night_temp      int
	schedule        string
	from_min        int = -1
	to_min          int = -1
	has_coords      bool
	lat             f64
	lon             f64
	scheduled       bool
	override_action string
}

fn parse_night_temp_strict(raw string, flag string) !int {
	if raw.len == 0 {
		return error('${flag} needs a Kelvin value.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
	}
	for b in raw.bytes() {
		if !b.is_digit() {
			return error('temperature must be between 1000 and 6500 K.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
		}
	}
	val := raw.int()
	if val < 1000 || val > 6500 {
		return error('temperature must be between 1000 and 6500 K.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
	}
	return val
}

fn parse_night_coord_strict(raw string, flag string, min_v f64, max_v f64) !f64 {
	s := raw.trim_space()
	if s.len == 0 {
		return error('${flag} needs a numeric coordinate.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
	}
	mut has_digit := false
	mut dots := 0
	for idx, b in s.bytes() {
		if idx == 0 && (b == `-` || b == `+`) {
			continue
		}
		if b == `.` {
			dots++
			if dots > 1 {
				return error('invalid coordinate for ${flag}: ${raw}.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
			}
			continue
		}
		if !b.is_digit() {
			return error('invalid coordinate for ${flag}: ${raw}.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
		}
		has_digit = true
	}
	if !has_digit {
		return error('invalid coordinate for ${flag}: ${raw}.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
	}
	val := s.f64()
	if val < min_v || val > max_v {
		return error('${flag} must be between ${min_v} and ${max_v}.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
	}
	return val
}

// parse_appearance_night_mode parses `appearance night-mode <verb>` arguments.
pub fn parse_appearance_night_mode(args []string) !NightModeCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance night-mode status')
	}
	leaf := args[0]
	if leaf !in ['status', 'toggle', 'auto', 'on', 'enable', 'off', 'disable', 'set', 'schedule',
		'override', 'sync', 'status-icon', 'status-text', 'backends'] {
		return error('unknown night-mode subcommand: ${leaf}.\nRun: horneroctl appearance night-mode --help')
	}
	mut dry_run := false
	mut yes := false
	mut temperature := 0
	mut day_temp := 0
	mut night_temp := 0
	mut schedule := ''
	mut from_min := -1
	mut to_min := -1
	mut has_lat := false
	mut has_lon := false
	mut lat := 0.0
	mut lon := 0.0
	mut scheduled := false
	mut override_action := ''
	mut i := 1
	for i < args.len {
		a := args[i]
		i++
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a == '--scheduled' {
			scheduled = true
			continue
		}
		if leaf == 'schedule' && a in ['status', 'set', 'solar', 'clear'] && schedule.len == 0 {
			schedule = a
			continue
		}
		if leaf == 'override' && a in ['status', 'resume'] && override_action.len == 0 {
			override_action = a
			continue
		}
		if a == '--from' || a == '--to' || a.starts_with('--from=') || a.starts_with('--to=') {
			is_from := a == '--from' || a.starts_with('--from=')
			flag := if is_from { '--from' } else { '--to' }
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('${flag} needs an HH:MM time.\nExample: horneroctl appearance night-mode schedule set --from 22:00 --to 07:00 --yes')
				}
				raw = args[i]
				i++
			}
			mins, valid := hornero_core.night_parse_hhmm(raw)
			if !valid {
				return error('invalid time for ${flag} (want HH:MM, 00:00-23:59).\nExample: horneroctl appearance night-mode schedule set --from 22:00 --to 07:00 --yes')
			}
			if is_from {
				from_min = mins
			} else {
				to_min = mins
			}
			continue
		}
		if a == '--temperature' || a.starts_with('--temperature=') {
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('--temperature needs a Kelvin value.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
				}
				raw = args[i]
				i++
			}
			temperature = parse_night_temp_strict(raw, '--temperature')!
			continue
		}
		if a == '--day-temp' || a.starts_with('--day-temp=') {
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('--day-temp needs a Kelvin value.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --day-temp 6500 --night-temp 3500 --yes')
				}
				raw = args[i]
				i++
			}
			day_temp = parse_night_temp_strict(raw, '--day-temp')!
			continue
		}
		if a == '--night-temp' || a.starts_with('--night-temp=') {
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('--night-temp needs a Kelvin value.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --day-temp 6500 --night-temp 3500 --yes')
				}
				raw = args[i]
				i++
			}
			night_temp = parse_night_temp_strict(raw, '--night-temp')!
			continue
		}
		if a == '--lat' || a.starts_with('--lat=') {
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('--lat needs a latitude value.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
				}
				raw = args[i]
				i++
			}
			lat = parse_night_coord_strict(raw, '--lat', -90.0, 90.0)!
			has_lat = true
			continue
		}
		if a == '--lon' || a.starts_with('--lon=') {
			mut raw := ''
			if a.contains('=') {
				raw = a.all_after('=')
			} else {
				if i >= args.len {
					return error('--lon needs a longitude value.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
				}
				raw = args[i]
				i++
			}
			lon = parse_night_coord_strict(raw, '--lon', -180.0, 180.0)!
			has_lon = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance night-mode status --dry-run')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl appearance night-mode --help')
	}
	if leaf in ['status', 'status-icon', 'status-text', 'backends'] && yes {
		return error('night-mode ${leaf} takes no --yes.\nExample: horneroctl appearance night-mode ${leaf}')
	}
	if leaf == 'schedule' && schedule in ['', 'status'] && (yes || dry_run) {
		return error('night-mode schedule status takes no --yes/--dry-run.\nExample: horneroctl appearance night-mode schedule status')
	}
	if leaf == 'override' && override_action in ['', 'status'] && (yes || dry_run) {
		return error('night-mode override status takes no --yes/--dry-run.\nExample: horneroctl appearance night-mode override status')
	}
	if temperature > 0 && leaf !in ['on', 'enable', 'set', 'toggle', 'auto'] {
		return error('--temperature applies to on/set/toggle.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
	}
	if (day_temp > 0 || night_temp > 0) && !(leaf == 'set' || (leaf == 'schedule' && schedule == 'solar')) {
		return error('--day-temp/--night-temp apply to set or schedule solar.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --day-temp 6500 --night-temp 3500 --yes')
	}
	if day_temp > 0 && night_temp > 0 && night_temp >= day_temp {
		return error('--night-temp (${night_temp}K) must be lower than --day-temp (${day_temp}K).\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --day-temp 6500 --night-temp 3500 --yes')
	}
	if (from_min >= 0 || to_min >= 0) && leaf != 'schedule' {
		return error('--from/--to apply to schedule set.\nExample: horneroctl appearance night-mode schedule set --from 22:00 --to 07:00 --yes')
	}
	if has_lat != has_lon {
		return error('--lat and --lon must be passed together.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
	}
	if (has_lat || has_lon) && !(leaf == 'schedule' && schedule == 'solar') {
		return error('--lat/--lon apply to schedule solar.\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
	}
	if scheduled && leaf !in ['on', 'enable', 'off', 'disable', 'sync'] {
		return error('--scheduled applies to on/off/sync.\nExample: horneroctl appearance night-mode sync --scheduled --yes')
	}
	return NightModeCmdOptions{
		leaf:            leaf
		dry_run:         dry_run
		yes:             yes
		temperature:     temperature
		day_temp:        day_temp
		night_temp:      night_temp
		schedule:        schedule
		from_min:        from_min
		to_min:          to_min
		has_coords:      has_lat && has_lon
		lat:             lat
		lon:             lon
		scheduled:       scheduled
		override_action: override_action
	}
}

// GtkCmdOptions covers `appearance gtk <verb>`: the GTK theme operations
// (list, current, apply, set-icons, color-scheme, sync-color-scheme,
// theme, auto, icons, info), all native.
pub struct GtkCmdOptions {
pub:
	leaf    string
	value   string
	extra   []string
	dry_run bool
	yes     bool
}

// parse_appearance_gtk parses `appearance gtk <verb>` arguments.
pub fn parse_appearance_gtk(args []string) !GtkCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance gtk list')
	}
	leaf := args[0]
	if leaf !in ['list', 'current', 'current-icon', 'current-color-scheme', 'apply', 'set-icons',
		'color-scheme', 'sync-color-scheme', 'theme', 'auto', 'icons', 'info', 'select'] {
		return error('unknown gtk subcommand: ${leaf}.\nRun: horneroctl appearance gtk --help')
	}
	mut value := ''
	mut extra := []string{}
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance gtk ${leaf} --dry-run')
		}
		if value.len == 0 {
			value = a
		} else {
			extra << a
		}
		i++
	}
	if leaf in ['list', 'icons', 'current', 'current-icon', 'current-color-scheme', 'sync-color-scheme',
		'auto']
		&& (value.len > 0 || extra.len > 0) {
		return error('gtk ${leaf} takes no value.\nExample: horneroctl appearance gtk ${leaf} --dry-run')
	}
	if leaf == 'select' && (value.len > 0 || extra.len > 0) {
		return error('gtk select takes no value.\nExample: horneroctl appearance gtk select --dry-run')
	}
	if leaf in ['apply', 'set-icons', 'color-scheme', 'info'] && value.len == 0 {
		return error('missing value.\nExample: horneroctl appearance gtk ${leaf} <value> --dry-run')
	}
	if leaf == 'apply' && extra.len > 2 {
		return error('too many values.\nExample: horneroctl appearance gtk apply Orchis-Dark Numix-Circle prefer-dark --dry-run')
	}
	return GtkCmdOptions{
		leaf:    leaf
		value:   value
		extra:   extra
		dry_run: dry_run
		yes:     yes
	}
}

// HyprlockCmdOptions covers `appearance hyprlock` (regenerate
// colors-hyprlock.conf from the live scheme).
pub struct HyprlockCmdOptions {
pub:
	wallpaper string
	dry_run   bool
	yes       bool
}

// HyprlandCmdOptions covers `appearance hyprland` (regenerate
// colors-hyprland.lua from the live scheme).
pub struct HyprlandCmdOptions {
pub:
	dry_run bool
	yes     bool
}

// parse_appearance_hyprland parses `appearance hyprland` arguments.
pub fn parse_appearance_hyprland(args []string) !HyprlandCmdOptions {
	mut dry_run := false
	mut yes := false
	for a in args {
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance hyprland --dry-run')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl appearance hyprland --help')
	}
	return HyprlandCmdOptions{
		dry_run: dry_run
		yes:     yes
	}
}

// parse_appearance_hyprlock parses `appearance hyprlock` arguments.
pub fn parse_appearance_hyprlock(args []string) !HyprlockCmdOptions {
	mut wallpaper := ''
	mut dry_run := false
	mut yes := false
	mut i := 0
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--wallpaper' {
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --wallpaper.\nExample: horneroctl appearance hyprlock --wallpaper ~/wall.jpg --dry-run')
			}
			wallpaper = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance hyprlock --dry-run')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl appearance hyprlock --help')
	}
	return HyprlockCmdOptions{
		wallpaper: wallpaper
		dry_run:   dry_run
		yes:       yes
	}
}

// PresetCmdOptions covers `shell preset <list|current|apply>`.
pub struct PresetCmdOptions {
pub:
	leaf    string // list | current | apply
	name    string // apply preset name
	full    bool   // list --full: full entry array as JSON
	dry_run bool
	yes     bool
}

pub fn parse_shell_preset(args []string) !PresetCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl shell preset list')
	}
	leaf := args[0]
	if leaf !in ['list', 'current', 'apply'] {
		return error('unknown preset subcommand: ${leaf}.\nRun: horneroctl shell preset --help')
	}
	mut name := ''
	mut full := false
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--full' && leaf == 'list' {
			full = true
			continue
		}
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl shell preset ${leaf} --dry-run')
		}
		if leaf == 'apply' && name.len == 0 {
			name = a
			continue
		}
		return error('unexpected argument: ${a}.\nExample: horneroctl shell preset ${leaf}')
	}
	if leaf == 'apply' && name.len == 0 {
		return error('missing preset name.\nExample: horneroctl shell preset apply hornero-left --dry-run')
	}
	if leaf == 'current' && (dry_run || yes) {
		return error('preset current takes no flags.\nExample: horneroctl shell preset current')
	}
	if leaf == 'list' && (dry_run || yes) {
		return error('preset list takes no flags except --full.\nExample: horneroctl shell preset list --full')
	}
	return PresetCmdOptions{
		leaf:    leaf
		name:    name
		full:    full
		dry_run: dry_run
		yes:     yes
	}
}

// LockProcessCmdOptions covers `shell lock-process <status|enable|disable>`.
pub struct LockProcessCmdOptions {
pub:
	leaf    string // status | enable | disable
	dry_run bool
	yes     bool
}

pub fn parse_shell_lock_process(args []string) !LockProcessCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl shell lock-process status')
	}
	leaf := args[0]
	if leaf !in ['status', 'enable', 'disable'] {
		return error('unknown lock-process subcommand: ${leaf}.\nRun: horneroctl shell lock-process --help')
	}
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl shell lock-process ${leaf} --dry-run')
		}
		return error('unexpected argument: ${a}.\nExample: horneroctl shell lock-process ${leaf}')
	}
	if leaf == 'status' && (dry_run || yes) {
		return error('lock-process status takes no flags.\nExample: horneroctl shell lock-process status')
	}
	return LockProcessCmdOptions{
		leaf:    leaf
		dry_run: dry_run
		yes:     yes
	}
}

// WelcomeCmdOptions covers
// `welcome <status|set-show-on-login|mark-seen|open|reset|preview-tx>`.
pub struct WelcomePreviewTxCmdOptions {
pub:
	action          string
	payload         string
	theme_id        string
	theme_mode      string
	wallpaper_path  string
	layout_preset   string
	chromatic       string
	personality     string
	experience_mode string
	tx_id           string
	dry_run         bool
	yes             bool
}

pub struct WelcomeCmdOptions {
pub:
	leaf       string
	value      string // set-show-on-login bool arg | open page | mark-seen --revision
	revision   string // mark-seen --revision value
	dry_run    bool
	yes        bool
	preview_tx WelcomePreviewTxCmdOptions
}

fn welcome_take_flag_val(args []string, i int, flag string, example string) !(string, int) {
	a := args[i]
	if a.starts_with(flag + '=') {
		v := a.all_after('=')
		if v.len == 0 {
			return error('missing value for ${flag}.\nExample: ${example}')
		}
		return v, i + 1
	}
	if i + 1 >= args.len || args[i + 1].starts_with('-') {
		return error('missing value for ${flag}.\nExample: ${example}')
	}
	return args[i + 1], i + 2
}

pub fn parse_welcome_preview_tx(args []string) !WelcomePreviewTxCmdOptions {
	if args.len == 0 {
		return error('missing preview-tx subcommand.\nExample: horneroctl welcome preview-tx status')
	}
	action := args[0]
	if action !in ['status', 'begin', 'update', 'commit', 'revert', 'clear', 'write'] {
		return error('unknown welcome preview-tx subcommand: ${action}.\nRun: horneroctl welcome preview-tx --help')
	}
	mut payload := ''
	mut theme_id := ''
	mut theme_mode := ''
	mut wallpaper_path := ''
	mut layout_preset := ''
	mut chromatic := ''
	mut personality := ''
	mut experience_mode := ''
	mut tx_id := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--payload' || a.starts_with('--payload=') {
			v, ni := welcome_take_flag_val(args, i, '--payload', 'horneroctl welcome preview-tx write --payload \'{"schemaVersion":1,"active":false}\' --yes')!
			payload = v
			i = ni
			continue
		}
		if a == '--theme' || a.starts_with('--theme=') {
			v, ni := welcome_take_flag_val(args, i, '--theme', 'horneroctl welcome preview-tx update --theme hornero-signal-night --dry-run')!
			theme_id = v
			i = ni
			continue
		}
		if a == '--mode' || a.starts_with('--mode=') {
			v, ni := welcome_take_flag_val(args, i, '--mode', 'horneroctl welcome preview-tx update --mode dark --dry-run')!
			theme_mode = v
			i = ni
			continue
		}
		if a == '--wallpaper' || a.starts_with('--wallpaper=') {
			v, ni := welcome_take_flag_val(args, i, '--wallpaper', 'horneroctl welcome preview-tx update --wallpaper /path/wall.png --dry-run')!
			wallpaper_path = v
			i = ni
			continue
		}
		if a == '--layout' || a.starts_with('--layout=') {
			v, ni := welcome_take_flag_val(args, i, '--layout', 'horneroctl welcome preview-tx update --layout hornero-left --dry-run')!
			layout_preset = v
			i = ni
			continue
		}
		if a == '--chromatic' || a.starts_with('--chromatic=') {
			v, ni := welcome_take_flag_val(args, i, '--chromatic', 'horneroctl welcome preview-tx update --chromatic false --dry-run')!
			chromatic = v
			i = ni
			continue
		}
		if a == '--personality' || a.starts_with('--personality=') {
			v, ni := welcome_take_flag_val(args, i, '--personality', 'horneroctl welcome preview-tx update --personality cozy --dry-run')!
			personality = v
			i = ni
			continue
		}
		if a == '--experience' || a.starts_with('--experience=') {
			v, ni := welcome_take_flag_val(args, i, '--experience', 'horneroctl welcome preview-tx update --experience everyday --dry-run')!
			experience_mode = v
			i = ni
			continue
		}
		if a == '--tx-id' || a.starts_with('--tx-id=') {
			v, ni := welcome_take_flag_val(args, i, '--tx-id', 'horneroctl welcome preview-tx begin --tx-id tx-1 --dry-run')!
			tx_id = v
			i = ni
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl welcome preview-tx status')
		}
		if action == 'write' && payload.len == 0 {
			payload = a
			i++
			continue
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl welcome preview-tx --help')
	}
	if action == 'status' && (yes || dry_run || payload.len > 0 || theme_id.len > 0 || theme_mode.len > 0
		|| wallpaper_path.len > 0 || layout_preset.len > 0 || chromatic.len > 0
		|| personality.len > 0 || experience_mode.len > 0 || tx_id.len > 0) {
		return error('welcome preview-tx status takes no arguments.\nExample: horneroctl welcome preview-tx status')
	}
	if action == 'write' && payload.len == 0 {
		return error('missing JSON payload for write.\nExample: horneroctl welcome preview-tx write \'{"schemaVersion":1,"active":false}\' --dry-run')
	}
	if action in ['commit', 'revert', 'clear'] && (payload.len > 0 || theme_id.len > 0
		|| theme_mode.len > 0 || wallpaper_path.len > 0 || layout_preset.len > 0
		|| chromatic.len > 0 || personality.len > 0 || experience_mode.len > 0 || tx_id.len > 0) {
		return error('welcome preview-tx ${action} takes no field flags.\nExample: horneroctl welcome preview-tx ${action} --dry-run')
	}
	return WelcomePreviewTxCmdOptions{
		action:          action
		payload:         payload
		theme_id:        theme_id
		theme_mode:      theme_mode
		wallpaper_path:  wallpaper_path
		layout_preset:   layout_preset
		chromatic:       chromatic
		personality:     personality
		experience_mode: experience_mode
		tx_id:           tx_id
		dry_run:         dry_run
		yes:             yes
	}
}

pub fn parse_welcome(args []string) !WelcomeCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl welcome status')
	}
	leaf := args[0]
	if leaf == 'preview-tx' {
		ptx := parse_welcome_preview_tx(args[1..])!
		return WelcomeCmdOptions{
			leaf:       leaf
			preview_tx: ptx
		}
	}
	if leaf !in ['status', 'set-show-on-login', 'mark-seen', 'open', 'reset'] {
		return error('unknown welcome subcommand: ${leaf}.\nRun: horneroctl welcome --help')
	}
	mut value := ''
	mut revision := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--revision' {
			if i + 1 >= args.len || args[i + 1].starts_with('-') {
				return error('missing value for --revision.\nExample: horneroctl welcome mark-seen --revision p1 --dry-run')
			}
			revision = args[i + 1]
			i += 2
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl welcome status')
		}
		if value.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl welcome --help')
		}
		value = a
		i++
	}
	if leaf == 'status' && (value.len > 0 || revision.len > 0 || dry_run || yes) {
		return error('welcome status takes no arguments.\nExample: horneroctl welcome status')
	}
	if leaf == 'reset' && (value.len > 0 || revision.len > 0) {
		return error('welcome reset takes no arguments.\nExample: horneroctl welcome reset --dry-run')
	}
	if leaf == 'set-show-on-login' && value.len == 0 {
		return error('missing value (true|false).\nExample: horneroctl welcome set-show-on-login false --dry-run')
	}
	if leaf == 'set-show-on-login' && revision.len > 0 {
		return error('welcome set-show-on-login takes no --revision.\nExample: horneroctl welcome set-show-on-login false --dry-run')
	}
	if leaf == 'mark-seen' && value.len > 0 {
		return error('welcome mark-seen takes --revision, not a positional.\nExample: horneroctl welcome mark-seen --revision p1 --dry-run')
	}
	if leaf == 'open' && revision.len > 0 {
		return error('welcome open takes no --revision.\nExample: horneroctl welcome open --dry-run')
	}
	if leaf == 'open' && yes {
		return error('welcome open needs no --yes (it only asks the shell).\nExample: horneroctl welcome open --dry-run')
	}
	return WelcomeCmdOptions{
		leaf:     leaf
		value:    value
		revision: revision
		dry_run:  dry_run
		yes:      yes
	}
}

pub fn parse_compositor_cmd(args []string) !string {
	if args.len == 0 {
		return error('expected detect, rules or keybinds.\nExample: horneroctl compositor detect --json')
	}
	if args[0] == 'detect' {
		for a in args[1..] {
			return error('unexpected argument for compositor detect: ${a}.\nExample: horneroctl compositor detect --json')
		}
		return 'detect'
	}
	if args[0] == 'rules' {
		_ := parse_compositor_rules_cmd(args[1..])!
		return 'rules'
	}
	if args[0] == 'keybinds' {
		_ := parse_compositor_keybinds_cmd(args[1..])!
		return 'keybinds'
	}
	return error('unknown compositor subcommand: ${args[0]}.\nExample: horneroctl compositor detect --json')
}

pub struct CompositorRulesCmdOptions {
pub:
	action     string
	compositor string
	file       string
	matcher    string
	effect     string
	index      int = -1
	dry_run    bool
	yes        bool
}

pub fn parse_compositor_rules_cmd(args []string) !CompositorRulesCmdOptions {
	if args.len == 0 {
		return error('expected list, add or remove.\nExample: horneroctl compositor rules list --compositor niri')
	}
	action := args[0]
	if action !in ['list', 'add', 'remove'] {
		return error('unknown rules action: ${action}.\nExample: horneroctl compositor rules list --compositor niri')
	}
	mut compositor := ''
	mut file := ''
	mut matcher := ''
	mut effect := ''
	mut index := -1
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--compositor' || a.starts_with('--compositor=') {
			v, ni := hw_take_value(args, i, 'compositor', 'horneroctl compositor rules list --compositor niri')!
			compositor = v
			i = ni
			continue
		}
		if a == '--file' || a.starts_with('--file=') {
			v, ni := hw_take_value(args, i, 'file', 'horneroctl compositor rules list --file /path/config')!
			file = v
			i = ni
			continue
		}
		if a == '--match' || a.starts_with('--match=') {
			v, ni := hw_take_value(args, i, 'match', 'horneroctl compositor rules add --match app-id="x" --effect open-floating=true')!
			matcher = v
			i = ni
			continue
		}
		if a == '--effect' || a.starts_with('--effect=') {
			v, ni := hw_take_value(args, i, 'effect', 'horneroctl compositor rules add --match app-id="x" --effect open-floating=true')!
			effect = v
			i = ni
			continue
		}
		if a == '--index' || a.starts_with('--index=') {
			v, ni := hw_take_value(args, i, 'index', 'horneroctl compositor rules remove --index 0')!
			index = v.int()
			i = ni
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag for compositor rules: ${a}.\nExample: horneroctl compositor rules list --compositor niri --json')
		}
		return error('unexpected argument for compositor rules: ${a}.\nExample: horneroctl compositor rules list --compositor niri')
	}
	if compositor.len == 0 {
		// default to detected backend name is resolved in dispatch via core default; require explicit for safety in add/remove
		compositor = 'niri'
	}
	if dry_run && yes {
		return error('cannot combine --dry-run and --yes.\nExample: horneroctl compositor rules add --compositor niri --match x --effect y --dry-run')
	}
	return CompositorRulesCmdOptions{
		action:     action
		compositor: compositor
		file:       file
		matcher:    matcher
		effect:     effect
		index:      index
		dry_run:    dry_run
		yes:        yes
	}
}

pub fn parse_doctor_cmd(args []string) !hornero_core.DoctorOptions {
	mut all := false
	mut fix := false
	mut dry_run := false
	mut yes := false
	mut compositors := false
	for a in args {
		match a {
			'--all' {
				all = true
			}
			'--compositors' {
				compositors = true
			}
			'--fix' {
				fix = true
			}
			'--dry-run' {
				dry_run = true
			}
			'--yes' {
				yes = true
			}
			else {
				if a.starts_with('-') {
					return error('unknown flag for doctor: ${a}.\nExample: horneroctl doctor --all')
				}
				return error('unexpected argument for doctor: ${a}.\nExample: horneroctl doctor --fix --dry-run')
			}
		}
	}
	if compositors && (all || fix || dry_run || yes) {
		return error('--compositors cannot be combined with --all/--fix.\nExample: horneroctl doctor --compositors --json')
	}
	if (dry_run || yes) && !fix {
		return error('--dry-run and --yes require --fix.\nExample: horneroctl doctor --fix --dry-run')
	}
	if dry_run && yes {
		return error('cannot combine --dry-run and --yes.\nExample: horneroctl doctor --fix --dry-run')
	}
	if all && fix {
		return error('cannot combine --all and --fix.\nExample: horneroctl doctor --fix --dry-run')
	}
	return hornero_core.DoctorOptions{
		all:         all
		fix:         fix
		dry_run:     dry_run
		yes:         yes
		compositors: compositors
	}
}

pub fn parse_update_cmd(args []string) !hornero_core.UpdateOptions {
	mut check := false
	mut dry_run := false
	mut yes := false
	mut no_aur := false
	mut no_flatpak := false
	mut no_snapshot := false
	for a in args {
		match a {
			'--check' {
				check = true
			}
			'--dry-run' {
				dry_run = true
			}
			'--yes' {
				yes = true
			}
			'--no-aur' {
				no_aur = true
			}
			'--no-flatpak' {
				no_flatpak = true
			}
			'--no-snapshot' {
				no_snapshot = true
			}
			else {
				if a.starts_with('-') {
					return error('unknown flag for update: ${a}.\nExample: horneroctl update --check')
				}
				return error('unexpected argument for update: ${a}.\nExample: horneroctl update --check')
			}
		}
	}
	if yes && (dry_run || check) {
		return error('cannot combine --yes with --check or --dry-run.\nExample: horneroctl update --check')
	}
	if check && dry_run {
		return error('cannot combine --check and --dry-run.\nExample: horneroctl update --check')
	}
	return hornero_core.UpdateOptions{
		check:       check
		dry_run:     dry_run
		yes:         yes
		no_aur:      no_aur
		no_flatpak:  no_flatpak
		no_snapshot: no_snapshot
	}
}

// CompositorKeybindsCmdOptions covers compositor keybinds arguments.
pub struct CompositorKeybindsCmdOptions {
pub:
	action     string
	compositor string
	file       string
	combo      string
	command    string
	index      int = -1
	dry_run    bool
	yes        bool
}

// parse_compositor_keybinds_cmd parses compositor keybinds arguments.
pub fn parse_compositor_keybinds_cmd(args []string) !CompositorKeybindsCmdOptions {
	if args.len == 0 {
		return error('expected list, add or remove.\nExample: horneroctl compositor keybinds list --compositor niri')
	}
	action := args[0]
	if action !in ['list', 'add', 'remove'] {
		return error('unknown keybinds action: ${action}.\nExample: horneroctl compositor keybinds list --compositor niri')
	}
	mut compositor := ''
	mut file := ''
	mut combo := ''
	mut command := ''
	mut index := -1
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if a == '--compositor' || a.starts_with('--compositor=') {
			v, ni := hw_take_value(args, i, 'compositor', 'horneroctl compositor keybinds list --compositor niri')!
			compositor = v
			i = ni
			continue
		}
		if a == '--file' || a.starts_with('--file=') {
			v, ni := hw_take_value(args, i, 'file', 'horneroctl compositor keybinds list --file /path/config')!
			file = v
			i = ni
			continue
		}
		if a == '--combo' || a.starts_with('--combo=') {
			v, ni := hw_take_value(args, i, 'combo', 'horneroctl compositor keybinds add --combo Mod+T --command spawn kitty')!
			combo = v
			i = ni
			continue
		}
		if a == '--command' || a.starts_with('--command=') {
			v, ni := hw_take_value(args, i, 'command', 'horneroctl compositor keybinds add --combo Mod+T --command spawn kitty')!
			command = v
			i = ni
			continue
		}
		if a == '--index' || a.starts_with('--index=') {
			v, ni := hw_take_value(args, i, 'index', 'horneroctl compositor keybinds remove --index 0')!
			index = v.int()
			i = ni
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag for compositor keybinds: ${a}.\nExample: horneroctl compositor keybinds list --compositor niri --json')
		}
		return error('unexpected argument for compositor keybinds: ${a}.\nExample: horneroctl compositor keybinds list --compositor niri')
	}
	if compositor.len == 0 {
		compositor = 'niri'
	}
	if dry_run && yes {
		return error('cannot combine --dry-run and --yes.\nExample: horneroctl compositor keybinds add --compositor niri --combo Mod+T --command x --dry-run')
	}
	return CompositorKeybindsCmdOptions{
		action:     action
		compositor: compositor
		file:       file
		combo:      combo
		command:    command
		index:      index
		dry_run:    dry_run
		yes:        yes
	}
}

// PersonalityCmdOptions covers `appearance personality <get|set> [<id>] [--yes] [--dry-run]`.
pub struct PersonalityCmdOptions {
pub:
	leaf    string // get | set
	id      string
	dry_run bool
	yes     bool
}

pub fn parse_appearance_personality(args []string) !PersonalityCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance personality get')
	}
	leaf := args[0]
	if leaf !in ['get', 'set'] {
		return error('unknown personality subcommand: ${leaf}.\nRun: horneroctl appearance personality --help')
	}
	mut id := ''
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--dry-run' {
			dry_run = true
			continue
		}
		if a == '--yes' {
			yes = true
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance personality ${leaf} --dry-run')
		}
		if id.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl appearance personality --help')
		}
		id = a
	}
	if leaf == 'get' && (id.len > 0 || yes) {
		return error('personality get takes no arguments.\nExample: horneroctl appearance personality get')
	}
	if leaf == 'set' && id.len == 0 {
		return error('missing personality id (cozy|signal|kawaii|quiet|neo|arcade).\nExample: horneroctl appearance personality set cozy --dry-run')
	}
	return PersonalityCmdOptions{
		leaf:    leaf
		id:      id
		dry_run: dry_run
		yes:     yes
	}
}

// NestCmdOptions covers `nest <list|show|export|apply> ...`.
pub struct NestCmdOptions {
pub:
	leaf        string // list | show | export | apply
	target      string // show <id> | export <file> | apply <id|file>
	id          string // export --id
	name        string // export --name
	author      string // export --author
	description string // export --description
	dry_run     bool
	yes         bool
}

pub fn parse_nest(args []string) !NestCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl nest list')
	}
	leaf := args[0]
	if leaf !in ['list', 'show', 'export', 'apply'] {
		return error('unknown nest subcommand: ${leaf}.\nRun: horneroctl nest --help')
	}
	mut target := ''
	mut id := ''
	mut name := ''
	mut author := ''
	mut description := ''
	mut dry_run := false
	mut yes := false
	mut i := 1
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			yes = true
			i++
			continue
		}
		if leaf == 'export' && (a == '--id' || a.starts_with('--id=')) {
			v, ni := welcome_take_flag_val(args, i, '--id', 'horneroctl nest export out.json --id my-nest --dry-run')!
			id = v
			i = ni
			continue
		}
		if leaf == 'export' && (a == '--name' || a.starts_with('--name=')) {
			v, ni := welcome_take_flag_val(args, i, '--name', 'horneroctl nest export out.json --name "My Nest" --dry-run')!
			name = v
			i = ni
			continue
		}
		if leaf == 'export' && (a == '--author' || a.starts_with('--author=')) {
			v, ni := welcome_take_flag_val(args, i, '--author', 'horneroctl nest export out.json --author Hornero --dry-run')!
			author = v
			i = ni
			continue
		}
		if leaf == 'export' && (a == '--description' || a.starts_with('--description=')) {
			v, ni := welcome_take_flag_val(args, i, '--description', 'horneroctl nest export out.json --description "..." --dry-run')!
			description = v
			i = ni
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl nest ${leaf} --help')
		}
		if target.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl nest --help')
		}
		target = a
		i++
	}
	if leaf == 'list' && (target.len > 0 || dry_run || yes) {
		return error('nest list takes no arguments.\nExample: horneroctl nest list --json')
	}
	if leaf == 'show' {
		if target.len == 0 {
			return error('missing nest id.\nExample: horneroctl nest show cozy-desktop')
		}
		if dry_run || yes {
			return error('nest show takes no --dry-run or --yes.\nExample: horneroctl nest show ${target}')
		}
	}
	if leaf == 'export' && target.len == 0 {
		return error('missing output file.\nExample: horneroctl nest export my-nest.json --dry-run')
	}
	if leaf == 'apply' && target.len == 0 {
		return error('missing nest id or file.\nExample: horneroctl nest apply cozy-desktop --dry-run')
	}
	return NestCmdOptions{
		leaf:        leaf
		target:      target
		id:          id
		name:        name
		author:      author
		description: description
		dry_run:     dry_run
		yes:         yes
	}
}
