module hornero_core

import os

fn package_ops_test_save_env(keys []string) map[string]string {
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
	}
	return saved
}

fn package_ops_test_restore_env(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn package_ops_test_break_privilege() {
	os.setenv('HORNERO_PKEXEC_BIN', '/nonexistent-pkexec-hornero-test', true)
	os.setenv('HORNERO_PACMAN_BIN', '/nonexistent-pacman-hornero-test', true)
	os.setenv('HORNERO_PARU_BIN', '/nonexistent-paru-hornero-test', true)
}

fn test_package_upgrade_needs_yes() {
	r := package_upgrade_report(PackageUpgradeOptions{})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_package_upgrade_dry_run_needs_no_backend() {
	// Hermetic: nonexistent privilege backends; dry-run still previews.
	saved := package_ops_test_save_env(['HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN'])
	package_ops_test_break_privilege()
	r := package_upgrade_report(PackageUpgradeOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	assert r.message.contains('-Syu')
	assert r.message.contains('polkit')
	package_ops_test_restore_env(saved)
}

fn test_package_upgrade_missing_pkexec() {
	// Hermetic: no override and an empty PATH, so pkexec cannot
	// resolve and the command fails with polkit guidance.
	saved := package_ops_test_save_env(['HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN', 'PATH'])
	os.unsetenv('HORNERO_PKEXEC_BIN')
	os.unsetenv('HORNERO_PACMAN_BIN')
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	r := package_upgrade_report(PackageUpgradeOptions{
		yes: true
	})
	assert !r.ok
	assert r.message.contains('pkexec')
	assert r.message.contains('polkit')
	package_ops_test_restore_env(saved)
}

fn test_package_deps_check_empty_path_reports_missing() {
	// Hermetic: empty PATH makes every pinned command missing.
	saved := package_ops_test_save_env(['PATH', 'HORNERO_DEPENDENCY_ROOT'])
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	os.setenv('HORNERO_DEPENDENCY_ROOT', '/nonexistent-hx-root-test', true)
	r := package_deps_check_report(PackageDepsOptions{})
	assert r.ok
	assert r.message.contains('git (core, missing)')
	assert r.message.contains('quickshell (wayland, missing)')
	assert r.data['count'] == '12'
	package_ops_test_restore_env(saved)
}

fn test_package_deps_check_optional_adds_groups() {
	saved := package_ops_test_save_env(['PATH', 'HORNERO_DEPENDENCY_ROOT'])
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	os.setenv('HORNERO_DEPENDENCY_ROOT', '/nonexistent-hx-root-test', true)
	r := package_deps_check_report(PackageDepsOptions{
		optional: true
	})
	assert r.ok
	assert r.message.contains('(dev, missing)')
	assert r.message.contains('(media, missing)')
	assert r.message.contains('(ai, missing)')
	package_ops_test_restore_env(saved)
}

fn test_package_deps_niri_checks_niri_runtime_instead_of_hyprland() {
	saved := package_ops_test_save_env(['PATH', 'HORNERO_DEPENDENCY_ROOT'])
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	os.setenv('HORNERO_DEPENDENCY_ROOT', '/nonexistent-hx-root-test', true)
	r := package_deps_check_report(PackageDepsOptions{
		compositor: 'niri'
	})
	assert r.ok
	assert r.data['compositor'] == 'niri'
	assert r.data['count'] == '12'
	assert r.data['missing'].contains('niri')
	assert r.data['missing'].contains('xwayland-satellite')
	assert r.data['missing'].contains('xdg-desktop-portal-gnome')
	assert r.data['missing'].contains('xdg-desktop-portal-gtk')
	assert !r.data['missing'].contains('hyprland')
	assert r.message.contains('Compositor: niri')
	assert !r.message.contains('experimental')
	package_ops_test_restore_env(saved)
}

fn test_package_deps_follows_installed_profile_compositor() {
	saved := package_ops_test_save_env([
		'PATH',
		'HORNERO_SYSTEM_PROFILE_FILE',
		'HORNERO_DEPENDENCY_ROOT',
		'NIRI_SOCKET',
		'HYPRLAND_INSTANCE_SIGNATURE',
	])
	path := os.join_path(os.getwd(), '.hornero-package-profile-test-${os.getpid()}.json')
	defer {
		os.rm(path) or {}
	}
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', path, true)
	os.unsetenv('NIRI_SOCKET')
	os.setenv('HYPRLAND_INSTANCE_SIGNATURE', 'inherited-parent-session', true)
	profile_json := '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"0123456789abcdef0123456789abcdef01234567","profilePackage":"hornero-profile-desktop-niri","edition":{"edition":"desktop","title":"HorneroOS Desktop","role":"desktop","maturity":"supported","compositor":"niri","compositorMaturity":"supported","packageSets":["base","desktop","compositor:niri"]}}'
	os.write_file(path, profile_json) or {
		assert false, err.msg()
	}
	written := os.read_file(path) or { '' }
	assert written == profile_json
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	os.setenv('HORNERO_DEPENDENCY_ROOT', '/nonexistent-hx-root-test', true)
	profile := system_profile_result()
	assert profile.ok, profile.message
	assert profile.data['compositor'] == 'niri'
	r := package_deps_check_report(PackageDepsOptions{})
	assert r.ok
	assert r.data['compositor'] == 'niri'
	assert r.data['missing'].contains('niri')
	assert !r.data['missing'].contains('hyprland')
	package_ops_test_restore_env(saved)
}

fn test_package_deps_detects_portal_service_binary_outside_path() {
	saved := package_ops_test_save_env(['PATH', 'HORNERO_DEPENDENCY_ROOT'])
	root := os.join_path(os.getwd(), '.hornero-package-portal-test-${os.getpid()}')
	defer {
		os.rmdir_all(root) or {}
	}
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	os.setenv('HORNERO_DEPENDENCY_ROOT', root, true)
	portal_dir := os.join_path(root, 'lib')
	os.mkdir_all(portal_dir) or { assert false, err.msg() }
	portal := os.join_path(portal_dir, 'xdg-desktop-portal-gnome')
	os.write_file(portal, 'fixture') or { assert false, err.msg() }
	assert package_dep_available(DepEntry{'xdg-desktop-portal-gnome', 'xdg-desktop-portal-gnome', '', 'wayland'})
	assert !package_dep_available(DepEntry{'xdg-desktop-portal-gtk', 'xdg-desktop-portal-gtk', '', 'wayland'})
	package_ops_test_restore_env(saved)
}

fn test_package_deps_install_needs_yes() {
	r := package_deps_install_report(PackageDepsOptions{
		install: true
	})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_package_deps_install_dry_run_previews() {
	// Hermetic: empty PATH (everything missing) + broken privilege
	// backends; dry-run still previews both install steps.
	saved := package_ops_test_save_env(['PATH', 'HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN',
		'HORNERO_PARU_BIN'])
	os.setenv('PATH', '/nonexistent-hx-path-test', true)
	package_ops_test_break_privilege()
	r := package_deps_install_report(PackageDepsOptions{
		install: true
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	assert r.message.contains('-S --needed')
	package_ops_test_restore_env(saved)
}

fn test_pkexec_elevation_blocker_and_exit_127_detection() {
	blocked := pkexec_elevation_blocker_result(PkexecContext{
		is_root:         false
		has_tty:         false
		has_display:     false
		pkexec_override: false
	}, 'store install', 'horneroctl store install firefox --yes') or {
		assert false, 'expected non-TTY without display to be blocked'
		return
	}
	assert !blocked.ok
	assert blocked.data['error_code'] == 'elevation.no_tty_or_polkit'
	assert blocked.data['elevation_method'] == 'pkexec'
	assert blocked.data['sudo_hint'] == 'sudo horneroctl store install firefox --yes'
	assert blocked.message.contains('sudo horneroctl store install firefox --yes')
	assert blocked.message.contains('interactive desktop session')

	// Allowed when root, TTY, desktop session, or test override is active
	assert pkexec_elevation_blocker_result(PkexecContext{ is_root: true }, 'store install',
		'horneroctl store install firefox --yes') == none
	assert pkexec_elevation_blocker_result(PkexecContext{ has_tty: true }, 'store install',
		'horneroctl store install firefox --yes') == none
	assert pkexec_elevation_blocker_result(PkexecContext{ has_display: true }, 'store install',
		'horneroctl store install firefox --yes') == none
	assert pkexec_elevation_blocker_result(PkexecContext{ pkexec_override: true }, 'store install',
		'horneroctl store install firefox --yes') == none

	// Post-invocation pkexec exit 127 with /dev/tty error
	elev_fail := pkexec_failure_result('store install', 'horneroctl store install firefox --yes',
		ExecReport{
			ok:        false
			exit_code: 127
			output:    '/dev/tty: No such device or address'
		}) or {
		assert false, 'expected exit 127 /dev/tty failure to be detected'
		return
	}
	assert !elev_fail.ok
	assert elev_fail.data['error_code'] == 'elevation.no_tty_or_polkit'
	assert elev_fail.data['exit_code'] == '127'
	assert elev_fail.data['sudo_hint'] == 'sudo horneroctl store install firefox --yes'

	// Normal pacman failure must not be misclassified
	assert pkexec_failure_result('store install', 'horneroctl store install firefox --yes',
		ExecReport{
			ok:        false
			exit_code: 1
			output:    'error: target not found: bogus'
		}) == none
}

fn test_package_upgrade_non_tty_without_display_returns_structured_error() {
	saved := package_ops_test_save_env(['HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN', 'PATH', 'DISPLAY',
		'WAYLAND_DISPLAY', 'HORNERO_FORCE_NO_TTY'])
	tmp := os.join_path(os.temp_dir(), 'hornero_pkg_nontty_${os.getpid()}')
	os.mkdir_all(tmp) or { assert false }
	defer {
		package_ops_test_restore_env(saved)
		os.rmdir_all(tmp) or {}
	}
	pkexec_stub := os.join_path(tmp, 'pkexec')
	pacman_stub := os.join_path(tmp, 'pacman')
	os.write_file(pkexec_stub, '#!/bin/sh\nexit 0\n') or { assert false }
	os.write_file(pacman_stub, '#!/bin/sh\nexit 0\n') or { assert false }
	os.chmod(pkexec_stub, 0o755) or { assert false }
	os.chmod(pacman_stub, 0o755) or { assert false }

	os.unsetenv('HORNERO_PKEXEC_BIN')
	os.unsetenv('HORNERO_PACMAN_BIN')
	os.unsetenv('DISPLAY')
	os.unsetenv('WAYLAND_DISPLAY')
	os.setenv('HORNERO_FORCE_NO_TTY', '1', true)
	os.setenv('PATH', tmp, true)

	r := package_upgrade_report(PackageUpgradeOptions{
		yes: true
	})
	if os.geteuid() != 0 {
		assert !r.ok
		assert r.data['error_code'] == 'elevation.no_tty_or_polkit'
		assert r.data['sudo_hint'] == 'sudo horneroctl package upgrade --yes'
		assert r.message.contains('sudo horneroctl package upgrade --yes')
	}
}

fn test_package_repair_executes_pacman_mkinitcpio_and_grub_mkconfig() {
	saved := package_ops_test_save_env([
		'HORNERO_PKEXEC_BIN',
		'HORNERO_PACMAN_BIN',
		'HORNERO_MKINITCPIO_BIN',
		'HORNERO_GRUB_MKCONFIG_BIN',
		'HORNERO_BOOT_DIR',
		'HORNERO_PACMAN_LOCK',
		'HORNERO_DF_BIN',
		'HORNERO_UPDATE_HISTORY',
	])
	tmp := os.join_path(os.temp_dir(), 'hornero_pkg_repair_${os.getpid()}')
	boot_dir := os.join_path(tmp, 'boot')
	grub_dir := os.join_path(boot_dir, 'grub')
	os.mkdir_all(grub_dir) or { assert false }
	os.write_file(os.join_path(grub_dir, 'grub.cfg'), '# stub') or { assert false }
	log_path := os.join_path(tmp, 'repair.log')
	pkexec_stub := os.join_path(tmp, 'pkexec')
	pacman_stub := os.join_path(tmp, 'pacman')
	mk_stub := os.join_path(tmp, 'mkinitcpio')
	grub_stub := os.join_path(tmp, 'grub-mkconfig')
	os.write_file(pkexec_stub, '#!/bin/sh\nexec "\$@"\n') or { assert false }
	os.write_file(pacman_stub, '#!/bin/sh\necho "pacman \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	os.write_file(mk_stub, '#!/bin/sh\necho "mkinitcpio \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	os.write_file(grub_stub, '#!/bin/sh\necho "grub-mkconfig \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	for b in [pkexec_stub, pacman_stub, mk_stub, grub_stub] {
		os.chmod(b, 0o755) or { assert false }
	}
	os.setenv('HORNERO_PKEXEC_BIN', pkexec_stub, true)
	os.setenv('HORNERO_PACMAN_BIN', pacman_stub, true)
	os.setenv('HORNERO_MKINITCPIO_BIN', mk_stub, true)
	os.setenv('HORNERO_GRUB_MKCONFIG_BIN', grub_stub, true)
	os.setenv('HORNERO_BOOT_DIR', boot_dir, true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(tmp, 'nonexistent.lck'), true)
	os.setenv('HORNERO_DF_BIN', '/nonexistent-df', true)
	os.setenv('HORNERO_UPDATE_HISTORY', os.join_path(tmp, 'history.jsonl'), true)
	defer {
		package_ops_test_restore_env(saved)
		os.rmdir_all(tmp) or {}
	}

	r := package_repair_report(PackageUpgradeOptions{
		yes: true
	})
	assert r.ok, r.message
	log_body := os.read_file(log_path) or { '' }
	assert log_body.contains('pacman -Syu')
	assert log_body.contains('mkinitcpio -P')
	assert log_body.contains('grub-mkconfig -o ${grub_dir}/grub.cfg')
}
