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

fn test_witty_doctor_checks_validate_config_desktop_entry_and_theme_freshness() {
	root := os.join_path(os.temp_dir(), 'hornero_witty_doctor_${os.getpid()}')
	os.rmdir_all(root) or {}
	cfg_home := os.join_path(root, 'config')
	witty_dir := os.join_path(cfg_home, 'witty')
	themes_dir := os.join_path(witty_dir, 'themes')
	apps_dir := os.join_path(root, 'applications')
	bin_dir := os.join_path(root, 'bin')
	for d in [themes_dir, apps_dir, bin_dir] {
		os.mkdir_all(d) or { assert false }
	}
	defer {
		os.rmdir_all(root) or {}
	}

	// Stub witty validator: fails when config contains "bad-key".
	witty_stub := os.join_path(bin_dir, 'witty')
	os.write_file(witty_stub, r'#!/bin/sh
for arg in "$@"; do
  case "$arg" in
    --config-file=*)
      f="${arg#--config-file=}"
      if grep -q "bad-key" "$f"; then
        echo "$f:1:bad-key: unknown field" >&2
        exit 1
      fi
      exit 0
      ;;
  esac
done
exit 0
') or {
		assert false
	}
	os.chmod(witty_stub, 0o755) or { assert false }

	live := SignalTheme{
		id:      'hornero-signal-night'
		mode:    'dark'
		palette: {
			'base': '#141B24'
			'ink':  '#E6EBF1'
		}
	}

	// 1. Healthy config, desktop entry, and fresh theme pass with zero warnings.
	os.write_file(os.join_path(witty_dir, 'config.witty'), 'theme = Hornero Dynamic\nfont-size = 12.0\n') or {
		assert false
	}
	os.write_file(os.join_path(themes_dir, 'Hornero Dynamic'), 'background = #141B24\nforeground = #E6EBF1\n') or {
		assert false
	}
	os.write_file(os.join_path(apps_dir, 'com.witty_terminal.witty.desktop'), '[Desktop Entry]\nName=Witty\nStartupWMClass=com.witty_terminal.witty\n') or {
		assert false
	}
	healthy := witty_doctor_checks(witty_stub, cfg_home, [apps_dir], live)
	assert healthy.len == 3
	for c in healthy {
		assert c.ok && !c.warn, 'expected clean pass for ${c.name}: ${c.detail}'
	}

	// 2. Invalid config fails witty-config, stale theme warns witty-theme, missing desktop entry warns witty-desktop-entry.
	os.write_file(os.join_path(witty_dir, 'config.witty'), 'bad-key = 1\n') or { assert false }
	os.write_file(os.join_path(themes_dir, 'Hornero Dynamic'), 'background = #FFFFFF\nforeground = #000000\n') or {
		assert false
	}
	degraded := witty_doctor_checks(witty_stub, cfg_home, [os.join_path(root, 'empty-apps')],
		live)
	assert degraded.len == 3
	assert degraded[0].name == 'witty-config' && !degraded[0].ok
	assert degraded[0].detail.contains('bad-key')
	assert degraded[1].name == 'witty-desktop-entry' && degraded[1].ok && degraded[1].warn
	assert degraded[2].name == 'witty-theme' && degraded[2].ok && degraded[2].warn
	assert degraded[2].detail.contains('stale')

	// 3. When witty is not installed, no checks are emitted.
	assert witty_doctor_checks('', cfg_home, [apps_dir], live).len == 0
}

fn test_doctor_skips_graphical_checks_on_headless_editions() {
	saved := doctor_test_save_env(['HORNERO_SYSTEM_PROFILE_FILE', 'WAYLAND_DISPLAY', 'NIRI_SOCKET',
		'HYPRLAND_INSTANCE_SIGNATURE', 'XDG_CURRENT_DESKTOP', 'XDG_CONFIG_HOME', 'XDG_STATE_HOME',
		'HORNERO_GAMING_SELECTION_FILE', 'HORNERO_STUDIO_SELECTION_FILE'])
	root := os.join_path(os.temp_dir(), 'hornero_doctor_headless_${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	defer {
		doctor_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	os.unsetenv('WAYLAND_DISPLAY')
	os.unsetenv('NIRI_SOCKET')
	os.unsetenv('HYPRLAND_INSTANCE_SIGNATURE')
	os.unsetenv('XDG_CURRENT_DESKTOP')
	os.setenv('XDG_CONFIG_HOME', os.join_path(root, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(root, 'state'), true)
	os.setenv('HORNERO_GAMING_SELECTION_FILE', os.join_path(root, 'missing-gaming.json'), true)
	os.setenv('HORNERO_STUDIO_SELECTION_FILE', os.join_path(root, 'missing-studio.json'), true)

	for edition in ['server', 'agents'] {
		sp_path := os.join_path(root, 'profile-${edition}.json')
		os.write_file(sp_path, '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"${'a'.repeat(40)}","profilePackage":"hornero-profile-${edition}","edition":{"edition":"${edition}","title":"HorneroOS ${edition}","role":"server","maturity":"planned","packageSets":["base","${edition}"]}}') or {
			assert false
		}
		os.setenv('HORNERO_SYSTEM_PROFILE_FILE', sp_path, true)

		checks := run_doctor()
		names := checks.map(it.name)
		assert 'desktop' in names
		assert 'wayland-session' !in names
		assert 'compositor-session' !in names
		assert 'quickshell-cli' !in names
		desk := checks.filter(it.name == 'desktop')[0]
		assert desk.ok
		assert desk.detail.contains('skipped')
		assert desk.detail.contains('headless edition')

		all_res := doctor_all_result()
		assert all_res.data['domain.desktop'] == 'skipped'
		assert all_res.data['domain.store'] == 'skipped'
		assert all_res.data['domain.bluetooth'] == 'skipped'
		assert 'domain.recovery' in all_res.data
		assert all_res.message.contains('headless edition')
	}
}
