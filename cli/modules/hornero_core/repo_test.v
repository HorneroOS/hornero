module hornero_core

fn sample_pacman_conf() string {
	return '
[options]
HoldPkg = pacman glibc
SigLevel = Required DatabaseOptional

[core]
Include = /etc/pacman.d/mirrorlist

[extra]
Include = /etc/pacman.d/mirrorlist

[multilib]
Include = /etc/pacman.d/mirrorlist

[chaotic-aur]
Include = /etc/pacman.d/chaotic-mirrorlist
'
}

fn test_parse_pacman_conf_and_sig_level_policy() {
	global_sig, sections := parse_pacman_conf(sample_pacman_conf())
	assert global_sig == 'Required DatabaseOptional'
	assert sig_level_is_safe(global_sig)
	assert !sig_level_is_safe('TrustAll')
	assert !sig_level_is_safe('Never')
	assert !sig_level_is_safe('')
	assert sections.len == 4
	assert sections.map(it.name) == ['core', 'extra', 'multilib', 'chaotic-aur']
}

fn test_parse_cpuinfo_isa_detects_v3_v4_znver4() {
	v3_cpu := 'vendor_id\t: AuthenticAMD\ncpu family\t: 25\nflags\t\t: cx16 lahf_lm popcnt sse4_1 sse4_2 ssse3 avx avx2 bmi1 bmi2 f16c fma abm movbe xsave\n'
	tiers_v3, znver4_v3 := parse_cpuinfo_isa(v3_cpu)
	assert 'x86-64-v3' in tiers_v3
	assert 'x86-64-v4' !in tiers_v3
	assert !znver4_v3

	znver4_cpu := 'vendor_id\t: AuthenticAMD\ncpu family\t: 25\nflags\t\t: cx16 lahf_lm popcnt sse4_1 sse4_2 ssse3 avx avx2 bmi1 bmi2 f16c fma abm movbe xsave avx512f avx512bw avx512cd avx512dq avx512vl\n'
	tiers_z4, znver4_z4 := parse_cpuinfo_isa(znver4_cpu)
	assert 'x86-64-v4' in tiers_z4
	assert znver4_z4
}

fn test_repo_status_and_plan_detect_chaotic_aur_and_unsafe_siglevel() {
	global_sig, sections := parse_pacman_conf(sample_pacman_conf())
	probe := RepoProbe{
		global_sig_level:       global_sig
		sections:               sections
		cpu_isa_tiers:          ['x86-64', 'x86-64-v2', 'x86-64-v3']
		cachyos_keyring_ready:  false
		running_kernel_pkgbase: 'linux'
		installed_kernels:      ['linux', 'linux-lts']
	}
	st := evaluate_repo_status(probe)
	assert st.provider == 'arch-official'
	assert st.integration_level == 'none'
	assert st.recommended_isa == 'v3'
	assert st.sig_level_valid
	assert st.chaotic_aur_present
	assert st.precedence_warnings.len > 0

	plan1 := repo_plan_report_from(probe, RepoOptions{
		action: 'plan'
		target: 'level1'
		isa:    'auto'
	})
	assert plan1.ok
	assert plan1.data['repo_name'] == 'cachyos-v3'
	assert plan1.data['replaces_userspace'] == 'false'
	assert plan1.data['signing_key_id'] == cachyos_signing_key_id
	assert plan1.message.contains('below [core]/[extra]/[multilib]')

	// Level 3 refuses when CPU lacks v4 for cachyos-v4.
	bad_l3 := repo_plan_report_from(probe, RepoOptions{
		action: 'plan'
		target: 'level3'
		isa:    'v4'
	})
	assert !bad_l3.ok
	assert bad_l3.data['error_code'] == 'repo.isa_unsupported'

	// Unsafe SigLevel fails closed.
	unsafe_probe := RepoProbe{
		...probe
		global_sig_level: 'Never'
	}
	unsafe_plan := repo_plan_report_from(unsafe_probe, RepoOptions{
		action: 'plan'
		target: 'level1'
	})
	assert !unsafe_plan.ok
	assert unsafe_plan.data['error_code'] == 'repo.unsafe_siglevel'
}

fn test_repo_remove_provider_safety_guards() {
	// Refuses if no Arch fallback kernel is installed.
	no_arch := RepoProbe{
		running_kernel_pkgbase: 'linux-cachyos'
		installed_kernels:      ['linux-cachyos']
	}
	r1 := repo_remove_provider_report_from(no_arch, RepoOptions{
		action: 'remove-provider'
		target: 'cachyos'
		yes:    true
	})
	assert !r1.ok
	assert r1.data['error_code'] == 'repo.no_arch_fallback_kernel'

	// Refuses if currently running CachyOS kernel even when Arch fallback exists.
	running_cachy := RepoProbe{
		running_kernel_pkgbase: 'linux-cachyos'
		installed_kernels:      ['linux', 'linux-cachyos']
	}
	r2 := repo_remove_provider_report_from(running_cachy, RepoOptions{
		action: 'remove-provider'
		target: 'cachyos'
		yes:    true
	})
	assert !r2.ok
	assert r2.data['error_code'] == 'repo.running_provider_kernel'

	// Succeeds in dry-run when running Arch kernel with CachyOS kernel also installed.
	safe := RepoProbe{
		running_kernel_pkgbase: 'linux'
		installed_kernels:      ['linux', 'linux-cachyos']
	}
	r3 := repo_remove_provider_report_from(safe, RepoOptions{
		action:  'remove-provider'
		target:  'cachyos'
		dry_run: true
	})
	assert r3.ok
	assert r3.data['dry_run'] == 'true'
	assert r3.data['planned_cmds'].contains('linux-cachyos')
}
