module hornero_core

import os

fn update_test_save_env(keys []string) map[string]string {
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
	}
	return saved
}

fn update_test_restore_env(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_update_requires_yes_check_or_dry_run() {
	r := update_report_with(UpdateOptions{}, RecoveryProbe{})
	assert !r.ok
	assert r.message.contains('--yes')
	assert r.message.contains('--check')
}

fn test_update_snapshot_plan_requires_btrfs_mount_config_and_snapper() {
	ready := RecoveryProbe{
		root_fstype:       'btrfs'
		snapshots_mounted: true
		snapper_bin:       '/usr/bin/snapper'
		snapper_config:    true
	}
	p1 := update_snapshot_plan(ready, false)
	assert p1.eligible && p1.would_snapshot

	p_no_snap := update_snapshot_plan(ready, true)
	assert p_no_snap.eligible && !p_no_snap.would_snapshot
	assert p_no_snap.reason.contains('--no-snapshot')

	mut ext4 := ready
	ext4.root_fstype = 'ext4'
	p_ext4 := update_snapshot_plan(ext4, false)
	assert !p_ext4.eligible && !p_ext4.would_snapshot
	assert p_ext4.reason.contains('ext4')

	mut no_mount := ready
	no_mount.snapshots_mounted = false
	assert !update_snapshot_plan(no_mount, false).would_snapshot

	mut no_cfg := ready
	no_cfg.snapper_config = false
	assert !update_snapshot_plan(no_cfg, false).would_snapshot
}

fn test_update_dry_run_respects_flags_and_snapshot_plan() {
	saved := update_test_save_env(['HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN', 'HORNERO_AUR_HELPER_BIN',
		'HORNERO_FLATPAK_BIN', 'HORNERO_PACMAN_LOCK', 'HORNERO_DF_BIN'])
	defer {
		update_test_restore_env(saved)
	}
	os.setenv('HORNERO_PKEXEC_BIN', '/opt/custom/bin/pkexec', true)
	os.setenv('HORNERO_PACMAN_BIN', '/usr/bin/pacman', true)
	os.setenv('HORNERO_AUR_HELPER_BIN', '/usr/bin/yay', true)
	os.setenv('HORNERO_FLATPAK_BIN', '/usr/bin/flatpak', true)
	os.setenv('HORNERO_PACMAN_LOCK', '/nonexistent-hornero-update.lck', true)
	os.setenv('HORNERO_DF_BIN', '/nonexistent-hornero-df', true)

	btrfs := RecoveryProbe{
		root_fstype:       'btrfs'
		snapshots_mounted: true
		snapper_bin:       '/usr/bin/snapper'
		snapper_config:    true
	}
	r := update_report_with(UpdateOptions{
		dry_run: true
	}, btrfs)
	assert r.ok
	assert r.data['dry_run'] == 'true'
	assert r.data['snapshot_planned'] == 'true'
	assert r.data['planned_commands'].contains('/opt/custom/bin/pkexec /usr/bin/snapper create --type pre --cleanup-algorithm number')
	assert r.data['planned_commands'].contains('/opt/custom/bin/pkexec /usr/bin/pacman -Syu --noconfirm')
	assert r.data['planned_commands'].contains('yay -Sua --noconfirm')
	assert r.data['planned_commands'].contains('flatpak update -y')
	assert r.data['planned_commands'].contains('/opt/custom/bin/pkexec /usr/bin/snapper create --type post')

	r_skip := update_report_with(UpdateOptions{
		dry_run:     true
		no_aur:      true
		no_flatpak:  true
		no_snapshot: true
	}, btrfs)
	assert r_skip.ok
	assert r_skip.data['snapshot_planned'] == 'false'
	assert r_skip.data['aur_status'] == 'skipped'
	assert r_skip.data['flatpak_status'] == 'skipped'
	assert !r_skip.data['planned_commands'].contains('yay')
	assert !r_skip.data['planned_commands'].contains('flatpak')
	assert !r_skip.data['planned_commands'].contains('snapper')
}

fn test_update_check_classifies_lanes_and_flatpak() {
	saved := update_test_save_env(['HORNERO_CHECKUPDATES_BIN', 'HORNERO_AUR_HELPER_BIN',
		'HORNERO_FLATPAK_BIN', 'HORNERO_PACMAN_LOCK', 'HORNERO_DF_BIN'])
	root := os.join_path(os.temp_dir(), 'hornero_update_check_${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	defer {
		update_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	check_stub := os.join_path(root, 'checkupdates')
	aur_stub := os.join_path(root, 'yay')
	fp_stub := os.join_path(root, 'flatpak')
	os.write_file(check_stub, '#!/bin/sh\necho "hornero-shell 0.2.0-1 -> 0.2.1-1"\necho "linux 6.12.1-1 -> 6.12.2-1"\n') or {
		assert false
	}
	os.write_file(aur_stub, '#!/bin/sh\necho "horneroctl-bin 0.1.0-1 -> 0.2.0-1"\necho "spotify 1.2-1 -> 1.3-1"\n') or {
		assert false
	}
	os.write_file(fp_stub, '#!/bin/sh\necho "org.mozilla.firefox"\n') or { assert false }
	os.chmod(check_stub, 0o755) or { assert false }
	os.chmod(aur_stub, 0o755) or { assert false }
	os.chmod(fp_stub, 0o755) or { assert false }

	os.setenv('HORNERO_CHECKUPDATES_BIN', check_stub, true)
	os.setenv('HORNERO_AUR_HELPER_BIN', aur_stub, true)
	os.setenv('HORNERO_FLATPAK_BIN', fp_stub, true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(root, 'missing.lck'), true)
	os.setenv('HORNERO_DF_BIN', '/nonexistent-df', true)

	r := update_report_with(UpdateOptions{
		check: true
	}, RecoveryProbe{
		root_fstype: 'ext4'
	})
	assert r.ok, r.message
	assert r.data['mode'] == 'check'
	assert r.data['hornero_pending_count'] == '2'
	assert r.data['hornero_pending'].contains('hornero-shell')
	assert r.data['hornero_pending'].contains('horneroctl-bin')
	assert r.data['system_pending_count'] == '2'
	assert r.data['flatpak_count'] == '1'
	assert r.data['flatpak_pending'] == 'org.mozilla.firefox'
	assert r.data['snapshot_planned'] == 'false'
}

fn test_update_apply_preflight_blocks_and_executes_with_snapper() {
	saved := update_test_save_env(['HORNERO_PKEXEC_BIN', 'HORNERO_PACMAN_BIN', 'HORNERO_AUR_HELPER_BIN',
		'HORNERO_FLATPAK_BIN', 'HORNERO_PACMAN_LOCK', 'HORNERO_DF_BIN', 'HORNERO_UPDATE_HISTORY',
		'HORNERO_KERNEL_RELEASE_FILE', 'HORNERO_MODULES_ROOT'])
	root := os.join_path(os.temp_dir(), 'hornero_update_apply_${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	defer {
		update_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	log_file := os.join_path(root, 'calls.log')
	pkexec_stub := os.join_path(root, 'pkexec')
	pacman_stub := os.join_path(root, 'pacman')
	yay_stub := os.join_path(root, 'yay')
	fp_stub := os.join_path(root, 'flatpak')
	snapper_stub := os.join_path(root, 'snapper')
	df_stub := os.join_path(root, 'df')

	os.write_file(pkexec_stub, '#!/bin/sh\necho "pkexec:\$*" >> "${log_file}"\nexec "\$@"\n') or {
		assert false
	}
	os.write_file(pacman_stub, '#!/bin/sh\necho "pacman:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(yay_stub, '#!/bin/sh\necho "yay:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(fp_stub, '#!/bin/sh\necho "flatpak:\$*" >> "${log_file}"\nexit 0\n') or {
		assert false
	}
	os.write_file(snapper_stub, '#!/bin/sh\necho "snapper:\$*" >> "${log_file}"\necho "42"\n') or {
		assert false
	}
	os.write_file(df_stub, '#!/bin/sh\necho "Filesystem 1024-blocks Used Available Capacity Mounted on"\necho "/dev/sda1 10000000 1000000 9000000 10% /"\n') or {
		assert false
	}
	for p in [pkexec_stub, pacman_stub, yay_stub, fp_stub, snapper_stub, df_stub] {
		os.chmod(p, 0o755) or { assert false }
	}

	os.setenv('HORNERO_PKEXEC_BIN', pkexec_stub, true)
	os.setenv('HORNERO_PACMAN_BIN', pacman_stub, true)
	os.setenv('HORNERO_AUR_HELPER_BIN', yay_stub, true)
	os.setenv('HORNERO_FLATPAK_BIN', fp_stub, true)
	os.setenv('HORNERO_DF_BIN', df_stub, true)
	os.setenv('HORNERO_UPDATE_HISTORY', os.join_path(root, 'history.jsonl'), true)
	os.setenv('HORNERO_KERNEL_RELEASE_FILE', os.join_path(root, 'missing-release'), true)

	// 1. Pacman lock blocks execution
	lock_file := os.join_path(root, 'db.lck')
	os.write_file(lock_file, '') or { assert false }
	os.setenv('HORNERO_PACMAN_LOCK', lock_file, true)
	blocked := update_report_with(UpdateOptions{
		yes: true
	}, RecoveryProbe{
		root_fstype:       'btrfs'
		snapshots_mounted: true
		snapper_bin:       snapper_stub
		snapper_config:    true
	})
	assert !blocked.ok
	assert blocked.message.contains('preflight refused')

	// 2. Successful run with Btrfs/Snapper pre & post checkpoints
	os.rm(lock_file) or {}
	res := update_report_with(UpdateOptions{
		yes: true
	}, RecoveryProbe{
		root_fstype:       'btrfs'
		snapshots_mounted: true
		snapper_bin:       snapper_stub
		snapper_config:    true
	})
	assert res.ok, res.message
	assert res.data['snapshot_taken'] == 'true'
	assert res.data['snapshot_pre_id'] == '42'
	assert res.data['snapshot_post_id'] == '42'
	assert res.data['pacman_command'].contains('-Syu --noconfirm')
	if os.geteuid() != 0 {
		assert res.data['aur_status'] == 'updated'
	}
	assert res.data['flatpak_status'] == 'updated'
	calls := os.read_file(log_file) or { '' }
	assert calls.contains('snapper:create --type pre --cleanup-algorithm number --print-number')
	assert calls.contains('pacman:-Syu --noconfirm')
	assert calls.contains('flatpak:update -y')
	assert calls.contains('snapper:create --type post --pre-number 42 --cleanup-algorithm number')
}
