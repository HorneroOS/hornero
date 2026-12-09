module hornero_core

import os

fn doctor_test_save_env(keys []string) map[string]string {
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
	}
	return saved
}

fn doctor_test_restore_env(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_doctor_all_aggregates_domains_and_optional_gaming_studio() {
	saved := doctor_test_save_env(['HORNERO_APP_CATALOG', 'HORNERO_PACMAN_LOCK', 'HORNERO_FLATPAK_BIN',
		'HORNERO_SYSTEM_PROFILE_FILE', 'HORNERO_GAMING_SELECTION_FILE', 'HORNERO_STUDIO_SELECTION_FILE',
		'XDG_CONFIG_HOME', 'XDG_STATE_HOME'])
	root := os.join_path(os.temp_dir(), 'hornero_doctor_all_${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	defer {
		doctor_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	os.setenv('XDG_CONFIG_HOME', os.join_path(root, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(root, 'state'), true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(root, 'missing.lck'), true)
	os.setenv('HORNERO_FLATPAK_BIN', '/nonexistent-flatpak', true)
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', os.join_path(root, 'missing-profile.json'), true)
	os.setenv('HORNERO_GAMING_SELECTION_FILE', os.join_path(root, 'missing-gaming.json'), true)
	os.setenv('HORNERO_STUDIO_SELECTION_FILE', os.join_path(root, 'missing-studio.json'), true)

	base := doctor_all_result_for(false, false)
	assert base.command == 'doctor'
	assert base.data['mode'] == 'all'
	assert base.data['domains'] == 'desktop,recovery,store,bluetooth'
	assert base.data['gaming_included'] == 'false'
	assert base.data['studio_included'] == 'false'
	assert 'domain.desktop' in base.data
	assert 'domain.recovery' in base.data
	assert 'domain.store' in base.data
	assert 'domain.bluetooth' in base.data
	assert base.data['reports'].contains('"domain":"store"')

	full := doctor_all_result_for(true, true)
	assert full.data['domains'] == 'desktop,recovery,store,bluetooth,gaming,studio'
	assert full.data['gaming_included'] == 'true'
	assert full.data['studio_included'] == 'true'
	assert 'domain.gaming' in full.data
	assert 'domain.studio' in full.data
	assert full.message.contains('== gaming')
	assert full.message.contains('== studio')
}

fn test_doctor_fix_gating_dry_run_and_apply() {
	saved := doctor_test_save_env(['HOME', 'XDG_CONFIG_HOME', 'XDG_STATE_HOME', 'XDG_DATA_HOME',
		'XDG_CACHE_HOME', 'HORNERO_WALLPAPER_POINTER_FILE', 'HORNERO_SEED_USER_BIN',
		'HORNERO_APPEARANCE_BIN', 'HORNERO_FLATHUB_ENSURE_BIN', 'HORNERO_FLATPAK_BIN'])
	root := os.join_path(os.temp_dir(), 'hornero_doctor_fix_${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	defer {
		doctor_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	home := os.join_path(root, 'home')
	os.mkdir_all(home) or { assert false }
	os.setenv('HOME', home, true)
	os.setenv('XDG_CONFIG_HOME', os.join_path(home, '.config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(home, '.local', 'state'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(home, '.local', 'share'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(home, '.cache'), true)
	wp_ptr := os.join_path(home, '.local', 'state', 'hornero', 'wallpaper', 'path')
	os.setenv('HORNERO_WALLPAPER_POINTER_FILE', wp_ptr, true)

	log_file := os.join_path(root, 'fix.log')
	seed_stub := os.join_path(root, 'seed-user.sh')
	app_stub := os.join_path(root, 'hornero-appearance')
	fh_stub := os.join_path(root, 'hornero-flathub-ensure')
	fp_stub := os.join_path(root, 'flatpak')

	os.write_file(seed_stub, '#!/bin/sh\necho "seed:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(app_stub, '#!/bin/sh\necho "appearance:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(fh_stub, '#!/bin/sh\necho "flathub:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(fp_stub, '#!/bin/sh\necho ""\n') or { assert false }
	for p in [seed_stub, app_stub, fh_stub, fp_stub] {
		os.chmod(p, 0o755) or { assert false }
	}
	os.setenv('HORNERO_SEED_USER_BIN', seed_stub, true)
	os.setenv('HORNERO_APPEARANCE_BIN', app_stub, true)
	os.setenv('HORNERO_FLATHUB_ENSURE_BIN', fh_stub, true)
	os.setenv('HORNERO_FLATPAK_BIN', fp_stub, true)

	// Write a corrupt signal/scheme.json to verify invalid JSON is also caught.
	scheme_file := signal_scheme_file()
	os.mkdir_all(os.dir(scheme_file)) or { assert false }
	os.write_file(scheme_file, '{not valid json') or { assert false }

	// 1. Without --yes or --dry-run: refuses and mutates nothing, reporting planned fixes.
	gated := doctor_cmd_result(DoctorOptions{
		fix: true
	})
	assert !gated.ok
	assert gated.data['requires_yes'] == 'true'
	assert gated.data['planned_count'] == '3'
	assert gated.data['planned_ids'] == 'seed-user,signal-scheme,flathub-remote'
	assert !os.exists(log_file)

	// 2. --dry-run previews exact commands without mutating.
	dry := doctor_cmd_result(DoctorOptions{
		fix:     true
		dry_run: true
	})
	assert dry.ok
	assert dry.data['dry_run'] == 'true'
	assert dry.data['planned_count'] == '3'
	assert dry.data['planned_fixes'].contains('--dest ${home}')
	assert dry.data['planned_fixes'].contains('theme apply hornero-signal-night')
	assert dry.data['planned_fixes'].contains('hornero-flathub-ensure')
	assert !os.exists(log_file)

	// 3. --fix --yes executes all 3 remediations.
	applied := doctor_cmd_result(DoctorOptions{
		fix: true
		yes: true
	})
	assert applied.ok, applied.message
	assert applied.data['applied_count'] == '3'
	assert applied.data['failed_count'] == '0'
	calls := os.read_file(log_file) or { '' }
	assert calls.contains('seed:--dest ${home}')
	assert calls.contains('appearance:theme apply hornero-signal-night')
	assert calls.contains('flathub:')

	// 4. When state is healthy, --fix --dry-run plans 0 fixes.
	os.mkdir_all(os.join_path(home, '.config', 'hornero')) or { assert false }
	os.write_file(os.join_path(home, '.config', 'hornero', 'shell.json'), '{}\n') or {
		assert false
	}
	os.mkdir_all(os.dir(wp_ptr)) or { assert false }
	os.write_file(wp_ptr, '/usr/share/hornero/wallpapers/default.png\n') or { assert false }
	theme_path := os.join_path(os.dir(@FILE), '..', '..', 'testdata', 'signal-themes',
		'hornero-signal-night', 'theme.json')
	valid_theme := os.read_file(theme_path) or {
		assert false, 'missing theme fixture'
		return
	}
	os.write_file(scheme_file, valid_theme) or { assert false }
	os.write_file(fp_stub, '#!/bin/sh\necho "flathub"\n') or { assert false }
	clean := doctor_cmd_result(DoctorOptions{
		fix:     true
		dry_run: true
	})
	assert clean.ok
	assert clean.data['planned_count'] == '0'
}

fn test_doctor_fix_packaged_bin_fallbacks() {
	saved := doctor_test_save_env(['PATH', 'HORNERO_APPEARANCE_BIN', 'HORNERO_FLATHUB_ENSURE_BIN'])
	defer {
		doctor_test_restore_env(saved)
	}
	os.unsetenv('HORNERO_APPEARANCE_BIN')
	os.unsetenv('HORNERO_FLATHUB_ENSURE_BIN')
	os.setenv('PATH', '/nonexistent-hornero-bin-dir', true)

	assert resolve_hornero_appearance_bin() == '/usr/share/hornero/bin/hornero-appearance'
	assert resolve_flathub_ensure_bin() == '/usr/share/hornero/bin/hornero-flathub-ensure'
}

fn test_compositor_doctor_checks_honest() {
	known := compositor_doctor_checks(CompositorDetection{
		kind:   .niri
		socket: '/run/niri.sock'
		pid:    42
		comm:   'niri'
		source: 'socket-owner:/proc/net/unix'
	})
	assert known.len == 4
	assert known[0].ok && known[0].name == 'compositor-detected'
	wlr := known.filter(it.name == 'wlr-protocols')
	assert wlr.len == 1 && wlr[0].warn && wlr[0].detail.contains('not-implemented')
	unknown := compositor_doctor_checks(CompositorDetection{ kind: .unknown, source: 'none' })
	assert !unknown[0].ok
	res := doctor_cmd_result(DoctorOptions{ compositors: true })
	assert res.data['wlr_gamma_control'] == 'not-implemented'
}

fn test_run_doctor_niri_session_has_no_hyprland_warnings() {
	saved := doctor_test_save_env(['NIRI_SOCKET', 'HYPRLAND_INSTANCE_SIGNATURE', 'XDG_CURRENT_DESKTOP',
		'WAYLAND_DISPLAY', 'XDG_RUNTIME_DIR'])
	defer {
		doctor_test_restore_env(saved)
	}
	os.unsetenv('HYPRLAND_INSTANCE_SIGNATURE')
	os.unsetenv('XDG_CURRENT_DESKTOP')
	os.unsetenv('WAYLAND_DISPLAY')
	os.unsetenv('XDG_RUNTIME_DIR')
	os.setenv('NIRI_SOCKET', '/tmp/niri-doctor-test.sock', true)
	checks := run_doctor()
	names := checks.map(it.name)
	assert 'niri-session' in names
	assert 'niri-ipc' in names
	assert 'hyprland-session' !in names
	assert 'hyprland-ctl' !in names
}
