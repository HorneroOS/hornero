module hornero_core

import os

fn rules_tmpdir() string {
	dir := os.join_path('/home', os.getenv('USER'), 'tmp-hornero-rules-test-${os.getpid()}')
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

fn test_compositor_rules_list_niri_and_add_remove() {
	dir := rules_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	os.write_file(path, 'window-rule {\n    match app-id="a"\n    open-floating true\n}\n') or { panic(err) }
	list := compositor_rules_result(CompositorRulesOptions{ action: 'list', compositor: 'niri', file: path })
	assert list.ok
	assert list.data['count'] == '1'
	// add without --yes/dry-run refused
	no := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'niri', file: path, matcher: 'app-id="b"', effect: 'open-floating true' })
	assert !no.ok
	dry := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'niri', file: path, matcher: 'app-id="b"', effect: 'open-floating true', dry_run: true })
	assert dry.ok
	// dry-run must not mutate
	assert parse_niri_window_rules(os.read_file(path) or { panic(err) }).len == 1
	add := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'niri', file: path, matcher: 'app-id="b"', effect: 'open-floating true', yes: true })
	assert add.ok
	assert add.data['backup'].len > 0
	assert os.exists(add.data['backup'])
	assert parse_niri_window_rules(os.read_file(path) or { panic(err) }).len == 2
	rm := compositor_rules_result(CompositorRulesOptions{ action: 'remove', compositor: 'niri', file: path, index: 0, yes: true })
	assert rm.ok
	assert parse_niri_window_rules(os.read_file(path) or { panic(err) }).len == 1
}

fn test_compositor_rules_labwc_mutation_via_xml_writer() {
	dir := rules_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'rc.xml')
	doc := '<openbox_config><theme><name>Signal</name></theme><windowRules><windowRule identifier="kitty"/></windowRules></openbox_config>'
	os.write_file(path, doc) or { panic(err) }
	list := compositor_rules_result(CompositorRulesOptions{ action: 'list', compositor: 'labwc', file: path })
	assert list.ok
	no := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'labwc', file: path, matcher: 'firefox', effect: 'ToggleFloating' })
	assert !no.ok
	add := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'labwc', file: path, matcher: 'firefox', effect: 'ToggleFloating', yes: true })
	assert add.ok
	after := os.read_file(path) or { panic(err) }
	assert after.contains('<theme><name>Signal</name></theme>')
	assert parse_labwc_window_rules(after).len == 2
	rm := compositor_rules_result(CompositorRulesOptions{ action: 'remove', compositor: 'labwc', file: path, index: 1, yes: true })
	assert rm.ok
	assert parse_labwc_window_rules(os.read_file(path) or { panic(err) }).len == 1
	// miracle stays read-only honest
	mir := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'miracle', file: path, matcher: 'x', effect: 'y', yes: true })
	assert !mir.ok
	assert mir.message.contains('read-only')
}

fn test_compositor_rules_sway_recursive_include() {
	dir := rules_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	sub := os.join_path(dir, 'extra.conf')
	os.write_file(sub, 'for_window [app_id="sub"] floating enable\n') or { panic(err) }
	main_path := os.join_path(dir, 'config')
	os.write_file(main_path, 'include extra.conf\nfor_window [app_id="main"] floating enable\ninclude extra.conf\n') or { panic(err) }
	text := load_sway_config_recursive(main_path)
	// cycle-safe: extra included once via visited guard on second include? second include is same file, visited prevents dup
	rules := parse_sway_window_rules(text)
	assert rules.len == 2
}

fn test_compositor_rules_niri_exact_single_removal_and_formatting() {
	dir := rules_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	// Duplicate rules and non-default indentation/semicolon formatting
	content := 'window-rule {\n  match app-id="dup";\n  open-floating true;\n}\nwindow-rule {\n    match app-id="dup"\n    open-floating true\n}\n'
	os.write_file(path, content) or { panic(err) }

	rm := compositor_rules_result(CompositorRulesOptions{ action: 'remove', compositor: 'niri', file: path, index: 0, yes: true })
	assert rm.ok
	after := os.read_file(path) or { panic(err) }
	remaining := parse_niri_window_rules(after)
	// Only the first copy was removed; the second copy survives!
	assert remaining.len == 1
	assert remaining[0].matcher == 'app-id="dup"'
	assert after.contains('    match app-id="dup"')

	// Missing rule fails cleanly with an error instead of returning ok
	if _ := remove_rule_from_text(.niri, 'window-rule {\n    match app-id="other"\n}\n', [
		RuleEntry{ matcher: 'app-id="dup"', effect: 'open-floating true' },
	], 0) {
		assert false
	}
}

fn test_compositor_rules_reject_malformed_inputs() {
	dir := rules_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	os.write_file(path, '') or { panic(err) }

	bad := [
		['app-id="a"\nwindow-rule {', 'open-floating true'],
		['app-id="a"', 'open-floating true\r'],
		['app-id="a"', 'open-floating true\x00'],
		['app-id="a" } window-rule {', 'open-floating true'],
		['app-id="a"', 'open-floating true } evil {'],
		['app-id="unclosed', 'open-floating true'],
	]
	for pair in bad {
		res := compositor_rules_result(CompositorRulesOptions{ action: 'add', compositor: 'niri', file: path, matcher: pair[0], effect: pair[1], yes: true })
		assert !res.ok
		if _ := render_rule_for(.niri, pair[0], pair[1]) {
			assert false
		}
	}

	// Balanced KDL nested block effect and raw-string semicolons remain valid
	ok_nested := render_rule_for(.niri, 'app-id="firefox"', 'default-column-width { proportion 0.5; }') or {
		assert false, err.msg()
		''
	}
	assert ok_nested.contains('default-column-width { proportion 0.5; }')
	ok_raw := render_rule_for(.niri, 'title=r#"a";b"#', 'open-floating true') or {
		assert false, err.msg()
		''
	}
	assert ok_raw.contains('title=r#"a";b"#')

	// Sway matcher allows trailing spaces after closing bracket
	ok_sway := render_rule_for(.sway, '[app_id="kitty"]  ', 'floating enable') or {
		assert false, err.msg()
		''
	}
	assert ok_sway.contains('[app_id="kitty"]')

	// labwc rejects raw XML delimiters in render_rule_for & compositor_rules_result
	if _ := render_rule_for(.labwc, 'kitty"><evil', 'ToggleFloating') {
		assert false
	}
}
