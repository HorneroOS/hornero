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

fn sway_validate_matcher(matcher string) ! {
	has_outer := matcher.starts_with('[')
	mut depth := 0
	mut in_string := false
	mut i := 0
	for i < matcher.len {
		b := matcher[i]
		if in_string {
			if b == `\\` && i + 1 < matcher.len {
				i += 2
				continue
			}
			if b == `"` {
				in_string = false
			}
			i++
			continue
		}
		if b == `"` {
			in_string = true
			i++
			continue
		}
		if b == `[` {
			if !has_outer {
				return error('unquoted [ in Sway matcher')
			}
			depth++
			if depth > 1 {
				return error('nested [ in Sway matcher')
			}
		} else if b == `]` {
			if !has_outer {
				return error('unquoted ] in Sway matcher')
			}
			depth--
			if depth < 0 || (depth == 0 && matcher[i + 1..].trim_space().len > 0) {
				return error('premature closing ] in Sway matcher')
			}
		}
		i++
	}
	if in_string {
		return error('unterminated string in Sway matcher')
	}
	if has_outer && depth != 0 {
		return error('unclosed [ in Sway matcher')
	}
}

fn validate_rule_inputs(kind CompositorKind, matcher string, effect string) ! {
	if matcher.trim_space().len == 0 || effect.trim_space().len == 0 {
		return error('matcher and effect must not be empty')
	}
	if has_unsafe_control_chars(matcher) || has_unsafe_control_chars(effect) {
		return error('control characters (newlines or NUL) are not allowed in window rule inputs')
	}
	match kind {
		.niri {
			kdl_validate_inline_fragment(matcher, false) or {
				return error('invalid Niri window-rule matcher: ${err.msg()}')
			}
			if kdl_has_unquoted_char(matcher, `;`) {
				return error('semicolons are not allowed in Niri window-rule matcher')
			}
			kdl_validate_inline_fragment(effect, true) or {
				return error('invalid Niri window-rule effect: ${err.msg()}')
			}
		}
		.sway, .scroll {
			sway_validate_matcher(matcher)!
		}
		.labwc {
			for val in [matcher, effect] {
				if val.contains('<') || val.contains('>') || val.contains('"') {
					return error('unsafe XML delimiter in labwc window rule input')
				}
			}
		}
		else {}
	}
}

fn render_rule_for(kind CompositorKind, matcher string, effect string) !string {
	validate_rule_inputs(kind, matcher, effect)!
	return match kind {
		.niri { render_niri_window_rule(matcher, effect) }
		.sway, .scroll { render_sway_window_rule(matcher, effect) }
		.mango { render_mango_window_rule(matcher, effect) }
		.labwc {
			'<windowRule identifier="${xml_escape_attr(matcher)}"><action name="${xml_escape_attr(effect)}"/></windowRule>'
		}
		else { '' }
	}
}

fn remove_rule_from_text(kind CompositorKind, text string, rules []RuleEntry, idx int) !string {
	if idx < 0 || idx >= rules.len {
		return error('rule index ${idx} out of range')
	}
	target := rules[idx]
	if kind == .niri {
		spans := niri_window_rule_spans(text)
		if idx < spans.len && spans[idx].matcher == target.matcher && spans[idx].effect == target.effect {
			return remove_kdl_block_at(text, spans[idx].start, spans[idx].end)
		}
		for s in spans {
			if s.matcher == target.matcher && s.effect == target.effect {
				return remove_kdl_block_at(text, s.start, s.end)
			}
		}
		return error('matching niri window-rule not found')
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
	if !dropped {
		return error('matching rule not found in ${kind.str()} config')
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
			validate_rule_inputs(kind, opts.matcher, opts.effect) or {
				return fail_result('compositor rules', err.msg())
			}
			new_text = labwc_add_window_rule(text, opts.matcher, opts.effect)
		} else {
			rendered := render_rule_for(kind, opts.matcher, opts.effect) or {
				return fail_result('compositor rules', err.msg())
			}
			new_text = text
			if new_text.len > 0 && !new_text.ends_with('\n') {
				new_text += '\n'
			}
			new_text += rendered
		}
	} else {
		if opts.index >= rules.len {
			return fail_result('compositor rules', 'index ${opts.index} out of range (${rules.len} rules in ${path}).')
		}
		if kind == .labwc {
			new_text = labwc_remove_window_rule(text, opts.index)
			if new_text == text {
				return fail_result('compositor rules', 'rule index ${opts.index} not found in ${path}.')
			}
		} else {
			new_text = remove_rule_from_text(kind, text, rules, opts.index) or {
				return fail_result('compositor rules', err.msg())
			}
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
