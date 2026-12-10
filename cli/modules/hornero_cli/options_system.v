module hornero_cli

import hornero_core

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

// PersonalityCmdOptions covers `appearance personality <get|set> [<id>] [--shell-only] [--yes] [--dry-run]`.
pub struct PersonalityCmdOptions {
pub:
	leaf       string // get | set
	id         string
	shell_only bool
	dry_run    bool
	yes        bool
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
	mut shell_only := false
	mut dry_run := false
	mut yes := false
	for a in args[1..] {
		if a == '--shell-only' {
			shell_only = true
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
			return error('unknown flag: ${a}.\nExample: horneroctl appearance personality ${leaf} --dry-run')
		}
		if id.len > 0 {
			return error('unexpected argument: ${a}.\nRun: horneroctl appearance personality --help')
		}
		id = a
	}
	if leaf == 'get' && (id.len > 0 || yes || shell_only) {
		return error('personality get takes no arguments.\nExample: horneroctl appearance personality get')
	}
	if leaf == 'set' && id.len == 0 {
		return error('missing personality id (cozy|signal|kawaii|quiet|neo|arcade).\nExample: horneroctl appearance personality set cozy --dry-run')
	}
	return PersonalityCmdOptions{
		leaf:       leaf
		id:         id
		shell_only: shell_only
		dry_run:    dry_run
		yes:        yes
	}
}

// FontsCmdOptions covers `appearance fonts <status|get|set> [--sans <name>] [--mono <name>] [--size <pt>] [--dry-run] [--yes]`.
pub struct FontsCmdOptions {
pub:
	leaf    string // status | get | set
	sans    string
	mono    string
	size    int
	dry_run bool
	yes     bool
}

pub fn parse_appearance_fonts(args []string) !FontsCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl appearance fonts status')
	}
	leaf := args[0]
	if leaf !in ['status', 'get', 'set'] {
		return error('unknown fonts subcommand: ${leaf}.\nRun: horneroctl appearance fonts --help')
	}
	mut sans := ''
	mut mono := ''
	mut size := 0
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
		if a == '--sans' || a.starts_with('--sans=') {
			v, ni := welcome_take_flag_val(args, i, '--sans', 'horneroctl appearance fonts set --sans "IBM Plex Sans" --yes')!
			sans = v
			i = ni
			continue
		}
		if a == '--mono' || a.starts_with('--mono=') {
			v, ni := welcome_take_flag_val(args, i, '--mono', 'horneroctl appearance fonts set --mono "IBM Plex Mono" --yes')!
			mono = v
			i = ni
			continue
		}
		if a == '--size' || a.starts_with('--size=') {
			v, ni := welcome_take_flag_val(args, i, '--size', 'horneroctl appearance fonts set --size 11 --yes')!
			if v.starts_with('-') || v.int().str() != v || v.int() <= 0 {
				return error('--size needs a positive integer, got: ${v}.\nExample: horneroctl appearance fonts set --size 11 --dry-run')
			}
			size = v.int()
			i = ni
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: horneroctl appearance fonts set --sans "IBM Plex Sans" --dry-run')
		}
		return error('unexpected argument: ${a}.\nRun: horneroctl appearance fonts --help')
	}
	if leaf in ['status', 'get'] && (sans.len > 0 || mono.len > 0 || size > 0 || yes || dry_run) {
		return error('appearance fonts ${leaf} takes no flags.\nExample: horneroctl appearance fonts status')
	}
	if leaf == 'set' && sans.len == 0 && mono.len == 0 && size == 0 {
		return error('appearance fonts set needs at least one of --sans, --mono, or --size.\nExample: horneroctl appearance fonts set --sans "IBM Plex Sans" --size 11 --dry-run')
	}
	return FontsCmdOptions{
		leaf:    leaf
		sans:    sans
		mono:    mono
		size:    size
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
