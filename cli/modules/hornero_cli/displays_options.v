module hornero_cli

import hornero_core

// Displays option parser: `displays <status|persist|profile <list|show|save|apply|match|delete>>`.
// Error strings always carry a correct Example (exit-2 contract).

pub struct DisplaysCmdOptions {
pub:
	action      string // status | persist | profile
	profile_sub string // list | show | save | apply | match | delete
	id          string
	name        string
	spec_json   string
	spec_file   string
	persist     bool
	dry_run     bool
	yes         bool
}

fn displays_consume_flag_val(args []string, i int, flag string, ex string) !(string, int) {
	a := args[i]
	if a.starts_with('${flag}=') {
		v := a.all_after('=')
		if v.len == 0 {
			return error('missing value for ${flag}.\nExample: ${ex}')
		}
		return v, i + 1
	}
	if i + 1 >= args.len || args[i + 1].len == 0 {
		return error('missing value for ${flag}.\nExample: ${ex}')
	}
	return args[i + 1], i + 2
}

pub fn parse_displays_cmd(args []string) !DisplaysCmdOptions {
	if args.len == 0 {
		return error('missing subcommand.\nExample: horneroctl displays status')
	}
	action := args[0]
	if action !in ['status', 'persist', 'profile'] {
		return error('unknown displays subcommand: ${action}.\nRun: horneroctl displays --help')
	}
	if action == 'status' {
		if args.len > 1 {
			if args[1].starts_with('-') {
				return error('displays status takes no flags.\nExample: horneroctl displays status --json')
			}
			return error('unexpected argument: ${args[1]}.\nExample: horneroctl displays status')
		}
		return DisplaysCmdOptions{
			action: 'status'
		}
	}
	if action == 'persist' {
		ex := 'horneroctl displays persist --dry-run'
		mut spec_json := ''
		mut spec_file := ''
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
			if a == '--spec-json' || a.starts_with('--spec-json=') {
				val, next_i := displays_consume_flag_val(args, i, '--spec-json', ex)!
				spec_json = val
				i = next_i
				continue
			}
			if a == '--spec-file' || a.starts_with('--spec-file=') {
				val, next_i := displays_consume_flag_val(args, i, '--spec-file', ex)!
				spec_file = val
				i = next_i
				continue
			}
			if a.starts_with('-') {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			return error('unexpected argument: ${a}.\nExample: ${ex}')
		}
		if spec_json.len > 0 && spec_file.len > 0 {
			return error('pass either --spec-json or --spec-file, not both.\nExample: ${ex}')
		}
		return DisplaysCmdOptions{
			action:    'persist'
			spec_json: spec_json
			spec_file: spec_file
			dry_run:   dry_run
			yes:       yes
		}
	}
	// action == 'profile'
	if args.len < 2 {
		return error('missing profile subcommand.\nExample: horneroctl displays profile list')
	}
	sub := args[1]
	if sub !in ['list', 'show', 'save', 'apply', 'match', 'delete'] {
		return error('unknown displays profile subcommand: ${sub}.\nRun: horneroctl displays profile --help')
	}
	ex := match sub {
		'show' { 'horneroctl displays profile show desk --json' }
		'save' { 'horneroctl displays profile save desk --name "Desk setup" --dry-run' }
		'apply' { 'horneroctl displays profile apply desk --dry-run' }
		'match' { 'horneroctl displays profile match --json' }
		'delete' { 'horneroctl displays profile delete desk --dry-run' }
		else { 'horneroctl displays profile list --json' }
	}
	mut positionals := []string{}
	mut name := ''
	mut spec_json := ''
	mut spec_file := ''
	mut persist := false
	mut dry_run := false
	mut yes := false
	mut i := 2
	for i < args.len {
		a := args[i]
		if a == '--dry-run' {
			if sub in ['list', 'show', 'match'] {
				return error('displays profile ${sub} takes no --dry-run.\nExample: ${ex}')
			}
			dry_run = true
			i++
			continue
		}
		if a == '--yes' {
			if sub in ['list', 'show', 'match'] {
				return error('displays profile ${sub} takes no --yes.\nExample: ${ex}')
			}
			yes = true
			i++
			continue
		}
		if a == '--persist' {
			if sub != 'apply' {
				return error('unknown flag: --persist.\nExample: ${ex}')
			}
			persist = true
			i++
			continue
		}
		if a == '--name' || a.starts_with('--name=') {
			if sub != 'save' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := displays_consume_flag_val(args, i, '--name', ex)!
			name = val
			i = next_i
			continue
		}
		if a == '--spec-json' || a.starts_with('--spec-json=') {
			if sub != 'save' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := displays_consume_flag_val(args, i, '--spec-json', ex)!
			spec_json = val
			i = next_i
			continue
		}
		if a == '--spec-file' || a.starts_with('--spec-file=') {
			if sub != 'save' {
				return error('unknown flag: ${a}.\nExample: ${ex}')
			}
			val, next_i := displays_consume_flag_val(args, i, '--spec-file', ex)!
			spec_file = val
			i = next_i
			continue
		}
		if a.starts_with('-') {
			return error('unknown flag: ${a}.\nExample: ${ex}')
		}
		positionals << a
		i++
	}
	if sub in ['list', 'match'] {
		if positionals.len > 0 {
			return error('unexpected argument: ${positionals[0]}.\nExample: ${ex}')
		}
	} else {
		if positionals.len == 0 {
			return error('missing profile id.\nExample: ${ex}')
		}
		if positionals.len > 1 {
			return error('unexpected argument: ${positionals[1]}.\nExample: ${ex}')
		}
		if !hornero_core.is_valid_display_profile_id(positionals[0]) {
			return error('invalid profile id "${positionals[0]}" (must match [a-z0-9_-]{1,48}).\nExample: ${ex}')
		}
	}
	if spec_json.len > 0 && spec_file.len > 0 {
		return error('pass either --spec-json or --spec-file, not both.\nExample: ${ex}')
	}
	return DisplaysCmdOptions{
		action:      'profile'
		profile_sub: sub
		id:          if positionals.len > 0 { positionals[0] } else { '' }
		name:        name
		spec_json:   spec_json
		spec_file:   spec_file
		persist:     persist
		dry_run:     dry_run
		yes:         yes
	}
}
