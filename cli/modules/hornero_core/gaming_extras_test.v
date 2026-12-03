module hornero_core

import os

const extras_root = '/tmp/hx-gaming-extras-test'

fn test_map_count_floor() {
	assert map_count_check(1048576).ok
	assert map_count_check(2147483642).ok
	bad := map_count_check(65530)
	assert !bad.ok
	assert bad.detail.contains('doctor does not change it')
	unreadable := map_count_check(0)
	assert unreadable.ok && unreadable.warn
}

fn test_nvidia_modeset_only_matters_when_the_module_is_loaded() {
	assert nvidia_modeset_check(false, '').ok
	assert nvidia_modeset_check(true, 'Y\n').ok
	assert !nvidia_modeset_check(true, 'N').ok
	assert !nvidia_modeset_check(true, '').ok
	assert lib32_driver_check(false, false).ok
	assert lib32_driver_check(true, true).ok
	assert !lib32_driver_check(true, false).ok
}

fn test_proton_builds_scan_and_wording() {
	if os.exists(extras_root) {
		os.rmdir_all(extras_root) or {}
	}
	common := '${extras_root}/steamapps/common'
	compat := '${extras_root}/compatibilitytools.d'
	os.mkdir_all('${common}/Proton 9.0') or { assert false }
	os.mkdir_all('${common}/Not A Tool') or { assert false }
	os.mkdir_all('${compat}/GE-Proton9-27') or { assert false }
	os.write_file('${compat}/stray-file', 'x') or { assert false }
	builds := proton_builds([common], [compat])
	assert builds == ['GE-Proton9-27', 'Proton 9.0']
	ok := proton_check(true, builds)
	assert ok.ok && !ok.warn
	assert ok.detail.contains('not a per-game compatibility claim')
	missing := proton_check(true, [])
	assert missing.ok && missing.warn
	assert proton_check(false, []).warn
	os.rmdir_all(extras_root) or {}
}

fn test_launch_options_use_only_installed_tools() {
	all := {
		'gamemode':  true
		'mangohud':  true
		'gamescope': true
	}
	opts, notes := steam_launch_options(LaunchOptionsRequest{
		gamemode: true
	}, all)
	assert opts == 'gamemoderun %command%'
	assert notes.len == 0
	full, _ := steam_launch_options(LaunchOptionsRequest{
		gamemode:   true
		mangohud:   true
		gamescope:  true
		width:      2560
		height:     1440
		refresh:    144
		fullscreen: true
	}, all)
	assert full == 'gamescope -W 2560 -H 1440 -r 144 -f -- gamemoderun mangohud %command%'
	// Missing tools are omitted and reported, never silently invented.
	partial, pnotes := steam_launch_options(LaunchOptionsRequest{
		gamemode:  true
		mangohud:  true
		gamescope: true
	}, {
		'gamemode': true
	})
	assert partial == 'gamemoderun %command%'
	assert pnotes.len == 2
	bare, _ := steam_launch_options(LaunchOptionsRequest{}, all)
	assert bare == '%command%'
}

fn test_optional_tool_missing_is_a_warning_not_a_failure() {
	c := optional_bin_check('nothing', 'definitely-not-a-real-binary-hx', 'because')
	assert c.ok
	assert c.warn
	assert c.detail.contains('optional')
}

fn test_doctor_data_distinguishes_warn_from_ok_and_fail() {
	res := gaming_doctor_result()
	for _, v in res.data {
		assert v in ['ok', 'warn', 'fail']
	}
	assert 'vm-max-map-count' in res.data
	assert 'proton' in res.data
	assert 'gamemode-libs' in res.data
	assert 'ntsync' in res.data
	assert 'controller-hidraw' in res.data
}

fn test_ntsync_and_controller_hidraw_checks_are_non_fatal() {
	nt_ok := ntsync_check(true)
	assert nt_ok.ok && !nt_ok.warn
	assert nt_ok.detail.contains('/dev/ntsync available')

	nt_missing := ntsync_check(false)
	assert nt_missing.ok && nt_missing.warn
	assert nt_missing.detail.contains('optional')

	hid_ok := controller_hidraw_check(true, 2)
	assert hid_ok.ok && !hid_ok.warn
	assert hid_ok.detail.contains('steam-devices')
	assert hid_ok.detail.contains('2 hidraw')

	hid_missing := controller_hidraw_check(false, 0)
	assert hid_missing.ok && hid_missing.warn
	assert hid_missing.detail.contains('steam-devices')
}

fn test_competitive_gaming_readiness_checks_distinguish_local_vs_upstream() {
	sec := SecurityProbe{
		is_uefi:                   true
		secure_boot_enabled:       true
		tpm2_present:              true
		eac_kernel_installed:      true
		running_kernel_pkgbase:    'linux-cachyos-eac'
		eac_signed_boot_installed: true
		eac_pe_sig_valid:          true
	}
	perf := PerfProbe{
		active_profile:       'competitive-gaming'
		sched_ext_supported:  true
		active_scx_scheduler: 'scx_flash'
	}
	checks := gaming_competitive_readiness_checks(sec, perf)
	names := checks.map(it.name)
	for req in ['scx-scheduler', 'secure-boot', 'tpm2', 'luks-pcr7-recovery', 'eac-kernel-signature',
		'upstream-eac-acceptance'] {
		assert req in names
	}
	up := checks.filter(it.name == 'upstream-eac-acceptance')[0]
	assert up.ok && up.warn
	assert up.detail.contains('not upstream Epic Games')

	// sbctl violation fails eac-kernel-signature.
	bad_sec := SecurityProbe{
		...sec
		sbctl_autosign_files: ['/boot/vmlinuz-linux-cachyos-eac']
	}
	bad_checks := gaming_competitive_readiness_checks(bad_sec, perf)
	sig := bad_checks.filter(it.name == 'eac-kernel-signature')[0]
	assert !sig.ok
}
