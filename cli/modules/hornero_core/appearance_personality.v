module hornero_core

import os
import x.json2

// Visual Personalities (SPEC R1.1): orthogonal, non-destructive presentation
// layer stored in `shell.json` (`appearance.personality`).
pub const appearance_personalities = ['cozy', 'signal', 'kawaii', 'quiet', 'neo', 'arcade']
pub const appearance_default_personality = 'cozy'

pub fn valid_appearance_personality(id string) bool {
	return id in appearance_personalities
}

pub struct PersonalitySelection {
pub:
	id     string
	source string // shell | system | default
	path   string
}

fn read_personality_from_file(path string) ?string {
	raw := os.read_file(path) or { return none }
	parsed := json2.decode[json2.Any](raw) or { return none }
	if parsed !is map[string]json2.Any {
		return none
	}
	doc := parsed.as_map()
	app := doc['appearance'] or { return none }
	if app !is map[string]json2.Any {
		return none
	}
	val := app.as_map()['personality'] or { return none }
	if val !is string {
		return none
	}
	s := val.str().trim_space().to_lower()
	if valid_appearance_personality(s) {
		return s
	}
	return none
}

// resolve_shell_personality reads `appearance.personality` without mutating:
// user shell.json -> system shell.json -> default ('cozy').
pub fn resolve_shell_personality() PersonalitySelection {
	paths := resolve_paths()
	user_path := shell_config_file(paths)
	if id := read_personality_from_file(user_path) {
		return PersonalitySelection{
			id:     id
			source: 'shell'
			path:   user_path
		}
	}
	sys_path := system_shell_config_file(paths)
	if id := read_personality_from_file(sys_path) {
		return PersonalitySelection{
			id:     id
			source: 'system'
			path:   sys_path
		}
	}
	return PersonalitySelection{
		id:     appearance_default_personality
		source: 'default'
		path:   user_path
	}
}

// persist_shell_personality atomically sets `appearance.personality` in user
// shell.json, preserving every other key. Refuses to overwrite invalid JSON.
pub fn persist_shell_personality(id string) !string {
	norm := id.trim_space().to_lower()
	if !valid_appearance_personality(norm) {
		return error('unknown personality: ${id} (use ${appearance_personalities.join('|')})')
	}
	path := shell_config_file(resolve_paths())
	mut doc := map[string]json2.Any{}
	if os.is_file(path) {
		raw := os.read_file(path) or { return error('cannot read ${path}: ${err.msg()}') }
		parsed := json2.decode[json2.Any](raw) or {
			return error('${path} is not valid JSON; not touching it')
		}
		if parsed !is map[string]json2.Any {
			return error('${path} is not a JSON object; not touching it')
		}
		doc = parsed.as_map()
	}
	mut appearance := map[string]json2.Any{}
	if existing := doc['appearance'] {
		if existing is map[string]json2.Any {
			appearance = existing.as_map()
		}
	}
	if current := appearance['personality'] {
		if current is string && current.str() == norm {
			return path
		}
	}
	appearance['personality'] = json2.Any(norm)
	doc['appearance'] = json2.Any(appearance)
	write_file_atomic(path, json2.encode(doc, escape_unicode: true) + '\n')!
	return path
}

pub struct AppearancePersonalityOptions {
pub:
	action  string // get | set
	id      string
	dry_run bool
	yes     bool
}

// appearance_personality_report implements `horneroctl appearance personality get|set`.
pub fn appearance_personality_report(opts AppearancePersonalityOptions) CommandResult {
	match opts.action {
		'get' {
			sel := resolve_shell_personality()
			if opts.dry_run {
				return ok_result('appearance personality get', 'would read appearance.personality from ${sel.path}',
					{
						'dry_run':     'true'
						'id':          sel.id
						'personality': sel.id
						'source':      sel.source
						'config':      sel.path
					})
			}
			return ok_result('appearance personality get', 'personality: ${sel.id} (${sel.source})',
				{
					'id':          sel.id
					'personality': sel.id
					'source':      sel.source
					'config':      sel.path
					'valid_ids':   appearance_personalities.join(',')
				})
		}
		'set' {
			norm := opts.id.trim_space().to_lower()
			if !valid_appearance_personality(norm) {
				return fail_result('appearance personality set', 'unknown personality: ${opts.id} (use ${appearance_personalities.join('|')}).\nExample: horneroctl appearance personality set cozy --dry-run')
			}
			if !opts.yes && !opts.dry_run {
				return fail_result('appearance personality set', 'refusing to change personality without --yes (preview with --dry-run).\nExample: horneroctl appearance personality set ${norm} --dry-run')
			}
			conf := shell_config_file(resolve_paths())
			if opts.dry_run {
				return ok_result('appearance personality set', 'would set appearance.personality=${norm} in ${conf}',
					{
						'id':          norm
						'personality': norm
						'config':      conf
						'dry_run':     'true'
					})
			}
			cur := resolve_shell_personality()
			path := persist_shell_personality(norm) or {
				return fail_result('appearance personality set', err.msg())
			}
			unchanged := cur.source == 'shell' && cur.id == norm
			msg := if unchanged {
				'personality already ${norm} (no change)'
			} else {
				'personality set to ${norm} (${path})'
			}
			mut data := {
				'id':          norm
				'personality': norm
				'config':      path
			}
			if unchanged {
				data['unchanged'] = 'true'
			}
			return ok_result('appearance personality set', msg, data)
		}
		else {
			return fail_result('appearance personality', 'unknown action: ${opts.action}.\nRun: horneroctl appearance personality --help')
		}
	}
}
