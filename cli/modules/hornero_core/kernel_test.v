module hornero_core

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
