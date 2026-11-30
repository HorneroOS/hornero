module hornero_cli

import hornero_core
import strconv

pub struct AudioEqCmdOptions {
pub:
	group   string // eq
	action  string // status | enable | disable | preset | set-band | balance | mono | reset
	preset  string
	band    int = -1
	gain_db f64
	balance f64
	mono    bool
	force   bool
	dry_run bool
	yes     bool
}

fn audio_eq_parse_float(raw string, label string, example string) !f64 {
	return strconv.atof64(raw) or {
		return error('invalid ${label} value: ${raw}.\nExample: ${example}')
	}
}

pub fn parse_audio_cmd(args []string) !AudioEqCmdOptions {
	if args.len == 0 {
		return error('missing audio subcommand.\nExample: horneroctl audio eq status')
	}
	if args[0] != 'eq' {
		return error('unknown audio subcommand: ${args[0]}.\nExample: horneroctl audio eq status')
	}
	if args.len == 1 {
		return AudioEqCmdOptions{
			group:  'eq'
			action: 'status'
		}
	}
	action := args[1]
	valid_actions := ['status', 'enable', 'disable', 'preset', 'set-band', 'balance', 'mono', 'reset']
	if action !in valid_actions {
		return error('unknown audio eq action: ${action}.\nExample: horneroctl audio eq status')
	}
	mut positionals := []string{}
	mut force := false
	mut dry_run := false
	mut yes := false
	for a in args[2..] {
		match a {
			'--force' {
				force = true
			}
			'--dry-run' {
				dry_run = true
			}
			'--yes' {
				yes = true
			}
			else {
				if a.starts_with('-') {
					// Allow negative numeric positional arguments for set-band / balance!
					if action in ['set-band', 'balance'] && a.len > 1
						&& (a[1].is_digit() || a[1] == `.`) {
						positionals << a
					} else {
						return error('unknown flag: ${a}.\nExample: horneroctl audio eq ${action} --dry-run')
					}
				} else {
					positionals << a
				}
			}
		}
	}
	if action == 'status' {
		if positionals.len > 0 || force || dry_run || yes {
			return error('audio eq status is read-only and takes no arguments.\nExample: horneroctl audio eq status --json')
		}
		return AudioEqCmdOptions{
			group:  'eq'
			action: 'status'
		}
	}
	mut preset := ''
	mut band := -1
	mut gain_db := 0.0
	mut balance := 0.0
	mut mono := false
	match action {
		'enable', 'disable', 'reset' {
			if positionals.len > 0 {
				return error('unexpected argument: ${positionals[0]}.\nExample: horneroctl audio eq ${action} --dry-run')
			}
			if action in ['disable', 'reset'] && force {
				return error('--force is not valid with audio eq ${action}.\nExample: horneroctl audio eq ${action} --yes')
			}
		}
		'preset' {
			if positionals.len != 1 {
				return error('audio eq preset requires a preset name (${hornero_core.audio_eq_preset_names.join(', ')}).\nExample: horneroctl audio eq preset warm --dry-run')
			}
			preset = positionals[0]
			if preset !in hornero_core.audio_eq_preset_names {
				return error('unknown EQ preset: ${preset}.\nValid presets: ${hornero_core.audio_eq_preset_names.join(', ')}.\nExample: horneroctl audio eq preset warm --dry-run')
			}
		}
		'set-band' {
			if positionals.len != 2 {
				return error('audio eq set-band requires <idx 0..9> <db>.\nExample: horneroctl audio eq set-band 2 3.5 --dry-run')
			}
			idx_raw := positionals[0]
			for c in idx_raw.bytes() {
				if !c.is_digit() {
					return error('band index must be an integer 0..9, got ${idx_raw}.\nExample: horneroctl audio eq set-band 2 3.5 --dry-run')
				}
			}
			band = idx_raw.int()
			if band < 0 || band >= 10 {
				return error('band index must be 0..9, got ${band}.\nExample: horneroctl audio eq set-band 2 3.5 --dry-run')
			}
			gain_db = audio_eq_parse_float(positionals[1], 'gain dB', 'horneroctl audio eq set-band 2 3.5 --dry-run')!
		}
		'balance' {
			if positionals.len != 1 {
				return error('audio eq balance requires <val -1.0..1.0>.\nExample: horneroctl audio eq balance -0.25 --dry-run')
			}
			balance = audio_eq_parse_float(positionals[0], 'balance', 'horneroctl audio eq balance 0.0 --dry-run')!
		}
		'mono' {
			if positionals.len != 1 || positionals[0] !in ['on', 'off'] {
				return error('audio eq mono requires on or off.\nExample: horneroctl audio eq mono on --dry-run')
			}
			mono = positionals[0] == 'on'
		}
		else {}
	}
	return AudioEqCmdOptions{
		group:   'eq'
		action:  action
		preset:  preset
		band:    band
		gain_db: gain_db
		balance: balance
		mono:    mono
		force:   force
		dry_run: dry_run
		yes:     yes
	}
}
