module hornero_core

import os
import x.json2

fn with_personality_xdg(tmp string, body fn ()) {
	os.rmdir_all(tmp) or {}
	os.mkdir_all(os.join_path(tmp, 'config', 'hornero')) or { panic(err) }
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(tmp, 'data'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	os.setenv('HORNERO_HYPRCTL_BIN', '/nonexistent-hyprctl-personality-test', true)
	os.setenv('HORNERO_PKILL_BIN', '/nonexistent-pkill-personality-test', true)
	os.setenv('HORNERO_PERSONALITIES_FILE', os.join_path(tmp, 'no-personalities.json'), true)
	body()
	for name in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME',
		'HORNERO_HYPRCTL_BIN', 'HORNERO_PKILL_BIN', 'HORNERO_PERSONALITIES_FILE'] {
		os.unsetenv(name)
	}
	os.rmdir_all(tmp) or {}
}

fn test_personality_default_when_missing() {
	tmp := os.join_path(os.temp_dir(), 'hx-personality-default')
	with_personality_xdg(tmp, fn () {
		rep := appearance_personality_report(AppearancePersonalityOptions{
			action: 'get'
		})
		assert rep.ok
		assert rep.data['id'] == 'cozy'
		expected_src := if _ := read_personality_from_file(system_shell_config_file(resolve_paths())) {
			'system'
		} else {
			'default'
		}
		assert rep.data['source'] == expected_src
	})
}

fn test_personality_set_requires_yes_and_validates_enum() {
	tmp := os.join_path(os.temp_dir(), 'hx-personality-guard')
	with_personality_xdg(tmp, fn () {
		bad := appearance_personality_report(AppearancePersonalityOptions{
			action: 'set'
			id:     'bogus'
			yes:    true
		})
		assert !bad.ok
		assert bad.message.contains('unknown personality')

		no_yes := appearance_personality_report(AppearancePersonalityOptions{
			action: 'set'
			id:     'signal'
		})
		assert !no_yes.ok
		assert no_yes.message.contains('--yes')

		dry := appearance_personality_report(AppearancePersonalityOptions{
			action:  'set'
			id:      'arcade'
			dry_run: true
		})
		assert dry.ok
		assert dry.data['dry_run'] == 'true'
		assert !os.exists(shell_config_file(resolve_paths()))
		assert !os.exists(appearance_hyprland_lua_path())
		assert !os.exists(gtk4_personality_css_path())
	})
}

fn test_personality_set_preserves_shell_json_and_all_enums() {
	tmp := os.join_path(os.temp_dir(), 'hx-personality-set')
	with_personality_xdg(tmp, fn () {
		conf := shell_config_file(resolve_paths())
		os.write_file(conf, '{"bar":{"height":40},"appearance":{"theme":"hornero-signal-night","cozyChips":true}}') or {
			assert false
		}
		for p in ['cozy', 'signal', 'kawaii', 'quiet', 'neo', 'arcade'] {
			rep := appearance_personality_report(AppearancePersonalityOptions{
				action: 'set'
				id:     p
				yes:    true
			})
			assert rep.ok, '${p}: ${rep.message}'
			got := appearance_personality_report(AppearancePersonalityOptions{
				action: 'get'
			})
			assert got.ok
			assert got.data['id'] == p
			assert got.data['source'] == 'shell'
		}
		raw := os.read_file(conf) or { '' }
		doc := json2.decode[map[string]json2.Any](raw) or {
			assert false
			return
		}
		assert jget(jmap(doc, 'appearance'), 'theme') == 'hornero-signal-night'
		assert jget(jmap(doc, 'appearance'), 'personality') == 'arcade'
		assert jmap(doc, 'bar')['height'] or { json2.Any(0) }.int() == 40
	})
}

fn test_personality_refuses_corrupt_shell_json() {
	tmp := os.join_path(os.temp_dir(), 'hx-personality-corrupt')
	with_personality_xdg(tmp, fn () {
		conf := shell_config_file(resolve_paths())
		os.write_file(conf, '{broken') or { assert false }
		rep := appearance_personality_report(AppearancePersonalityOptions{
			action: 'set'
			id:     'neo'
			yes:    true
		})
		assert !rep.ok
		assert rep.message.contains('not valid JSON')
		assert (os.read_file(conf) or { '' }) == '{broken'
	})
}

fn test_personality_registry_canonical_defaults_and_json_override() {
	kawaii := builtin_personality_profile('kawaii')
	assert kawaii.hyprland.rounding == 18 && kawaii.hyprland.rounding_power == 2.4
	assert kawaii.hyprland.border_size == 2 && kawaii.hyprland.gaps_in == 10 && kawaii.hyprland.gaps_out == 22
	assert kawaii.hyprland.blur.enabled && kawaii.hyprland.blur.size == 8 && kawaii.hyprland.blur.passes == 3
	assert kawaii.hyprland.shadow.enabled && kawaii.hyprland.shadow.range == 18 && kawaii.hyprland.shadow.offset == '0 6'
	assert kawaii.hyprland.animation_profile == 'kawaii'
	assert kawaii.gtk.button_radius == 999 && kawaii.gtk.accent_border_mix == 28
	assert kawaii.hyprlock.rounding == 16 && kawaii.hyprlock.border_size == 2
	assert kawaii.kitty.window_padding_width == 18
	assert kawaii.shell.atmosphere.tone == 'cozy' && kawaii.shell.curve_style == 'lively'
	assert kawaii.shell.cozy_chips && kawaii.shell.workspace_face == 'morph'

	arcade := builtin_personality_profile('arcade')
	assert arcade.hyprland.rounding == 0 && !arcade.hyprland.blur.enabled && !arcade.hyprland.shadow.enabled
	assert arcade.gtk.border_width == 2 && arcade.gtk.accent_border_mix == 35
	assert arcade.hyprlock.rounding == 0 && arcade.kitty.window_padding_width == 10
	assert arcade.shell.atmosphere.scanlines == 0.06 && arcade.shell.workspace_face == 'pixel'

	tmp := os.join_path(os.temp_dir(), 'hx-personality-override')
	with_personality_xdg(tmp, fn [tmp] () {
		reg := os.join_path(tmp, 'personalities.json')
		os.write_file(reg, '{"cozy":{"hyprland":{"rounding":19},"kitty":{"window_padding_width":21}}}') or {
			panic(err)
		}
		os.setenv('HORNERO_PERSONALITIES_FILE', reg, true)
		loaded := personality_profile('cozy')
		assert loaded.hyprland.rounding == 19
		assert loaded.hyprland.gaps_in == 8 // untouched fields keep canonical defaults
		assert loaded.kitty.window_padding_width == 21
	})
}

fn test_personality_full_stack_propagation_and_shell_only() {
	tmp := os.join_path(os.temp_dir(), 'hx-personality-fullstack')
	with_personality_xdg(tmp, fn [tmp] () {
		// Seed user GTK css, Miracle-WM, Labwc, Sway, and Niri configs to verify propagation.
		gtk3_css := os.join_path(tmp, 'config', 'gtk-3.0', 'gtk.css')
		gtk4_css := os.join_path(tmp, 'config', 'gtk-4.0', 'gtk.css')
		os.mkdir_all(os.dir(gtk3_css)) or { panic(err) }
		os.mkdir_all(os.dir(gtk4_css)) or { panic(err) }
		os.write_file(gtk3_css, '/* user gtk3 rule */\nwindow { color: red; }\n') or { panic(err) }
		os.write_file(gtk4_css, '/* user gtk4 rule */\n') or { panic(err) }

		miracle := os.join_path(tmp, 'config', 'miracle-wm', 'config.yaml')
		os.mkdir_all(os.dir(miracle)) or { panic(err) }
		os.write_file(miracle, 'border:\n  size: 1\n  radius: 5\ninner_gaps:\n  x: 6\n  y: 6\nouter_gaps:\n  x: 18\n  y: 18\n') or {
			panic(err)
		}
		labwc := os.join_path(tmp, 'config', 'labwc', 'rc.xml')
		os.mkdir_all(os.dir(labwc)) or { panic(err) }
		os.write_file(labwc, '<openbox_config>\n  <core>\n    <gap left="18" right="18" top="18" bottom="18" />\n  </core>\n  <theme>\n    <cornerRadius>5</cornerRadius>\n    <border><width>1</width></border>\n  </theme>\n</openbox_config>\n') or {
			panic(err)
		}
		os.mkdir_all(os.join_path(tmp, 'config', 'sway')) or { panic(err) }
		os.mkdir_all(os.join_path(tmp, 'config', 'niri')) or { panic(err) }

		rep := appearance_personality_report(AppearancePersonalityOptions{
			action: 'set'
			id:     'kawaii'
			yes:    true
		})
		assert rep.ok, rep.message

		// 1. shell.json updated with atmosphere, anim.curveStyle, cozyChips.
		shell_raw := os.read_file(shell_config_file(resolve_paths())) or { '' }
		shell_doc := json2.decode[map[string]json2.Any](shell_raw) or { panic(err) }
		app := jmap(shell_doc, 'appearance')
		assert jget(app, 'personality') == 'kawaii'
		assert jget(jmap(app, 'atmosphere'), 'tone') == 'cozy'
		assert jget(jmap(app, 'anim'), 'curveStyle') == 'lively'
		assert (app['cozyChips'] or { json2.Any(false) }).bool() == true

		// 2. Hyprland state + appearance-hyprland.lua.
		ws := windows_restore_value()
		assert ws.rounding == 18 && ws.gaps_in == 10 && ws.gaps_out == 22 && ws.blur_enabled
		assert animation_current_profile() == 'kawaii'
		lua := os.read_file(appearance_hyprland_lua_path()) or { '' }
		assert lua.contains('rounding = 18,')
		assert lua.contains('rounding_power = 2.40,')
		assert lua.contains('animations-kawaii.lua')

		// 3. GTK3 & GTK4 personality CSS + idempotent imports preserving user rules.
		g4_pers := os.read_file(gtk4_personality_css_path()) or { '' }
		assert g4_pers.contains(personality_css_marker)
		assert g4_pers.contains('--window-radius: 18px;')
		assert g4_pers.contains('border-radius: 999px;')
		assert g4_pers.contains('color-mix(in srgb, @accent_bg_color 28%, @borders)')
		g3_pers := os.read_file(gtk3_personality_css_path()) or { '' }
		assert g3_pers.contains(personality_css_marker)
		assert g3_pers.contains('mix(@theme_selected_bg_color, @borders, 0.72)')

		g3_main := os.read_file(gtk3_css) or { '' }
		assert g3_main.contains('user gtk3 rule')
		assert g3_main.contains('@import url("hornero-personality.css");')
		// Re-running import must not duplicate it.
		ensure_gtk_personality_import(gtk3_css) or { panic(err) }
		assert (os.read_file(gtk3_css) or { '' }).count('hornero-personality.css') == 1

		// 4. Hyprlock variables + Kitty padding.
		lock_conf := os.read_file(signal_output_paths().hyprlock_conf) or { '' }
		assert lock_conf.contains('\$hs_rounding = 16')
		assert lock_conf.contains('\$hs_border_size = 2')
		kitty_conf := os.read_file(kitty_hornero_colors_path()) or { '' }
		assert kitty_conf.contains('window_padding_width 18')

		// 5. Secondary compositors.
		assert (os.read_file(miracle) or { '' }).contains('radius: 18')
		assert (os.read_file(labwc) or { '' }).contains('<cornerRadius>18</cornerRadius>')
		assert (os.read_file(os.join_path(tmp, 'config', 'sway', 'hornero-personality.conf')) or {
			''
		}).contains('gaps inner 10')
		assert (os.read_file(os.join_path(tmp, 'config', 'niri', 'hornero-appearance.kdl')) or { '' }).contains('geometry-corner-radius 18')

		// 6. --shell-only changes only appearance.personality, leaving Hyprland/GTK untouched.
		so := appearance_personality_report(AppearancePersonalityOptions{
			action:     'set'
			id:         'arcade'
			shell_only: true
			yes:        true
		})
		assert so.ok, so.message
		assert resolve_shell_personality().id == 'arcade'
		assert windows_restore_value().rounding == 18 // unchanged!
		assert (os.read_file(gtk4_personality_css_path()) or { '' }).contains('--window-radius: 18px;')
	})
}
