module hornero_core

fn test_labwc_xml_keybind_round_trip_preserves_rest() {
	doc := '<openbox_config><theme><name>Signal</name></theme><keyboard><keybind key="W-q"><action name="Close"/></keybind></keyboard><windowRules><windowRule identifier="keep"/></windowRules></openbox_config>'
	added := labwc_add_keybind(doc, 'W-Return', 'kitty & co')
	assert added.contains('<theme><name>Signal</name></theme>')
	assert added.contains('kitty &amp; co')
	binds := parse_labwc_binds(added)
	assert binds.len == 2
	assert binds[1].combo == 'W-Return'
	removed := labwc_remove_keybind(added, 1)
	assert removed == doc
	assert parse_labwc_binds(removed).len == 1
}

fn test_labwc_xml_window_rule_round_trip() {
	doc := '<openbox_config><keyboard><keybind key="W-q"><action name="Close"/></keybind></keyboard></openbox_config>'
	added := labwc_add_window_rule(doc, 'kitty', 'ToggleFloating')
	assert added.contains('<windowRules>')
	rules := parse_labwc_window_rules(added)
	assert rules.len == 1
	assert rules[0].matcher == 'kitty'
	removed := labwc_remove_window_rule(added, 0)
	assert parse_labwc_window_rules(removed).len == 0
	assert removed.contains('<keyboard>')
}

fn test_labwc_xml_escapes_attr() {
	added := labwc_add_keybind('<openbox_config></openbox_config>', 'W-"x"', 'a<b')
	assert added.contains('&quot;x&quot;')
	assert added.contains('a&lt;b')
	assert parse_labwc_binds(added).len == 1
}
