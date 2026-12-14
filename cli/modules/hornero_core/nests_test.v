module hornero_core

import os
import x.json2

fn nest_test_deps() AppearanceBackends {
	return AppearanceBackends{
		gtk_apply:   fn (t string, i string, p string, d bool) CommandResult {
			return ok_result('gtk', 'stub', {})
		}
		pack_extras: fn (id string, g string, n string) {}
		reload:      fn () {}
	}
}

fn with_nest_xdg(tmp string, body fn (string)) {
	os.rmdir_all(tmp) or {}
	os.mkdir_all(os.join_path(tmp, 'config', 'hornero', 'nests')) or { panic(err) }
	os.mkdir_all(os.join_path(tmp, 'data', 'hornero', 'snapshots')) or { panic(err) }
	os.mkdir_all(os.join_path(tmp, 'state', 'hornero')) or { panic(err) }
	os.mkdir_all(os.join_path(tmp, 'cache', 'hornero')) or { panic(err) }
	os.mkdir_all(os.join_path(tmp, 'presets')) or { panic(err) }
	os.write_file(os.join_path(tmp, 'presets', 'hornero-left.json'), '{"_name":"Hornero Left","bar":{"persistent":true,"showOnHover":true,"sizes":{"innerWidth":40},"bars":[{"edge":"left","style":"attached","reserve":true,"margin":14,"thickness":40,"groups":{"start":[{"id":"workspaces","enabled":true}],"center":[{"id":"clock","enabled":true}],"end":[]}}]},"border":{"frameEnabled":true},"appearance":{"rounding":{"scale":1.0},"padding":{"scale":1.0},"spacing":{"scale":1.0}}}') or {
		panic(err)
	}
	os.write_file(os.join_path(tmp, 'presets', 'cockpit.json'), '{"_name":"Cockpit","bar":{"persistent":true,"showOnHover":true,"sizes":{"innerWidth":30},"bars":[{"edge":"top","style":"inset","reserve":true,"margin":6,"thickness":36,"groups":{"start":[{"id":"logo","enabled":true}],"center":[{"id":"clock","enabled":true}],"end":[]}}]},"border":{"frameEnabled":true},"appearance":{"rounding":{"scale":1.0},"padding":{"scale":1.0},"spacing":{"scale":1.0}}}') or {
		panic(err)
	}
	themes_dir := os.join_path(os.dir(@FILE), '..', '..', 'testdata', 'signal-themes')
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(tmp, 'data'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	os.setenv('HORNERO_SNAPSHOTS_DIR', os.join_path(tmp, 'data', 'hornero', 'snapshots'), true)
	os.setenv('HORNERO_PRESETS_DIR', os.join_path(tmp, 'presets'), true)
	os.setenv('HORNERO_THEMES_DIR', themes_dir, true)
	os.setenv('HORNERO_BYPASS_QUICKSHELL', '1', true)
	os.setenv('HORNERO_SHELL_RUNNING', '0', true)
	os.setenv('HORNERO_NESTS_DIR', os.join_path(tmp, 'config', 'hornero', 'nests'), true)
	os.setenv('HORNERO_HYPRCTL_BIN', '/nonexistent-hyprctl-nest-test', true)
	os.setenv('HORNERO_PKILL_BIN', '/nonexistent-pkill-nest-test', true)
	os.setenv('HORNERO_PERSONALITIES_FILE', os.join_path(tmp, 'no-personalities.json'), true)
	body(tmp)
	for name in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME',
		'HORNERO_SNAPSHOTS_DIR', 'HORNERO_PRESETS_DIR', 'HORNERO_THEMES_DIR',
		'HORNERO_BYPASS_QUICKSHELL', 'HORNERO_SHELL_RUNNING', 'HORNERO_NESTS_DIR', 'HORNERO_HYPRCTL_BIN',
		'HORNERO_PKILL_BIN', 'HORNERO_PERSONALITIES_FILE'] {
		os.unsetenv(name)
	}
	os.rmdir_all(tmp) or {}
}

fn sample_nest_json() string {
	return '{
  "schemaVersion": 1,
  "id": "cozy-desktop",
  "name": "Cozy Desktop",
  "author": "HorneroOS",
  "license": "MIT",
  "description": "Warm ceramic balance.",
  "personality": "cozy",
  "theme": "hornero-signal-night",
  "chromatic": { "enabled": false, "variant": "balanced" },
  "layoutPreset": "hornero-left",
  "experienceMode": "everyday",
  "workspaceFace": "morph",
  "wallpaper": "hornero-signal-night/hornero-signal-night-01.png",
  "recommendedExtensions": ["hornero-calendar", "hornero-weather"]
}\n'
}

fn test_nest_validation_rejects_disallowed_fields_and_unsafe_values() {
	assert parse_nest_json(sample_nest_json(), 'ok.json') or {
		assert false, err.msg()
		return
	}.id == 'cozy-desktop'

	for face in ['cozy', 'pixel'] {
		ok_face := '{"schemaVersion":1,"id":"f-${face}","name":"Face","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","workspaceFace":"${face}"}'
		parsed := parse_nest_json(ok_face, '${face}.json') or {
			assert false, err.msg()
			return
		}
		assert parsed.workspace_face == face
	}

	bad_cases := [
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","exec":"rm -rf /"}',
		'{"schemaVersion":2,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday"}',
		'{"schemaVersion":1,"id":"../escape","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"bogus","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"turbo"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","workspaceFace":"cube"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","wallpaper":"../../etc/passwd.png"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","wallpaper":"https://evil.test/a.png"}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","chromatic":{"enabled":false,"shellCmd":"id"}}',
		'{"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","recommendedExtensions":["bad;cmd"]}',
	]
	for raw in bad_cases {
		if _ := parse_nest_json(raw, 'bad.json') {
			assert false, 'expected validation failure for ${raw}'
		}
	}
}

fn test_nest_list_show_and_lookup_precedence() {
	tmp := os.join_path(os.temp_dir(), 'hx-nest-list')
	with_nest_xdg(tmp, fn (root string) {
		user_dir := os.join_path(root, 'config', 'hornero', 'nests')
		sys_dir := os.join_path(root, 'sys-nests')
		os.mkdir_all(sys_dir) or { panic(err) }
		os.setenv('HORNERO_NESTS_DIR', '${user_dir}:${sys_dir}', true)
		os.write_file(os.join_path(user_dir, 'nest.schema.json'), '{"title":"schema"}') or {
			panic(err)
		}
		os.write_file(os.join_path(user_dir, 'cozy-desktop.json'), sample_nest_json()) or {
			panic(err)
		}
		os.write_file(os.join_path(sys_dir, 'cozy-desktop.json'), sample_nest_json().replace('"Cozy Desktop"',
			'"System Shadowed"')) or { panic(err) }
		os.write_file(os.join_path(sys_dir, 'signal-night.json'), sample_nest_json().replace('"cozy-desktop"',
			'"signal-night"').replace('"Cozy Desktop"', '"Signal Night"').replace('"cozy"',
			'"signal"')) or { panic(err) }

		listed := nest_list_report()
		assert listed.ok
		assert listed.data['count'] == '2'
		assert listed.data['ids'] == 'cozy-desktop,signal-night'

		shown := nest_show_report('cozy-desktop')
		assert shown.ok
		assert shown.data['name'] == 'Cozy Desktop'
		assert shown.data['personality'] == 'cozy'
		assert shown.data['workspace_face'] == 'morph'
	})
}

fn test_nest_apply_snapshot_and_atomic_updates() {
	tmp := os.join_path(os.temp_dir(), 'hx-nest-apply')
	with_nest_xdg(tmp, fn (root string) {
		nests_dir := os.join_path(root, 'config', 'hornero', 'nests')
		nest_file := os.join_path(nests_dir, 'kawaii-desktop.json')
		os.write_file(nest_file, '{
  "schemaVersion": 1,
  "id": "kawaii-desktop",
  "name": "Kawaii Desktop",
  "author": "HorneroOS",
  "license": "MIT",
  "description": "Playful warm desktop.",
  "personality": "kawaii",
  "theme": "hornero-signal-day",
  "chromatic": { "enabled": false, "variant": "vibrant" },
  "layoutPreset": "hornero-left",
  "experienceMode": "studio",
  "workspaceFace": "trace",
  "recommendedExtensions": ["hornero-calendar"]
}\n') or { panic(err) }

		conf := shell_config_file(resolve_paths())
		os.write_file(conf, '{"customKeep":42,"appearance":{"theme":"hornero-signal-night","personality":"cozy"}}') or {
			panic(err)
		}

		// Refuses without --yes.
		no_yes := nest_apply_report_with(NestApplyOptions{
			target: 'kawaii-desktop'
		}, nest_test_deps())
		assert !no_yes.ok
		assert no_yes.message.contains('--yes')

		// Dry-run writes nothing and creates no snapshot.
		dry := nest_apply_report_with(NestApplyOptions{
			target:  'kawaii-desktop'
			dry_run: true
		}, nest_test_deps())
		assert dry.ok, dry.message
		assert dry.data['dry_run'] == 'true'
		assert resolve_shell_personality().id == 'cozy'

		// Real apply creates snapshot backup and applies all fields.
		applied := nest_apply_report_with(NestApplyOptions{
			target: 'kawaii-desktop'
			yes:    true
		}, nest_test_deps())
		assert applied.ok, applied.message
		assert applied.data['snapshot'].starts_with('config_')
		assert resolve_shell_personality().id == 'kawaii'
		assert read_shell_workspace_face() == 'trace'
		assert read_nest_experience_mode() == 'studio'
		assert current_preset_name() == 'hornero-left'
		assert resolve_signal_selection().id == 'hornero-signal-day'

		// Unrelated settings in shell.json are preserved.
		raw := os.read_file(conf) or { '' }
		doc := json2.decode[map[string]json2.Any](raw) or {
			assert false
			return
		}
		assert (doc['customKeep'] or { json2.Any(0) }).int() == 42

		// Full-stack personality propagation happened while preserving explicit workspaceFace & chromatic.variant.
		app := jmap(doc, 'appearance')
		assert jget(jmap(app, 'atmosphere'), 'tone') == 'cozy'
		assert jget(jmap(app, 'anim'), 'curveStyle') == 'lively'
		assert (app['cozyChips'] or { json2.Any(false) }).bool() == true
		assert jget(jmap(app, 'chromatic'), 'variant') == 'vibrant'
		assert (os.read_file(appearance_hyprland_lua_path()) or { '' }).contains('rounding = 18,')
		assert (os.read_file(gtk4_personality_css_path()) or { '' }).contains('--window-radius: 18px;')
		assert (os.read_file(signal_output_paths().hyprlock_conf) or { '' }).contains('\$hs_rounding = 16')
		assert (os.read_file(kitty_hornero_colors_path()) or { '' }).contains('window_padding_width 18')

		// Export captures the applied state into a valid, re-parseable Nest.
		exp_out := os.join_path(root, 'exported-kawaii.json')
		exp_dry := nest_export_report(NestExportOptions{
			file:    exp_out
			dry_run: true
		})
		assert exp_dry.ok
		assert !os.exists(exp_out)

		exp := nest_export_report(NestExportOptions{
			file: exp_out
			yes:  true
		})
		assert exp.ok, exp.message
		reparsed := parse_nest_json(os.read_file(exp_out) or { '' }, exp_out) or {
			assert false, err.msg()
			return
		}
		assert reparsed.personality == 'kawaii'
		assert reparsed.theme == 'hornero-signal-day'
		assert reparsed.layout_preset == 'hornero-left'
		assert reparsed.experience_mode == 'studio'
		assert reparsed.workspace_face == 'trace'
	})
}

fn test_nest_accepts_dollar_schema_and_starter_catalog() {
	with_schema := sample_nest_json().replace('"schemaVersion": 1,', '"\$schema": "./nest.schema.json",\n  "schemaVersion": 1,')
	parsed := parse_nest_json(with_schema, 'with-schema.json') or {
		assert false, err.msg()
		return
	}
	assert parsed.id == 'cozy-desktop'

	bad_schema_type := '{"\$schema":123,"schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday"}'
	if _ := parse_nest_json(bad_schema_type, 'bad-schema-type.json') {
		assert false, 'expected non-string \$schema to fail'
	}

	bad_chrom_script := '{"\$schema":"./nest.schema.json","schemaVersion":1,"id":"x","name":"X","personality":"cozy","theme":"hornero-signal-night","layoutPreset":"hornero-left","experienceMode":"everyday","chromatic":{"enabled":false,"script":"id"}}'
	if _ := parse_nest_json(bad_chrom_script, 'bad-chromatic-script.json') {
		assert false, 'expected unknown chromatic.script to fail'
	}

	mut starter_dir := os.join_path('..', '..', 'config', 'profiles', 'nests')
	if !os.is_dir(starter_dir) {
		starter_dir = os.join_path(os.dir(@FILE), '..', '..', '..', '..', 'config', 'profiles',
			'nests')
	}
	if os.is_dir(starter_dir) {
		real_starter := os.real_path(starter_dir)
		entries := os.ls(real_starter) or {
			assert false, err.msg()
			return
		}
		mut parsed_ids := []string{}
		for fname in entries {
			if !fname.ends_with('.json') || fname == 'nest.schema.json' {
				continue
			}
			full := os.join_path(real_starter, fname)
			raw := os.read_file(full) or {
				assert false, err.msg()
				return
			}
			spec := parse_nest_json(raw, full) or {
				assert false, '${fname}: ${err.msg()}'
				return
			}
			parsed_ids << spec.id
		}
		parsed_ids.sort()
		expected_ids := ['cozy-desktop', 'gaming', 'kawaii-desktop', 'professional-light',
			'signal-night', 'studio']
		assert parsed_ids == expected_ids

		tmp := os.join_path(os.temp_dir(), 'hx-nest-starter-catalog')
		with_nest_xdg(tmp, fn [real_starter, expected_ids] (root string) {
			os.setenv('HORNERO_NESTS_DIR', real_starter, true)
			listed := nest_list_report()
			assert listed.ok, listed.message
			assert listed.data['count'] == '6'
			assert listed.data['ids'] == expected_ids.join(',')
			assert list_nests().len == 6
		})
	}
}
