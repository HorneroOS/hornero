module hornero_core

import os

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

fn test_repo_dropin_ordering_fingerprint_and_real_apply_remove() {
	dropin := '/etc/pacman.d/hornero-cachyos.conf'
	l1_conf := render_pacman_conf_with_cachyos(sample_pacman_conf(), dropin, 'level1')
	_, l1_sections := parse_pacman_conf(l1_conf)
	// Include line must appear after [multilib] and before [chaotic-aur].
	idx_multilib := l1_conf.index('[multilib]') or { -1 }
	idx_inc := l1_conf.index('Include = ${dropin}') or { -1 }
	idx_chaotic := l1_conf.index('[chaotic-aur]') or { -1 }
	assert idx_multilib >= 0 && idx_inc > idx_multilib && idx_chaotic > idx_inc
	assert l1_sections.len == 4

	l3_conf := render_pacman_conf_with_cachyos(sample_pacman_conf(), dropin, 'level3')
	idx_l3_inc := l3_conf.index('Include = ${dropin}') or { -1 }
	idx_core := l3_conf.index('[core]') or { -1 }
	assert idx_l3_inc >= 0 && idx_core > idx_l3_inc

	cleaned := render_pacman_conf_without_cachyos(l1_conf, dropin)
	assert !cleaned.contains(dropin)

	assert verify_gpg_fingerprint_output('pub   rsa4096 2023-01-01 [SC]\n      882D CFE4 8E20 51D4 8E25  62AB F3B6 0748 8DB3 5A47\n',
		cachyos_master_fingerprint)
	assert !verify_gpg_fingerprint_output('882D848B8DB35A47', cachyos_master_fingerprint)

	// Hermetic end-to-end test for repo_apply_report_from & repo_remove_provider_report_from.
	root := os.join_path(os.temp_dir(), 'hornero-repo-apply-test-${os.getpid()}')
	bin_dir := os.join_path(root, 'bin')
	etc_dir := os.join_path(root, 'etc', 'pacman.d')
	os.mkdir_all(bin_dir) or { assert false }
	os.mkdir_all(etc_dir) or { assert false }
	conf_path := os.join_path(root, 'etc', 'pacman.conf')
	dropin_path := os.join_path(etc_dir, 'hornero-cachyos.conf')
	mirror_path := os.join_path(etc_dir, 'cachyos-mirrorlist')
	log_path := os.join_path(root, 'exec.log')
	os.write_file(conf_path, sample_pacman_conf()) or { assert false }

	pkexec_stub := os.join_path(bin_dir, 'pkexec')
	pacman_stub := os.join_path(bin_dir, 'pacman')
	pac_key_stub := os.join_path(bin_dir, 'pacman-key')
	os.write_file(pkexec_stub, '#!/bin/sh\nexec "\$@"\n') or { assert false }
	os.write_file(pacman_stub, '#!/bin/sh\necho "pacman \$*" >> "${log_path}"\nif [ "\$1" = "-Qq" ]; then exit 0; fi\nexit 0\n') or {
		assert false
	}
	os.write_file(pac_key_stub, '#!/bin/sh\necho "pacman-key \$*" >> "${log_path}"\nif [ "\$1" = "--finger" ]; then echo "882D CFE4 8E20 51D4 8E25  62AB F3B6 0748 8DB3 5A47"; fi\nexit 0\n') or {
		assert false
	}
	for b in [pkexec_stub, pacman_stub, pac_key_stub] {
		os.chmod(b, 0o755) or { assert false }
	}

	saved_path := os.getenv('PATH')
	saved_pkexec := os.getenv('HORNERO_PKEXEC_BIN')
	saved_pacman := os.getenv('HORNERO_PACMAN_BIN')
	saved_conf := os.getenv('HORNERO_PACMAN_CONF')
	saved_dropin := os.getenv('HORNERO_CACHYOS_PACMAN_DROPIN')
	saved_mirror := os.getenv('HORNERO_CACHYOS_MIRRORLIST')
	saved_lock := os.getenv('HORNERO_PACMAN_LOCK')
	saved_df := os.getenv('HORNERO_DF_BIN')

	os.setenv('PATH', '${bin_dir}:/usr/bin:/bin', true)
	os.setenv('HORNERO_PKEXEC_BIN', pkexec_stub, true)
	os.setenv('HORNERO_PACMAN_BIN', pacman_stub, true)
	os.setenv('HORNERO_PACMAN_CONF', conf_path, true)
	os.setenv('HORNERO_CACHYOS_PACMAN_DROPIN', dropin_path, true)
	os.setenv('HORNERO_CACHYOS_MIRRORLIST', mirror_path, true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(root, 'nonexistent.lck'), true)
	os.setenv('HORNERO_DF_BIN', '/nonexistent-df', true)
	defer {
		os.setenv('PATH', saved_path, true)
		for k, v in {
			'HORNERO_PKEXEC_BIN':            saved_pkexec
			'HORNERO_PACMAN_BIN':            saved_pacman
			'HORNERO_PACMAN_CONF':           saved_conf
			'HORNERO_CACHYOS_PACMAN_DROPIN': saved_dropin
			'HORNERO_CACHYOS_MIRRORLIST':    saved_mirror
			'HORNERO_PACMAN_LOCK':           saved_lock
			'HORNERO_DF_BIN':                saved_df
		} {
			if v.len == 0 {
				os.unsetenv(k)
			} else {
				os.setenv(k, v, true)
			}
		}
		os.rmdir_all(root) or {}
	}

	global_sig, sections := parse_pacman_conf(sample_pacman_conf())
	probe := RepoProbe{
		pacman_conf_path:      conf_path
		global_sig_level:      global_sig
		sections:              sections
		cpu_isa_tiers:         ['x86-64', 'x86-64-v2', 'x86-64-v3']
		cachyos_keyring_ready: false
	}
	res := repo_apply_report_from(probe, RepoOptions{
		action: 'apply'
		target: 'level1'
		isa:    'auto'
		yes:    true
	})
	assert res.ok, res.message
	assert os.is_file(dropin_path)
	assert os.is_file(mirror_path)
	mirror_body := os.read_file(mirror_path) or { '' }
	assert mirror_body.contains(r'/$arch/$repo')
	conf_after := os.read_file(conf_path) or { '' }
	assert conf_after.contains('Include = ${dropin_path}')
	log_body := os.read_file(log_path) or { '' }
	assert log_body.contains('pacman-key --recv-keys ${cachyos_signing_key_id}')
	assert log_body.contains('pacman-key --finger ${cachyos_signing_key_id}')
	assert log_body.contains('pacman-key --lsign-key ${cachyos_signing_key_id}')
	assert log_body.contains('pacman -Syu --needed cachyos-keyring cachyos-mirrorlist')

	// Remove provider via pkexec removes drop-in, cleans pacman.conf, removes cachy pkgs, and runs -Syu.
	rm_res := repo_remove_provider_report_from(RepoProbe{
		running_kernel_pkgbase: 'linux'
		installed_kernels:      ['linux', 'linux-cachyos']
	}, RepoOptions{
		action: 'remove-provider'
		target: 'cachyos'
		yes:    true
	})
	assert rm_res.ok, rm_res.message
	assert !os.is_file(dropin_path)
	conf_cleaned := os.read_file(conf_path) or { '' }
	assert !conf_cleaned.contains(dropin_path)
	log_after_rm := os.read_file(log_path) or { '' }
	assert log_after_rm.contains('pacman -Rns --noconfirm linux-cachyos')
	assert log_after_rm.contains('pacman -Syu')
}
