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
