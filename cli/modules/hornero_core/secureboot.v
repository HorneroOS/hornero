module hornero_core

import os
import x.json2

// Read-only Secure Boot, TPM 2.0, LUKS PCR 7, and CachyOS EAC Linux v2
// diagnostics and authorization-gated boot planning (`horneroctl security`,
// `horneroctl boot`).
//
// Hard Safety Prohibitions:
// - NEVER clears the TPM (`tpm2_clear`).
// - NEVER wipes or blindly replaces firmware PK/KEK/db keys (always preserves
//   Microsoft UEFI CA, OEM/ASUS keys, and user keys).
// - Strict No-Resign Policy: NEVER re-signs, strips, or registers
//   `linux-cachyos-eac`, `systemd-boot-cachyos-signed`, or EAC modules in
//   `sbctl` auto-signing databases; fails closed if detected.
// - NEVER chainloads `systemd-boot-cachyos-signed` from unsigned GRUB and
//   NEVER overwrites `/boot/EFI/BOOT/BOOTX64.EFI`, GRUB, or Windows Boot Manager.

pub enum SecurityReadinessState {
	ready
	unsupported
	firmware_action
	reboot_required
	unverified
}

pub fn (s SecurityReadinessState) str() string {
	return match s {
		.ready { 'ready' }
		.unsupported { 'unsupported' }
		.firmware_action { 'firmware-action' }
		.reboot_required { 'reboot-required' }
		.unverified { 'unverified' }
	}
}

pub const blackwell_min_nvidia_major = 570

pub struct SecurityProbe {
pub:
	is_uefi                   bool
	secure_boot_enabled       bool
	setup_mode                bool
	has_microsoft_ca          bool
	has_oem_keys              bool
	has_user_keys             bool
	tpm2_present              bool
	tpm2_pcr_banks_ok         bool
	luks_encrypted            bool
	luks_tpm2_pcr7_bound      bool
	luks_recovery_slot_ok     bool
	windows_dual_boot         bool
	sbctl_installed           bool
	sbctl_autosign_files      []string
	eac_kernel_installed      bool
	running_kernel_pkgbase    string
	eac_signed_boot_installed bool
	eac_pe_sig_valid          bool
	eac_pe_sig_checked        bool
	bootloader                string // systemd-boot | grub | unknown
	esp_device                string
	esp_mount                 string
	dmi_vendor                string
	dmi_product               string
	has_nvidia                bool
	nvidia_module_version     string
	nvidia_drm_modeset        string
	nvidia_drm_fbdev          string
	kernel_cmdline            string
}

pub struct SecurityClassification {
pub:
	state              SecurityReadinessState
	eac_ready          bool
	sbctl_violation    bool
	luks_pcr7_safe     bool
	blackwell_ok       bool
	blockers           []string
	warnings           []string
	preserved_entities []string
}

pub struct SecurityOptions {
pub:
	action  string // status | probe | eac-check | plan
	mode    string // standard | eac | dual-boot
	dry_run bool
	yes     bool
}

pub struct BootOptions {
pub:
	action  string // status | entries | eac-plan
	dry_run bool
	yes     bool
}

fn read_efivar_bool(prefix string) (bool, bool) {
	dir := os.getenv_opt('HORNERO_EFIVARS_DIR') or { '/sys/firmware/efi/efivars' }
	for entry in os.ls(dir) or { []string{} } {
		if entry.starts_with(prefix + '-') {
			bytes := os.read_bytes(os.join_path(dir, entry)) or { continue }
			if bytes.len >= 5 {
				// First 4 bytes are UEFI variable attributes; byte 4 is value.
				return true, bytes[4] == 1
			}
		}
	}
	return false, false
}

fn parse_sbctl_files_db(raw string) []string {
	mut out := []string{}
	trimmed := raw.trim_space()
	if trimmed.len == 0 {
		return out
	}
	// sbctl >= 0.14 uses JSON map or array; older uses line-delimited paths.
	if trimmed.starts_with('{') {
		if decoded := json2.decode[map[string]json2.Any](trimmed) {
			for k, _ in decoded {
				out << k
			}
			return out
		}
	}
	for line in trimmed.split_into_lines() {
		l := line.trim_space()
		if l.len > 0 && !l.starts_with('#') {
			out << l
		}
	}
	return out
}

pub fn find_eac_sbctl_violations(files []string) []string {
	mut bad := []string{}
	for f in files {
		lower := f.to_lower()
		if lower.contains('cachyos-eac') || lower.contains('systemd-boot-cachyos-signed')
			|| lower.contains('hornero-eac') {
			bad << f
		}
	}
	return bad
}

pub fn parse_efibootmgr_has_windows(raw string) bool {
	lower := raw.to_lower()
	return lower.contains('windows boot manager') || lower.contains('bootmgfw.efi')
}

fn efivar_ascii_lower(bytes []u8) string {
	if bytes.len <= 4 {
		return ''
	}
	mut out := []u8{cap: bytes.len - 4}
	for b in bytes[4..] {
		if b >= 0x20 && b <= 0x7e {
			if b >= `A` && b <= `Z` {
				out << b + 32
			} else {
				out << b
			}
		}
	}
	return out.bytestr()
}

pub fn probe_uefi_keys(efivars_dir string) (bool, bool, bool) {
	mut has_ms := false
	mut has_oem := false
	mut has_user := false
	mut pk_nonempty := false
	mut pk_text := ''
	oem_markers := ['asus', 'asustek', 'dell', 'lenovo', 'hewlett', 'acer', 'msi', 'gigabyte',
		'american megatrends', 'oem']
	user_markers := ['sbctl', 'hornero', 'cachyos', 'user']
	for entry in os.ls(efivars_dir) or { []string{} } {
		if !(entry.starts_with('db-') || entry.starts_with('KEK-') || entry.starts_with('PK-')) {
			continue
		}
		bytes := os.read_bytes(os.join_path(efivars_dir, entry)) or { continue }
		if bytes.len <= 4 {
			continue
		}
		text := efivar_ascii_lower(bytes)
		if entry.starts_with('PK-') {
			pk_nonempty = true
			pk_text = text
		}
		if (entry.starts_with('db-') || entry.starts_with('KEK-'))
			&& (text.contains('microsoft') || text.contains('windows')) {
			has_ms = true
		}
		for m in oem_markers {
			if text.contains(m) {
				has_oem = true
				break
			}
		}
		for u in user_markers {
			if text.contains(u) {
				has_user = true
				break
			}
		}
	}
	if pk_nonempty && !has_oem && !pk_text.contains('sbctl') && !pk_text.contains('hornero') {
		has_oem = true
	}
	return has_ms, has_oem, has_user
}

pub fn parse_tpm2_pcr_banks(raw string) bool {
	mut in_sha256 := false
	for raw_line in raw.split_into_lines() {
		line := raw_line.trim_space().to_lower()
		if line.starts_with('sha256:') {
			in_sha256 = true
			rest := line.all_after(':').trim_space()
			for tok in rest.replace(',', ' ').replace('[', ' ').replace(']', ' ').fields() {
				if tok == '7' {
					return true
				}
			}
			continue
		}
		if in_sha256 {
			if line.contains(':') && !line.starts_with('-') {
				in_sha256 = false
				continue
			}
			cleaned := line.trim_left('- ').trim_space()
			if cleaned == '7' {
				return true
			}
		}
	}
	return false
}

fn probe_tpm2_pcr_banks(tpm_present bool) bool {
	if !tpm_present {
		return false
	}
	getcap_override := os.getenv('HORNERO_TPM2_GETCAP_OUTPUT')
	if getcap_override.len > 0 {
		return parse_tpm2_pcr_banks(getcap_override)
	}
	t2 := find_on_path('tpm2_getcap')
	if t2.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        t2
			args:        ['pcrs']
			timeout_sec: 2
		})
		if rep.ok && parse_tpm2_pcr_banks(rep.output) {
			return true
		}
	}
	pcr_dir := os.getenv_opt('HORNERO_TPM2_PCR_DIR') or { '/sys/class/tpm/tpm0/pcr-sha256' }
	return os.is_dir(pcr_dir) && os.is_file(os.join_path(pcr_dir, '7'))
}

fn normalize_luks_dev_spec(spec string) string {
	s := spec.trim_space()
	if s.starts_with('PARTUUID=') {
		return '/dev/disk/by-partuuid/' + s.all_after('PARTUUID=')
	}
	if s.starts_with('UUID=') {
		return '/dev/disk/by-uuid/' + s.all_after('UUID=')
	}
	if s.starts_with('PARTLABEL=') {
		return '/dev/disk/by-partlabel/' + s.all_after('PARTLABEL=')
	}
	if s.starts_with('LABEL=') {
		return '/dev/disk/by-label/' + s.all_after('LABEL=')
	}
	return s
}

pub fn extract_luks_devices(cmdline string, crypttab string) []string {
	mut devs := []string{}
	for tok in cmdline.fields() {
		if tok.starts_with('cryptdevice=') {
			val := tok.all_after('cryptdevice=')
			dev_part := val.all_before(':')
			dev := normalize_luks_dev_spec(dev_part)
			if dev.len > 0 && dev !in devs {
				devs << dev
			}
		} else if tok.starts_with('rd.luks.name=') {
			val := tok.all_after('rd.luks.name=')
			uuid := val.all_before('=')
			if uuid.len > 0 {
				dev := '/dev/disk/by-uuid/${uuid}'
				if dev !in devs {
					devs << dev
				}
			}
		} else if tok.starts_with('rd.luks.uuid=') {
			uuid := tok.all_after('rd.luks.uuid=')
			if uuid.len > 0 {
				dev := '/dev/disk/by-uuid/${uuid}'
				if dev !in devs {
					devs << dev
				}
			}
		}
	}
	if devs.len == 0 {
		for raw_line in crypttab.split_into_lines() {
			line := raw_line.split('#')[0].trim_space()
			if line.len == 0 {
				continue
			}
			fields := line.fields()
			if fields.len >= 2 {
				dev := normalize_luks_dev_spec(fields[1])
				if dev.len > 0 && dev !in devs {
					devs << dev
				}
			}
		}
	}
	return devs
}

fn pcr_list_has_7(raw string) bool {
	cleaned := raw.replace('+', ' ').replace(',', ' ')
	for tok in cleaned.fields() {
		if tok == '7' {
			return true
		}
	}
	return false
}

// parse_luks_probe_output inspects `cryptsetup luksDump` and `systemd-cryptenroll`
// output to determine (tpm2_pcr7_bound, recovery_slot_ok, verified).
pub fn parse_luks_probe_output(luks_dump string, cryptenroll_out string) (bool, bool, bool) {
	mut pcr7_bound := false
	mut recovery_ok := false
	mut verified := false

	mut section := ''
	mut active_keyslots := []string{}
	mut tpm2_keyslots := []string{}
	mut cur_token_type := ''

	for raw_line in luks_dump.split_into_lines() {
		trimmed := raw_line.trim_space()
		if trimmed.len == 0 {
			continue
		}
		if !raw_line.starts_with(' ') && !raw_line.starts_with('\t') && trimmed.ends_with(':') {
			section = trimmed[..trimmed.len - 1].to_lower()
			cur_token_type = ''
			continue
		}
		if section == 'keyslots' {
			if trimmed.contains(':') {
				slot_id := trimmed.all_before(':').trim_space()
				rest := trimmed.all_after(':').trim_space().to_lower()
				if slot_id.len > 0 && slot_id[0].is_digit()
					&& (rest.starts_with('luks2') || rest.contains('enabled')) {
					if slot_id !in active_keyslots {
						active_keyslots << slot_id
					}
				}
			}
		} else if section == 'tokens' {
			if trimmed.contains(':') {
				lhs := trimmed.all_before(':').trim_space()
				rhs := trimmed.all_after(':').trim_space().to_lower()
				if lhs.len > 0 && lhs[0].is_digit() {
					cur_token_type = rhs
					if cur_token_type.contains('recovery') || cur_token_type.contains('password') {
						recovery_ok = true
					}
				} else if cur_token_type.contains('tpm2') {
					if lhs.to_lower() in ['tpm2-pcrs', 'tpm2-hash-pcrs'] && pcr_list_has_7(rhs) {
						pcr7_bound = true
					} else if lhs.to_lower() == 'keyslot' {
						for s in rhs.fields() {
							if s !in tpm2_keyslots {
								tpm2_keyslots << s
							}
						}
					}
				}
			}
		}
	}

	if active_keyslots.len > 0 {
		verified = true
		for s in active_keyslots {
			if s !in tpm2_keyslots {
				recovery_ok = true
				break
			}
		}
	}

	for raw_line in cryptenroll_out.split_into_lines() {
		fields := raw_line.trim_space().to_lower().fields()
		if fields.len >= 2 && fields[0][0].is_digit() {
			verified = true
			slot_type := fields[1]
			if slot_type in ['password', 'recovery', 'pkcs11', 'fido2'] {
				recovery_ok = true
			}
			if slot_type == 'tpm2' && raw_line.to_lower().contains('pcr') && pcr_list_has_7(raw_line) {
				pcr7_bound = true
			}
		}
	}

	return pcr7_bound, recovery_ok, verified
}

fn probe_luks_security(luks_enc bool, cmdline string, crypttab string) (bool, bool) {
	if !luks_enc {
		return false, true
	}
	dump_override := os.getenv('HORNERO_LUKS_DUMP_OUTPUT')
	enroll_override := os.getenv('HORNERO_CRYPTENROLL_OUTPUT')
	if dump_override.len > 0 || enroll_override.len > 0 {
		pcr7, rec_ok, verified := parse_luks_probe_output(dump_override, enroll_override)
		if !verified {
			return false, false
		}
		return pcr7, rec_ok
	}
	devs := extract_luks_devices(cmdline, crypttab)
	if devs.len == 0 {
		return false, false
	}
	cryptsetup_bin := find_on_path('cryptsetup')
	cryptenroll_bin := find_on_path('systemd-cryptenroll')
	mut any_verified := false
	mut any_pcr7 := false
	mut all_verified_have_recovery := true
	for dev in devs {
		mut dump_out := ''
		if cryptsetup_bin.len > 0 {
			rep := run_exec(ExecSpec{
				prog:        cryptsetup_bin
				args:        ['luksDump', dev]
				timeout_sec: 2
			})
			if rep.ok {
				dump_out = rep.output
			}
		}
		mut enroll_out := ''
		if cryptenroll_bin.len > 0 {
			rep := run_exec(ExecSpec{
				prog:        cryptenroll_bin
				args:        [dev]
				timeout_sec: 2
			})
			if rep.ok {
				enroll_out = rep.output
			}
		}
		pcr7, rec_ok, verified := parse_luks_probe_output(dump_out, enroll_out)
		if verified {
			any_verified = true
			if pcr7 {
				any_pcr7 = true
			}
			if !rec_ok {
				all_verified_have_recovery = false
			}
		}
	}
	if !any_verified {
		return false, false
	}
	return any_pcr7, all_verified_have_recovery
}

pub fn parse_pe_sig_output(output string) (bool, bool) {
	lower := output.to_lower().trim_space()
	if lower.len == 0 {
		return false, false
	}
	if lower.contains('no signature table present') || lower.contains('no signatures found')
		|| lower.contains('image not signed') {
		return true, false
	}
	if lower.contains('signature 1') || lower.contains('subject=') || lower.contains('issuer=')
		|| lower.contains('certificate address') || lower.contains('common name') {
		return true, true
	}
	return false, false
}

fn probe_eac_pe_signature(boot_dir string) (bool, bool, bool) {
	raw_paths := os.getenv('HORNERO_EAC_EFI_PATHS')
	candidates := if raw_paths.len > 0 {
		raw_paths.split(':').filter(it.len > 0)
	} else {
		['/usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed', os.join_path(boot_dir,
			'EFI', 'hornero-eac', 'systemd-bootx64.efi')]
	}
	mut existing := []string{}
	for c in candidates {
		if os.is_file(c) {
			existing << c
		}
	}
	eac_boot_bin := existing.len > 0
	sb_override := os.getenv('HORNERO_SBVERIFY_OUTPUT')
	pe_override := os.getenv('HORNERO_PESIGN_OUTPUT')
	if sb_override.len > 0 {
		checked, valid := parse_pe_sig_output(sb_override)
		return eac_boot_bin, checked, valid
	}
	if pe_override.len > 0 {
		checked, valid := parse_pe_sig_output(pe_override)
		return eac_boot_bin, checked, valid
	}
	if !eac_boot_bin {
		return false, false, false
	}
	sbverify_bin := find_on_path('sbverify')
	if sbverify_bin.len > 0 {
		mut all_checked := true
		mut all_valid := true
		for p in existing {
			rep := run_exec(ExecSpec{
				prog:        sbverify_bin
				args:        ['--list', p]
				timeout_sec: 2
			})
			checked, valid := parse_pe_sig_output(rep.output)
			if !checked {
				all_checked = false
				all_valid = false
				break
			}
			if !valid {
				all_valid = false
			}
		}
		if all_checked {
			return true, true, all_valid
		}
	}
	pesign_bin := find_on_path('pesign')
	if pesign_bin.len > 0 {
		mut all_checked := true
		mut all_valid := true
		for p in existing {
			rep := run_exec(ExecSpec{
				prog:        pesign_bin
				args:        ['-S', '-i', p]
				timeout_sec: 2
			})
			checked, valid := parse_pe_sig_output(rep.output)
			if !checked {
				all_checked = false
				all_valid = false
				break
			}
			if !valid {
				all_valid = false
			}
		}
		if all_checked {
			return true, true, all_valid
		}
	}
	return true, false, false
}

pub fn probe_security_state() SecurityProbe {
	efi_dir := os.getenv_opt('HORNERO_EFI_DIR') or { '/sys/firmware/efi' }
	is_uefi := os.is_dir(efi_dir)
	sb_found, sb_on := read_efivar_bool('SecureBoot')
	sm_found, sm_on := read_efivar_bool('SetupMode')
	_ = sb_found
	_ = sm_found

	efivars_dir := os.getenv_opt('HORNERO_EFIVARS_DIR') or { '/sys/firmware/efi/efivars' }
	has_ms_ca, has_oem, has_user := if is_uefi {
		probe_uefi_keys(efivars_dir)
	} else {
		false, false, false
	}

	tpm_dev := os.getenv_opt('HORNERO_TPM_DEV') or { '/dev/tpmrm0' }
	tpm_present := os.exists(tpm_dev) || os.exists('/dev/tpm0')
	pcr_banks_ok := probe_tpm2_pcr_banks(tpm_present)

	boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
	mut win_dual := os.is_file(os.join_path(boot_dir, 'EFI', 'Microsoft', 'Boot', 'bootmgfw.efi'))
	if !win_dual {
		mut efi_out := os.getenv('HORNERO_EFIBOOTMGR_OUTPUT')
		if efi_out.len == 0 {
			ebm := find_on_path('efibootmgr')
			if ebm.len > 0 {
				rep := run_exec(ExecSpec{
					prog:        ebm
					timeout_sec: 2
				})
				if rep.ok {
					efi_out = rep.output
				}
			}
		}
		if parse_efibootmgr_has_windows(efi_out) {
			win_dual = true
		}
	}

	sbctl_db_path := os.getenv_opt('HORNERO_SBCTL_FILES_DB') or { '/usr/share/secureboot/files.db' }
	mut sbctl_files := []string{}
	if os.is_file(sbctl_db_path) {
		sbctl_files = parse_sbctl_files_db(os.read_file(sbctl_db_path) or { '' })
	}

	cmdline := (os.read_file('/proc/cmdline') or { '' }).trim_space()
	crypttab := os.read_file('/etc/crypttab') or { '' }
	luks_enc := cmdline.contains('cryptdevice=') || cmdline.contains('rd.luks.')
		|| crypttab.trim_space().len > 0
	luks_pcr7, luks_rec_ok := probe_luks_security(luks_enc, cmdline, crypttab)

	kp := probe_kernel_state()
	eac_installed := 'linux-cachyos-eac' in kp.installed_kernels
	eac_boot_bin, eac_sig_checked, eac_sig_valid := probe_eac_pe_signature(boot_dir)

	dmi_vendor := (os.read_file('/sys/class/dmi/id/sys_vendor') or { '' }).trim_space()
	dmi_product := (os.read_file('/sys/class/dmi/id/product_name') or { '' }).trim_space()
	nv_params_dir := os.getenv_opt('HORNERO_NVIDIA_DRM_PARAMS_DIR') or {
		'/sys/module/nvidia_drm/parameters'
	}
	nv_modeset := (os.read_file(os.join_path(nv_params_dir, 'modeset')) or { '' }).trim_space()
	nv_fbdev := (os.read_file(os.join_path(nv_params_dir, 'fbdev')) or { '' }).trim_space()

	return SecurityProbe{
		is_uefi:                   is_uefi
		secure_boot_enabled:       sb_on
		setup_mode:                sm_on
		has_microsoft_ca:          has_ms_ca
		has_oem_keys:              has_oem
		has_user_keys:             has_user
		tpm2_present:              tpm_present
		tpm2_pcr_banks_ok:         pcr_banks_ok
		luks_encrypted:            luks_enc
		luks_tpm2_pcr7_bound:      luks_pcr7
		luks_recovery_slot_ok:     luks_rec_ok
		windows_dual_boot:         win_dual
		sbctl_installed:           find_on_path('sbctl').len > 0
		sbctl_autosign_files:      sbctl_files
		eac_kernel_installed:      eac_installed
		running_kernel_pkgbase:    kp.running_pkgbase
		eac_signed_boot_installed: eac_boot_bin
		eac_pe_sig_valid:          eac_sig_valid
		eac_pe_sig_checked:        eac_sig_checked
		bootloader:                kp.bootloader
		esp_mount:                 boot_dir
		dmi_vendor:                dmi_vendor
		dmi_product:               dmi_product
		has_nvidia:                kp.has_nvidia
		nvidia_module_version:     kp.nvidia_module_version
		nvidia_drm_modeset:        nv_modeset
		nvidia_drm_fbdev:          nv_fbdev
		kernel_cmdline:            cmdline
	}
}

pub fn classify_security_state(p SecurityProbe) SecurityClassification {
	mut blockers := []string{}
	mut warnings := []string{}
	mut preserved := ['Microsoft UEFI CA', 'OEM/Firmware keys', 'User keys']
	if p.windows_dual_boot {
		preserved << 'Windows Boot Manager'
	}
	if p.luks_encrypted {
		preserved << 'LUKS recovery key slot'
	}

	sbctl_bad := find_eac_sbctl_violations(p.sbctl_autosign_files)
	sbctl_violation := sbctl_bad.len > 0
	if sbctl_violation {
		blockers << 'STRICT NO-RESIGN VIOLATION: EAC artifact(s) found in sbctl auto-sign database (${sbctl_bad.join(', ')}); remove them immediately and reinstall upstream signed packages'
	}

	luks_pcr7_safe := !(p.luks_tpm2_pcr7_bound && !p.luks_recovery_slot_ok)
	if !luks_pcr7_safe {
		blockers << 'LUKS2 TPM2 PCR 7 binding detected without verified fallback recovery key slot: enroll a recovery key (`systemd-cryptenroll --recovery-key`) before changing Secure Boot or bootloader binaries'
	} else if p.luks_encrypted && !p.luks_recovery_slot_ok {
		warnings << 'LUKS2 keyslots could not be verified unprivileged (run with sudo or check `cryptsetup luksDump` for a fallback recovery slot before changing Secure Boot keys)'
	}

	mut blackwell_ok := true
	is_asus_g16 := p.dmi_product.contains('G615') || p.dmi_product.contains('ROG Strix G16')
	if p.has_nvidia {
		major := p.nvidia_module_version.all_before('.').int()
		if is_asus_g16 && major > 0 && major < blackwell_min_nvidia_major {
			blackwell_ok = false
			blockers << 'ASUS ROG Strix G16 (RTX 5070 Ti Blackwell) requires nvidia-open >= ${blackwell_min_nvidia_major} (detected ${p.nvidia_module_version})'
		}
		modeset_ok := p.nvidia_drm_modeset == 'Y'
			|| p.kernel_cmdline.contains('nvidia_drm.modeset=1')
			|| p.kernel_cmdline.contains('nvidia-drm.modeset=1')
		fbdev_ok := p.nvidia_drm_fbdev == 'Y'
			|| p.kernel_cmdline.contains('nvidia_drm.fbdev=1')
			|| p.kernel_cmdline.contains('nvidia-drm.fbdev=1')
		if p.kernel_cmdline.len > 0 || p.nvidia_drm_modeset.len > 0 || p.nvidia_drm_fbdev.len > 0 {
			if !modeset_ok {
				warnings << 'nvidia_drm.modeset is not active (neither /sys/module/nvidia_drm/parameters/modeset=Y nor kernel cmdline nvidia_drm.modeset=1)'
			}
			if !fbdev_ok {
				warnings << 'nvidia_drm.fbdev is not active (neither /sys/module/nvidia_drm/parameters/fbdev=Y nor kernel cmdline nvidia_drm.fbdev=1; recommended for Wayland/hybrid Blackwell)'
			}
		}
	}

	if !p.is_uefi {
		blockers << 'system booted in legacy BIOS mode; UEFI required for Secure Boot & EAC Linux v2'
		return SecurityClassification{
			state:              .unsupported
			eac_ready:          false
			sbctl_violation:    sbctl_violation
			luks_pcr7_safe:     luks_pcr7_safe
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if !p.tpm2_present {
		blockers << 'TPM 2.0 device (/dev/tpmrm0) not detected or disabled in firmware'
		return SecurityClassification{
			state:              .firmware_action
			eac_ready:          false
			sbctl_violation:    sbctl_violation
			luks_pcr7_safe:     luks_pcr7_safe
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if sbctl_violation || !luks_pcr7_safe || !blackwell_ok {
		return SecurityClassification{
			state:              .unverified
			eac_ready:          false
			sbctl_violation:    sbctl_violation
			luks_pcr7_safe:     luks_pcr7_safe
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if p.setup_mode || !p.secure_boot_enabled {
		blockers << 'Secure Boot is disabled (or in SetupMode); firmware enrollment/activation required before EAC Linux v2 readiness'
		return SecurityClassification{
			state:              .firmware_action
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if p.eac_kernel_installed && p.running_kernel_pkgbase != 'linux-cachyos-eac' {
		warnings << 'linux-cachyos-eac is installed but currently running ${p.running_kernel_pkgbase}; reboot into the Competitive Gaming UEFI entry'
		return SecurityClassification{
			state:              .reboot_required
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if !p.eac_kernel_installed || !p.eac_signed_boot_installed {
		warnings << 'Secure Boot & TPM 2.0 are active; install linux-cachyos-eac and systemd-boot-cachyos-signed for EAC Linux v2'
		return SecurityClassification{
			state:              .unverified
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if p.eac_pe_sig_checked && !p.eac_pe_sig_valid {
		blockers << 'upstream PE/module signature verification failed for EAC boot artifacts (fail-closed)'
		return SecurityClassification{
			state:              .unverified
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if p.eac_signed_boot_installed && !p.eac_pe_sig_valid {
		warnings << 'EAC PE signature verification tool (sbverify/pesign) unavailable or signature unverified (fail-closed)'
		return SecurityClassification{
			state:              .unverified
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	if p.luks_encrypted && !p.luks_recovery_slot_ok {
		return SecurityClassification{
			state:              .unverified
			eac_ready:          false
			sbctl_violation:    false
			luks_pcr7_safe:     true
			blackwell_ok:       blackwell_ok
			blockers:           blockers
			warnings:           warnings
			preserved_entities: preserved
		}
	}
	return SecurityClassification{
		state:              .ready
		eac_ready:          true
		sbctl_violation:    false
		luks_pcr7_safe:     true
		blackwell_ok:       blackwell_ok
		blockers:           blockers
		warnings:           warnings
		preserved_entities: preserved
	}
}

pub fn security_status_report_from(p SecurityProbe) CommandResult {
	cls := classify_security_state(p)
	mut lines := [
		'status: ${cls.state.str()}',
		'uefi: ${p.is_uefi}, secure_boot: ${p.secure_boot_enabled}, setup_mode: ${p.setup_mode}',
		'uefi_keys: microsoft_ca=${p.has_microsoft_ca}, oem_keys=${p.has_oem_keys}, user_keys=${p.has_user_keys}',
		'tpm2: ${p.tpm2_present} (pcr_banks_ok=${p.tpm2_pcr_banks_ok})',
		'luks_encrypted: ${p.luks_encrypted}, pcr7_bound: ${p.luks_tpm2_pcr7_bound}, recovery_slot_ok: ${p.luks_recovery_slot_ok}, recovery_slot_safe: ${cls.luks_pcr7_safe}',
		'windows_dual_boot: ${p.windows_dual_boot}',
		'eac_kernel_installed: ${p.eac_kernel_installed}, running_pkgbase: ${p.running_kernel_pkgbase}, eac_signed_boot: ${p.eac_signed_boot_installed} (pe_sig_checked=${p.eac_pe_sig_checked}, pe_sig_valid=${p.eac_pe_sig_valid})',
		'sbctl_no_resign_ok: ${!cls.sbctl_violation}',
		'preserved: ${cls.preserved_entities.join(', ')}',
	]
	for b in cls.blockers {
		lines << 'blocker: ${b}'
	}
	for w in cls.warnings {
		lines << 'warning: ${w}'
	}
	return ok_result('security status', lines.join('\n'), {
		'status':                    cls.state.str()
		'eac_ready':                 cls.eac_ready.str()
		'is_uefi':                   p.is_uefi.str()
		'secure_boot_enabled':       p.secure_boot_enabled.str()
		'setup_mode':                p.setup_mode.str()
		'has_microsoft_ca':          p.has_microsoft_ca.str()
		'has_oem_keys':              p.has_oem_keys.str()
		'has_user_keys':             p.has_user_keys.str()
		'tpm2_present':              p.tpm2_present.str()
		'tpm2_pcr_banks_ok':         p.tpm2_pcr_banks_ok.str()
		'luks_encrypted':            p.luks_encrypted.str()
		'luks_tpm2_pcr7_bound':      p.luks_tpm2_pcr7_bound.str()
		'luks_recovery_slot_ok':     p.luks_recovery_slot_ok.str()
		'luks_pcr7_safe':            cls.luks_pcr7_safe.str()
		'windows_dual_boot':         p.windows_dual_boot.str()
		'sbctl_violation':           cls.sbctl_violation.str()
		'eac_kernel_installed':      p.eac_kernel_installed.str()
		'eac_signed_boot_installed': p.eac_signed_boot_installed.str()
		'eac_pe_sig_checked':        p.eac_pe_sig_checked.str()
		'eac_pe_sig_valid':          p.eac_pe_sig_valid.str()
		'blackwell_ok':              cls.blackwell_ok.str()
		'blockers':                  cls.blockers.join('; ')
		'warnings':                  cls.warnings.join('; ')
		'classification_json':       json2.encode(cls, escape_unicode: true)
	})
}

pub fn security_status_report() CommandResult {
	return security_status_report_from(probe_security_state())
}

pub fn security_eac_check_report_from(p SecurityProbe) CommandResult {
	cls := classify_security_state(p)
	if cls.sbctl_violation {
		return fail_result_data('security eac-check', cls.blockers.join('\n'), {
			'error_code': 'security.eac_resign_forbidden'
			'status':     cls.state.str()
			'eac_ready':  'false'
		})
	}
	if p.eac_pe_sig_checked && !p.eac_pe_sig_valid {
		return fail_result_data('security eac-check', cls.blockers.join('\n'), {
			'error_code': 'security.eac_signature_invalid'
			'status':     cls.state.str()
			'eac_ready':  'false'
		})
	}
	if p.eac_signed_boot_installed && !p.eac_pe_sig_valid {
		return fail_result_data('security eac-check', cls.warnings.join('\n'), {
			'error_code': 'security.eac_signature_unverified'
			'status':     cls.state.str()
			'eac_ready':  'false'
		})
	}
	return security_status_report_from(p)
}

pub fn security_eac_check_report() CommandResult {
	return security_eac_check_report_from(probe_security_state())
}

pub fn security_plan_report_from(p SecurityProbe, opts SecurityOptions) CommandResult {
	cmd := 'security plan'
	mode := if opts.mode.len > 0 { opts.mode } else { 'eac' }
	if mode !in ['standard', 'eac', 'dual-boot'] {
		return fail_result(cmd, 'unknown security plan mode: ${mode} (use standard|eac|dual-boot).\nExample: horneroctl security plan --mode eac')
	}
	cls := classify_security_state(p)
	if !p.is_uefi {
		return fail_result_data(cmd, 'cannot build Secure Boot plan: system booted in legacy BIOS mode',
			{
				'error_code': 'security.bios_unsupported'
				'status':     'unsupported'
			})
	}
	if cls.sbctl_violation {
		return fail_result_data(cmd, cls.blockers.join('\n'), {
			'error_code': 'security.eac_resign_forbidden'
		})
	}
	if !cls.luks_pcr7_safe {
		return fail_result_data(cmd, cls.blockers.join('\n'), {
			'error_code': 'security.luks_pcr7_lockout_risk'
		})
	}
	mut steps := []string{}
	if p.luks_encrypted {
		steps << 'verify LUKS2 recovery passphrase/key slot via `sudo cryptsetup luksDump <luks-part>` BEFORE touching Secure Boot keys'
	}
	steps << 'preserve existing Microsoft UEFI CA, OEM/ASUS firmware keys, user keys, and ${if p.windows_dual_boot {
		'Windows Boot Manager'
	} else {
		'standard boot paths'
	}} (NEVER run tpm2_clear or wipe PK/KEK/db)'
	if mode == 'eac' || mode == 'dual-boot' {
		steps << 'enable CachyOS Level 1 repo (`horneroctl repo apply level1 --yes`) and install `linux-cachyos-eac`, `cachyos-eac-signing-key`, `systemd-boot-cachyos-signed`'
		steps << 'enroll `cachyos-eac-signing-key` alongside Microsoft/OEM keys WITHOUT adding EAC binaries to sbctl auto-sign DB'
		steps << 'deploy isolated UEFI entry via `horneroctl boot eac-plan` (/boot/EFI/hornero-eac/systemd-bootx64.efi -> "HorneroOS Competitive Gaming (EAC Linux v2)")'
	}
	if !p.secure_boot_enabled {
		steps << 'reboot into UEFI firmware setup to confirm Secure Boot is Enabled after key verification'
	}
	lines := [
		'security plan (mode=${mode}, current_status=${cls.state.str()}, read-only plan — firmware mutations require explicit user authorization):',
		'  preserved: ${cls.preserved_entities.join(', ')}',
		'  steps:',
	]
	mut out_lines := lines.clone()
	for s in steps {
		out_lines << '    - ${s}'
	}
	return ok_result(cmd, out_lines.join('\n'), {
		'mode':               mode
		'status':             cls.state.str()
		'preserved_entities': cls.preserved_entities.join(',')
		'steps':              steps.join(' ; ')
		'never_clears_tpm':   'true'
		'no_resign_policy':   'true'
	})
}

pub fn security_plan_report(opts SecurityOptions) CommandResult {
	return security_plan_report_from(probe_security_state(), opts)
}

pub fn boot_status_report_from(p SecurityProbe) CommandResult {
	cls := classify_security_state(p)
	lines := [
		'bootloader: ${p.bootloader}',
		'uefi: ${p.is_uefi}',
		'secure_boot: ${p.secure_boot_enabled}',
		'windows_dual_boot: ${p.windows_dual_boot}',
		'running_pkgbase: ${p.running_kernel_pkgbase}',
		'eac_signed_boot_installed: ${p.eac_signed_boot_installed}',
		'eac_boot_entry_target: /boot/EFI/hornero-eac/systemd-bootx64.efi',
		'security_status: ${cls.state.str()}',
	]
	return ok_result('boot status', lines.join('\n'), {
		'bootloader':                p.bootloader
		'is_uefi':                   p.is_uefi.str()
		'secure_boot_enabled':       p.secure_boot_enabled.str()
		'windows_dual_boot':         p.windows_dual_boot.str()
		'running_pkgbase':           p.running_kernel_pkgbase
		'eac_signed_boot_installed': p.eac_signed_boot_installed.str()
		'eac_esp_path':              '/boot/EFI/hornero-eac/systemd-bootx64.efi'
		'eac_entry_label':           'HorneroOS Competitive Gaming (EAC Linux v2)'
		'security_status':           cls.state.str()
	})
}

pub fn boot_status_report() CommandResult {
	return boot_status_report_from(probe_security_state())
}

pub fn boot_entries_report() CommandResult {
	boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
	entries_dir := os.join_path(boot_dir, 'loader', 'entries')
	mut entries := os.ls(entries_dir) or { []string{} }
	entries.sort()
	mut lines := ['Boot loader entries (${entries_dir}):']
	if entries.len == 0 {
		lines << '  (none readable unprivileged or using GRUB / non-systemd-boot)'
	} else {
		for e in entries {
			lines << '  - ${e}'
		}
	}
	return ok_result('boot entries', lines.join('\n'), {
		'entries_dir': entries_dir
		'entries':     entries.join(',')
		'count':       entries.len.str()
	})
}

pub fn boot_eac_plan_report_from(p SecurityProbe, opts BootOptions) CommandResult {
	cmd := 'boot eac-plan'
	if !p.is_uefi {
		return fail_result_data(cmd, 'cannot plan isolated EAC UEFI boot entry on legacy BIOS',
			{
				'error_code': 'boot.bios_unsupported'
			})
	}
	cls := classify_security_state(p)
	if cls.sbctl_violation {
		return fail_result_data(cmd, cls.blockers.join('\n'), {
			'error_code': 'security.eac_resign_forbidden'
		})
	}
	if !cls.luks_pcr7_safe {
		return fail_result_data(cmd, cls.blockers.join('\n'), {
			'error_code': 'security.luks_pcr7_lockout_risk'
		})
	}
	isolated_efi := '/boot/EFI/hornero-eac/systemd-bootx64.efi'
	entry_label := 'HorneroOS Competitive Gaming (EAC Linux v2)'
	steps := [
		'copy upstream /usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed verbatim to ${isolated_efi} (preserving upstream PE signature; NEVER re-sign)',
		'write dedicated loader entry /boot/loader/entries/hornero-competitive-gaming-eac.conf pointing to /vmlinuz-linux-cachyos-eac + /initramfs-linux-cachyos-eac.img',
		'register direct UEFI NVRAM boot entry via `efibootmgr --create --disk <esp-disk> --part <esp-part> --label "${entry_label}" --loader \\EFI\\hornero-eac\\systemd-bootx64.efi` (NO GRUB chainload)',
		'preserve /boot/EFI/BOOT/BOOTX64.EFI, existing GRUB, standard systemd-boot, and Windows Boot Manager untouched',
	]
	mut lines := [
		'Competitive Gaming (EAC Linux v2) isolated UEFI boot plan:',
		'  isolated_efi: ${isolated_efi}',
		'  uefi_label: ${entry_label}',
		'  chainload_grub: false (direct UEFI NVRAM entry)',
		'  preserves_bootx64: true',
		'  steps:',
	]
	for s in steps {
		lines << '    - ${s}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'isolated_efi':      isolated_efi
		'uefi_label':        entry_label
		'chainload_grub':    'false'
		'preserves_bootx64': 'true'
		'dry_run':           opts.dry_run.str()
		'steps':             steps.join(' ; ')
	})
}

pub fn boot_eac_plan_report(opts BootOptions) CommandResult {
	return boot_eac_plan_report_from(probe_security_state(), opts)
}
