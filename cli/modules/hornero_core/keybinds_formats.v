module hornero_core

import os

// Clean-room parsers for compositor keybind and window-rule formats.
// Only functional formats are reimplemented from public config syntax;
// no external project source is copied.

// FormatKeybindEntry { is a public compositor-format helper.
pub struct FormatKeybindEntry {
pub:
	combo  string
	action string
	source string
}

// RuleEntry { is a public compositor-format helper.
pub struct RuleEntry {
pub:
	matcher string
	effect  string
	raw     string
}

fn strip_comment(line string) string {
	if idx := line.index('#') {
		return line[..idx]
	}
	return line
}

// parse_niri_binds extracts binds from a Niri KDL `binds { ... }` block.
pub fn parse_niri_binds(text string) []FormatKeybindEntry {
	mut out := []FormatKeybindEntry{}
	mut in_binds := false
	mut depth := 0
	for raw_line in text.split('\n') {
		line := raw_line.trim_space()
		if !in_binds {
			if line.starts_with('binds ') || line == 'binds {' || line.starts_with('binds {') {
				in_binds = true
				depth = 1
			}
			continue
		}
		if line == '}' {
			depth--
			if depth <= 0 {
				break
			}
			continue
		}
		if line.len == 0 || line.starts_with('//') {
			continue
		}
		// Form: Mod+T { spawn "cmd" "..."; }  or  Mod+Q { close-window; }
		brace := line.index('{') or { continue }
		combo := line[..brace].trim_space()
		// Strip trailing bind properties such as allow-when-locked=true
		combo_clean := combo.split(' ')[0]
		mut action := line[brace + 1..].trim_space()
		if action.ends_with('}') {
			action = action[..action.len - 1].trim_space()
		}
		if action.ends_with(';') {
			action = action[..action.len - 1].trim_space()
		}
		if combo_clean.len > 0 {
			out << FormatKeybindEntry{ combo: combo_clean, action: action, source: 'niri' }
		}
	}
	return out
}

// parse_niri_window_rules extracts window-rule blocks from Niri KDL.
pub fn parse_niri_window_rules(text string) []RuleEntry {
	mut out := []RuleEntry{}
	mut rest := text
	for {
		start := rest.index('window-rule {') or { break }
		rest = rest[start + 13..]
		end := rest.index('\n}') or { break }
		block := rest[..end]
		rest = rest[end + 2..]
		mut matcher := ''
		mut effects := []string{}
		for raw in block.split('\n') {
			line := raw.trim_space()
			if line.starts_with('match ') {
				matcher = line[6..].trim_space()
				if matcher.ends_with(';') { matcher = matcher[..matcher.len - 1].trim_space() }
			} else if line.len > 0 && !line.starts_with('//') {
				mut e := line
				if e.ends_with(';') { e = e[..e.len - 1].trim_space() }
				effects << e
			}
		}
		if matcher.len > 0 {
			out << RuleEntry{ matcher: matcher, effect: effects.join('; '), raw: block.trim_space() }
		}
	}
	return out
}

// render_niri_window_rule is a public compositor-format helper.
pub fn render_niri_window_rule(matcher string, effect string) string {
	return 'window-rule {\n    match ${matcher}\n    ${effect}\n}\n'
}

// parse_mango_binds parses MangoWC `bind=`/`axisbind=` lines.
// Format: bind=SUPER,Return,spawn,terminal  (mods,key,action,args...)
pub fn parse_mango_binds(text string) []FormatKeybindEntry {
	mut out := []FormatKeybindEntry{}
	for raw_line in text.split('\n') {
		line := strip_comment(raw_line).trim_space()
		if line.starts_with('bind=') || line.starts_with('axisbind=') {
			eq_idx := line.index('=') or { continue }
			rhs := line[eq_idx + 1..]
			parts := rhs.split(',')
			if parts.len < 3 { continue }
			combo := parts[0].trim_space() + '+' + parts[1].trim_space()
			action := parts[2..].join(',').trim_space()
			out << FormatKeybindEntry{ combo: combo, action: action, source: 'mango' }
		}
	}
	return out
}

// parse_mango_window_rules is a public compositor-format helper.
pub fn parse_mango_window_rules(text string) []RuleEntry {
	mut out := []RuleEntry{}
	for raw_line in text.split('\n') {
		line := strip_comment(raw_line).trim_space()
		if line.starts_with('windowrule=') {
			rhs := line[11..].trim_space()
			// windowrule=<effect..., matcher...> keep raw split at last comma group
			out << RuleEntry{ matcher: rhs, effect: rhs, raw: line }
		}
	}
	return out
}

// render_mango_window_rule is a public compositor-format helper.
pub fn render_mango_window_rule(matcher string, effect string) string {
	return 'windowrule=${effect},${matcher}\n'
}

// parse_sway_binds parses Sway/Scroll `bindsym`/`bindcode` lines.
pub fn parse_sway_binds(text string) []FormatKeybindEntry {
	mut out := []FormatKeybindEntry{}
	for raw_line in text.split('\n') {
		line := strip_comment(raw_line).trim_space()
		if line.starts_with('bindsym ') || line.starts_with('bindcode ') {
			rest := line[8..].trim_space()
			parts := rest.split_nth(' ', 2)
			if parts.len < 2 { continue }
			// skip leading flags like --release
			mut combo := parts[0].trim_space()
			mut action := parts[1].trim_space()
			if combo.starts_with('--') {
				p2 := action.split_nth(' ', 2)
				if p2.len < 2 { continue }
				combo = p2[0].trim_space()
				action = p2[1].trim_space()
			}
			out << FormatKeybindEntry{ combo: combo, action: action, source: 'sway' }
		}
	}
	return out
}

// parse_sway_window_rules is a public compositor-format helper.
pub fn parse_sway_window_rules(text string) []RuleEntry {
	mut out := []RuleEntry{}
	for raw_line in text.split('\n') {
		line := strip_comment(raw_line).trim_space()
		if line.starts_with('for_window ') {
			rest := line[11..].trim_space()
			close := rest.index(']') or { continue }
			matcher := rest[..close + 1].trim_space()
			effect := rest[close + 1..].trim_space()
			out << RuleEntry{ matcher: matcher, effect: effect, raw: line }
		}
	}
	return out
}

// render_sway_window_rule is a public compositor-format helper.
pub fn render_sway_window_rule(matcher string, effect string) string {
	m := if matcher.starts_with('[') { matcher } else { '[${matcher}]' }
	return 'for_window ${m} ${effect}\n'
}

// sway_include_paths returns include targets in file order.
pub fn sway_include_paths(text string) []string {
	mut out := []string{}
	for raw_line in text.split('\n') {
		line := strip_comment(raw_line).trim_space()
		if line.starts_with('include ') {
			out << line[8..].trim_space()
		}
	}
	return out
}

// load_sway_config_recursive reads root and its includes (cycle-safe).
pub fn load_sway_config_recursive(root string) string {
	mut visited := map[string]bool{}
	return load_sway_inner(root, mut visited, 0)
}

fn load_sway_inner(path string, mut visited map[string]bool, depth int) string {
	if depth > 16 { return '' }
	clean := path
	if visited[clean] { return '' }
	visited[clean] = true
	text := os.read_file(clean) or { return '' }
	mut out := text + '\n'
	base := os.dir(clean)
	for inc in sway_include_paths(text) {
		mut target := inc
		if target.starts_with('~/') {
			target = os.join_path(os.home_dir(), target[2..])
		} else if !os.is_abs_path(target) {
			target = os.join_path(base, target)
		}
		// glob includes are not expanded without a live shell; skip honestly
		if target.contains('*') { continue }
		out += load_sway_inner(target, mut visited, depth + 1)
	}
	return out
}

// parse_labwc_binds parses labwc rc.xml <keybind key="..."> entries.
pub fn parse_labwc_binds(text string) []FormatKeybindEntry {
	mut out := []FormatKeybindEntry{}
	mut rest := text
	for {
		start := rest.index('<keybind ') or { break }
		rest = rest[start..]
		end := rest.index('</keybind>') or { break }
		block := rest[..end]
		rest = rest[end + 10..]
		key := xml_attr(block, 'key')
		if key.len == 0 { continue }
		mut action := xml_attr(block, 'name')
		if cmd_start := block.index('<command>') {
			if cmd_end := block.index('</command>') {
				if cmd_end > cmd_start + 9 {
					action = block[cmd_start + 9..cmd_end].trim_space()
				}
			}
		}
		out << FormatKeybindEntry{ combo: key, action: action, source: 'labwc' }
	}
	return out
}

// parse_labwc_window_rules is a public compositor-format helper.
pub fn parse_labwc_window_rules(text string) []RuleEntry {
	mut out := []RuleEntry{}
	mut rest := text
	for {
		start := rest.index('<windowRule ') or { break }
		rest = rest[start..]
		gt := rest.index('>') or { break }
		end := if gt > 0 && rest[gt - 1] == `/` {
			gt + 1
		} else {
			rel := rest.index('</windowRule>') or { break }
			rel + 13
		}
		block := rest[..end]
		rest = rest[end..]
		ident := xml_attr(block, 'identifier')
		title := xml_attr(block, 'title')
		matcher := if ident.len > 0 { ident } else { title }
		if matcher.len == 0 { continue }
		out << RuleEntry{ matcher: matcher, effect: block.trim_space(), raw: block.trim_space() }
	}
	return out
}

fn xml_attr(block string, name string) string {
	needle := '${name}="'
	idx := block.index(needle) or { return '' }
	rest := block[idx + needle.len..]
	end := rest.index('"') or { return '' }
	return rest[..end]
}

// parse_miracle_binds parses Miracle-WM YAML custom_actions entries.
// Best-effort subset: list items under custom_actions: with key:/action:
// fields. Unrecognised shapes yield no entries rather than guesses.
pub fn parse_miracle_binds(text string) []FormatKeybindEntry {
	mut out := []FormatKeybindEntry{}
	mut in_custom := false
	mut cur_key := ''
	mut cur_mods := ''
	for raw_line in text.split('\n') {
		line := raw_line.trim_space()
		if line.starts_with('custom_actions:') {
			in_custom = true
			continue
		}
		if in_custom && line.len > 0 && !line.starts_with('-') && !raw_line.starts_with(' ') && !raw_line.starts_with('\t') {
			in_custom = false
		}
		if !in_custom { continue }
		if line.starts_with('- key:') || line.starts_with('key:') {
			cur_key = yaml_value(line)
		} else if line.starts_with('modifiers:') {
			cur_mods = yaml_value(line).trim('[').trim(']')
		} else if line.starts_with('action:') || line.starts_with('command:') {
			act := yaml_value(line)
			if cur_key.len > 0 {
				combo := if cur_mods.len > 0 {
					cur_mods.replace(', ', '+').replace(',', '+') + '+' + cur_key
				} else {
					cur_key
				}
				out << FormatKeybindEntry{ combo: combo, action: act, source: 'miracle' }
				cur_key = ''
				cur_mods = ''
			}
		}
	}
	return out
}

// yaml_value is a public compositor-format helper.
fn yaml_value(line string) string {
	idx := line.index(':') or { return '' }
	return line[idx + 1..].trim_space().trim('"').trim("'")
}
