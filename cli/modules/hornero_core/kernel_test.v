module hornero_core

import os

fn kernel_test_save_env(keys []string) map[string]string {
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
	}
	return saved
}

fn kernel_test_restore_env(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_kernel_catalogue_includes_arch_and_cachyos_providers() {
	cat := kernel_catalogue()
	ids := cat.map(it.id)
	for expected in ['linux', 'linux-lts', 'linux-zen', 'linux-hardened', 'linux-cachyos',
		'linux-cachyos-lts', 'linux-cachyos-bore', 'linux-cachyos-hardened', 'linux-cachyos-eac'] {
		assert expected in ids, 'missing kernel ${expected}'
	}
	defaults := cat.filter(it.is_default)
	assert defaults.len == 1 && defaults[0].id == 'linux'
	eac := find_kernel_entry('linux-cachyos-eac') or {
		assert false
		return
	}
	assert eac.provider == 'cachyos'
	assert eac.eac_signed
	assert eac.sched_ext
	assert eac.repository_level == 1
}

fn test_kernel_remove_safety_guards_block_running_and_last_kernel() {
	dual := KernelProbe{
		running_pkgbase:   'linux'
		installed_kernels: ['linux', 'linux-lts']
		bootloader:        'systemd-boot'
	}
	// Cannot remove running kernel.
	rm_running := kernel_remove_report_from(dual, KernelOptions{
		action: 'remove'
		target: 'linux'
		yes:    true
	})
	assert !rm_running.ok
	assert rm_running.data['error_code'] == 'kernel.remove_unsafe'
	assert rm_running.data['reason'] == 'running_kernel'

	// Cannot remove last bootable kernel.
	single := KernelProbe{
		running_pkgbase:   'linux-lts'
		installed_kernels: ['linux']
		bootloader:        'grub'
	}
	rm_last := kernel_remove_report_from(single, KernelOptions{
		action: 'remove'
		target: 'linux'
		yes:    true
	})
	assert !rm_last.ok
	assert rm_last.data['error_code'] == 'kernel.remove_unsafe'
	assert rm_last.data['reason'] == 'last_bootable_kernel'

	// Can dry-run remove non-running fallback kernel when >= 2 installed.
	rm_ok := kernel_remove_report_from(dual, KernelOptions{
		action:  'remove'
		target:  'linux-lts'
		dry_run: true
	})
	assert rm_ok.ok
	assert rm_ok.data['dry_run'] == 'true'
}

fn test_kernel_plan_install_checks_provider_nvidia_coherence_and_esp() {
	arch_only := KernelProbe{
		running_pkgbase:       'linux'
		installed_kernels:     ['linux', 'linux-lts']
		bootloader:            'systemd-boot'
		esp_free_kb:           500 * 1024
		has_nvidia:            true
		nvidia_module_version: '590.44'
		nvidia_utils_version:  '590.44'
		cachyos_repo_enabled:  false
		recovery_mode:         'snapper-systemd-boot'
	}
	// CachyOS kernel refuses without CachyOS Level 1 repo enabled.
	blocked := kernel_plan_report_from(arch_only, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  'linux-cachyos-eac'
	})
	assert !blocked.ok
	assert blocked.data['error_code'] == 'kernel.provider_not_enabled'

	// With CachyOS enabled, EAC plan succeeds and includes signed boot artifacts + coherent NVIDIA module.
	with_cachy := KernelProbe{
		...arch_only
		cachyos_repo_enabled: true
	}
	eac_plan := kernel_plan_report_from(with_cachy, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  'linux-cachyos-eac'
	})
	assert eac_plan.ok
	assert eac_plan.data['eac_signed'] == 'true'
	assert eac_plan.data['packages'].contains('linux-cachyos-eac-nvidia-open')
	assert eac_plan.data['packages'].contains('systemd-boot-cachyos-signed')
	assert eac_plan.data['command_line'].contains('-Syu')

	// NVIDIA ABI skew fails closed.
	skew := KernelProbe{
		...with_cachy
		nvidia_module_version: '580.12'
		nvidia_utils_version:  '590.44'
	}
	skew_plan := kernel_plan_report_from(skew, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  'linux-cachyos'
	})
	assert !skew_plan.ok
	assert skew_plan.data['error_code'] == 'kernel.nvidia_abi_skew'

	// Full ESP fails closed.
	full_esp := KernelProbe{
		...with_cachy
		esp_free_kb: 16 * 1024
	}
	esp_plan := kernel_plan_report_from(full_esp, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  'linux-cachyos'
	})
	assert !esp_plan.ok
	assert esp_plan.data['error_code'] == 'kernel.esp_full'
}

fn test_kernel_migrate_preserves_colibri_udev_encrypt_hooks() {
	colibri_like := KernelProbe{
		running_pkgbase:      'linux'
		installed_kernels:    ['linux', 'linux-lts']
		bootloader:           'systemd-boot'
		mkinitcpio_hooks:     ['base', 'udev', 'autodetect', 'microcode', 'modconf', 'kms', 'keyboard',
			'keymap', 'consolefont', 'block', 'encrypt', 'filesystems', 'fsck']
		cachyos_repo_enabled: false
		recovery_mode:        'degraded'
	}
	res := kernel_migrate_report_from(colibri_like, KernelOptions{
		action:  'migrate'
		target:  'linux-cachyos'
		dry_run: true
	})
	assert res.ok
	assert res.data['initramfs_style'] == 'udev+encrypt (preserved)'
	assert res.data['arch_fallback'] == 'true'
	assert res.data['steps'].contains('horneroctl repo apply level1 --yes')
}

fn test_kernel_f2_nvidia_utils_probe_f7_switch_resolution_and_json_fields() {
	// F2: parse_pacman_pkg_version & /usr/lib/libGLX_nvidia.so.* fallback (never copies module_version).
	assert parse_pacman_pkg_version('nvidia-utils 620.73.04-1') == '620.73.04'
	assert parse_pacman_pkg_version('') == ''

	root := os.join_path(os.temp_dir(), 'hornero-kernel-f2-f7-test-${os.getpid()}')
	boot_dir := os.join_path(root, 'boot')
	entries_dir := os.join_path(boot_dir, 'loader', 'entries')
	grub_dir := os.join_path(boot_dir, 'grub')
	usr_lib := os.join_path(root, 'usr_lib')
	bin_dir := os.join_path(root, 'bin')
	os.mkdir_all(entries_dir) or { assert false }
	os.mkdir_all(grub_dir) or { assert false }
	os.mkdir_all(usr_lib) or { assert false }
	os.mkdir_all(bin_dir) or { assert false }
	os.write_file(os.join_path(usr_lib, 'libGLX_nvidia.so.590.44'), '') or { assert false }

	saved_usr_lib := os.getenv('HORNERO_USR_LIB_DIR')
	saved_pac := os.getenv('HORNERO_PACMAN_BIN')
	saved_nv_ver := os.getenv('HORNERO_NVIDIA_UTILS_VERSION')
	saved_boot := os.getenv('HORNERO_BOOT_DIR')
	saved_grub_cfg := os.getenv('HORNERO_GRUB_CFG')
	saved_path := os.getenv('PATH')
	os.unsetenv('HORNERO_NVIDIA_UTILS_VERSION')
	os.setenv('HORNERO_PACMAN_BIN', '/nonexistent-pacman-test', true)
	os.setenv('HORNERO_USR_LIB_DIR', usr_lib, true)
	defer {
		os.setenv('PATH', saved_path, true)
		for k, v in {
			'HORNERO_USR_LIB_DIR':          saved_usr_lib
			'HORNERO_PACMAN_BIN':           saved_pac
			'HORNERO_NVIDIA_UTILS_VERSION': saved_nv_ver
			'HORNERO_BOOT_DIR':             saved_boot
			'HORNERO_GRUB_CFG':             saved_grub_cfg
		} {
			if v.len == 0 {
				os.unsetenv(k)
			} else {
				os.setenv(k, v, true)
			}
		}
		os.rmdir_all(root) or {}
	}
	assert probe_nvidia_utils_version() == '590.44'

	// F7: bootctl status fallback for default_boot_kernel.
	bc_status := '
System:
   Secure Boot: disabled
Default Boot Loader Entry:
         type: Boot Loader Specification Type #1 (.conf)
        title: Arch Linux (linux)
           id: 2026-03-23_23-50-09_linux.conf
'
	assert parse_bootctl_default_entry(bc_status) == '2026-03-23_23-50-09_linux.conf'

	// F7: Exact systemd-boot entry resolution (no *linux* glob collision).
	os.write_file(os.join_path(entries_dir, '2026-03-23_23-50-09_linux-lts.conf'), 'title Arch LTS\nlinux /vmlinuz-linux-lts\n') or {
		assert false
	}
	os.write_file(os.join_path(entries_dir, '2026-03-23_23-50-09_linux.conf'), 'title Arch Linux\nlinux /vmlinuz-linux\n') or {
		assert false
	}
	assert find_systemd_boot_entry_for_kernel(entries_dir, 'linux') == '2026-03-23_23-50-09_linux.conf'
	assert find_systemd_boot_entry_for_kernel(entries_dir, 'linux-lts') == '2026-03-23_23-50-09_linux-lts.conf'

	os.setenv('HORNERO_BOOT_DIR', boot_dir, true)
	sd_probe := KernelProbe{
		running_pkgbase:   'linux-lts'
		installed_kernels: ['linux', 'linux-lts']
		bootloader:        'systemd-boot'
		esp_free_kb:       757760
	}
	sd_plan := kernel_plan_report_from(sd_probe, KernelOptions{
		action:  'plan'
		plan_op: 'switch'
		target:  'linux'
	})
	assert sd_plan.ok
	assert sd_plan.data['boot_entry'] == '2026-03-23_23-50-09_linux.conf'
	assert !sd_plan.data['command_line'].contains('*linux*')
	assert sd_plan.data['headers'] == 'linux-headers'

	// F7: Exact GRUB menuentry resolution (does not match linux-lts for linux).
	grub_cfg := "
menuentry 'Arch Linux, with Linux linux-lts' --class arch {
	linux /vmlinuz-linux-lts root=UUID=1234 rw
}
menuentry 'Arch Linux, with Linux linux' --class arch {
	linux /vmlinuz-linux root=UUID=1234 rw
}
menuentry 'Arch Linux, with Linux linux (fallback initramfs)' --class arch {
	linux /vmlinuz-linux root=UUID=1234 rw
}
"
	assert find_grub_menuentry_for_kernel(grub_cfg, 'linux') == 'Arch Linux, with Linux linux'
	assert find_grub_menuentry_for_kernel(grub_cfg, 'linux-lts') == 'Arch Linux, with Linux linux-lts'
	grub_cfg_path := os.join_path(grub_dir, 'grub.cfg')
	os.write_file(grub_cfg_path, grub_cfg) or { assert false }
	os.setenv('HORNERO_GRUB_CFG', grub_cfg_path, true)
	grub_probe := KernelProbe{
		...sd_probe
		bootloader: 'grub'
	}
	grub_plan := kernel_plan_report_from(grub_probe, KernelOptions{
		action:  'plan'
		plan_op: 'switch'
		target:  'linux-lts'
	})
	assert grub_plan.ok
	assert grub_plan.data['boot_entry'] == 'Arch Linux, with Linux linux-lts'
	assert grub_plan.data['command_line'].contains('Arch Linux, with Linux linux-lts')

	// F3/JSON contract: kernel plan install exposes headers, esp_free_kb, esp_free_mib, esp_required_mib;
	// kernel status exposes eac_signed.
	inst_plan := kernel_plan_report_from(sd_probe, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  'linux-zen'
	})
	assert inst_plan.ok
	assert inst_plan.data['headers'] == 'linux-zen-headers'
	assert inst_plan.data['esp_free_kb'] == '757760'
	assert inst_plan.data['esp_free_mib'] == '740'
	assert inst_plan.data['esp_required_mib'] == '64'

	eac_st := kernel_status_report_from(KernelProbe{
		running_pkgbase:   'linux-cachyos-eac'
		installed_kernels: ['linux', 'linux-cachyos-eac']
		bootloader:        'systemd-boot'
	})
	assert eac_st.ok
	assert eac_st.data['eac_signed'] == 'true'

	std_st := kernel_status_report_from(sd_probe)
	assert std_st.ok
	assert std_st.data['eac_signed'] == 'false'
}

fn test_kernel_f3_migrate_executes_all_planned_steps() {
	root := os.join_path(os.temp_dir(), 'hornero-kernel-migrate-test-${os.getpid()}')
	bin_dir := os.join_path(root, 'bin')
	boot_dir := os.join_path(root, 'boot')
	grub_dir := os.join_path(boot_dir, 'grub')
	etc_dir := os.join_path(root, 'etc', 'pacman.d')
	os.mkdir_all(bin_dir) or { assert false }
	os.mkdir_all(grub_dir) or { assert false }
	os.mkdir_all(etc_dir) or { assert false }

	conf_path := os.join_path(root, 'etc', 'pacman.conf')
	dropin_path := os.join_path(etc_dir, 'hornero-cachyos.conf')
	mirror_path := os.join_path(etc_dir, 'cachyos-mirrorlist')
	log_path := os.join_path(root, 'migrate.log')
	os.write_file(conf_path, '[options]\nSigLevel = Required DatabaseOptional\n[core]\n[extra]\n') or {
		assert false
	}
	os.write_file(os.join_path(grub_dir, 'grub.cfg'), '# stub') or { assert false }

	pkexec_stub := os.join_path(bin_dir, 'pkexec')
	pacman_stub := os.join_path(bin_dir, 'pacman')
	mk_stub := os.join_path(bin_dir, 'mkinitcpio')
	grub_mk_stub := os.join_path(bin_dir, 'grub-mkconfig')
	os.write_file(pkexec_stub, '#!/bin/sh\nexec "\$@"\n') or { assert false }
	os.write_file(pacman_stub, '#!/bin/sh\necho "pacman \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	os.write_file(mk_stub, '#!/bin/sh\necho "mkinitcpio \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	os.write_file(grub_mk_stub, '#!/bin/sh\necho "grub-mkconfig \$*" >> "${log_path}"\nexit 0\n') or {
		assert false
	}
	for b in [pkexec_stub, pacman_stub, mk_stub, grub_mk_stub] {
		os.chmod(b, 0o755) or { assert false }
	}

	saved := kernel_test_save_env([
		'PATH',
		'HORNERO_PKEXEC_BIN',
		'HORNERO_PACMAN_BIN',
		'HORNERO_MKINITCPIO_BIN',
		'HORNERO_GRUB_MKCONFIG_BIN',
		'HORNERO_PACMAN_CONF',
		'HORNERO_CACHYOS_PACMAN_DROPIN',
		'HORNERO_CACHYOS_MIRRORLIST',
		'HORNERO_CACHYOS_KEYRING_INSTALLED',
		'HORNERO_PACMAN_LOCK',
		'HORNERO_DF_BIN',
		'HORNERO_BOOT_DIR',
	])
	os.setenv('PATH', '${bin_dir}:/usr/bin:/bin', true)
	os.setenv('HORNERO_PKEXEC_BIN', pkexec_stub, true)
	os.setenv('HORNERO_PACMAN_BIN', pacman_stub, true)
	os.setenv('HORNERO_MKINITCPIO_BIN', mk_stub, true)
	os.setenv('HORNERO_GRUB_MKCONFIG_BIN', grub_mk_stub, true)
	os.setenv('HORNERO_PACMAN_CONF', conf_path, true)
	os.setenv('HORNERO_CACHYOS_PACMAN_DROPIN', dropin_path, true)
	os.setenv('HORNERO_CACHYOS_MIRRORLIST', mirror_path, true)
	os.setenv('HORNERO_CACHYOS_KEYRING_INSTALLED', '1', true)
	os.setenv('HORNERO_PACMAN_LOCK', os.join_path(root, 'nonexistent.lck'), true)
	os.setenv('HORNERO_DF_BIN', '/nonexistent-df', true)
	os.setenv('HORNERO_BOOT_DIR', boot_dir, true)
	defer {
		kernel_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}

	probe := KernelProbe{
		running_pkgbase:      'linux-zen'
		installed_kernels:    ['linux-zen']
		bootloader:           'grub'
		cachyos_repo_enabled: false
		mkinitcpio_hooks:     ['base', 'udev', 'encrypt', 'filesystems']
		recovery_mode:        'grub-btrfs'
		esp_free_kb:          512 * 1024
	}
	res := kernel_migrate_report_from(probe, KernelOptions{
		action:  'migrate'
		target:  'linux-cachyos'
		yes:     true
		dry_run: false
	})
	assert res.ok, res.message
	assert os.is_file(dropin_path)
	log_body := os.read_file(log_path) or { '' }
	assert log_body.contains('pacman -Syu --needed cachyos-keyring cachyos-mirrorlist')
	assert log_body.contains('pacman -Syu --needed linux-lts linux-lts-headers linux-cachyos linux-cachyos-headers')
	assert log_body.contains('mkinitcpio -P')
	assert log_body.contains('grub-mkconfig -o ${grub_dir}/grub.cfg')
}
