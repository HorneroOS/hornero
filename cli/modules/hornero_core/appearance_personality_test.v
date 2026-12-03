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
	body()
	for name in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME'] {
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
		assert rep.data['source'] == 'default'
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
