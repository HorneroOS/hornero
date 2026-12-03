module hornero_core

import os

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

fn test_f1_separate_esp_efibootmgr_uefi_keys_tpm2_luks_pe_and_nvidia_drm_probes() {
	// 1. Separate-ESP dual-boot via efibootmgr output.
	efiboot_out := '
BootCurrent: 0002
Boot0002* Linux Boot Manager\tHD(1,GPT,97c0ef04-9d2e-4336-8d82-32c0b57fa068,0x800,0x200000)/\\EFI\\SYSTEMD\\SYSTEMD-BOOTX64.EFI
Boot0004  Windows Boot Manager\tHD(1,GPT,07e23e59-8ec4-48cf-84e5-7510763fd1e0,0x800,0xff800)/\\EFI\\MICROSOFT\\BOOT\\BOOTMGFW.EFI
'
	assert parse_efibootmgr_has_windows(efiboot_out)
	assert !parse_efibootmgr_has_windows('Boot0002* Linux Boot Manager')

	// 2. UEFI PK/KEK/db efivar key scanning + TPM2 PCR banks.
	root := os.join_path(os.temp_dir(), 'hornero-f1-test-${os.getpid()}')
	efivars := os.join_path(root, 'efivars')
	os.mkdir_all(efivars) or { assert false }
	defer {
		os.rmdir_all(root) or {}
	}
	mut db_bytes := [u8(7), 0, 0, 0]
	db_bytes << 'Microsoft Corporation UEFI CA 2011'.bytes()
	os.write_bytes(os.join_path(efivars, 'db-d719b2cb'), db_bytes) or { assert false }
	mut pk_bytes := [u8(7), 0, 0, 0]
	pk_bytes << 'ASUSTeK MotherBoard PK'.bytes()
	os.write_bytes(os.join_path(efivars, 'PK-8be4df61'), pk_bytes) or { assert false }
	has_ms, has_oem, has_user := probe_uefi_keys(efivars)
	assert has_ms
	assert has_oem
	assert !has_user

	assert parse_tpm2_pcr_banks('sha1: [ ]\nsha256: [ 0, 1, 2, 7, 11 ]\n')
	assert !parse_tpm2_pcr_banks('sha1: [ 0, 7 ]\nsha256: [ ]\n')

	// 3. LUKS2 cryptsetup luksDump & systemd-cryptenroll parsing (lockout vs safe vs unverified).
	luks_lockout := '
LUKS header information
Version:       \t2
Keyslots:
  1: luks2
Tokens:
  0: systemd-tpm2
\ttpm2-hash-pcrs:   7
\tKeyslot:    1
'
	pcr7_only, rec_only, ver_only := parse_luks_probe_output(luks_lockout, '')
	assert ver_only
	assert pcr7_only
	assert !rec_only

	luks_safe := '
LUKS header information
Version:       \t2
Keyslots:
  0: luks2
  1: luks2
Tokens:
  0: systemd-tpm2
\ttpm2-pcrs:        0+7
\tKeyslot:    1
'
	pcr7_ok, rec_ok, ver_ok := parse_luks_probe_output(luks_safe, '')
	assert ver_ok
	assert pcr7_ok
	assert rec_ok

	// Unprivileged / unreadable LUKS header must NOT fake recovery_slot_ok = true.
	pcr7_unver, rec_unver, ver_unver := parse_luks_probe_output('Device /dev/sdb2 does not exist or access denied.',
		'')
	assert !ver_unver
	assert !pcr7_unver
	assert !rec_unver
	unverified_luks := SecurityProbe{
		is_uefi:                   true
		tpm2_present:              true
		secure_boot_enabled:       true
		luks_encrypted:            true
		luks_tpm2_pcr7_bound:      false
		luks_recovery_slot_ok:     false
		eac_kernel_installed:      true
		running_kernel_pkgbase:    'linux-cachyos-eac'
		eac_signed_boot_installed: true
		eac_pe_sig_checked:        true
		eac_pe_sig_valid:          true
	}
	cls_unver := classify_security_state(unverified_luks)
	assert cls_unver.state == .unverified
	assert cls_unver.warnings.any(it.contains('LUKS2 keyslots could not be verified'))

	// 4. EAC PE signature parsing (fail-closed on unsigned or unchecked).
	chk_ok, sig_ok := parse_pe_sig_output('signature 1\nissuer= /CN=CachyOS\nsubject= /CN=CachyOS')
	assert chk_ok && sig_ok
	chk_bad, sig_bad := parse_pe_sig_output('No signature table present')
	assert chk_bad && !sig_bad
	bad_pe := SecurityProbe{
		is_uefi:                   true
		tpm2_present:              true
		secure_boot_enabled:       true
		eac_kernel_installed:      true
		running_kernel_pkgbase:    'linux-cachyos-eac'
		eac_signed_boot_installed: true
		eac_pe_sig_checked:        true
		eac_pe_sig_valid:          false
	}
	eac_fail := security_eac_check_report_from(bad_pe)
	assert !eac_fail.ok
	assert eac_fail.data['error_code'] == 'security.eac_signature_invalid'

	// 5. nvidia_drm sysfs parameters (modeset=Y, fbdev=Y) suppress false cmdline warnings.
	colibri_nv := SecurityProbe{
		is_uefi:               true
		tpm2_present:          true
		secure_boot_enabled:   false
		has_nvidia:            true
		nvidia_module_version: '620.73.04'
		nvidia_drm_modeset:    'Y'
		nvidia_drm_fbdev:      'Y'
		kernel_cmdline:        'initrd=\\initramfs-linux.img root=/dev/mapper/root rw'
	}
	cls_nv := classify_security_state(colibri_nv)
	assert !cls_nv.warnings.any(it.contains('nvidia_drm'))
}
