module hornero_core

import os

fn test_perf_catalog_has_all_seven_profiles() {
	cat := perf_profile_catalog()
	assert cat.len == 7
	ids := cat.map(it.id)
	for expected in ['balanced', 'performance', 'development', 'studio', 'gaming', 'competitive-gaming',
		'battery'] {
		assert expected in ids
	}
}

fn test_perf_set_distinguishes_runtime_vs_reboot_required() {
	// Kernel without sched_ext + non-EAC kernel requesting competitive-gaming.
	no_scx := PerfProbe{
		active_profile:      'balanced'
		sched_ext_supported: false
		sched_ext_state:     'unsupported'
		running_pkgbase:     'linux-lts'
	}
	res := perf_set_report_from(no_scx, PerfOptions{
		action:  'set'
		profile: 'competitive-gaming'
		dry_run: true
	})
	assert res.ok
	assert res.data['reboot_required'] == 'true'
	assert res.data['reboot_actions'].contains('sched_ext')
	assert res.data['reboot_actions'].contains('linux-cachyos-eac')
	assert res.data['restore_command'].contains('perf scheduler disable')

	// Kernel with sched_ext requesting gaming: runtime only, no reboot required.
	with_scx := PerfProbe{
		active_profile:      'balanced'
		sched_ext_supported: true
		sched_ext_state:     'disabled'
		running_pkgbase:     'linux-cachyos'
	}
	res2 := perf_set_report_from(with_scx, PerfOptions{
		action:  'set'
		profile: 'gaming'
		dry_run: true
	})
	assert res2.ok
	assert res2.data['reboot_required'] == 'false'
	assert res2.data['scx_scheduler'] == 'scx_lavd'
	assert res2.data['systemd_slice'] == 'app-games.slice'
}

fn test_perf_single_scheduler_exclusivity_blocks_auto_cpufreq_conflict() {
	conflicted := PerfProbe{
		active_profile:      'balanced'
		sched_ext_supported: true
		active_conflicts:    ['auto-cpufreq.service']
	}
	res := perf_set_report_from(conflicted, PerfOptions{
		action:  'set'
		profile: 'gaming'
		yes:     true
	})
	assert !res.ok
	assert res.data['error_code'] == 'perf.scheduler_conflict'
	assert res.data['conflicts'] == 'auto-cpufreq.service'

	sres := perf_scheduler_report_from(conflicted, PerfOptions{
		action:    'scheduler'
		sched_op:  'set'
		scheduler: 'scx_lavd'
		yes:       true
	})
	assert !sres.ok
	assert sres.data['error_code'] == 'perf.scheduler_conflict'
}

fn test_perf_scheduler_disable_eevdf_fallback_and_state_persistence() {
	root := os.join_path(os.temp_dir(), 'hornero-perf-test-${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	state_file := os.join_path(root, 'perf-profile')
	os.setenv('HORNERO_PERF_STATE_FILE', state_file, true)
	defer {
		os.unsetenv('HORNERO_PERF_STATE_FILE')
		os.rmdir_all(root) or {}
	}
	clean := PerfProbe{
		active_profile:      'balanced'
		sched_ext_supported: true
		sched_ext_state:     'enabled'
		running_pkgbase:     'linux'
	}
	// Apply balanced with no external binaries needed when scxctl/powerprofilesctl empty.
	applied := perf_set_report_from(clean, PerfOptions{
		action:  'set'
		profile: 'balanced'
		yes:     true
	})
	assert applied.ok
	assert os.read_file(state_file) or { '' }.trim_space() == 'balanced'

	// Disable SCX -> EEVDF fallback dry-run.
	dis := perf_scheduler_report_from(clean, PerfOptions{
		action:   'scheduler'
		sched_op: 'disable'
		dry_run:  true
	})
	assert dis.ok
	assert dis.data['fallback'] == 'eevdf'
}

fn test_perf_probe_reads_default_perf_profile_fallback_and_emits_slice_and_reboot() {
	root := os.join_path(os.temp_dir(), 'hornero-perf-default-test-${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	state_file := os.join_path(root, 'missing-user-perf-profile')
	default_file := os.join_path(root, 'default-perf-profile')
	os.write_file(default_file, 'gaming\n') or { assert false }
	saved_state := os.getenv('HORNERO_PERF_STATE_FILE')
	saved_default := os.getenv('HORNERO_DEFAULT_PERF_PROFILE_FILE')
	os.setenv('HORNERO_PERF_STATE_FILE', state_file, true)
	os.setenv('HORNERO_DEFAULT_PERF_PROFILE_FILE', default_file, true)
	defer {
		if saved_state.len == 0 {
			os.unsetenv('HORNERO_PERF_STATE_FILE')
		} else {
			os.setenv('HORNERO_PERF_STATE_FILE', saved_state, true)
		}
		if saved_default.len == 0 {
			os.unsetenv('HORNERO_DEFAULT_PERF_PROFILE_FILE')
		} else {
			os.setenv('HORNERO_DEFAULT_PERF_PROFILE_FILE', saved_default, true)
		}
		os.rmdir_all(root) or {}
	}
	probed := probe_perf_state()
	assert probed.active_profile == 'gaming'

	// User state overrides system default when present.
	os.write_file(state_file, 'studio\n') or { assert false }
	probed_user := probe_perf_state()
	assert probed_user.active_profile == 'studio'

	// perf status emits systemd_slice, reboot_required, and reboot_reason.
	st := perf_status_report_from(PerfProbe{
		active_profile:      'competitive-gaming'
		sched_ext_supported: true
		running_pkgbase:     'linux'
	})
	assert st.ok
	assert st.data['systemd_slice'] == 'app-games.slice'
	assert st.data['reboot_required'] == 'true'
	assert st.data['reboot_reason'].contains('linux-cachyos-eac')
}

fn test_perf_probe_defaults_to_gaming_on_gaming_edition_when_default_file_absent() {
	root := os.join_path(os.temp_dir(), 'hornero-perf-edition-fallback-${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	saved_state := os.getenv('HORNERO_PERF_STATE_FILE')
	saved_default := os.getenv('HORNERO_DEFAULT_PERF_PROFILE_FILE')
	saved_profile := os.getenv('HORNERO_SYSTEM_PROFILE_FILE')
	defer {
		if saved_state.len == 0 {
			os.unsetenv('HORNERO_PERF_STATE_FILE')
		} else {
			os.setenv('HORNERO_PERF_STATE_FILE', saved_state, true)
		}
		if saved_default.len == 0 {
			os.unsetenv('HORNERO_DEFAULT_PERF_PROFILE_FILE')
		} else {
			os.setenv('HORNERO_DEFAULT_PERF_PROFILE_FILE', saved_default, true)
		}
		if saved_profile.len == 0 {
			os.unsetenv('HORNERO_SYSTEM_PROFILE_FILE')
		} else {
			os.setenv('HORNERO_SYSTEM_PROFILE_FILE', saved_profile, true)
		}
		os.rmdir_all(root) or {}
	}
	os.setenv('HORNERO_PERF_STATE_FILE', os.join_path(root, 'missing-state'), true)
	os.setenv('HORNERO_DEFAULT_PERF_PROFILE_FILE', os.join_path(root, 'missing-default'), true)

	gaming_prof := os.join_path(root, 'gaming-profile.json')
	os.write_file(gaming_prof, '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"${'a'.repeat(40)}","profilePackage":"hornero-profile-gaming","edition":{"edition":"gaming","title":"HorneroOS Gaming","role":"gaming-workstation","maturity":"supported","compositor":"hyprland","compositorMaturity":"supported","packageSets":["base","desktop","gaming"]}}') or {
		assert false
	}
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', gaming_prof, true)
	assert probe_perf_state().active_profile == 'gaming'

	desktop_prof := os.join_path(root, 'desktop-profile.json')
	os.write_file(desktop_prof, '{"apiVersion":"hornero.os/v1","kind":"InstalledProfile","sourceRevision":"${'a'.repeat(40)}","profilePackage":"hornero-profile-desktop","edition":{"edition":"desktop","title":"HorneroOS Desktop","role":"desktop","maturity":"supported","compositor":"hyprland","compositorMaturity":"supported","packageSets":["base","desktop"]}}') or {
		assert false
	}
	os.setenv('HORNERO_SYSTEM_PROFILE_FILE', desktop_prof, true)
	assert probe_perf_state().active_profile == 'balanced'
}
