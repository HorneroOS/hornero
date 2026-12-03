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
