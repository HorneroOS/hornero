module hornero_core

import os
import x.json2

const lp_factory = '{"appearance":{"rounding":{"scale":1},"reducedMotion":false,"anim":{"curveStyle":"smooth"}},"launcher":{"favouriteApps":[],"sizes":{"itemWidth":640}},"general":{"apps":{"terminal":["kitty"]}}}'

fn lp_obj(s string) map[string]json2.Any {
	return (json2.decode[json2.Any](s) or { panic(err) }).as_map()
}

fn test_look_pack_export_lists_only_changes() {
	cur := lp_obj('{"appearance":{"rounding":{"scale":1.6},"reducedMotion":false,"anim":{"curveStyle":"smooth"}},"launcher":{"favouriteApps":["x"],"sizes":{"itemWidth":700}},"general":{"apps":{"terminal":["foot"]}}}')
	text := look_pack_export_text(cur, lp_obj(lp_factory), 'Cozy')
	pack := lp_obj(text)
	assert pack['schema'].str() == look_pack_schema
	assert pack['name'].str() == 'Cozy'
	values := pack['values'].as_map()
	assert values.len == 2
	assert values['appearance.rounding.scale'].f64() == 1.6
	assert values['launcher.sizes.itemWidth'].f64() == 700
}

fn test_look_pack_export_of_factory_is_empty() {
	text := look_pack_export_text(lp_obj(lp_factory), lp_obj(lp_factory), 'x')
	assert lp_obj(text)['values'].as_map().len == 0
}

fn test_look_pack_validate_rejects_and_clamps() {
	pack := lp_obj('{"schema":"hornero/look-pack@1","values":{"appearance.rounding.scale":9999,"appearance.reducedMotion":"yes","launcher.favouriteApps":["x"],"general.apps.terminal":["foot"],"nope.x":1}}')
	v := look_pack_validate(pack, lp_obj(lp_factory)) or { panic(err) }
	assert v.accepted.len == 1
	assert v.accepted['appearance.rounding.scale'].f64() == 10
	assert v.rejected.len == 4
}

fn test_look_pack_validate_rejects_foreign_documents() {
	look_pack_validate(lp_obj('{"schema":"other"}'), lp_obj(lp_factory)) or {
		assert err.msg().contains('not a Hornero look pack')
		return
	}
	assert false, 'expected error'
}

fn test_look_pack_import_round_trip_and_gates() {
	root := os.join_path(os.temp_dir(), 'hx-lookpack-test')
	os.rmdir_all(root) or {}
	os.mkdir_all(root + '/config/hornero') or { assert false }
	os.write_file(root + '/factory.json', lp_factory) or { assert false }
	os.write_file(root + '/config/hornero/shell.json', '{"general":{"apps":{"terminal":["foot"]}}}') or {
		assert false
	}
	os.write_file(root + '/pack.json', '{"schema":"hornero/look-pack@1","values":{"appearance.rounding.scale":1.6}}') or {
		assert false
	}
	old := os.getenv('XDG_CONFIG_HOME')
	os.setenv('XDG_CONFIG_HOME', root + '/config', true)
	defer {
		os.setenv('XDG_CONFIG_HOME', old, true)
		os.rmdir_all(root) or {}
	}
	refused := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory.json'
	})
	assert !refused.ok
	dry := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory.json'
		dry_run: true
	})
	assert dry.ok
	assert !(os.read_file(root + '/config/hornero/shell.json') or { '' }).contains('rounding')
	done := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory.json'
		yes:     true
	})
	assert done.ok
	after := lp_obj(os.read_file(root + '/config/hornero/shell.json') or { '' })
	assert after['appearance'].as_map()['rounding'].as_map()['scale'].f64() == 1.6
	assert after['general'].as_map()['apps'].as_map()['terminal'].as_array()[0].str() == 'foot'
	exported := config_look_export_report(LookPackExportOptions{
		factory: root + '/factory.json'
	})
	assert exported.ok && exported.message.contains('appearance.rounding.scale')
}

fn test_look_pack_excludes_launcher_wallpaper_grid_keys() {
	fac := lp_obj('{"launcher":{"maxWallpapers":24,"sizes":{"itemWidth":640,"wallpaperWidth":280,"wallpaperHeight":200}}}')
	cur := lp_obj('{"launcher":{"maxWallpapers":48,"sizes":{"itemWidth":720,"wallpaperWidth":360,"wallpaperHeight":260}}}')
	exported := lp_obj(look_pack_export_text(cur, fac, 'Wallpapers'))
	values := exported['values'].as_map()
	assert values.len == 1
	assert values['launcher.sizes.itemWidth'].f64() == 720

	pack := lp_obj('{"schema":"hornero/look-pack@1","values":{"launcher.maxWallpapers":48,"launcher.sizes.wallpaperWidth":360,"launcher.sizes.wallpaperHeight":260,"launcher.sizes.itemWidth":720}}')
	v := look_pack_validate(pack, fac) or { panic(err) }
	assert v.accepted.len == 1
	assert v.accepted['launcher.sizes.itemWidth'].f64() == 720
	assert v.rejected.len == 3
	for msg in v.rejected {
		assert msg.contains('unknown setting')
	}
}

fn test_look_pack_validate_with_ranges_clamps_to_canonical_bounds() {
	fac := lp_obj('{"appearance":{"glow":{"intensity":1},"font":{"weight":{"shift":0}},"rounding":{"scale":1}},"launcher":{"sizes":{"itemWidth":640}}}')
	pack := lp_obj('{"schema":"hornero/look-pack@1","values":{"appearance.glow.intensity":10.0,"appearance.font.weight.shift":-500,"appearance.rounding.scale":50,"launcher.sizes.itemWidth":100}}')
	// Standalone fallback clamps glow.intensity heuristically (0..10), not 1.5.
	fallback := look_pack_validate(pack, fac) or { panic(err) }
	assert fallback.accepted['appearance.glow.intensity'].f64() == 10.0
	assert fallback.accepted['launcher.sizes.itemWidth'].f64() == 100.0

	// Canonical slider ranges clamp glow.intensity to 1.5, weight.shift to -200, itemWidth to 400.
	ranges := {
		'appearance.glow.intensity':    LookPackRange{
			min: 0.0
			max: 1.5
		}
		'appearance.font.weight.shift': LookPackRange{
			min: -200.0
			max: 200.0
		}
		'launcher.sizes.itemWidth':     LookPackRange{
			min: 400.0
			max: 1000.0
		}
	}
	strict := look_pack_validate_with_ranges(pack, fac, ranges) or { panic(err) }
	assert strict.accepted.len == 4
	assert strict.accepted['appearance.glow.intensity'].f64() == 1.5
	assert strict.accepted['appearance.font.weight.shift'].f64() == -200.0
	assert strict.accepted['launcher.sizes.itemWidth'].f64() == 400.0
	// Unlisted keys still use factory heuristic fallback.
	assert strict.accepted['appearance.rounding.scale'].f64() == 10.0
}

fn test_look_pack_import_discovers_and_uses_ranges_json() {
	root := os.join_path(os.temp_dir(), 'hx-lookpack-ranges-test')
	os.rmdir_all(root) or {}
	os.mkdir_all(root + '/config/hornero') or { assert false }
	os.mkdir_all(root + '/xdg/quickshell/hornero/config') or { assert false }
	os.mkdir_all(root + '/factory_dir') or { assert false }
	os.mkdir_all(root + '/isolated_qc') or { assert false }
	fac_json := '{"appearance":{"glow":{"intensity":1}},"launcher":{"sizes":{"itemWidth":640}}}'
	ranges_json := '{"schema":"hornero/ranges@1","ranges":{"appearance.glow.intensity":{"min":0,"max":1.5,"step":0.05,"default":1},"launcher.sizes.itemWidth":{"min":400,"max":1000,"step":10,"default":640}}}'
	pack_json := '{"schema":"hornero/look-pack@1","values":{"appearance.glow.intensity":10.0,"launcher.sizes.itemWidth":99999}}'
	os.write_file(root + '/factory_dir/shell.default.json', fac_json) or { assert false }
	os.write_file(root + '/pack.json', pack_json) or { assert false }
	os.write_file(root + '/explicit_ranges.json', ranges_json) or { assert false }
	os.write_file(root + '/xdg/quickshell/hornero/config/ranges.json', ranges_json) or {
		assert false
	}

	old_xdg := os.getenv('XDG_CONFIG_HOME')
	old_dirs := os.getenv('XDG_CONFIG_DIRS')
	old_qc := os.getenv('HORNERO_QUICKSHELL_CONFIG_DIR')
	old_ranges := os.getenv('HORNERO_SHELL_RANGES_FILE')
	os.setenv('XDG_CONFIG_HOME', root + '/config', true)
	os.setenv('XDG_CONFIG_DIRS', root + '/nonexistent_xdg', true)
	os.setenv('HORNERO_QUICKSHELL_CONFIG_DIR', root + '/isolated_qc', true)
	os.setenv('HORNERO_SHELL_RANGES_FILE', '', true)
	defer {
		os.setenv('XDG_CONFIG_HOME', old_xdg, true)
		os.setenv('XDG_CONFIG_DIRS', old_dirs, true)
		os.setenv('HORNERO_QUICKSHELL_CONFIG_DIR', old_qc, true)
		os.setenv('HORNERO_SHELL_RANGES_FILE', old_ranges, true)
		os.rmdir_all(root) or {}
	}

	// 1. Without ranges.json anywhere, fallback clamps itemWidth to 6400 and leaves glow.intensity at 10.0.
	assert look_pack_discover_ranges_file(root + '/factory_dir/shell.default.json') == ''
	no_ranges := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory_dir/shell.default.json'
		yes:     true
	})
	assert no_ranges.ok
	after_fallback := lp_obj(os.read_file(root + '/config/hornero/shell.json') or { '' })
	assert after_fallback['appearance'].as_map()['glow'].as_map()['intensity'].f64() == 10.0
	assert after_fallback['launcher'].as_map()['sizes'].as_map()['itemWidth'].f64() == 6400.0

	// 2. Explicit opts.ranges clamps glow.intensity to 1.5 and itemWidth to 1000.
	explicit := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory_dir/shell.default.json'
		ranges:  root + '/explicit_ranges.json'
		yes:     true
	})
	assert explicit.ok
	assert explicit.data['ranges'] == root + '/explicit_ranges.json'
	after_explicit := lp_obj(os.read_file(root + '/config/hornero/shell.json') or { '' })
	assert after_explicit['appearance'].as_map()['glow'].as_map()['intensity'].f64() == 1.5
	assert after_explicit['launcher'].as_map()['sizes'].as_map()['itemWidth'].f64() == 1000.0

	// 3. Discovery via XDG_CONFIG_DIRS (<xdg>/quickshell/hornero/config/ranges.json).
	os.setenv('XDG_CONFIG_DIRS', root + '/xdg', true)
	assert look_pack_discover_ranges_file(root + '/factory_dir/shell.default.json') == root + '/xdg/quickshell/hornero/config/ranges.json'
	os.rm(root + '/config/hornero/shell.json') or {}
	via_xdg := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory_dir/shell.default.json'
		yes:     true
	})
	assert via_xdg.ok
	assert via_xdg.data['ranges'] == root + '/xdg/quickshell/hornero/config/ranges.json'
	after_xdg := lp_obj(os.read_file(root + '/config/hornero/shell.json') or { '' })
	assert after_xdg['appearance'].as_map()['glow'].as_map()['intensity'].f64() == 1.5

	// 4. Discovery via sibling ranges.json beside factory file wins over XDG_CONFIG_DIRS.
	os.write_file(root + '/factory_dir/ranges.json', ranges_json) or { assert false }
	assert look_pack_discover_ranges_file(root + '/factory_dir/shell.default.json') == root + '/factory_dir/ranges.json'

	// 5. Invalid ranges file fails cleanly.
	os.write_file(root + '/bad_ranges.json', '{"schema":"other","ranges":{}}') or { assert false }
	bad := config_look_import_report(LookPackImportOptions{
		file:    root + '/pack.json'
		factory: root + '/factory_dir/shell.default.json'
		ranges:  root + '/bad_ranges.json'
		dry_run: true
	})
	assert !bad.ok
	assert bad.message.contains('unexpected ranges schema')
}
