module hornero_core

fn test_security_classification_states_and_strict_no_resign() {
	// BIOS -> unsupported
	bios := SecurityProbe{
		is_uefi: false
	}
	assert classify_security_state(bios).state == .unsupported

	// UEFI without TPM2 -> firmware-action
	no_tpm := SecurityProbe{
		is_uefi:      true
		tpm2_present: false
	}
	assert classify_security_state(no_tpm).state == .firmware_action

	// UEFI + TPM2 + Secure Boot off -> firmware-action
	sb_off := SecurityProbe{
		is_uefi:             true
		tpm2_present:        true
		secure_boot_enabled: false
	}
	assert classify_security_state(sb_off).state == .firmware_action

	// Strict No-Resign: sbctl auto-sign DB containing linux-cachyos-eac fails closed.
	sbctl_bad := SecurityProbe{
		is_uefi:              true
		tpm2_present:         true
		secure_boot_enabled:  true
		sbctl_autosign_files: ['/boot/vmlinuz-linux-cachyos-eac']
	}
	cls_bad := classify_security_state(sbctl_bad)
	assert cls_bad.state == .unverified
	assert cls_bad.sbctl_violation
	eac_res := security_eac_check_report_from(sbctl_bad)
	assert !eac_res.ok
	assert eac_res.data['error_code'] == 'security.eac_resign_forbidden'

	// LUKS PCR7 bound without recovery slot fails closed.
	pcr7_risk := SecurityProbe{
		is_uefi:               true
		tpm2_present:          true
		secure_boot_enabled:   true
		luks_encrypted:        true
		luks_tpm2_pcr7_bound:  true
		luks_recovery_slot_ok: false
	}
	cls_pcr7 := classify_security_state(pcr7_risk)
	assert !cls_pcr7.luks_pcr7_safe
	plan_pcr7 := security_plan_report_from(pcr7_risk, SecurityOptions{
		action: 'plan'
		mode:   'eac'
	})
	assert !plan_pcr7.ok
	assert plan_pcr7.data['error_code'] == 'security.luks_pcr7_lockout_risk'

	// Installed EAC kernel while running another kernel -> reboot-required.
	reboot_needed := SecurityProbe{
		is_uefi:                   true
		tpm2_present:              true
		secure_boot_enabled:       true
		eac_kernel_installed:      true
		running_kernel_pkgbase:    'linux'
		eac_signed_boot_installed: true
		eac_pe_sig_valid:          true
	}
	assert classify_security_state(reboot_needed).state == .reboot_required

	// Running EAC kernel with Secure Boot + TPM2 + signed boot -> ready.
	ready_probe := SecurityProbe{
		...reboot_needed
		running_kernel_pkgbase: 'linux-cachyos-eac'
		windows_dual_boot:      true
		luks_encrypted:         true
		luks_tpm2_pcr7_bound:   true
		luks_recovery_slot_ok:  true
	}
	cls_ready := classify_security_state(ready_probe)
	assert cls_ready.state == .ready
	assert cls_ready.eac_ready
	assert 'Windows Boot Manager' in cls_ready.preserved_entities
}

fn test_asus_rog_strix_g16_blackwell_floor_and_boot_eac_plan() {
	g16_old_driver := SecurityProbe{
		is_uefi:               true
		tpm2_present:          true
		secure_boot_enabled:   true
		dmi_vendor:            'ASUSTeK COMPUTER INC.'
		dmi_product:           'ROG Strix G16 G615LR'
		has_nvidia:            true
		nvidia_module_version: '550.54'
	}
	cls := classify_security_state(g16_old_driver)
	assert !cls.blackwell_ok
	assert cls.state == .unverified

	boot_plan := boot_eac_plan_report_from(SecurityProbe{
		is_uefi:               true
		tpm2_present:          true
		secure_boot_enabled:   true
		luks_encrypted:        true
		luks_tpm2_pcr7_bound:  true
		luks_recovery_slot_ok: true
		windows_dual_boot:     true
		bootloader:            'systemd-boot'
	}, BootOptions{
		action:  'eac-plan'
		dry_run: true
	})
	assert boot_plan.ok
	assert boot_plan.data['chainload_grub'] == 'false'
	assert boot_plan.data['preserves_bootx64'] == 'true'
	assert boot_plan.data['isolated_efi'] == '/boot/EFI/hornero-eac/systemd-bootx64.efi'
}
