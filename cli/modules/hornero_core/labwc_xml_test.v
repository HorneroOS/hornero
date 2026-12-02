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

fn test_labwc_xml_remove_skips_comments() {
	doc := '<openbox_config><keyboard><!-- <keybind key="W-a"><action name="Close"/></keybind> --><keybind key="W-b"><action name="Close"/></keybind><!-- <keybind key="W-c"><action name="Close"/></keybind> --><keybind key="W-d"><action name="Execute"><command>kitty</command></action></keybind></keyboard><windowRules><!-- <windowRule identifier="ignored"/> --><windowRule identifier="first"/><!-- <windowRule identifier="mid"><action name="Close"/></windowRule> --><windowRule identifier="second"/></windowRules></openbox_config>'
	// Removing index 0 skips the commented-out W-a keybind and removes W-b.
	r0 := labwc_remove_keybind(doc, 0)
	assert r0.contains('<!-- <keybind key="W-a"><action name="Close"/></keybind> -->')
	assert !r0.contains('key="W-b"')
	assert r0.contains('key="W-d"')

	// Removing index 1 skips both commented-out keybinds and removes W-d.
	r1 := labwc_remove_keybind(doc, 1)
	assert r1.contains('<!-- <keybind key="W-c"><action name="Close"/></keybind> -->')
	assert r1.contains('key="W-b"')
	assert !r1.contains('key="W-d"')

	// Same for windowRule: index 1 skips both comments and removes "second".
	w1 := labwc_remove_window_rule(doc, 1)
	assert w1.contains('<!-- <windowRule identifier="ignored"/> -->')
	assert w1.contains('<!-- <windowRule identifier="mid"><action name="Close"/></windowRule> -->')
	assert w1.contains('identifier="first"')
	assert !w1.contains('identifier="second"')

	// Comment inside an element containing a closing tag must not truncate removal.
	nested := '<openbox_config><keyboard><keybind key="W-x"><!-- </keybind> --><action name="Close"/></keybind><keybind key="W-y"><action name="Close"/></keybind></keyboard></openbox_config>'
	rn := labwc_remove_keybind(nested, 0)
	assert !rn.contains('key="W-x"')
	assert rn.contains('key="W-y"')
}
