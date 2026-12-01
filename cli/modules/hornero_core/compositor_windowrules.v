module hornero_core

import os

// Unified window-rules surface across compositors.
// list is read-only. add/remove require --dry-run or --yes, write a
// timestamped backup next to the target, then replace atomically.
// labwc mutation goes through the rc.xml writer in labwc_xml.v
// (round-trip safe surgical edits). miracle stays list-only: no
// verified YAML schema fixture exists in this repo.

// CompositorRulesOptions { is a public compositor-format helper.
pub struct CompositorRulesOptions {
pub:
	action     string // list | add | remove
	compositor string
	file       string
	matcher    string
	effect     string
	index      int = -1
	dry_run    bool
	yes        bool
}

// compositor_rules_default_file is a public compositor-format helper.
pub fn compositor_rules_default_file(kind CompositorKind) string {
	env_file := os.getenv('HORNERO_COMPOSITOR_RULES_FILE')
	if env_file.len > 0 {
		return env_file
	}
	mut base := os.getenv('XDG_CONFIG_HOME')
	if base.len == 0 {
		base = os.join_path(os.home_dir(), '.config')
	}
	return match kind {
		.niri { os.join_path(base, 'niri', 'config.kdl') }
		.sway { os.join_path(base, 'sway', 'config') }
		.scroll { os.join_path(base, 'scroll', 'config') }
		.mango { os.join_path(base, 'mango', 'config.conf') }
		.labwc { os.join_path(base, 'labwc', 'rc.xml') }
		.miracle { os.join_path(base, 'miracle-wm', 'config.yaml') }
		else { '' }
	}
}

// parse_rules_for is a public compositor-format helper.
pub fn parse_rules_for(kind CompositorKind, text string) []RuleEntry {
	return match kind {
		.niri { parse_niri_window_rules(text) }
		.sway, .scroll { parse_sway_window_rules(text) }
		.mango { parse_mango_window_rules(text) }
		.labwc { parse_labwc_window_rules(text) }
		else { []RuleEntry{} }
	}
}

fn rules_mutation_supported(kind CompositorKind) bool {
	return kind in [.niri, .sway, .scroll, .mango, .labwc]
}

fn render_rule_for(kind CompositorKind, matcher string, effect string) string {
	return match kind {
		.niri { render_niri_window_rule(matcher, effect) }
		.sway, .scroll { render_sway_window_rule(matcher, effect) }
		.mango { render_mango_window_rule(matcher, effect) }
		.labwc { '<windowRule identifier="${matcher}"><action name="${effect}"/></windowRule>' }
		else { '' }
	}
}

fn remove_rule_from_text(kind CompositorKind, text string, rules []RuleEntry, idx int) string {
	target := rules[idx]
	if kind == .niri {
		rendered := render_niri_window_rule(target.matcher, target.effect)
		if text.contains(rendered) {
			return text.replace(rendered, '')
		}
		return text
	}
	// Line-based formats: drop the exact raw line.
	mut kept := []string{}
	mut dropped := false
	for line in text.split('\n') {
		if !dropped && line.trim_space() == target.raw.trim_space() {
			dropped = true
			continue
		}
		kept << line
	}
	return kept.join('\n')
}

// compositor_rules_result is a public compositor-format helper.
pub fn compositor_rules_result(opts CompositorRulesOptions) CommandResult {
	kind := compositor_kind_from_name(opts.compositor)
	if kind == .unknown || kind == .hyprland {
		return fail_result('compositor rules', 'unsupported compositor for compositor rules: ${opts.compositor}. Use niri, mango, sway, scroll, labwc or miracle (hyprland rules live under: horneroctl hypr windows rules).')
	}
	path := if opts.file.len > 0 { opts.file } else { compositor_rules_default_file(kind) }
	if opts.action == 'list' {
		text := if kind in [.sway, .scroll] && opts.file.len == 0 {
			load_sway_config_recursive(path)
		} else {
			os.read_file(path) or {
				return fail_result('compositor rules', 'cannot read ${path}: ${err.msg()}')
			}
		}
		// For explicit sway files still honour includes relative to it.
		mut effective := text
		if kind in [.sway, .scroll] && opts.file.len > 0 {
			effective = load_sway_config_recursive(path)
			if effective.len == 0 { effective = text }
		}
		rules := parse_rules_for(kind, effective)
		mut lines := []string{}
		for i, r in rules {
			lines << '${i}: ${r.matcher} -> ${r.effect}'
		}
		return ok_result('compositor rules', 'rules: ${rules.len}\n${lines.join('\n')}', {
			'compositor': kind.str()
			'file':       path
			'count':      rules.len.str()
			'rules':      lines.join('\n')
		})
	}
	if opts.action !in ['add', 'remove'] {
		return fail_result('compositor rules', 'unknown rules action: ${opts.action}. Use list, add or remove.')
	}
	if !rules_mutation_supported(kind) {
		return fail_result('compositor rules', 'compositor rules ${opts.action} is read-only for ${kind.str()} in horneroctl; edit ${path} with its native tooling. list is supported.')
	}
	if opts.action == 'add' && (opts.matcher.len == 0 || opts.effect.len == 0) {
		return fail_result('compositor rules', 'rules add needs --match and --effect.\nExample: horneroctl compositor rules add --compositor niri --match app-id="kitty" --effect open-floating=true --yes')
	}
	if opts.action == 'remove' && opts.index < 0 {
		return fail_result('compositor rules', 'rules remove needs --index N (see rules list).\nExample: horneroctl compositor rules remove --compositor sway --index 0 --yes')
	}
	if !opts.dry_run && !opts.yes {
		return fail_result('compositor rules', 'rules ${opts.action} writes ${path}. Preview with --dry-run or confirm with --yes. Nothing written.')
	}
	text := os.read_file(path) or { '' }
	rules := parse_rules_for(kind, text)
	mut new_text := ''
	if opts.action == 'add' {
		if kind == .labwc {
			new_text = labwc_add_window_rule(text, opts.matcher, opts.effect)
		} else {
			rendered := render_rule_for(kind, opts.matcher, opts.effect)
			new_text = text
			if new_text.len > 0 && !new_text.ends_with('\n') { new_text += '\n' }
			new_text += rendered
		}
	} else {
		if opts.index >= rules.len {
			return fail_result('compositor rules', 'index ${opts.index} out of range (${rules.len} rules in ${path}).')
		}
		if kind == .labwc {
			new_text = labwc_remove_window_rule(text, opts.index)
		} else {
			new_text = remove_rule_from_text(kind, text, rules, opts.index)
		}
	}
	if opts.dry_run {
		return ok_result('compositor rules', 'Would write ${path} (${opts.action}):\n${new_text}', {
			'dry_run': 'true'
			'file':    path
			'action':  opts.action
		})
	}
	mut backup := ''
	if os.exists(path) {
		b := '${path}.hornero-backup-${os.getpid()}'
		os.cp(path, b) or {
			return fail_result('compositor rules', 'cannot create backup ${b}: ${err.msg()}. Nothing written.')
		}
		backup = b
	}
	write_file_atomic(path, new_text) or {
		return fail_result('compositor rules', 'cannot write ${path}: ${err.msg()}')
	}
	return ok_result('compositor rules', 'rules ${opts.action} applied to ${path} (backup: ${backup})', {
		'compositor': kind.str()
		'file':       path
		'backup':     backup
		'action':     opts.action
	})
}
