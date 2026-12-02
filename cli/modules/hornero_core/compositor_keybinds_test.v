module hornero_core

import os

fn kb_tmpdir() string {
	dir := os.join_path('/home', os.getenv('USER'), 'tmp-hornero-kb-test-${os.getpid()}')
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

fn test_keybinds_niri_add_remove_backup() {
	dir := kb_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	os.write_file(path, 'binds {\n    Mod+Q { close-window; }\n}\n') or { panic(err) }
	no := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'niri', file: path, combo: 'Mod+T', command: 'spawn "kitty"' })
	assert !no.ok
	dry := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'niri', file: path, combo: 'Mod+T', command: 'spawn "kitty"', dry_run: true })
	assert dry.ok
	assert parse_niri_binds(os.read_file(path) or { panic(err) }).len == 1
	add := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'niri', file: path, combo: 'Mod+T', command: 'spawn "kitty"', yes: true })
	assert add.ok
	assert os.exists(add.data['backup'])
	text := os.read_file(path) or { panic(err) }
	assert parse_niri_binds(text).len == 2
	assert text.contains('binds {')
	rm := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'niri', file: path, index: 0, yes: true })
	assert rm.ok
	assert parse_niri_binds(os.read_file(path) or { panic(err) }).len == 1
}

fn test_keybinds_sway_mango_add_remove() {
	dir := kb_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	sp := os.join_path(dir, 'config')
	os.write_file(sp, 'bindsym $mod+Return exec kitty\n') or { panic(err) }
	add := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'sway', file: sp, combo: '$mod+q', command: 'kill', yes: true })
	assert add.ok
	assert parse_sway_binds(os.read_file(sp) or { panic(err) }).len == 2
	rm := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'sway', file: sp, index: 0, yes: true })
	assert rm.ok
	assert parse_sway_binds(os.read_file(sp) or { panic(err) }).len == 1

	mp := os.join_path(dir, 'config.conf')
	os.write_file(mp, 'bind=SUPER,Return,spawn,kitty\n') or { panic(err) }
	madd := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'mango', file: mp, combo: 'SUPER+q', command: 'killclient', yes: true })
	assert madd.ok
	assert os.read_file(mp) or { panic(err) }.contains('bind=SUPER,q,killclient')
	assert parse_mango_binds(os.read_file(mp) or { panic(err) }).len == 2
	mrm := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'mango', file: mp, index: 0, yes: true })
	assert mrm.ok
	assert parse_mango_binds(os.read_file(mp) or { panic(err) }).len == 1
}

fn test_keybinds_labwc_xml_and_miracle_honest() {
	dir := kb_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'rc.xml')
	doc := '<openbox_config><theme><name>Signal</name></theme><keyboard><keybind key="W-q"><action name="Close"/></keybind></keyboard></openbox_config>'
	os.write_file(path, doc) or { panic(err) }
	list := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'list', compositor: 'labwc', file: path })
	assert list.ok
	assert list.data['count'] == '1'
	add := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'labwc', file: path, combo: 'W-Return', command: 'kitty', yes: true })
	assert add.ok
	after := os.read_file(path) or { panic(err) }
	assert after.contains('<theme><name>Signal</name></theme>')
	assert parse_labwc_binds(after).len == 2
	rm := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'labwc', file: path, index: 0, yes: true })
	assert rm.ok
	assert parse_labwc_binds(os.read_file(path) or { panic(err) }).len == 1

	mir := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'miracle', file: path, combo: 'X', command: 'y', yes: true })
	assert !mir.ok
	assert mir.message.contains('read-only')
	out_range := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'labwc', file: path, index: 9, yes: true })
	assert !out_range.ok
}

fn test_keybinds_niri_multiline_add_and_remove_clean() {
	dir := kb_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	initial := 'binds {\n    Mod+Space {\n        spawn "horneroctl" "launcher";\n    }\n    Mod+D { spawn "horneroctl" "dashboard"; }\n}\n'
	os.write_file(path, initial) or { panic(err) }

	add := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'niri', file: path, combo: 'Mod+T', command: 'spawn "kitty"', yes: true })
	assert add.ok
	after_add := os.read_file(path) or { panic(err) }
	assert parse_niri_binds(after_add).len == 3
	// Ensure new bind was placed inside binds { ... }, not after Mod+Space's closing brace
	assert after_add.index('Mod+D') or { -1 } < after_add.index('Mod+T') or { -1 }

	rm := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'remove', compositor: 'niri', file: path, index: 0, yes: true })
	assert rm.ok
	after_rm := os.read_file(path) or { panic(err) }
	assert !after_rm.contains('Mod+Space')
	assert !after_rm.contains('launcher')
	// No orphaned closing brace left behind: remaining binds parse cleanly
	remaining := parse_niri_binds(after_rm)
	assert remaining.len == 2
	assert remaining[0].combo == 'Mod+D'
	assert remaining[1].combo == 'Mod+T'
}

fn test_keybinds_rejects_malformed_inputs_and_not_found() {
	dir := kb_tmpdir()
	defer { os.rmdir_all(dir) or {} }
	path := os.join_path(dir, 'config.kdl')
	os.write_file(path, 'binds {\n    Mod+Q { close-window; }\n}\n') or { panic(err) }

	// Reject newline, CR, NUL, unbalanced/raw braces, unterminated quotes
	bad_inputs := [
		['Mod+T\nMod+Evil { spawn "x"; }', 'spawn "kitty"'],
		['Mod+T', 'spawn "kitty"\nMod+Evil { spawn "x"; }'],
		['Mod+T\r', 'spawn "kitty"'],
		['Mod+T', 'spawn "kitty"\x00'],
		['Mod+T { evil; }', 'spawn "kitty"'],
		['Mod+T', 'close-window; } Mod+Evil { spawn "x"'],
		['Mod+T', 'spawn "unterminated'],
		['Mod+T', 'spawn r#"kitty#'],
	]
	for pair in bad_inputs {
		res := compositor_keybinds_result(CompositorKeybindsOptions{ action: 'add', compositor: 'niri', file: path, combo: pair[0], command: pair[1], yes: true })
		assert !res.ok
		if _ := render_bind_for(.niri, pair[0], pair[1]) {
			assert false, 'expected render_bind_for to reject ${pair[0]} / ${pair[1]}'
		}
	}
	// Quoted braces inside a valid command remain allowed
	ok_quoted := render_bind_for(.niri, 'Mod+B', 'spawn "sh" "-c" "echo {ok}"') or {
		assert false, err.msg()
		''
	}
	assert ok_quoted.contains('echo {ok}')

	// Removing a semicolon-terminated inline bind strips its trailing semicolon cleanly
	inline_rm := remove_bind_from_text(.niri, 'binds { Mod+A { close-window; }; Mod+B { quit; }; }',
		[], 0) or {
		assert false, err.msg()
		''
	}
	assert !inline_rm.contains('binds { ;')
	assert parse_niri_binds(inline_rm).len == 1
	assert parse_niri_binds(inline_rm)[0].combo == 'Mod+B'

	// remove_bind_from_text returns error when target is missing
	if _ := remove_bind_from_text(.niri, 'binds {\n}\n', [], 0) {
		assert false
	}
}
