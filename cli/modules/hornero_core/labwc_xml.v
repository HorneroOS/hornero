module hornero_core

// labwc rc.xml writer: surgical text edits that preserve the rest of
// the document byte-for-byte. Only the <keyboard> keybind list and the
// <windowRules> list are touched; everything else round-trips intact.

// xml_escape_attr is a public compositor-format helper.
pub fn xml_escape_attr(s string) string {
	return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')
}

// xml_escape_text is a public compositor-format helper.
pub fn xml_escape_text(s string) string {
	return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;')
}

fn xml_insert_before(text string, close_tag string, snippet string, wrapped string) string {
	if idx := text.index(close_tag) {
		return text[..idx] + snippet + text[idx..]
	}
	if idx2 := text.index('</openbox_config>') {
		return text[..idx2] + wrapped + text[idx2..]
	}
	mut out := text
	if out.len > 0 && !out.ends_with('\n') {
		out += '\n'
	}
	return out + wrapped + '\n'
}

// labwc_add_keybind inserts an Execute keybind into <keyboard>.
// labwc_add_keybind is a public compositor-format helper.
pub fn labwc_add_keybind(text string, combo string, command string) string {
	snippet := '<keybind key="${xml_escape_attr(combo)}"><action name="Execute"><command>${xml_escape_text(command)}</command></action></keybind>'
	wrapped := '<keyboard>${snippet}</keyboard>'
	return xml_insert_before(text, '</keyboard>', snippet, wrapped)
}

// labwc_add_window_rule inserts a windowRule into <windowRules>.
// labwc_add_window_rule is a public compositor-format helper.
pub fn labwc_add_window_rule(text string, matcher string, effect string) string {
	snippet := '<windowRule identifier="${xml_escape_attr(matcher)}"><action name="${xml_escape_attr(effect)}"/></windowRule>'
	wrapped := '<windowRules>${snippet}</windowRules>'
	return xml_insert_before(text, '</windowRules>', snippet, wrapped)
}

fn xml_remove_nth(text string, open string, close string, index int) string {
	mut rest_start := 0
	mut count := 0
	for {
		rel := text[rest_start..].index(open) or { return text }
		start := rest_start + rel
		after := start + open.len
		gt_rel := text[start..].index('>') or { return text }
		gt := start + gt_rel
		mut end := -1
		if gt > start && text[gt - 1] == `/` {
			end = gt + 1
		} else {
			cr := text[after..].index(close) or { return text }
			end = after + cr + close.len
		}
		if count == index {
			return text[..start] + text[end..]
		}
		count++
		rest_start = end
	}
	return text
}

// labwc_remove_keybind removes the keybind at index (parser order).
// labwc_remove_keybind is a public compositor-format helper.
pub fn labwc_remove_keybind(text string, index int) string {
	return xml_remove_nth(text, '<keybind ', '</keybind>', index)
}

// labwc_remove_window_rule removes the windowRule at index.
// labwc_remove_window_rule is a public compositor-format helper.
pub fn labwc_remove_window_rule(text string, index int) string {
	return xml_remove_nth(text, '<windowRule ', '</windowRule>', index)
}
