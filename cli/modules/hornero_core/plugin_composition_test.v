module hornero_core

import crypto.ed25519
import crypto.sha256
import encoding.base64
import os
import time
import x.json2

fn plugin_comp_test_root(suffix string) string {
	root := os.join_path(os.temp_dir(), 'hornero-plugin-comp-${os.getpid()}-${time.now().unix_milli()}-${suffix}')
	os.mkdir_all(root) or { panic(err) }
	return root
}

fn plugin_comp_test_env(root string) map[string]string {
	keys := ['XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_DIRS',
		'HORNERO_SYSTEM_PLUGINS_DIR', 'HORNERO_PLUGINS_CATALOG_PUBKEY', 'HORNERO_PLUGINS_CATALOG_URL',
		'HORNERO_PLUGINS_OFFLINE', 'HORNERO_PLUGINS_COMPOSITION_FILE', 'HORNERO_SYSTEM_PROFILE_FILE',
		'HORNERO_PLUGIN_VALIDATOR', 'HORNERO_ASSISTANT_POLICY_FILE']
	mut saved := map[string]string{}
	saved['PATH'] = os.getenv('PATH')
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('XDG_STATE_HOME', '${root}/state', true)
	os.setenv('XDG_CACHE_HOME', '${root}/cache', true)
	os.setenv('XDG_DATA_DIRS', '${root}/sys/share', true)
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', '${root}/nonexistent-system-profile.json', true)
	os.setenv('HORNERO_PLUGINS_CATALOG_PUBKEY', '${root}/nonexistent-plugins-catalog.pub', true)
	return saved
}

fn plugin_comp_test_restore(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn plugin_comp_write_plugin(dir string, id string, name string, version string, commands []string) string {
	os.mkdir_all(dir) or { panic(err) }
	mut cmds := []string{}
	for c in commands {
		cmds << '"${c}"'
	}
	manifest := '{"schemaVersion":3,"id":"${id}","name":"${name}","version":"${version}","description":"Test plugin","author":"HorneroOS","license":"MIT","entrypoint":"Main.qml","files":["Main.qml"],"capabilities":{"processCommands":[${cmds.join(',')}],"networkHosts":[],"settings":{}}}'
	os.write_file(os.join_path(dir, 'manifest.json'), manifest) or { panic(err) }
	os.write_file(os.join_path(dir, 'Main.qml'), 'import QtQuick\nItem {}\n') or { panic(err) }
	return community_plugin_payload_hash(dir)
}

fn plugin_comp_write_legacy_minisig(pub_path string, sig_path string, payload string) {
	pub_key, priv_key := ed25519.generate_key() or { panic(err) }
	key_id := [u8(1), 2, 3, 4, 5, 6, 7, 8]
	mut pub_raw := [u8(`E`), `d`]
	pub_raw << key_id
	pub_raw << pub_key
	os.mkdir_all(os.dir(pub_path)) or { panic(err) }
	os.write_file(pub_path, 'untrusted comment: hornero test key\n${base64.encode(pub_raw)}\n') or {
		panic(err)
	}
	sig_bytes := ed25519.sign(priv_key, payload.bytes()) or { panic(err) }
	mut sig_raw := [u8(`E`), `d`]
	sig_raw << key_id
	sig_raw << sig_bytes
	os.write_file(sig_path, 'untrusted comment: sig\n${base64.encode(sig_raw)}\ntrusted comment: test\n${base64.encode(sig_bytes)}\n') or {
		panic(err)
	}
}

fn plugin_comp_sign_catalog_for_test(root string, cat_path string, payload string) {
	pub_path := '${root}/etc/hornero/plugins-catalog.pub'
	sig_path := '${cat_path}.minisig'
	plugin_comp_write_legacy_minisig(pub_path, sig_path, payload)
	os.setenv('HORNERO_PLUGINS_CATALOG_PUBKEY', pub_path, true)
	if find_on_path('minisign').len > 0 {
		bin_dir := '${root}/test-bin'
		os.mkdir_all(bin_dir) or { panic(err) }
		for tool in ['timeout', 'git', 'env', 'sh'] {
			found := find_on_path(tool)
			if found.len > 0 && !os.exists('${bin_dir}/${tool}') {
				os.symlink(found, '${bin_dir}/${tool}') or {}
			}
		}
		os.setenv('PATH', bin_dir, true)
	}
}

fn test_system_bundle_discovery_and_user_precedence() {
	root := plugin_comp_test_root('sys-discovery')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	sys_plugins := '${root}/sys/share/hornero/plugins'
	validator := '${root}/validator.sh'
	os.write_file(validator, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(validator, 0o755) or { panic(err) }
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	h_clip := plugin_comp_write_plugin('${sys_plugins}/store/hornero-clipboard', 'hornero-clipboard',
		'Hornero Clipboard', '1.0.0', ['wl-paste'])
	h_vol := plugin_comp_write_plugin('${sys_plugins}/store/hornero-volume', 'hornero-volume',
		'Hornero Volume', '1.0.0', ['wpctl'])
	catalog_json := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"hornero-clipboard","name":"Hornero Clipboard","version":"1.0.0","trust":"official","placement":"dashboard","category":"utilities","path":"plugins/hornero-clipboard","sha256":"${h_clip}","capabilities":{"processCommands":["wl-paste"],"networkHosts":[],"settings":{}}},{"id":"hornero-volume","name":"Hornero Volume","version":"1.0.0","trust":"official","placement":"bar","category":"media","path":"plugins/hornero-volume","sha256":"${h_vol}","capabilities":{"processCommands":["wpctl"],"networkHosts":[],"settings":{}}}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, catalog_json) or { panic(err) }

	// Unsigned catalog.json must NOT elevate system bundles to official trust.
	unsigned_listed := community_plugin_list_report()
	assert unsigned_listed.ok
	u_rows := json2.decode[[]json2.Any](unsigned_listed.data['plugins']) or { panic(err) }
	assert u_rows[0].as_map()['trust']!.str() == 'unverified'
	assert u_rows[0].as_map()['provenance']!.str() == 'bundled-unsigned'

	// Signed catalog.json verifies and yields official bundled provenance.
	plugin_comp_sign_catalog_for_test(root, cat_path, catalog_json)

	// Preinstalled system bundles start inert (installed=true, enabled=false, authorized=false, user_decision=unset).
	listed := community_plugin_list_report()
	assert listed.ok, listed.message
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	assert rows.len == 2
	r0 := rows[0].as_map()
	assert r0['id']!.str() == 'hornero-clipboard'
	assert r0['scope']!.str() == 'system'
	assert r0['installed']! as bool
	assert !(r0['enabled']! as bool)
	assert !(r0['authorized']! as bool)
	assert r0['user_decision']!.str() == 'unset'
	assert r0['provenance']!.str() == 'bundled-official'

	// Explicit user install in XDG_DATA_HOME takes precedence over system store.
	user_pkg := '${root}/user-src/hornero-volume'
	plugin_comp_write_plugin(user_pkg, 'hornero-volume', 'User Volume Override', '2.0.0',
		['wpctl'])
	inst := community_plugin_install_local_report(CommunityPluginOptions{
		value: user_pkg
		yes:   true
	})
	assert inst.ok, inst.message
	listed2 := community_plugin_list_report()
	rows2 := json2.decode[[]json2.Any](listed2.data['plugins']) or { panic(err) }
	mut found_user := false
	for row in rows2 {
		m := row.as_map()
		if m['id']!.str() == 'hornero-volume' {
			assert m['scope']!.str() == 'user'
			assert m['version']!.str() == '2.0.0'
			found_user = true
		}
	}
	assert found_user
}

fn test_offline_bundled_catalog_and_minisig_verification() {
	root := plugin_comp_test_root('offline-catalog')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	sys_plugins := '${root}/sys/share/hornero/plugins'
	h := plugin_comp_write_plugin('${sys_plugins}/store/hornero-weather', 'hornero-weather',
		'Hornero Weather', '1.0.0', [])
	shot_bytes := 'fake-png-bytes'
	shot_hash := sha256.hexhash(shot_bytes)
	os.mkdir_all('${sys_plugins}/screenshots') or { panic(err) }
	os.write_file('${sys_plugins}/screenshots/${shot_hash}.png', shot_bytes) or { panic(err) }

	catalog_json := '{"schemaVersion":1,"generatedFrom":"${'b'.repeat(40)}","plugins":[{"id":"hornero-weather","name":"Hornero Weather","version":"1.0.0","trust":"official","placement":"dashboard","category":"utilities","path":"plugins/hornero-weather","sha256":"${h}","screenshots":[{"path":"docs/screenshots/weather.png","sha256":"${shot_hash}","alt":"Weather"}]}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, catalog_json) or { panic(err) }
	pub_path := '${root}/etc/hornero/plugins-catalog.pub'
	sig_path := '${cat_path}.minisig'
	// Test native legacy Ed verification even without external minisign binary.
	saved_path := os.getenv('PATH')
	os.setenv('PATH', '/nonexistent', true)
	defer {
		os.setenv('PATH', saved_path, true)
	}
	plugin_comp_write_legacy_minisig(pub_path, sig_path, catalog_json)
	os.setenv('HORNERO_PLUGINS_CATALOG_PUBKEY', pub_path, true)

	res := community_plugin_catalog_report_with_options(CommunityPluginOptions{ offline: true })
	assert res.ok, res.message
	assert res.data['offline'] == 'true'
	assert res.data['revision'] == 'b'.repeat(40)
	rows := json2.decode[[]json2.Any](res.data['plugins']) or { panic(err) }
	assert rows.len == 1
	assert rows[0].as_map()['screenshot_files']!.as_array().len == 1

	// Tampered catalog.json fails closed when signature fails verification!
	os.write_file(cat_path, catalog_json.replace('Hornero Weather', 'Tampered Weather')) or {
		panic(err)
	}
	bad := community_plugin_catalog_report_with_options(CommunityPluginOptions{ offline: true })
	assert !bad.ok
	assert bad.data['error'] == 'catalogue-invalid'
}

fn test_system_receipt_v2_preserves_disabled_removed_and_detects_escalation() {
	root := plugin_comp_test_root('v2-lifecycle')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	sys_plugins := '${root}/sys/share/hornero/plugins'
	validator := '${root}/validator.sh'
	os.write_file(validator, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(validator, 0o755) or { panic(err) }
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	ha := plugin_comp_write_plugin('${sys_plugins}/store/plugin-a', 'plugin-a', 'Plugin A',
		'1.0.0', ['date'])
	hb := plugin_comp_write_plugin('${sys_plugins}/store/plugin-b', 'plugin-b', 'Plugin B',
		'1.0.0', ['date'])
	hc := plugin_comp_write_plugin('${sys_plugins}/store/plugin-c', 'plugin-c', 'Plugin C',
		'1.0.0', ['date'])
	cat1 := '{"schemaVersion":1,"generatedFrom":"${'c'.repeat(40)}","plugins":[{"id":"plugin-a","name":"Plugin A","version":"1.0.0","trust":"official","path":"plugins/plugin-a","sha256":"${ha}","capabilities":{"processCommands":["date"],"networkHosts":[]}},{"id":"plugin-b","name":"Plugin B","version":"1.0.0","trust":"official","path":"plugins/plugin-b","sha256":"${hb}","capabilities":{"processCommands":["date"],"networkHosts":[]}},{"id":"plugin-c","name":"Plugin C","version":"1.0.0","trust":"official","path":"plugins/plugin-c","sha256":"${hc}","capabilities":{"processCommands":["date"],"networkHosts":[]}}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, cat1) or { panic(err) }
	plugin_comp_sign_catalog_for_test(root, cat_path, cat1)

	assert community_plugin_enable_report(CommunityPluginOptions{ value: 'plugin-a', yes: true }).ok
	assert community_plugin_disable_report(CommunityPluginOptions{ value: 'plugin-b', yes: true }).ok
	assert community_plugin_remove_report(CommunityPluginOptions{ value: 'plugin-c', yes: true }).ok
	assert os.is_dir('${sys_plugins}/store/plugin-c')

	// Simulate system package upgrade:
	// - plugin-a bumps to 1.1.0 and adds a new command 'curl' -> must require reauth!
	// - plugin-b bumps to 1.1.0 -> must stay disabled!
	// - plugin-c bumps to 1.1.0 -> must stay removed!
	ha2 := plugin_comp_write_plugin('${sys_plugins}/store/plugin-a', 'plugin-a', 'Plugin A',
		'1.1.0', ['date', 'curl'])
	hb2 := plugin_comp_write_plugin('${sys_plugins}/store/plugin-b', 'plugin-b', 'Plugin B',
		'1.1.0', ['date'])
	hc2 := plugin_comp_write_plugin('${sys_plugins}/store/plugin-c', 'plugin-c', 'Plugin C',
		'1.1.0', ['date'])
	cat2 := '{"schemaVersion":1,"generatedFrom":"${'d'.repeat(40)}","plugins":[{"id":"plugin-a","name":"Plugin A","version":"1.1.0","trust":"official","path":"plugins/plugin-a","sha256":"${ha2}","capabilities":{"processCommands":["date","curl"],"networkHosts":[]}},{"id":"plugin-b","name":"Plugin B","version":"1.1.0","trust":"official","path":"plugins/plugin-b","sha256":"${hb2}","capabilities":{"processCommands":["date"],"networkHosts":[]}},{"id":"plugin-c","name":"Plugin C","version":"1.1.0","trust":"official","path":"plugins/plugin-c","sha256":"${hc2}","capabilities":{"processCommands":["date"],"networkHosts":[]}}]}'
	os.write_file(cat_path, cat2) or { panic(err) }
	plugin_comp_sign_catalog_for_test(root, cat_path, cat2)

	listed := community_plugin_list_report()
	assert listed.ok
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	for row in rows {
		m := row.as_map()
		match m['id']!.str() {
			'plugin-a' {
				assert m['reauth_required']! as bool
				assert !(m['enabled']! as bool)
				assert !(m['authorized']! as bool)
			}
			'plugin-b' {
				assert m['user_decision']!.str() == 'disabled'
				assert !(m['enabled']! as bool)
			}
			'plugin-c' {
				assert m['user_decision']!.str() == 'removed'
				assert !(m['enabled']! as bool)
			}
			else {
				assert false
			}
		}
	}
}

fn test_v1_receipt_backward_compatibility() {
	root := plugin_comp_test_root('v1-compat')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	payload := '${root}/data/hornero/plugins/example-v1'
	h := plugin_comp_write_plugin(payload, 'example-v1', 'Example V1', '1.0.0', [])
	receipts := '${root}/state/hornero/plugins/receipts'
	os.mkdir_all(receipts) or { panic(err) }
	os.write_file('${receipts}/example-v1.json', '{"schema_version":1,"id":"example-v1","name":"Example V1","version":"1.0.0","source":"${plugin_catalog_source}","revision":"${'e'.repeat(40)}","installed_at":"1","enabled":true,"catalog_sha256":"${h}"}') or {
		panic(err)
	}
	listed := community_plugin_list_report()
	assert listed.ok
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	assert rows.len == 1
	m := rows[0].as_map()
	assert m['scope']!.str() == 'user'
	assert m['user_decision']!.str() == 'enabled'
	assert m['enabled']! as bool
	assert m['authorized']! as bool
}

fn test_plugin_composition_reads_yaml_and_system_profile() {
	root := plugin_comp_test_root('comp-yaml')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	repo_yaml := os.real_path(os.join_path(os.dir(@FILE), '..', '..', '..', 'editions',
		'extensions-composition.yaml'))
	os.setenv('HORNERO_PLUGINS_COMPOSITION_FILE', repo_yaml, true)

	// Explicit gaming edition check.
	gaming := community_plugin_composition_report('gaming')
	assert gaming.ok, gaming.message
	assert gaming.data['edition'] == 'gaming'
	assert gaming.data['graphical'] == 'true'
	g_plugins := json2.decode[[]json2.Any](gaming.data['plugins']) or { panic(err) }
	assert g_plugins.len == 34 // 25 base-graphical + 2 gaming + 5 developer + 2 optional

	// Headless server edition has zero GUI extensions.
	server := community_plugin_composition_report('server')
	assert server.ok, server.message
	assert server.data['graphical'] == 'false'
	assert server.data['plugins'] == '[]'

	// Auto-detect edition from system-profile.json.
	sp_path := '${root}/system-profile.json'
	os.write_file(sp_path, '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"${'f'.repeat(40)}","profilePackage":"hornero-profile-studio","edition":{"edition":"studio","title":"HorneroOS Studio","role":"creative-workstation","maturity":"supported","compositor":"hyprland","compositorMaturity":"supported","packageSets":["base","desktop","studio"]}}') or {
		panic(err)
	}
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', sp_path, true)
	studio := community_plugin_composition_report('')
	assert studio.ok, studio.message
	assert studio.data['edition'] == 'studio'
	assert studio.data['edition_source'] == 'system-profile'
}

fn test_prehashed_ed_catalog_signature_error_and_offline_https_fail_closed() {
	root := plugin_comp_test_root('ed-prehash-offline')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	sys_plugins := '${root}/sys/share/hornero/plugins'
	h := plugin_comp_write_plugin('${sys_plugins}/store/hornero-clock', 'hornero-clock',
		'Hornero Clock', '1.0.0', [])
	cat_json := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"hornero-clock","name":"Hornero Clock","version":"1.0.0","trust":"official","path":"plugins/hornero-clock","sha256":"${h}"}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, cat_json) or { panic(err) }

	// Prehashed ED signature without minisign binary returns explicit error.
	pub_path := '${root}/etc/hornero/plugins-catalog.pub'
	os.mkdir_all(os.dir(pub_path)) or { panic(err) }
	mut pub_raw := [u8(`E`), `d`]
	pub_raw << [u8(1), 2, 3, 4, 5, 6, 7, 8]
	pub_raw << []u8{len: 32, init: u8(1)}
	os.write_file(pub_path, 'untrusted comment: pub\n${base64.encode(pub_raw)}\n') or { panic(err) }
	mut sig_raw := [u8(`E`), `D`]
	sig_raw << [u8(1), 2, 3, 4, 5, 6, 7, 8]
	sig_raw << []u8{len: 64, init: u8(2)}
	os.write_file('${cat_path}.minisig', 'untrusted comment: sig\n${base64.encode(sig_raw)}\ntrusted comment: t\n${base64.encode([]u8{len: 64})}\n') or {
		panic(err)
	}
	os.setenv('HORNERO_PLUGINS_CATALOG_PUBKEY', pub_path, true)
	os.setenv('PATH', '${root}/empty-bin', true)

	ed_res := community_plugin_catalog_report_with_options(CommunityPluginOptions{ offline: true })
	assert !ed_res.ok
	assert ed_res.data['error'] == 'catalogue-invalid'
	assert ed_res.message.contains('prehashed (ED)')

	// Offline mode with HTTPS URL override fails closed without cloning.
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', 'https://example.invalid/plugins.git', true)
	off_res := community_plugin_catalog_report_with_options(CommunityPluginOptions{ offline: true })
	assert !off_res.ok
	assert off_res.data['error'] == 'catalogue-unavailable'
}

fn test_unowned_user_override_removal_refusal_and_broker_escalation_guard() {
	root := plugin_comp_test_root('broker-remove-guard')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	os.setenv('HORNERO_ASSISTANT_POLICY_FILE', '${root}/no-policy.json', true)
	sys_plugins := '${root}/sys/share/hornero/plugins'
	validator := '${root}/validator.sh'
	os.write_file(validator, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(validator, 0o755) or { panic(err) }
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	// Unsigned system plugin + unowned user override dir: remove must refuse.
	plugin_comp_write_plugin('${sys_plugins}/store/plugin-x', 'plugin-x', 'Plugin X', '1.0.0',
		['date'])
	unowned := '${root}/data/hornero/plugins/plugin-x'
	os.mkdir_all(unowned) or { panic(err) }
	os.write_file('${unowned}/keep.txt', 'mine\n') or { panic(err) }

	rm_res := community_plugin_remove_report(CommunityPluginOptions{ value: 'plugin-x', yes: true })
	assert !rm_res.ok
	assert rm_res.data['error'] == 'not-installed'
	assert os.is_file('${unowned}/keep.txt')

	// Remove unowned user dir and verify local trust + broker subject + escalation guard.
	os.rmdir_all(unowned) or {}
	// Unsigned system bundle cannot be enabled until trusted.
	assert !community_plugin_enable_report(CommunityPluginOptions{ value: 'plugin-x', yes: true }).ok
	tr := community_plugin_trust_report(CommunityPluginOptions{ value: 'plugin-x', yes: true })
	assert tr.ok, tr.message
	en := community_plugin_enable_report(CommunityPluginOptions{ value: 'plugin-x', yes: true })
	assert en.ok, en.message
	subj := plugin_broker_subject('plugin-x') or { panic(err) }
	assert subj.record.id == 'plugin-x'

	// System upgrade adding capability must block broker until re-enabled.
	plugin_comp_write_plugin('${sys_plugins}/store/plugin-x', 'plugin-x', 'Plugin X', '1.1.0',
		['date', 'curl'])
	if _ := plugin_broker_subject('plugin-x') {
		assert false, 'broker must reject upgraded system plugin with new capabilities'
	}
}

fn test_catalog_update_capability_escalation_and_rollback_decision() {
	root := plugin_comp_test_root('cat-upd-esc')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := '${root}/validator.sh'
	os.write_file(validator, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(validator, 0o755) or { panic(err) }
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	cat_dir := '${root}/catalog'
	h1 := plugin_comp_write_plugin('${cat_dir}/plugins/plug-u', 'plug-u', 'Plug U', '1.0.0',
		['date'])
	os.write_file('${cat_dir}/catalog.json', '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"plug-u","name":"Plug U","version":"1.0.0","trust":"official","path":"plugins/plug-u","sha256":"${h1}","capabilities":{"processCommands":["date"],"networkHosts":[]}}]}') or {
		panic(err)
	}
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', cat_dir, true)

	inst := community_plugin_catalog_install_report('plug-u', CommunityPluginOptions{ yes: true })
	assert inst.ok, inst.message
	en := community_plugin_enable_report(CommunityPluginOptions{ value: 'plug-u', yes: true })
	assert en.ok, en.message

	// Update catalog to 1.1.0 adding 'curl' -> must auto-disable & flag reauth_required.
	h2 := plugin_comp_write_plugin('${cat_dir}/plugins/plug-u', 'plug-u', 'Plug U', '1.1.0',
		['date', 'curl'])
	os.write_file('${cat_dir}/catalog.json', '{"schemaVersion":1,"generatedFrom":"${'b'.repeat(40)}","plugins":[{"id":"plug-u","name":"Plug U","version":"1.1.0","trust":"official","path":"plugins/plug-u","sha256":"${h2}","capabilities":{"processCommands":["date","curl"],"networkHosts":[]}}]}') or {
		panic(err)
	}
	upd := community_plugin_catalog_update_report('plug-u', CommunityPluginOptions{ yes: true })
	assert upd.ok, upd.message
	assert upd.data['reauth_required'] == 'true'

	listed := community_plugin_list_report()
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	m := rows[0].as_map()
	assert m['reauth_required']! as bool
	assert !(m['enabled']! as bool)
	assert !(m['authorized']! as bool)

	// Rollback clears reauth_required and sets consistent v2 user_decision.
	rb := community_plugin_catalog_rollback_report('plug-u', CommunityPluginOptions{ yes: true })
	assert rb.ok, rb.message
	listed2 := community_plugin_list_report()
	rows2 := json2.decode[[]json2.Any](listed2.data['plugins']) or { panic(err) }
	m2 := rows2[0].as_map()
	assert !(m2['reauth_required']! as bool)
	assert m2['user_decision']!.str() == 'disabled'
}

fn test_headless_editions_reject_gui_plugin_install_and_enable() {
	root := plugin_comp_test_root('headless-guard')
	saved := plugin_comp_test_env(root)
	defer {
		plugin_comp_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	repo_yaml := os.real_path(os.join_path(os.dir(@FILE), '..', '..', '..', 'editions',
		'extensions-composition.yaml'))
	os.setenv('HORNERO_PLUGINS_COMPOSITION_FILE', repo_yaml, true)

	for edition in ['server', 'agents'] {
		sp_path := '${root}/profile-${edition}.json'
		os.write_file(sp_path, '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"${'a'.repeat(40)}","profilePackage":"hornero-profile-${edition}","edition":{"edition":"${edition}","title":"HorneroOS ${edition}","role":"server","maturity":"planned","packageSets":["base","${edition}"]}}') or {
			panic(err)
		}
		os.setenv('HORNERO_SYSTEM_PROFILE_FILE', sp_path, true)

		inst := community_plugin_install_report(CommunityPluginOptions{
			value:   'https://github.com/example/plugin.git'
			dry_run: true
		})
		assert !inst.ok
		assert inst.data['error'] == 'headless-edition-forbidden'
		assert inst.message.contains('forbiddenCapabilities')

		local_inst := community_plugin_install_local_report(CommunityPluginOptions{
			value:   root
			dry_run: true
		})
		assert !local_inst.ok
		assert local_inst.data['error'] == 'headless-edition-forbidden'
		assert local_inst.message.contains('forbiddenCapabilities')

		cat_inst := community_plugin_catalog_install_report('hornero-pomodoro', CommunityPluginOptions{
			dry_run: true
		})
		assert !cat_inst.ok
		assert cat_inst.data['error'] == 'headless-edition-forbidden'
		assert cat_inst.message.contains('forbiddenCapabilities')

		en := community_plugin_enable_report(CommunityPluginOptions{
			value: 'hornero-pomodoro'
			yes:   true
		})
		assert !en.ok
		assert en.data['error'] == 'headless-edition-forbidden'
		assert en.message.contains('forbiddenCapabilities')
	}
}
