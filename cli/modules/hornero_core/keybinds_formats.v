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

struct KdlBindSpan {
	start  int
	end    int
	combo  string
	action string
}

struct KdlBindsScan {
	spans       []KdlBindSpan
	close_brace int = -1
}

struct KdlRuleSpan {
	start   int
	end     int
	matcher string
	effect  string
	raw     string
}

fn has_unsafe_control_chars(s string) bool {
	for b in s.bytes() {
		if b == 0 || b == `\n` || b == `\r` || (b < 0x20 && b != `\t`) || b == 0x7f {
			return true
		}
	}
	return false
}

fn kdl_raw_string_hashes(text string, pos int) int {
	// Matches KDL raw string prefix: r"..." or r#"..."# (not preceded by ident char).
	if text[pos] != `r` {
		return -1
	}
	if pos > 0 {
		prev := text[pos - 1]
		is_ident := (prev >= `a` && prev <= `z`) || (prev >= `A` && prev <= `Z`)
			|| (prev >= `0` && prev <= `9`) || prev == `_` || prev == `-`
		if is_ident {
			return -1
		}
	}
	mut j := pos + 1
	mut hashes := 0
	for j < text.len && text[j] == `#` {
		hashes++
		j++
	}
	if j < text.len && text[j] == `"` {
		return hashes
	}
	return -1
}

fn kdl_skip_raw_string(text string, pos int, hashes int) int {
	// pos points at 'r'; skip past opening r#*" to matching "#*
	mut i := pos + 1 + hashes + 1
	for i < text.len {
		if text[i] == `"` {
			mut ok := true
			for h in 0 .. hashes {
				if i + 1 + h >= text.len || text[i + 1 + h] != `#` {
					ok = false
					break
				}
			}
			if ok {
				return i + hashes
			}
		}
		i++
	}
	return text.len - 1
}

fn kdl_first_token(header string) string {
	trimmed := header.trim_space()
	for i, b in trimmed.bytes() {
		if b == ` ` || b == `\t` {
			return trimmed[..i]
		}
	}
	return trimmed
}

fn kdl_header_matches(header string, name string) bool {
	return header == name || header.starts_with('${name} ') || header.starts_with('${name}\t')
}

fn kdl_strip_comments_respecting_strings(s string) string {
	mut out := []u8{cap: s.len}
	mut i := 0
	mut in_string := false
	mut in_line_comment := false
	mut block_comment_depth := 0
	for i < s.len {
		b := s[i]
		if in_line_comment {
			if b == `\n` {
				in_line_comment = false
				out << `\n`
			}
			i++
			continue
		}
		if block_comment_depth > 0 {
			if b == `/` && i + 1 < s.len && s[i + 1] == `*` {
				block_comment_depth++
				i += 2
				continue
			}
			if b == `*` && i + 1 < s.len && s[i + 1] == `/` {
				block_comment_depth--
				i += 2
				continue
			}
			if b == `\n` {
				out << `\n`
			}
			i++
			continue
		}
		if in_string {
			out << b
			if b == `\\` && i + 1 < s.len {
				i++
				out << s[i]
				i++
				continue
			}
			if b == `"` {
				in_string = false
			}
			i++
			continue
		}
		hashes := kdl_raw_string_hashes(s, i)
		if hashes >= 0 {
			end_idx := kdl_skip_raw_string(s, i, hashes)
			for k := i; k <= end_idx && k < s.len; k++ {
				out << s[k]
			}
			i = end_idx + 1
			continue
		}
		if b == `"` {
			in_string = true
			out << b
			i++
			continue
		}
		if b == `/` && i + 1 < s.len && s[i + 1] == `/` {
			in_line_comment = true
			i += 2
			continue
		}
		if b == `/` && i + 1 < s.len && s[i + 1] == `*` {
			block_comment_depth = 1
			i += 2
			continue
		}
		out << b
		i++
	}
	return out.bytestr()
}

fn kdl_extract_bind_action(body string) string {
	cleaned := kdl_strip_comments_respecting_strings(body)
	mut parts := []string{}
	for raw in cleaned.split('\n') {
		mut line := raw.trim_space()
		if line.ends_with(';') {
			line = line[..line.len - 1].trim_space()
		}
		if line.len > 0 {
			parts << line
		}
	}
	return parts.join('; ')
}

fn kdl_validate_inline_fragment(s string, allow_balanced_braces bool) ! {
	if has_unsafe_control_chars(s) {
		return error('control characters are not allowed in compositor config input')
	}
	mut i := 0
	mut in_string := false
	mut depth := 0
	for i < s.len {
		b := s[i]
		if in_string {
			if b == `\\` {
				if i + 1 >= s.len {
					return error('unterminated escape sequence in KDL input')
				}
				i += 2
				continue
			}
			if b == `"` {
				in_string = false
			}
			i++
			continue
		}
		hashes := kdl_raw_string_hashes(s, i)
		if hashes >= 0 {
			end_idx := kdl_skip_raw_string(s, i, hashes)
			if end_idx >= s.len || s[end_idx] != if hashes == 0 { `"` } else { `#` } {
				return error('unterminated raw string in KDL input')
			}
			i = end_idx + 1
			continue
		}
		if b == `"` {
			in_string = true
			i++
			continue
		}
		if b == `/` && i + 1 < s.len && (s[i + 1] == `/` || s[i + 1] == `*`) {
			return error('comments are not allowed in inline KDL input')
		}
		if b == `{` {
			if !allow_balanced_braces {
				return error('braces are not allowed in KDL input')
			}
			depth++
		} else if b == `}` {
			if !allow_balanced_braces {
				return error('braces are not allowed in KDL input')
			}
			depth--
			if depth < 0 {
				return error('unbalanced closing brace in KDL input')
			}
		}
		i++
	}
	if in_string {
		return error('unterminated quoted string in KDL input')
	}
	if depth != 0 {
		return error('unbalanced braces in KDL input')
	}
}

fn kdl_has_unquoted_char(s string, target u8) bool {
	mut i := 0
	mut in_string := false
	for i < s.len {
		b := s[i]
		if in_string {
			if b == `\\` && i + 1 < s.len {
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
		if b == target {
			return true
		}
		i++
	}
	return false
}

fn niri_binds_scan(text string) KdlBindsScan {
	mut spans := []KdlBindSpan{}
	mut close_brace := -1
	mut i := 0
	mut depth := 0
	mut in_binds := false
	mut in_string := false
	mut in_line_comment := false
	mut block_comment_depth := 0
	mut stmt_buf := []u8{}
	mut stmt_first_pos := -1
	mut bind_start := -1
	mut bind_open_brace := -1
	mut bind_header := ''

	for i < text.len {
		b := text[i]
		if in_line_comment {
			if b == `\n` {
				in_line_comment = false
				stmt_buf.clear()
				stmt_first_pos = -1
			}
			i++
			continue
		}
		if block_comment_depth > 0 {
			if b == `/` && i + 1 < text.len && text[i + 1] == `*` {
				block_comment_depth++
				i += 2
				continue
			}
			if b == `*` && i + 1 < text.len && text[i + 1] == `/` {
				block_comment_depth--
				if block_comment_depth == 0 && stmt_buf.len > 0 {
					stmt_buf << ` `
				}
				i += 2
				continue
			}
			i++
			continue
		}
		if in_string {
			if depth <= 1 {
				stmt_buf << b
			}
			if b == `\\` && i + 1 < text.len {
				i++
				if depth <= 1 {
					stmt_buf << text[i]
				}
				i++
				continue
			}
			if b == `"` {
				in_string = false
			}
			i++
			continue
		}
		hashes := kdl_raw_string_hashes(text, i)
		if hashes >= 0 {
			end_idx := kdl_skip_raw_string(text, i, hashes)
			if stmt_first_pos < 0 {
				stmt_first_pos = i
			}
			if depth <= 1 {
				for k := i; k <= end_idx && k < text.len; k++ {
					stmt_buf << text[k]
				}
			}
			i = end_idx + 1
			continue
		}
		if b == `"` {
			in_string = true
			if stmt_first_pos < 0 {
				stmt_first_pos = i
			}
			if depth <= 1 {
				stmt_buf << b
			}
			i++
			continue
		}
		if b == `/` && i + 1 < text.len && text[i + 1] == `/` {
			in_line_comment = true
			i += 2
			continue
		}
		if b == `/` && i + 1 < text.len && text[i + 1] == `*` {
			block_comment_depth = 1
			i += 2
			continue
		}
		if b == `{` {
			header := stmt_buf.bytestr().trim_space()
			if depth == 0 && !in_binds && kdl_header_matches(header, 'binds') {
				in_binds = true
			} else if in_binds && depth == 1 {
				bind_start = if stmt_first_pos >= 0 { stmt_first_pos } else { i }
				bind_open_brace = i
				bind_header = header
			}
			stmt_buf.clear()
			stmt_first_pos = -1
			depth++
			i++
			continue
		}
		if b == `}` {
			depth--
			if depth < 0 {
				depth = 0
			}
			if in_binds && depth == 1 && bind_open_brace >= 0 {
				combo := kdl_first_token(bind_header)
				if combo.len > 0 {
					body := text[bind_open_brace + 1..i]
					spans << KdlBindSpan{
						start:  bind_start
						end:    i + 1
						combo:  combo
						action: kdl_extract_bind_action(body)
					}
				}
				bind_start = -1
				bind_open_brace = -1
				bind_header = ''
			} else if in_binds && depth == 0 {
				in_binds = false
				if close_brace < 0 {
					close_brace = i
				}
			}
			stmt_buf.clear()
			stmt_first_pos = -1
			i++
			continue
		}
		if b == `\n` || b == `;` {
			stmt_buf.clear()
			stmt_first_pos = -1
			i++
			continue
		}
		if b == ` ` || b == `\t` || b == `\r` {
			if stmt_first_pos >= 0 && depth <= 1 {
				stmt_buf << b
			}
			i++
			continue
		}
		if stmt_first_pos < 0 {
			stmt_first_pos = i
		}
		if depth <= 1 {
			stmt_buf << b
		}
		i++
	}
	return KdlBindsScan{
		spans:       spans
		close_brace: close_brace
	}
}

fn niri_window_rule_spans(text string) []KdlRuleSpan {
	mut spans := []KdlRuleSpan{}
	mut i := 0
	mut depth := 0
	mut in_rule := false
	mut in_string := false
	mut in_line_comment := false
	mut block_comment_depth := 0
	mut stmt_buf := []u8{}
	mut stmt_first_pos := -1
	mut rule_start := -1
	mut rule_open_brace := -1

	for i < text.len {
		b := text[i]
		if in_line_comment {
			if b == `\n` {
				in_line_comment = false
				stmt_buf.clear()
				stmt_first_pos = -1
			}
			i++
			continue
		}
		if block_comment_depth > 0 {
			if b == `/` && i + 1 < text.len && text[i + 1] == `*` {
				block_comment_depth++
				i += 2
				continue
			}
			if b == `*` && i + 1 < text.len && text[i + 1] == `/` {
				block_comment_depth--
				if block_comment_depth == 0 && stmt_buf.len > 0 {
					stmt_buf << ` `
				}
				i += 2
				continue
			}
			i++
			continue
		}
		if in_string {
			if depth == 0 {
				stmt_buf << b
			}
			if b == `\\` && i + 1 < text.len {
				i++
				if depth == 0 {
					stmt_buf << text[i]
				}
				i++
				continue
			}
			if b == `"` {
				in_string = false
			}
			i++
			continue
		}
		hashes := kdl_raw_string_hashes(text, i)
		if hashes >= 0 {
			end_idx := kdl_skip_raw_string(text, i, hashes)
			if stmt_first_pos < 0 {
				stmt_first_pos = i
			}
			if depth == 0 {
				for k := i; k <= end_idx && k < text.len; k++ {
					stmt_buf << text[k]
				}
			}
			i = end_idx + 1
			continue
		}
		if b == `"` {
			in_string = true
			if stmt_first_pos < 0 {
				stmt_first_pos = i
			}
			if depth == 0 {
				stmt_buf << b
			}
			i++
			continue
		}
		if b == `/` && i + 1 < text.len && text[i + 1] == `/` {
			in_line_comment = true
			i += 2
			continue
		}
		if b == `/` && i + 1 < text.len && text[i + 1] == `*` {
			block_comment_depth = 1
			i += 2
			continue
		}
		if b == `{` {
			header := stmt_buf.bytestr().trim_space()
			if depth == 0 && kdl_header_matches(header, 'window-rule') {
				in_rule = true
				rule_start = if stmt_first_pos >= 0 { stmt_first_pos } else { i }
				rule_open_brace = i
			}
			stmt_buf.clear()
			stmt_first_pos = -1
			depth++
			i++
			continue
		}
		if b == `}` {
			depth--
			if depth < 0 {
				depth = 0
			}
			if in_rule && depth == 0 && rule_open_brace >= 0 {
				block := text[rule_open_brace + 1..i]
				cleaned := kdl_strip_comments_respecting_strings(block)
				mut matcher := ''
				mut effects := []string{}
				for raw in cleaned.split('\n') {
					line := raw.trim_space()
					if line.starts_with('match ') {
						matcher = line[6..].trim_space()
						if matcher.ends_with(';') {
							matcher = matcher[..matcher.len - 1].trim_space()
						}
					} else if line.len > 0 {
						mut e := line
						if e.ends_with(';') {
							e = e[..e.len - 1].trim_space()
						}
						effects << e
					}
				}
				if matcher.len > 0 {
					spans << KdlRuleSpan{
						start:   rule_start
						end:     i + 1
						matcher: matcher
						effect:  effects.join('; ')
						raw:     block.trim_space()
					}
				}
				in_rule = false
				rule_start = -1
				rule_open_brace = -1
			}
			stmt_buf.clear()
			stmt_first_pos = -1
			i++
			continue
		}
		if b == `\n` || b == `;` {
			stmt_buf.clear()
			stmt_first_pos = -1
			i++
			continue
		}
		if b == ` ` || b == `\t` || b == `\r` {
			if stmt_first_pos >= 0 && depth == 0 {
				stmt_buf << b
			}
			i++
			continue
		}
		if stmt_first_pos < 0 {
			stmt_first_pos = i
		}
		if depth == 0 {
			stmt_buf << b
		}
		i++
	}
	return spans
}

fn remove_kdl_block_at(text string, start int, end int) string {
	mut line_start := start
	for line_start > 0 && text[line_start - 1] != `\n` {
		line_start--
	}
	mut line_end := end
	for line_end < text.len && text[line_end] != `\n` && text[line_end] != `\r` {
		line_end++
	}
	if text[line_start..start].trim_space().len == 0 && text[end..line_end].trim_space().len == 0 {
		mut cut_end := line_end
		if cut_end < text.len && text[cut_end] == `\r` {
			cut_end++
		}
		if cut_end < text.len && text[cut_end] == `\n` {
			cut_end++
			return text[..line_start] + text[cut_end..]
		}
		if line_start > 0 && text[line_start - 1] == `\n` {
			mut cut_start := line_start - 1
			if cut_start > 0 && text[cut_start - 1] == `\r` {
				cut_start--
			}
			return text[..cut_start] + text[cut_end..]
		}
		return text[..line_start] + text[cut_end..]
	}
	return text[..start] + text[end..]
}

// parse_niri_binds extracts binds from a Niri KDL `binds { ... }` block.
pub fn parse_niri_binds(text string) []FormatKeybindEntry {
	scan := niri_binds_scan(text)
	mut out := []FormatKeybindEntry{cap: scan.spans.len}
	for s in scan.spans {
		out << FormatKeybindEntry{
			combo:  s.combo
			action: s.action
			source: 'niri'
		}
	}
	return out
}

// parse_niri_window_rules extracts window-rule blocks from Niri KDL.
pub fn parse_niri_window_rules(text string) []RuleEntry {
	spans := niri_window_rule_spans(text)
	mut out := []RuleEntry{cap: spans.len}
	for s in spans {
		out << RuleEntry{
			matcher: s.matcher
			effect:  s.effect
			raw:     s.raw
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
