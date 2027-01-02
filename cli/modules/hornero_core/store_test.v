module hornero_core

import os
import x.json2

fn store_test_setup(name string) string {
	root := os.join_path(os.temp_dir(), 'hornero_store_test_${name}_${os.getpid()}')
	os.rmdir_all(root) or {}
	os.mkdir_all(os.join_path(root, 'config', 'hornero', 'hornero-apps')) or { assert false }
	os.mkdir_all(os.join_path(root, 'data', 'applications')) or { assert false }
	os.mkdir_all(os.join_path(root, 'state', 'hornero', 'store')) or { assert false }
	os.setenv('XDG_CONFIG_HOME', os.join_path(root, 'config'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(root, 'data'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(root, 'state'), true)
	os.setenv('HORNERO_STORE_POLICY_FILE', os.join_path(root, 'config', 'hornero', 'hornero-apps',
		'policy.json'), true)
	os.setenv('HORNERO_STORE_AUDIT_FILE', os.join_path(root, 'state', 'hornero', 'store',
		'audit.jsonl'), true)
	os.setenv('HORNERO_STORE_APPIMAGES_DIR', os.join_path(root, 'data', 'hornero', 'appimages'),
		true)
	os.setenv('HORNERO_STORE_QUEUE_FILE', os.join_path(root, 'config', 'hornero',
		'store-onboarding-queue.json'), true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(root, 'nonexistent-db.lck'), true)
	os.setenv('HORNERO_STORE_PACMAN_INSTALLED', 'firefox,ollama', true)
	os.setenv('HORNERO_STORE_FLATPAK_INSTALLED', 'ai.jan.Jan', true)
	os.setenv('HORNERO_PKEXEC_BIN', '/nonexistent-pkexec', true)
	os.setenv('HORNERO_PACMAN_BIN', '/nonexistent-pacman', true)
	os.setenv('HORNERO_FLATPAK_BIN', '/nonexistent-flatpak', true)
	os.setenv('HORNERO_AUR_HELPER_BIN', '/nonexistent-yay', true)
	os.setenv('HORNERO_QS_BIN', '/nonexistent-qs', true)
	return root
}

fn store_test_teardown(root string) {
	for k in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'HORNERO_STORE_POLICY_FILE',
		'HORNERO_STORE_AUDIT_FILE', 'HORNERO_STORE_APPIMAGES_DIR', 'HORNERO_STORE_QUEUE_FILE',
		'HORNERO_PACMAN_LOCK', 'HORNERO_STORE_PACMAN_INSTALLED', 'HORNERO_STORE_FLATPAK_INSTALLED',
		'HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN', 'HORNERO_FLATPAK_BIN', 'HORNERO_AUR_HELPER_BIN',
		'HORNERO_QS_BIN', 'HORNERO_APP_CATALOG'] {
		os.unsetenv(k)
	}
	os.rmdir_all(root) or {}
}

fn test_catalog_loads_canonical_entries_and_claude_policy() {
	root := store_test_setup('cat')
	defer {
		store_test_teardown(root)
	}
	cat := load_app_catalog() or {
		assert false, 'load_app_catalog failed: ${err}'
		return
	}
	assert cat.apps.len >= 200
	assert cat.categories.len == 12
	assert cat.collections.len == 10
	assert cat.profiles.len == 9

	claude := find_catalog_app(cat, 'claude-desktop') or {
		assert false, 'claude-desktop missing'
		return
	}
	assert claude.recommended_source == 'webapp'
	assert claude.sources.any(it.backend == 'aur' && it.provenance == 'community_package')

	chatgpt := find_catalog_app(cat, 'chatgpt-desktop') or {
		assert false, 'chatgpt-desktop missing'
		return
	}
	assert chatgpt.recommended_source == 'vendor_repo'
}

fn test_store_search_show_categories_collections_profiles_and_installed() {
	root := store_test_setup('query')
	defer {
		store_test_teardown(root)
	}
	sres := store_search_result(StoreSearchOptions{
		query: 'firefox'
	})
	assert sres.ok
	assert sres.data['count'].int() >= 1
	assert sres.data['apps'].contains('"installed":true')
	assert sres.data['apps'].contains('"icon":')

	lres := store_list_result(StoreListOptions{
		limit: 5
	})
	assert lres.ok
	assert lres.data['apps'].contains('"icon":')

	show := store_show_result('claude-desktop')
	assert show.ok
	assert show.data['id'] == 'claude-desktop'
	assert show.data['policy_allowed'] == 'false' // proprietary requires opt-in

	cats := store_categories_result()
	assert cats.ok && cats.data['count'] == '12'

	cols := store_collections_result()
	assert cols.ok && cols.data['count'] == '10'

	profs := store_profiles_result()
	assert profs.ok && profs.data['count'] == '9'

	pshow := store_profile_show_result('ai-native-workstation')
	assert pshow.ok && pshow.data['total_count'].int() > 0

	inst := store_installed_result('')
	assert inst.ok && inst.data['count'].int() >= 3
}

fn test_store_policy_gates_and_install_dry_run() {
	root := store_test_setup('policy')
	defer {
		store_test_teardown(root)
	}
	// Proprietary app blocked without --accept-proprietary
	blocked := store_install_result(StoreInstallOptions{
		id:      'spotify'
		dry_run: true
	})
	assert !blocked.ok
	assert blocked.data['policy_blocked'] == 'true'

	// Proprietary app allowed with --accept-proprietary on dry-run (AUR also requires --allow-aur if AUR)
	// Spotify has flatpak (flathub_community) + aur; recommended is flatpak.
	ok_prop := store_install_result(StoreInstallOptions{
		id:                 'spotify'
		accept_proprietary: true
		dry_run:            true
	})
	assert ok_prop.ok
	assert ok_prop.data['dry_run'] == 'true'

	// AUR source blocked without --allow-aur
	aur_blocked := store_install_result(StoreInstallOptions{
		id:                 'claude-desktop'
		source:             'aur'
		accept_proprietary: true
		dry_run:            true
	})
	assert !aur_blocked.ok
	assert aur_blocked.data['policy_blocked'] == 'true'

	// AUR allowed with --allow-aur on dry-run
	os.setenv('HORNERO_AUR_HELPER_BIN', '/usr/bin/echo', true)
	aur_ok := store_install_result(StoreInstallOptions{
		id:                 'claude-desktop'
		source:             'aur'
		accept_proprietary: true
		allow_aur:          true
		dry_run:            true
	})
	assert aur_ok.ok

	// Mutating policy set requires --yes
	pol_no_yes := store_policy_set_result(StorePolicySetOptions{
		has_verified_only: true
		verified_only:     true
	})
	assert !pol_no_yes.ok

	pol_yes := store_policy_set_result(StorePolicySetOptions{
		has_verified_only: true
		verified_only:     true
		yes:               true
	})
	assert pol_yes.ok
	assert load_store_policy().verified_only == true

	// Verified-only blocks unverified flatpak (flathub_community)
	unver_blocked := store_install_result(StoreInstallOptions{
		id:                 'spotify'
		source:             'flatpak'
		accept_proprietary: true
		dry_run:            true
	})
	assert !unver_blocked.ok
}

fn test_store_webapp_profile_dir_and_appimage_lifecycle() {
	root := store_test_setup('appimg')
	defer {
		store_test_teardown(root)
	}
	profile_dir := os.join_path(root, 'browser-profile')
	wa := store_webapp_add_result(WebAppSpec{
		id:          'claude-web'
		name:        'Claude'
		url:         'https://claude.ai'
		profile_dir: profile_dir
	}, false, true)
	assert wa.ok
	assert wa.data['profile_dir'] == profile_dir
	desktop_txt := os.read_file(wa.data['file_path']) or { '' }
	assert desktop_txt.contains('--user-data-dir=${profile_dir}')

	wlist := store_webapp_list_result()
	assert wlist.ok && wlist.data['count'] == '1'

	wrm := store_webapp_remove_result('claude-web', false, true)
	assert wrm.ok

	// AppImage import + symlink rejection + remove
	src := os.join_path(root, 'demo.AppImage')
	os.write_file(src, 'fake-appimage-binary') or { assert false }
	link := os.join_path(root, 'link.AppImage')
	os.symlink(src, link) or {}
	if os.is_link(link) {
		bad_link := store_appimage_import_result(link, 'bad', 'Bad', '', '', false, true)
		assert !bad_link.ok
	}

	imp := store_appimage_import_result(src, 'demo-app', 'Demo App', '', '', false, true)
	assert imp.ok
	assert os.exists(imp.data['binary_path'])
	assert os.exists(imp.data['desktop_path'])
	assert imp.data['sha256'].len == 64

	alist := store_appimage_list_result()
	assert alist.ok && alist.data['count'] == '1'

	arm := store_appimage_remove_result('demo-app', false, true)
	assert arm.ok
	assert !os.exists(imp.data['binary_path'])

	// Auto-derived AppImage ID slugification & path traversal rejection
	assert slugify_appimage_id('SampleTool-1.0.AppImage') == 'sampletool-1-0'
	assert slugify_appimage_id('./downloads/My.Cool_App+2.3.AppImage') == 'my-cool-app-2-3'

	dotted := os.join_path(root, 'SampleTool-1.0.AppImage')
	os.write_file(dotted, 'fake-sample-tool') or { assert false }
	auto_imp := store_appimage_import_result(dotted, '', 'Sample Tool', '', '', true, false)
	assert auto_imp.ok
	assert auto_imp.data['id'] == 'sampletool-1-0'

	bad_trav := store_appimage_import_result('../evil.AppImage', '', 'Evil', '', '', true, false)
	assert !bad_trav.ok

	bad_id_trav := store_appimage_import_result(dotted, '../evil', 'Evil', '', '', true, false)
	assert !bad_id_trav.ok

	bad_id_chars := store_appimage_import_result(dotted, 'SampleTool-1.0', 'Bad', '', '', true, false)
	assert !bad_id_chars.ok
}

fn test_store_manifest_queue_sources_and_doctor() {
	root := store_test_setup('mq')
	defer {
		store_test_teardown(root)
	}
	manifest := os.join_path(root, 'apps.json')
	exp := store_manifest_export_result(manifest, false, true)
	assert exp.ok && exp.data['count'].int() >= 3

	imp := store_manifest_import_result(manifest)
	assert imp.ok

	apply_dry := store_manifest_apply_result(manifest, true, false, true, false)
	assert apply_dry.ok

	// Queue lifecycle
	qa := store_queue_add_result('firefox', 'arch_native', false, true)
	assert qa.ok && qa.data['count'] == '1'
	ql := store_queue_list_result()
	assert ql.ok && ql.data['count'] == '1'
	qr := store_queue_run_result(false, false, true, false)
	assert qr.ok
	qc := store_queue_clear_result(false, true)
	assert qc.ok && qc.data['count'] == '0'

	srcs := store_sources_result()
	assert srcs.ok
	parsed := json2.decode[[]json2.Any](srcs.data['sources']) or {
		assert false
		return
	}
	assert parsed.len == 7
	assert srcs.data['sources'].contains('"backend":"snap"')

	doc := store_doctor_result()
	assert doc.ok
	assert doc.data['failures'] == '0'
}

fn test_store_non_tty_pkexec_guard_and_update_preflight() {
	root := store_test_setup('nontty')
	defer {
		os.unsetenv('HORNERO_FORCE_NO_TTY')
		store_test_teardown(root)
	}
	// Mock pkexec returning exit 127 with /dev/tty error (hornero#512)
	pkexec_127 := os.join_path(root, 'pkexec-127.sh')
	pacman_ok := os.join_path(root, 'pacman-ok.sh')
	os.write_file(pkexec_127, '#!/bin/sh\necho "/dev/tty: No such device or address" >&2\nexit 127\n') or {
		assert false
	}
	os.write_file(pacman_ok, '#!/bin/sh\nexit 0\n') or { assert false }
	os.chmod(pkexec_127, 0o755) or { assert false }
	os.chmod(pacman_ok, 0o755) or { assert false }
	os.setenv('HORNERO_PKEXEC_BIN', pkexec_127, true)
	os.setenv('HORNERO_PACMAN_BIN', pacman_ok, true)

	inst := store_install_result(StoreInstallOptions{
		id:  'firefox'
		yes: true
	})
	assert !inst.ok
	assert inst.data['error_code'] == 'elevation.no_tty_or_polkit'
	assert inst.data['sudo_hint'] == 'sudo horneroctl store install firefox --yes'
	assert inst.message.contains('sudo horneroctl store install firefox --yes')

	rem := store_remove_result(StoreRemoveOptions{
		id:  'firefox'
		yes: true
	})
	assert !rem.ok
	assert rem.data['error_code'] == 'elevation.no_tty_or_polkit'
	assert rem.data['sudo_hint'] == 'sudo horneroctl store remove firefox --yes'

	upd := store_update_result(StoreUpdateOptions{
		all:     true
		backend: 'arch_native'
		yes:     true
	})
	assert !upd.ok
	assert upd.data['error_code'] == 'elevation.no_tty_or_polkit'
	assert upd.data['sudo_hint'] == 'sudo horneroctl store update --all --yes'

	// Preflight lock blocker in store_update_result
	lock_file := os.join_path(root, 'db.lck')
	os.write_file(lock_file, '') or { assert false }
	os.setenv('HORNERO_PACMAN_LOCK', lock_file, true)
	locked := store_update_result(StoreUpdateOptions{
		all: true
		yes: true
	})
	assert !locked.ok
	assert locked.message.contains('preflight refused:')
	assert locked.message.contains('locked')
}

fn test_store_gui_passes_target_and_omits_conflicting_config_flag() {
	root := store_test_setup('gui')
	saved_bypass := os.getenv('HORNERO_BYPASS_QUICKSHELL')
	defer {
		if saved_bypass.len > 0 {
			os.setenv('HORNERO_BYPASS_QUICKSHELL', saved_bypass, true)
		} else {
			os.unsetenv('HORNERO_BYPASS_QUICKSHELL')
		}
		store_test_teardown(root)
	}

	// Empty app_id must default to `discover` and never emit `-c` or `--config`
	// (Quickshell rejects `-c` when `QS_CONFIG_PATH` is set by `ensure_quickshell_ipc_config`).
	dry_default := store_gui_result('', true)
	assert dry_default.ok
	assert dry_default.data['command_line'].ends_with('ipc call apps open discover')
	assert !dry_default.data['command_line'].contains(' -c ')
	assert !dry_default.data['command_line'].contains('--config')

	dry_app := store_gui_result('  firefox  ', true)
	assert dry_app.ok
	assert dry_app.data['command_line'].ends_with('ipc call apps open firefox')
	assert !dry_app.data['command_line'].contains(' -c ')
	assert !dry_app.data['command_line'].contains('--config')

	// Live execution with mock `qs` verifies exact argv passed to Quickshell.
	qs_log := os.join_path(root, 'qs.log')
	mock_qs := os.join_path(root, 'qs')
	os.write_file(mock_qs, '#!/bin/sh\necho "\$*" >> "${qs_log}"\nexit 0\n') or { assert false }
	os.chmod(mock_qs, 0o755) or { assert false }
	os.setenv('HORNERO_QS_BIN', mock_qs, true)
	os.setenv('HORNERO_BYPASS_QUICKSHELL', '0', true)

	live_default := store_gui_result('', false)
	assert live_default.ok, live_default.message
	live_app := store_gui_result('firefox', false)
	assert live_app.ok, live_app.message

	log_lines := (os.read_file(qs_log) or { '' }).split_into_lines().filter(it.len > 0)
	assert log_lines == [
		'ipc call apps open discover',
		'ipc call apps open firefox',
	]
}

fn test_store_policy_read_path_resolution_chain() {
	root := os.join_path(os.temp_dir(), 'hornero_store_policy_chain_${os.getpid()}')
	os.rmdir_all(root) or {}
	defer {
		os.rmdir_all(root) or {}
	}
	cfg_dir := os.join_path(root, 'config')
	p_env := os.join_path(root, 'env-policy.json')
	p_user_apps_dir := os.join_path(cfg_dir, 'hornero', 'hornero-apps', 'policy.json')
	p_user_compat := os.join_path(cfg_dir, 'hornero', 'apps', 'policy.json')
	p_etc_hornero := os.join_path(root, 'etc', 'hornero', 'hornero-apps', 'policy.json')
	p_etc_xdg := os.join_path(root, 'etc', 'xdg', 'hornero', 'apps', 'policy.json')
	p_usr_share := os.join_path(root, 'usr', 'share', 'hornero', 'apps', 'policy.json')
	sys_defaults := [p_etc_hornero, p_etc_xdg, p_usr_share]

	// Verify exact candidate order matches hornero-config parity chain.
	cands := store_policy_read_candidates(cfg_dir, '', sys_defaults)
	assert cands == [p_user_apps_dir, p_user_compat, p_etc_hornero, p_etc_xdg, p_usr_share]

	// 1. Nothing exists -> falls back to default user write path.
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_user_apps_dir

	// 2. /usr/share/hornero/apps/policy.json selected when lowest tier exists.
	os.mkdir_all(os.dir(p_usr_share)) or { assert false }
	os.write_file(p_usr_share, '{"verifiedOnly":true}\n') or { assert false }
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_usr_share

	// 3. /etc/xdg/hornero/apps/policy.json takes precedence over /usr/share.
	os.mkdir_all(os.dir(p_etc_xdg)) or { assert false }
	os.write_file(p_etc_xdg, '{"verifiedOnly":true}\n') or { assert false }
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_etc_xdg

	// 4. /etc/hornero/hornero-apps/policy.json takes precedence over /etc/xdg.
	os.mkdir_all(os.dir(p_etc_hornero)) or { assert false }
	os.write_file(p_etc_hornero, '{"verifiedOnly":true}\n') or { assert false }
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_etc_hornero

	// 5. ~/.config/hornero/apps/policy.json takes precedence over /etc/*.
	os.mkdir_all(os.dir(p_user_compat)) or { assert false }
	os.write_file(p_user_compat, '{"verifiedOnly":true}\n') or { assert false }
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_user_compat

	// 6. ~/.config/hornero/hornero-apps/policy.json takes precedence over ~/.config/hornero/apps.
	os.mkdir_all(os.dir(p_user_apps_dir)) or { assert false }
	os.write_file(p_user_apps_dir, '{"verifiedOnly":true}\n') or { assert false }
	assert resolve_store_policy_read_path_from('', cfg_dir, '', sys_defaults) == p_user_apps_dir

	// 7. HORNERO_STORE_POLICY_FILE always wins.
	assert resolve_store_policy_read_path_from(p_env, cfg_dir, '', sys_defaults) == p_env
}
