module hornero_core

fn test_parse_niri_binds_fixture() {
	text := 'binds {\n    Mod+T { spawn "kitty"; }\n    Mod+Q { close-window; }\n    Mod+Shift+E { quit; }\n}\n'
	binds := parse_niri_binds(text)
	assert binds.len == 3
	assert binds[0].combo == 'Mod+T'
	assert binds[0].action.contains('spawn')
	assert binds[1].combo == 'Mod+Q'
}

fn test_parse_niri_window_rules_fixture() {
	text := 'window-rule {\n    match app-id="org.telegram"\n    open-floating true\n}\nwindow-rule {\n    match title="PiP"\n    open-floating true\n}\n'
	rules := parse_niri_window_rules(text)
	assert rules.len == 2
	assert rules[0].matcher == 'app-id="org.telegram"'
	assert render_niri_window_rule('app-id="kitty"', 'open-floating true').contains('match app-id="kitty"')
}

fn test_parse_mango_fixture() {
	text := '# c\nbind=SUPER,Return,spawn,kitty\naxisbind=NONE,UP,viewtoleft\nwindowrule=float,appid=kitty\n'
	binds := parse_mango_binds(text)
	assert binds.len == 2
	assert binds[0].combo == 'SUPER+Return'
	rules := parse_mango_window_rules(text)
	assert rules.len == 1
}

fn test_parse_sway_fixture() {
	text := 'bindsym $mod+Return exec kitty\nbindcode --release 133 exec foo\nfor_window [app_id="kitty"] floating enable\ninclude other.conf\n'
	binds := parse_sway_binds(text)
	assert binds.len == 2
	assert binds[0].combo == '$mod+Return'
	rules := parse_sway_window_rules(text)
	assert rules.len == 1
	assert rules[0].effect == 'floating enable'
	assert sway_include_paths(text) == ['other.conf']
	assert render_sway_window_rule('app_id="x"', 'floating enable') == 'for_window [app_id="x"] floating enable\n'
}

fn test_parse_labwc_fixture() {
	text := '<keyboard><keybind key="W-Return"><action name="Execute"><command>kitty</command></action></keybind></keyboard><windowRules><windowRule identifier="kitty"><action name="ToggleFloating"/></windowRule></windowRules>'
	binds := parse_labwc_binds(text)
	assert binds.len == 1
	assert binds[0].combo == 'W-Return'
	assert binds[0].action == 'kitty'
	rules := parse_labwc_window_rules(text)
	assert rules.len == 1
	assert rules[0].matcher == 'kitty'
}

fn test_parse_miracle_fixture() {
	text := 'custom_actions:\n  - key: KEY_T\n    modifiers: [CTRL, ALT]\n    action: terminal\n'
	binds := parse_miracle_binds(text)
	assert binds.len == 1
	assert binds[0].action == 'terminal'
	// Unrecognised shapes yield nothing, never guesses.
	assert parse_miracle_binds('foo: bar\n').len == 0
}

fn test_keyboard_keymap_unavailable_honest() {
	r := keyboard_keymap_result()
	assert !r.ok
	assert r.data['available'] == 'false'
	assert r.data['reason'] == 'libxkbcommon-not-linked'
}
