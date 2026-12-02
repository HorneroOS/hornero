module hornero_core

import os

// Unified keybind surface across compositors, mirroring
// compositor_windowrules: list is read-only; add/remove require
// --dry-run or --yes, write a backup next to the target, then replace
// atomically. labwc writes go through the rc.xml writer in labwc_xml.v.
// miracle stays list-only: no verified YAML schema fixture exists in
// this repo, so mutation fails honestly instead of inventing a shape.

// CompositorKeybindsOptions is a public compositor-format helper.
pub struct CompositorKeybindsOptions {
pub:
	action     string // list | add | remove
	compositor string
	file       string
	combo      string
	command    string
	index      int = -1
	dry_run    bool
	yes        bool
}

// compositor_keybinds_default_file is a public compositor-format helper.
pub fn compositor_keybinds_default_file(kind CompositorKind) string {
	env_file := os.getenv('HORNERO_COMPOSITOR_KEYBINDS_FILE')
	if env_file.len > 0 {
		return env_file
	}
	return compositor_rules_default_file(kind)
}

// parse_binds_for is a public compositor-format helper.
pub fn parse_binds_for(kind CompositorKind, text string) []FormatKeybindEntry {
	return match kind {
		.niri { parse_niri_binds(text) }
		.sway, .scroll { parse_sway_binds(text) }
		.mango { parse_mango_binds(text) }
		.labwc { parse_labwc_binds(text) }
		.miracle { parse_miracle_binds(text) }
		else { []FormatKeybindEntry{} }
	}
}

fn keybinds_mutation_supported(kind CompositorKind) bool {
	return kind in [.niri, .sway, .scroll, .mango, .labwc]
}

fn validate_bind_inputs(kind CompositorKind, combo string, command string) ! {
	if combo.trim_space().len == 0 || command.trim_space().len == 0 {
		return error('combo and command must not be empty')
	}
	if has_unsafe_control_chars(combo) || has_unsafe_control_chars(command) {
		return error('control characters (newlines or NUL) are not allowed in keybind inputs')
	}
	match kind {
		.niri {
			kdl_validate_inline_fragment(combo, false) or {
				return error('invalid Niri keybind combo: ${err.msg()}')
			}
			if kdl_has_unquoted_char(combo, `;`) {
				return error('semicolons are not allowed in Niri keybind combo')
			}
			kdl_validate_inline_fragment(command, false) or {
				return error('invalid Niri keybind command: ${err.msg()}')
			}
		}
		.mango {
			if combo.contains(',') {
				return error('commas are not allowed in Mango keybind combo')
			}
		}
		.labwc {
			if combo.contains('<') || combo.contains('>') || combo.contains('"') {
				return error('unsafe XML delimiter in labwc keybind combo')
			}
		}
		else {}
	}
}

// render_bind_for is a public compositor-format helper.
pub fn render_bind_for(kind CompositorKind, combo string, command string) !string {
	validate_bind_inputs(kind, combo, command)!
	return match kind {
		.niri {
			mut cmd := command.trim_space()
			if cmd.ends_with(';') {
				cmd = cmd[..cmd.len - 1].trim_space()
			}
			'    ${combo} { ${cmd}; }\n'
		}
		.sway, .scroll {
			'bindsym ${combo} ${command}\n'
		}
		.mango {
			if idx := combo.last_index('+') {
				'bind=${combo[..idx]},${combo[idx + 1..]},${command}\n'
			} else {
				'bind=NONE,${combo},${command}\n'
			}
		}
		else {
			''
		}
	}
}

fn add_bind_to_text(kind CompositorKind, text string, combo string, command string) !string {
	validate_bind_inputs(kind, combo, command)!
	if kind == .labwc {
		return labwc_add_keybind(text, combo, command)
	}
	rendered := render_bind_for(kind, combo, command)!
	if kind == .niri {
		// Insert before the closing brace of the binds block when present.
		scan := niri_binds_scan(text)
		if scan.close_brace >= 0 {
			mut line_start := scan.close_brace
			for line_start > 0 && text[line_start - 1] != `\n` {
				line_start--
			}
			if text[line_start..scan.close_brace].trim_space().len == 0 {
				return text[..line_start] + rendered + text[line_start..]
			}
			return text[..scan.close_brace] + '\n' + rendered + text[scan.close_brace..]
		}
		mut out := text
		if out.len > 0 && !out.ends_with('\n') {
			out += '\n'
		}
		return out + 'binds {\n' + rendered + '}\n'
	}
	mut out := text
	if out.len > 0 && !out.ends_with('\n') {
		out += '\n'
	}
	return out + rendered
}

fn remove_bind_from_text(kind CompositorKind, text string, binds []FormatKeybindEntry, idx int) !string {
	if idx < 0 {
		return error('keybind index ${idx} out of range')
	}
	if kind == .labwc {
		updated := labwc_remove_keybind(text, idx)
		if updated == text {
			return error('keybind index ${idx} not found in labwc config')
		}
		return updated
	}
	if kind == .niri {
		scan := niri_binds_scan(text)
		if idx >= scan.spans.len {
			return error('keybind index ${idx} not found in niri binds')
		}
		span := scan.spans[idx]
		return remove_kdl_block_at(text, span.start, span.end)
	}
	mut kept := []string{}
	mut count := 0
	mut dropped := false
	for raw in text.split('\n') {
		line := raw.trim_space()
		clean := strip_comment(line)
		is_bind := if kind == .mango {
			clean.starts_with('bind=') || clean.starts_with('axisbind=')
		} else {
			clean.starts_with('bindsym ') || clean.starts_with('bindcode ')
		}
		if is_bind {
			if count == idx && !dropped {
				dropped = true
				count++
				continue
			}
			count++
		}
		kept << raw
	}
	_ = binds
	if !dropped {
		return error('keybind index ${idx} not found in ${kind.str()} config')
	}
	return kept.join('\n')
}

// compositor_keybinds_result is a public compositor-format helper.
pub fn compositor_keybinds_result(opts CompositorKeybindsOptions) CommandResult {
	kind := compositor_kind_from_name(opts.compositor)
	if kind == .unknown || kind == .hyprland {
		return fail_result('compositor keybinds', 'unsupported compositor for compositor keybinds: ${opts.compositor}. Use niri, mango, sway, scroll, labwc or miracle (hyprland keybinds live under: horneroctl hardware keyboard keys).')
	}
	path := if opts.file.len > 0 { opts.file } else { compositor_keybinds_default_file(kind) }
	if opts.action == 'list' {
		text := if kind in [.sway, .scroll] {
			loaded := load_sway_config_recursive(path)
			if loaded.len > 0 {
				loaded
			} else {
				os.read_file(path) or {
					return fail_result('compositor keybinds', 'cannot read ${path}: ${err.msg()}')
				}
			}
		} else {
			os.read_file(path) or {
				return fail_result('compositor keybinds', 'cannot read ${path}: ${err.msg()}')
			}
		}
		binds := parse_binds_for(kind, text)
		mut lines := []string{}
		for i, b in binds {
			lines << '${i}: ${b.combo} -> ${b.action}'
		}
		return ok_result('compositor keybinds', 'keybinds: ${binds.len}\n${lines.join('\n')}', {
			'compositor': kind.str()
			'file':       path
			'count':      binds.len.str()
			'binds':      lines.join('\n')
		})
	}
	if opts.action !in ['add', 'remove'] {
		return fail_result('compositor keybinds', 'unknown keybinds action: ${opts.action}. Use list, add or remove.')
	}
	if !keybinds_mutation_supported(kind) {
		return fail_result('compositor keybinds', 'compositor keybinds ${opts.action} is read-only for ${kind.str()} in horneroctl; edit ${path} with its native tooling. list is supported.')
	}
	if opts.action == 'add' && (opts.combo.len == 0 || opts.command.len == 0) {
		return fail_result('compositor keybinds', 'keybinds add needs --combo and --command.\nExample: horneroctl compositor keybinds add --compositor niri --combo Mod+T --command spawn "kitty" --yes')
	}
	if opts.action == 'remove' && opts.index < 0 {
		return fail_result('compositor keybinds', 'keybinds remove needs --index N (see keybinds list).\nExample: horneroctl compositor keybinds remove --compositor sway --index 0 --yes')
	}
	if !opts.dry_run && !opts.yes {
		return fail_result('compositor keybinds', 'keybinds ${opts.action} writes ${path}. Preview with --dry-run or confirm with --yes. Nothing written.')
	}
	text := os.read_file(path) or { '' }
	binds := parse_binds_for(kind, text)
	mut new_text := ''
	if opts.action == 'add' {
		new_text = add_bind_to_text(kind, text, opts.combo, opts.command) or {
			return fail_result('compositor keybinds', err.msg())
		}
	} else {
		if opts.index >= binds.len {
			return fail_result('compositor keybinds', 'index ${opts.index} out of range (${binds.len} keybinds in ${path}).')
		}
		new_text = remove_bind_from_text(kind, text, binds, opts.index) or {
			return fail_result('compositor keybinds', err.msg())
		}
	}
	if opts.dry_run {
		return ok_result('compositor keybinds', 'Would write ${path} (${opts.action}):\n${new_text}', {
			'dry_run': 'true'
			'file':    path
			'action':  opts.action
		})
	}
	mut backup := ''
	if os.exists(path) {
		b := '${path}.hornero-backup-${os.getpid()}'
		os.cp(path, b) or {
			return fail_result('compositor keybinds', 'cannot create backup ${b}: ${err.msg()}. Nothing written.')
		}
		backup = b
	}
	write_file_atomic(path, new_text) or {
		return fail_result('compositor keybinds', 'cannot write ${path}: ${err.msg()}')
	}
	return ok_result('compositor keybinds', 'keybinds ${opts.action} applied to ${path} (backup: ${backup})', {
		'compositor': kind.str()
		'file':       path
		'backup':     backup
		'action':     opts.action
	})
}
