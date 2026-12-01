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
