module hornero_core

import os
import x.json2

// Canonical Kernel Manager (`horneroctl kernel`).
//
// Synced with `editions/catalogue.yaml` (`hornero.os/v1` EditionCatalogue):
// Official Arch kernels (`linux`, `linux-lts`, `linux-zen`, `linux-hardened`)
// remain first-class alongside validated upstream CachyOS kernel entries.
// Never introduces a Hornero-maintained kernel fork and never silently removes
// the running kernel or the last bootable kernel.

pub struct KernelCatalogEntry {
pub:
	id               string
	provider         string // arch-official | cachyos
	headers          string
	image            string
	maturity         string // supported | preview | experimental
	is_default       bool
	repository_level int
	nvidia_open      string
	nvidia_dkms      string
	nvidia_cachyos   string
	eac_signed       bool
	sched_ext        bool
	notes            string
}

pub fn kernel_catalogue() []KernelCatalogEntry {
	return [
		KernelCatalogEntry{
			id:               'linux'
			provider:         'arch-official'
			headers:          'linux-headers'
			image:            'vmlinuz-linux'
			maturity:         'supported'
			is_default:       true
			repository_level: 0
			nvidia_open:      'nvidia-open'
			nvidia_dkms:      'nvidia-open-dkms'
			eac_signed:       false
			sched_ext:        true
			notes:            'Default Arch Linux mainline kernel with EEVDF and sched_ext support.'
		},
		KernelCatalogEntry{
			id:               'linux-lts'
			provider:         'arch-official'
			headers:          'linux-lts-headers'
			image:            'vmlinuz-linux-lts'
			maturity:         'supported'
			is_default:       false
			repository_level: 0
			nvidia_open:      'nvidia-open-lts'
			nvidia_dkms:      'nvidia-open-dkms'
			eac_signed:       false
			sched_ext:        true
			notes:            'Arch Linux Long Term Support fallback kernel.'
		},
		KernelCatalogEntry{
			id:               'linux-zen'
			provider:         'arch-official'
			headers:          'linux-zen-headers'
			image:            'vmlinuz-linux-zen'
			maturity:         'supported'
			is_default:       false
			repository_level: 0
			nvidia_open:      'nvidia-open-dkms'
			nvidia_dkms:      'nvidia-open-dkms'
			eac_signed:       false
			sched_ext:        true
			notes:            'Arch Linux Zen desktop-tuned kernel.'
		},
		KernelCatalogEntry{
			id:               'linux-hardened'
			provider:         'arch-official'
			headers:          'linux-hardened-headers'
			image:            'vmlinuz-linux-hardened'
			maturity:         'supported'
			is_default:       false
			repository_level: 0
			nvidia_open:      ''
			nvidia_dkms:      'nvidia-open-dkms'
			eac_signed:       false
			sched_ext:        false
			notes:            'Security-hardened Arch Linux kernel; proprietary NVIDIA modules are unsupported upstream.'
		},
		KernelCatalogEntry{
			id:               'linux-cachyos'
			provider:         'cachyos'
			headers:          'linux-cachyos-headers'
			image:            'vmlinuz-linux-cachyos'
			maturity:         'preview'
			is_default:       false
			repository_level: 1
			nvidia_open:      'linux-cachyos-nvidia-open'
			nvidia_dkms:      'nvidia-open-dkms'
			nvidia_cachyos:   'linux-cachyos-nvidia-open'
			eac_signed:       false
			sched_ext:        true
			notes:            'Upstream CachyOS BORE + sched_ext kernel consumed via Level 1 repository integration.'
		},
		KernelCatalogEntry{
			id:               'linux-cachyos-lts'
			provider:         'cachyos'
			headers:          'linux-cachyos-lts-headers'
			image:            'vmlinuz-linux-cachyos-lts'
			maturity:         'preview'
			is_default:       false
			repository_level: 1
			nvidia_open:      'linux-cachyos-lts-nvidia-open'
			nvidia_dkms:      'nvidia-open-dkms'
			nvidia_cachyos:   'linux-cachyos-lts-nvidia-open'
			eac_signed:       false
			sched_ext:        true
			notes:            'Upstream CachyOS LTS kernel with BORE/sched_ext support.'
		},
		KernelCatalogEntry{
			id:               'linux-cachyos-bore'
			provider:         'cachyos'
			headers:          'linux-cachyos-bore-headers'
			image:            'vmlinuz-linux-cachyos-bore'
			maturity:         'preview'
			is_default:       false
			repository_level: 1
			nvidia_open:      'linux-cachyos-bore-nvidia-open'
			nvidia_dkms:      'nvidia-open-dkms'
			nvidia_cachyos:   'linux-cachyos-bore-nvidia-open'
			eac_signed:       false
			sched_ext:        true
			notes:            'Upstream CachyOS BORE scheduler kernel variant.'
		},
		KernelCatalogEntry{
			id:               'linux-cachyos-hardened'
			provider:         'cachyos'
			headers:          'linux-cachyos-hardened-headers'
			image:            'vmlinuz-linux-cachyos-hardened'
			maturity:         'experimental'
			is_default:       false
			repository_level: 1
			nvidia_open:      ''
			nvidia_dkms:      'nvidia-open-dkms'
			eac_signed:       false
			sched_ext:        true
			notes:            'Upstream CachyOS hardened kernel variant.'
		},
		KernelCatalogEntry{
			id:               'linux-cachyos-eac'
			provider:         'cachyos'
			headers:          'linux-cachyos-eac-headers'
			image:            'vmlinuz-linux-cachyos-eac'
			maturity:         'experimental'
			is_default:       false
			repository_level: 1
			nvidia_open:      'linux-cachyos-eac-nvidia-open'
			nvidia_dkms:      'nvidia-open-dkms'
			nvidia_cachyos:   'linux-cachyos-eac-nvidia-open'
			eac_signed:       true
			sched_ext:        true
			notes:            'Upstream CachyOS EAC Linux v2 signed kernel; must preserve upstream PE/module signatures without sbctl re-signing.'
		},
	]
}

pub fn find_kernel_entry(id string) ?KernelCatalogEntry {
	for entry in kernel_catalogue() {
		if entry.id == id {
			return entry
		}
	}
	return none
}

pub struct KernelProbe {
pub:
	running_release       string
	running_pkgbase       string
	installed_kernels     []string
	bootloader            string // systemd-boot | grub | unknown
	default_boot_kernel   string
	oneshot_boot_kernel   string
	esp_free_kb           i64
	has_nvidia            bool
	nvidia_module_version string
	nvidia_utils_version  string
	nvidia_dkms_present   bool
	cachyos_repo_enabled  bool
	sched_ext_available   bool
	ntsync_available      bool
	mkinitcpio_hooks      []string
	recovery_mode         string // grub-btrfs | snapper-systemd-boot | degraded
	reboot_required       bool
	reboot_reason         string
}

pub struct KernelListEntry {
pub:
	id            string
	provider      string
	maturity      string
	installed     bool
	running       bool
	is_default    bool
	eac_signed    bool
	sched_ext     bool
	nvidia_module string
}

pub struct KernelOptions {
pub:
	action    string // list | status | recommend | plan | install | switch | remove | migrate
	plan_op   string // install | switch | remove (when action == 'plan')
	target    string // kernel id
	mode      string // recommendation workload mode
	next_boot bool
	dry_run   bool
	yes       bool
}

fn parse_mkinitcpio_hooks(content string) []string {
	for raw in content.split_into_lines() {
		line := raw.split('#')[0].trim_space()
		if line.starts_with('HOOKS=') {
			inner := line.all_after('HOOKS=').trim('()" ')
			return inner.fields()
		}
	}
	return []string{}
}

pub fn detect_bootloader_kind(boot_dir string) string {
	if os.is_dir(os.join_path(boot_dir, 'loader'))
		|| os.is_file(os.join_path(boot_dir, 'loader', 'loader.conf')) {
		return 'systemd-boot'
	}
	if os.is_file(os.join_path(boot_dir, 'grub', 'grub.cfg')) {
		return 'grub'
	}
	if os.is_dir('/sys/firmware/efi') && find_on_path('bootctl').len > 0 {
		return 'systemd-boot'
	}
	return 'unknown'
}

fn resolve_mkinitcpio_bin() string {
	env := os.getenv('HORNERO_MKINITCPIO_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('mkinitcpio')
}

fn resolve_grub_mkconfig_bin() string {
	env := os.getenv('HORNERO_GRUB_MKCONFIG_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('grub-mkconfig')
}

pub fn parse_pacman_pkg_version(output string) string {
	fields := output.trim_space().fields()
	if fields.len >= 2 {
		ver := fields[1].trim_space()
		if ver.contains('-') {
			return ver.all_before('-')
		}
		return ver
	}
	return ''
}

pub fn probe_nvidia_utils_version() string {
	env := os.getenv('HORNERO_NVIDIA_UTILS_VERSION')
	if env.len > 0 {
		return env.trim_space()
	}
	pac := resolve_pacman_bin()
	if pac.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        pac
			args:        ['-Q', 'nvidia-utils']
			timeout_sec: 2
		})
		if rep.ok {
			ver := parse_pacman_pkg_version(rep.output)
			if ver.len > 0 {
				return ver
			}
		}
	}
	usr_lib := os.getenv_opt('HORNERO_USR_LIB_DIR') or { '/usr/lib' }
	for entry in os.ls(usr_lib) or { []string{} } {
		if entry.starts_with('libGLX_nvidia.so.') {
			suffix := entry['libGLX_nvidia.so.'.len..]
			if suffix.len > 0 && suffix != '0' && suffix.contains('.') {
				return suffix
			}
		}
	}
	return ''
}

pub fn parse_bootctl_default_entry(raw string) string {
	mut in_default := false
	for raw_line in raw.split_into_lines() {
		trimmed := raw_line.trim_space()
		if trimmed == 'Default Boot Loader Entry:' {
			in_default = true
			continue
		}
		if in_default {
			if trimmed.len == 0 {
				break
			}
			if trimmed.starts_with('id:') {
				return trimmed.all_after('id:').trim_space()
			}
		}
	}
	return ''
}

pub fn find_grub_menuentry_for_kernel(grub_cfg string, kernel_id string) string {
	needle := 'vmlinuz-${kernel_id}'
	mut titles := []string{}
	mut positions := []int{}
	mut idx := 0
	for {
		pos := grub_cfg.index_after('menuentry', idx) or { break }
		// Ensure word boundary before/after `menuentry`.
		before_ok := pos == 0 || grub_cfg[pos - 1] in [` `, `\t`, `\n`, `\r`, `{`, `;`]
		after_pos := pos + 'menuentry'.len
		after_ok := after_pos < grub_cfg.len && grub_cfg[after_pos] in [` `, `\t`]
		if before_ok && after_ok {
			rest := grub_cfg[after_pos..].trim_left(' \t')
			if rest.len > 0 && (rest[0] == `'` || rest[0] == `"`) {
				q := rest[0]
				end_q := rest[1..].index_u8(q)
				if end_q >= 0 {
					titles << rest[1..1 + end_q]
					positions << pos
				}
			}
		}
		idx = pos + 'menuentry'.len
	}
	mut fallback_match := ''
	for i, title in titles {
		start := positions[i]
		end := if i + 1 < positions.len { positions[i + 1] } else { grub_cfg.len }
		body := grub_cfg[start..end]
		mut search_from := 0
		mut matched := false
		for {
			m := body.index_after(needle, search_from) or { break }
			end_m := m + needle.len
			if end_m >= body.len || body[end_m] in [` `, `\t`, `\n`, `\r`, `'`, `"`, `;`] {
				matched = true
				break
			}
			search_from = end_m
		}
		if matched {
			lower_t := title.to_lower()
			if !lower_t.contains('fallback') && !lower_t.contains('recovery') {
				return title
			}
			if fallback_match.len == 0 {
				fallback_match = title
			}
		}
	}
	return fallback_match
}

pub fn find_systemd_boot_entry_for_kernel(entries_dir string, kernel_id string) string {
	mut files := (os.ls(entries_dir) or { []string{} }).filter(it.ends_with('.conf'))
	files.sort()
	if files.len == 0 {
		return ''
	}
	mut ordered := files.filter(!it.to_lower().contains('fallback'))
	ordered << files.filter(it.to_lower().contains('fallback'))
	target_img := 'vmlinuz-${kernel_id}'
	for f in ordered {
		content := os.read_file(os.join_path(entries_dir, f)) or { continue }
		for raw_line in content.split_into_lines() {
			line := raw_line.split('#')[0].trim_space()
			fields := line.fields()
			if fields.len >= 2 && fields[0] == 'linux' {
				img := os.base(fields[1].trim_space())
				if img == target_img {
					return f
				}
			}
		}
	}
	// Filename fallback if entry content was unreadable.
	for f in ordered {
		if f == '${kernel_id}.conf' || f.ends_with('_${kernel_id}.conf')
			|| f.ends_with('-${kernel_id}.conf') {
			return f
		}
	}
	return ''
}

pub fn probe_kernel_state() KernelProbe {
	boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
	running_rel := (os.read_file(resolve_kernel_release_file()) or { '' }).trim_space()
	modules_root := resolve_modules_root()
	mut running_pkgbase := ''
	if running_rel.len > 0 {
		pb := os.join_path(modules_root, running_rel, 'pkgbase')
		if os.is_file(pb) {
			running_pkgbase = (os.read_file(pb) or { '' }).trim_space()
		}
	}
	mut installed := []string{}
	for entry in os.ls(modules_root) or { []string{} } {
		pb := os.join_path(modules_root, entry, 'pkgbase')
		if os.is_file(pb) {
			name := (os.read_file(pb) or { '' }).trim_space()
			if name.len > 0 && name !in installed {
				installed << name
			}
		}
	}
	// Fallback: check ${boot_dir}/vmlinuz-* if readable and modules_root yielded none.
	for f in os.ls(boot_dir) or { []string{} } {
		if f.starts_with('vmlinuz-') {
			name := f['vmlinuz-'.len..]
			if name.len > 0 && name !in installed {
				installed << name
			}
		}
	}
	installed.sort()

	bootloader := detect_bootloader_kind(boot_dir)
	mut default_boot := ''
	if os.is_file(os.join_path(boot_dir, 'loader', 'loader.conf')) {
		lconf := os.read_file(os.join_path(boot_dir, 'loader', 'loader.conf')) or { '' }
		for line in lconf.split_into_lines() {
			t := line.split('#')[0].trim_space()
			if t.starts_with('default ') || t.starts_with('default\t') {
				default_boot = t.all_after('default').trim_space()
			}
		}
	}
	if default_boot.len == 0 && bootloader == 'systemd-boot' {
		mut bc_out := os.getenv('HORNERO_BOOTCTL_STATUS_OUTPUT')
		if bc_out.len == 0 {
			bc := find_on_path('bootctl')
			if bc.len > 0 {
				rep := run_exec(ExecSpec{
					prog:        bc
					args:        ['status']
					timeout_sec: 2
				})
				if rep.ok {
					bc_out = rep.output
				}
			}
		}
		default_boot = parse_bootctl_default_entry(bc_out)
	}
	if default_boot.len == 0 && bootloader == 'grub' {
		ge := find_on_path('grub-editenv')
		if ge.len > 0 {
			rep := run_exec(ExecSpec{
				prog:        ge
				args:        ['list']
				timeout_sec: 2
			})
			if rep.ok {
				for line in rep.output.split_into_lines() {
					if line.starts_with('saved_entry=') {
						default_boot = line.all_after('saved_entry=').trim_space()
						break
					}
				}
			}
		}
	}

	gpu := gaming_gpu_probe()
	repo_st := evaluate_repo_status(probe_repo_state())
	mk_raw := os.read_file('/etc/mkinitcpio.conf') or { '' }
	hooks := parse_mkinitcpio_hooks(mk_raw)
	rec := recovery_probe()
	rec_mode := recovery_rollback_mode(rec)
	needs_reboot, reboot_reason := reboot_required()

	utils_ver := if gpu.has_userspace || gpu.has_nvidia {
		probe_nvidia_utils_version()
	} else {
		''
	}

	return KernelProbe{
		running_release:       running_rel
		running_pkgbase:       running_pkgbase
		installed_kernels:     installed
		bootloader:            bootloader
		default_boot_kernel:   default_boot
		esp_free_kb:           free_space_kb(boot_dir)
		has_nvidia:            gpu.has_nvidia
		nvidia_module_version: gpu.module_version
		nvidia_utils_version:  utils_ver
		nvidia_dkms_present:   os.is_dir('/var/lib/dkms/nvidia')
		cachyos_repo_enabled:  repo_st.provider == 'cachyos'
		sched_ext_available:   os.is_dir('/sys/kernel/sched_ext')
		ntsync_available:      os.exists('/dev/ntsync')
		mkinitcpio_hooks:      hooks
		recovery_mode:         rec_mode
		reboot_required:       needs_reboot
		reboot_reason:         reboot_reason
	}
}

pub fn kernel_nvidia_coherence(p KernelProbe, entry KernelCatalogEntry) (string, []string, bool) {
	if !p.has_nvidia {
		return '', []string{}, true
	}
	mut warnings := []string{}
	mut pkg := entry.nvidia_dkms
	if entry.id == 'linux' {
		pkg = if p.installed_kernels.len > 1 || p.nvidia_dkms_present {
			'nvidia-open-dkms'
		} else {
			'nvidia-open'
		}
	} else if entry.id == 'linux-lts' {
		pkg = if p.installed_kernels.len > 1 || p.nvidia_dkms_present {
			'nvidia-open-dkms'
		} else {
			'nvidia-open-lts'
		}
	} else if entry.id == 'linux-cachyos-eac' {
		pkg = entry.nvidia_cachyos
		warnings << 'EAC Linux v2 requires upstream-signed ${entry.nvidia_cachyos}; verify its version matches [extra] nvidia-utils (${if p.nvidia_utils_version.len > 0 {
			p.nvidia_utils_version
		} else {
			'unknown'
		}}) and never re-sign with sbctl'
	} else if entry.provider == 'cachyos' && entry.nvidia_cachyos.len > 0 {
		// Prefer DKMS matched to nvidia-utils unless single-kernel prebuilt CachyOS module matches.
		if p.nvidia_dkms_present || p.installed_kernels.len > 1 {
			pkg = 'nvidia-open-dkms'
		} else {
			pkg = entry.nvidia_cachyos
		}
	}
	if entry.id in ['linux-hardened', 'linux-cachyos-hardened'] {
		warnings << '${entry.id} with proprietary NVIDIA modules is unsupported upstream and may fail to build or boot'
	}
	if p.nvidia_utils_version.len > 0 && p.nvidia_module_version.len > 0 {
		utils_major := p.nvidia_utils_version.all_before('.')
		mod_major := p.nvidia_module_version.all_before('.')
		if utils_major.len > 0 && mod_major.len > 0 && utils_major != mod_major {
			warnings << 'NVIDIA kernel/userspace ABI skew detected (module=${p.nvidia_module_version}, userspace=${p.nvidia_utils_version})'
			return pkg, warnings, false
		}
	}
	return pkg, warnings, true
}

pub fn kernel_list_report_from(p KernelProbe) CommandResult {
	cat := kernel_catalogue()
	mut entries := []KernelListEntry{}
	mut lines := []string{}
	for k in cat {
		is_installed := k.id in p.installed_kernels
		is_running := k.id == p.running_pkgbase
		nv_pkg, _, _ := kernel_nvidia_coherence(p, k)
		entries << KernelListEntry{
			id:            k.id
			provider:      k.provider
			maturity:      k.maturity
			installed:     is_installed
			running:       is_running
			is_default:    k.is_default
			eac_signed:    k.eac_signed
			sched_ext:     k.sched_ext
			nvidia_module: nv_pkg
		}
		mark := if is_running {
			'*'
		} else if is_installed {
			'+'
		} else {
			' '
		}
		mut tags := [k.provider, k.maturity]
		if k.sched_ext {
			tags << 'sched-ext'
		}
		if k.eac_signed {
			tags << 'eac-signed'
		}
		if is_running {
			tags << 'running'
		} else if is_installed {
			tags << 'installed'
		}
		lines << '${mark} ${k.id:-24s} [${tags.join(', ')}]'
	}
	return ok_result('kernel list', lines.join('\n'), {
		'running_pkgbase':   p.running_pkgbase
		'running_release':   p.running_release
		'installed_kernels': p.installed_kernels.join(',')
		'bootloader':        p.bootloader
		'kernels':           json2.encode(entries, escape_unicode: true)
	})
}

pub fn kernel_list_report() CommandResult {
	return kernel_list_report_from(probe_kernel_state())
}

pub fn kernel_status_report_from(p KernelProbe) CommandResult {
	fallback_present := p.installed_kernels.len >= 2
	running_entry := find_kernel_entry(p.running_pkgbase) or { KernelCatalogEntry{} }
	lines := [
		'running: ${if p.running_release.len > 0 { p.running_release } else { 'unknown' }} (pkgbase=${if p.running_pkgbase.len > 0 {
			p.running_pkgbase
		} else {
			'unknown'
		}})',
		'installed: ${if p.installed_kernels.len > 0 {
			p.installed_kernels.join(', ')
		} else {
			'none detected'
		}}',
		'bootloader: ${p.bootloader}',
		'fallback_kernel: ${if fallback_present {
			'present'
		} else {
			'missing (single kernel only)'
		}}',
		'sched_ext: ${p.sched_ext_available}',
		'ntsync: ${p.ntsync_available}',
		'cachyos_repo: ${p.cachyos_repo_enabled}',
		'recovery_mode: ${p.recovery_mode}',
		'reboot_required: ${p.reboot_required}',
	]
	return ok_result('kernel status', lines.join('\n'), {
		'running_release':       p.running_release
		'running_pkgbase':       p.running_pkgbase
		'installed_kernels':     p.installed_kernels.join(',')
		'bootloader':            p.bootloader
		'default_boot_kernel':   p.default_boot_kernel
		'fallback_present':      fallback_present.str()
		'esp_free_kb':           p.esp_free_kb.str()
		'has_nvidia':            p.has_nvidia.str()
		'nvidia_module_version': p.nvidia_module_version
		'nvidia_utils_version':  p.nvidia_utils_version
		'nvidia_dkms_present':   p.nvidia_dkms_present.str()
		'cachyos_repo_enabled':  p.cachyos_repo_enabled.str()
		'sched_ext_available':   p.sched_ext_available.str()
		'ntsync_available':      p.ntsync_available.str()
		'eac_signed':            running_entry.eac_signed.str()
		'mkinitcpio_hooks':      p.mkinitcpio_hooks.join(',')
		'recovery_mode':         p.recovery_mode
		'reboot_required':       p.reboot_required.str()
		'reboot_reason':         p.reboot_reason
	})
}

pub fn kernel_status_report() CommandResult {
	return kernel_status_report_from(probe_kernel_state())
}

pub fn kernel_recommend_report_from(p KernelProbe, mode string) CommandResult {
	target_mode := if mode.len > 0 { mode } else { 'balanced' }
	if target_mode !in ['balanced', 'performance', 'development', 'studio', 'gaming',
		'competitive-gaming', 'battery'] {
		return fail_result('kernel recommend', 'unknown performance mode: ${target_mode}.\nExample: horneroctl kernel recommend --mode gaming')
	}
	mut recommended := 'linux'
	mut fallback := 'linux-lts'
	mut reason := 'Official Arch mainline kernel with EEVDF + sched_ext; paired with linux-lts fallback.'
	if target_mode == 'competitive-gaming' {
		recommended = 'linux-cachyos-eac'
		reason = 'Upstream CachyOS EAC Linux v2 signed kernel for competitive anti-cheat compatibility (requires CachyOS Level 1 repo + Secure Boot + TPM 2.0 + intact upstream signatures).'
	} else if target_mode in ['gaming', 'performance'] {
		if p.cachyos_repo_enabled {
			recommended = 'linux-cachyos'
			reason = 'CachyOS BORE + sched_ext kernel (Level 1 repo already enabled).'
		} else {
			recommended = 'linux-cachyos'
			reason = 'Recommended optional CachyOS BORE + sched_ext kernel (enable Level 1 repo first via `horneroctl repo apply level1 --yes`), or keep official Arch `linux` + SCX.'
		}
	} else if target_mode == 'battery' {
		recommended = 'linux-lts'
		reason = 'Stable Arch Linux LTS kernel with predictable power behavior and scx_cosmos support.'
	}
	entry := find_kernel_entry(recommended) or { kernel_catalogue()[0] }
	nv_pkg, warnings, _ := kernel_nvidia_coherence(p, entry)
	mut lines := [
		'recommended_kernel: ${recommended} (provider=${entry.provider}, maturity=${entry.maturity})',
		'fallback_kernel: ${fallback}',
		'mode: ${target_mode}',
		'reason: ${reason}',
	]
	if nv_pkg.len > 0 {
		lines << 'nvidia_module: ${nv_pkg}'
	}
	for w in warnings {
		lines << 'warning: ${w}'
	}
	return ok_result('kernel recommend', lines.join('\n'), {
		'recommended_kernel': recommended
		'provider':           entry.provider
		'maturity':           entry.maturity
		'fallback_kernel':    fallback
		'mode':               target_mode
		'reason':             reason
		'nvidia_module':      nv_pkg
		'requires_cachyos':   (entry.provider == 'cachyos').str()
		'eac_signed':         entry.eac_signed.str()
	})
}

pub fn kernel_recommend_report(mode string) CommandResult {
	return kernel_recommend_report_from(probe_kernel_state(), mode)
}

pub fn kernel_plan_report_from(p KernelProbe, opts KernelOptions) CommandResult {
	cmd := 'kernel plan'
	op := opts.plan_op
	if op !in ['install', 'switch', 'remove'] {
		return fail_result(cmd, 'unknown kernel plan operation: ${op} (use install|switch|remove).\nExample: horneroctl kernel plan install linux-lts')
	}
	entry := find_kernel_entry(opts.target) or {
		return fail_result(cmd, 'unknown kernel: ${opts.target}.\nRun: horneroctl kernel list')
	}
	esp_free_mib := if p.esp_free_kb >= 0 { p.esp_free_kb / 1024 } else { -1 }
	if op == 'remove' {
		if opts.target == p.running_pkgbase {
			return fail_result_data(cmd, 'refusing to remove currently running kernel ${opts.target}: switch to and boot a fallback kernel first.',
				{
					'error_code': 'kernel.remove_unsafe'
					'reason':     'running_kernel'
				})
		}
		if opts.target !in p.installed_kernels {
			return fail_result(cmd, 'kernel ${opts.target} is not installed')
		}
		if p.installed_kernels.len <= 1 {
			return fail_result_data(cmd, 'refusing to remove last remaining bootable kernel ${opts.target}: install a fallback kernel first.',
				{
					'error_code': 'kernel.remove_unsafe'
					'reason':     'last_bootable_kernel'
				})
		}
		pacman := resolve_pacman_bin()
		pac_prog := if pacman.len > 0 { pacman } else { 'pacman' }
		cmd_str := command_line(pac_prog, ['-Rns', entry.id, entry.headers])
		return ok_result(cmd, 'kernel plan remove ${entry.id}:\n  command: ${cmd_str}\n  reboot_required: false',
			{
				'operation':        'remove'
				'kernel':           entry.id
				'headers':          entry.headers
				'packages':         '${entry.id},${entry.headers}'
				'esp_free_kb':      p.esp_free_kb.str()
				'esp_free_mib':     esp_free_mib.str()
				'esp_required_mib': '0'
				'command_line':     cmd_str
				'reboot_required':  'false'
			})
	}
	if op == 'switch' {
		if entry.id !in p.installed_kernels {
			return fail_result(cmd, 'cannot switch to ${entry.id}: kernel is not installed.\nExample: horneroctl kernel install ${entry.id} --dry-run')
		}
		boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
		mut target_entry := ''
		if p.bootloader == 'grub' {
			grub_cfg_path := os.getenv_opt('HORNERO_GRUB_CFG') or {
				os.join_path(boot_dir, 'grub', 'grub.cfg')
			}
			if os.is_file(grub_cfg_path) {
				grub_raw := os.read_file(grub_cfg_path) or { '' }
				target_entry = find_grub_menuentry_for_kernel(grub_raw, entry.id)
				if target_entry.len == 0 {
					return fail_result_data(cmd, 'no GRUB menuentry found for ${entry.id} in ${grub_cfg_path}',
						{
							'error_code': 'kernel.boot_entry_not_found'
						})
				}
			}
		} else {
			entries_dir := os.join_path(boot_dir, 'loader', 'entries')
			target_entry = find_systemd_boot_entry_for_kernel(entries_dir, entry.id)
			if target_entry.len == 0 && os.is_dir(entries_dir) {
				existing := (os.ls(entries_dir) or { []string{} }).filter(it.ends_with('.conf'))
				if existing.len > 0 {
					return fail_result_data(cmd, 'no systemd-boot entry found for ${entry.id} in ${entries_dir}',
						{
							'error_code': 'kernel.boot_entry_not_found'
						})
				}
			}
		}
		verb := if opts.next_boot { 'oneshot' } else { 'default' }
		display_entry := if target_entry.len > 0 {
			target_entry
		} else {
			'<entry-for-${entry.id}>'
		}
		boot_cmd := if p.bootloader == 'grub' {
			grub_arg := if target_entry.len > 0 { target_entry } else { entry.id }
			if opts.next_boot {
				command_line('grub-reboot', [grub_arg])
			} else {
				command_line('grub-set-default', [grub_arg])
			}
		} else {
			if opts.next_boot {
				command_line('bootctl', ['set-oneshot', display_entry])
			} else {
				command_line('bootctl', ['set-default', display_entry])
			}
		}
		return ok_result(cmd, 'kernel plan switch ${entry.id} (${verb}, bootloader=${p.bootloader}):\n  command: ${boot_cmd}\n  reboot_required: true',
			{
				'operation':        'switch'
				'kernel':           entry.id
				'headers':          entry.headers
				'bootloader':       p.bootloader
				'boot_entry':       target_entry
				'next_boot':        opts.next_boot.str()
				'esp_free_kb':      p.esp_free_kb.str()
				'esp_free_mib':     esp_free_mib.str()
				'esp_required_mib': '0'
				'command_line':     boot_cmd
				'reboot_required':  'true'
			})
	}

	// op == 'install'
	if entry.provider == 'cachyos' && !p.cachyos_repo_enabled {
		return fail_result_data(cmd, 'cannot plan install of ${entry.id}: CachyOS Level 1 repository is not enabled. Run `horneroctl repo apply level1 --yes` first.',
			{
				'error_code':       'kernel.provider_not_enabled'
				'required_repo':    'cachyos'
				'repository_level': '1'
			})
	}
	nv_pkg, mut warnings, nv_ok := kernel_nvidia_coherence(p, entry)
	if !nv_ok {
		return fail_result_data(cmd, 'refusing kernel install plan due to NVIDIA ABI skew: ${warnings.join('; ')}',
			{
				'error_code': 'kernel.nvidia_abi_skew'
			})
	}
	if p.esp_free_kb >= 0 && p.esp_free_kb < 64 * 1024 {
		return fail_result_data(cmd, 'insufficient ESP free space on /boot (${p.esp_free_kb / 1024} MiB < 64 MiB required for ${entry.image} + initramfs)',
			{
				'error_code': 'kernel.esp_full'
			})
	}
	if p.recovery_mode == 'degraded' {
		warnings << 'recovery readiness is degraded (no active Btrfs/Snapper rollback store); retain a fallback Arch kernel entry'
	}
	mut pkgs := [entry.id, entry.headers]
	if nv_pkg.len > 0 && nv_pkg !in pkgs {
		pkgs << nv_pkg
	}
	if entry.eac_signed {
		pkgs << 'cachyos-eac-signing-key'
		pkgs << 'systemd-boot-cachyos-signed'
	}
	pacman := resolve_pacman_bin()
	pac_prog := if pacman.len > 0 { pacman } else { 'pacman' }
	mut pac_args := ['-Syu', '--needed']
	pac_args << pkgs
	cmd_str := command_line(pac_prog, pac_args)
	mut lines := [
		'kernel plan install ${entry.id} (provider=${entry.provider}, level=${entry.repository_level}):',
		'  packages: ${pkgs.join(', ')}',
		'  bootloader: ${p.bootloader}',
		'  recovery_mode: ${p.recovery_mode}',
		'  command: ${cmd_str}',
		'  reboot_required: true',
	]
	for w in warnings {
		lines << '  warning: ${w}'
	}
	return ok_result(cmd, lines.join('\n'), {
		'operation':        'install'
		'kernel':           entry.id
		'headers':          entry.headers
		'provider':         entry.provider
		'packages':         pkgs.join(',')
		'nvidia_module':    nv_pkg
		'bootloader':       p.bootloader
		'recovery_mode':    p.recovery_mode
		'eac_signed':       entry.eac_signed.str()
		'esp_free_kb':      p.esp_free_kb.str()
		'esp_free_mib':     esp_free_mib.str()
		'esp_required_mib': '64'
		'command_line':     cmd_str
		'warnings':         warnings.join('; ')
		'reboot_required':  'true'
	})
}

pub fn kernel_plan_report(opts KernelOptions) CommandResult {
	return kernel_plan_report_from(probe_kernel_state(), opts)
}

pub fn kernel_install_report_from(p KernelProbe, opts KernelOptions) CommandResult {
	cmd := 'kernel install'
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to install kernel without --yes (preview with --dry-run).\nExample: horneroctl kernel install ${opts.target} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	plan := kernel_plan_report_from(p, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  opts.target
	})
	if !plan.ok {
		return plan
	}
	if opts.dry_run {
		mut data := plan.data.clone()
		data['dry_run'] = 'true'
		return ok_result(cmd, 'Dry run (no packages installed):\n${plan.message}', data)
	}
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'install', 'horneroctl kernel install ${opts.target} --yes',
		false)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('kernel', false) or { return fail_result(cmd, err.msg()) }
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}
	mut pac_args := ['-Syu', '--needed']
	pac_args << plan.data['packages'].split(',').filter(it.len > 0)
	exec_prog, exec_args := build_privileged_exec(pkexec, pacman, pac_args)
	rep := run_exec(ExecSpec{
		prog: exec_prog
		args: exec_args
	})
	if !rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel install ${opts.target} --yes',
			rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'kernel install failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	mut data := plan.data.clone()
	data['command_line'] = rep.command_line
	return ok_result(cmd, 'Installed kernel ${opts.target}. Reboot to boot the new kernel.\n${rep.output}',
		data)
}

pub fn kernel_install_report(opts KernelOptions) CommandResult {
	return kernel_install_report_from(probe_kernel_state(), opts)
}

pub fn kernel_switch_report_from(p KernelProbe, opts KernelOptions) CommandResult {
	cmd := 'kernel switch'
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to switch boot target without --yes (preview with --dry-run).\nExample: horneroctl kernel switch ${opts.target} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	plan := kernel_plan_report_from(p, KernelOptions{
		action:    'plan'
		plan_op:   'switch'
		target:    opts.target
		next_boot: opts.next_boot
	})
	if !plan.ok {
		return plan
	}
	if opts.dry_run {
		mut data := plan.data.clone()
		data['dry_run'] = 'true'
		return ok_result(cmd, 'Dry run (boot target unchanged):\n${plan.message}', data)
	}
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'switch', 'horneroctl kernel switch ${opts.target} --yes',
		false)
	if err_res := elev_err {
		return err_res
	}
	target_entry := plan.data['boot_entry']
	if target_entry.len == 0 {
		return fail_result_data(cmd, 'could not resolve exact boot entry for ${opts.target} (bootloader=${p.bootloader}); refusing ambiguous wildcard switch',
			{
				'error_code': 'kernel.boot_entry_not_found'
			})
	}
	mut prog := if p.bootloader == 'grub' {
		if opts.next_boot { find_on_path('grub-reboot') } else { find_on_path('grub-set-default') }
	} else {
		find_on_path('bootctl')
	}
	if prog.len == 0 {
		return fail_result(cmd, 'bootloader control binary not found for ${p.bootloader}')
	}
	args := if p.bootloader == 'grub' {
		[target_entry]
	} else if opts.next_boot {
		['set-oneshot', target_entry]
	} else {
		['set-default', target_entry]
	}
	exec_prog, exec_args := build_privileged_exec(pkexec, prog, args)
	rep := run_exec(ExecSpec{
		prog: exec_prog
		args: exec_args
	})
	if !rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel switch ${opts.target} --yes',
			rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'kernel switch failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	mut data := plan.data.clone()
	data['command_line'] = rep.command_line
	return ok_result(cmd, 'Updated boot target to ${opts.target} (${if opts.next_boot {
		'next-boot'
	} else {
		'default'
	}}). Reboot to apply.',
		data)
}

pub fn kernel_switch_report(opts KernelOptions) CommandResult {
	return kernel_switch_report_from(probe_kernel_state(), opts)
}

pub fn kernel_remove_report_from(p KernelProbe, opts KernelOptions) CommandResult {
	cmd := 'kernel remove'
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to remove kernel without --yes (preview with --dry-run).\nExample: horneroctl kernel remove ${opts.target} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	plan := kernel_plan_report_from(p, KernelOptions{
		action:  'plan'
		plan_op: 'remove'
		target:  opts.target
	})
	if !plan.ok {
		return plan
	}
	if opts.dry_run {
		mut data := plan.data.clone()
		data['dry_run'] = 'true'
		return ok_result(cmd, 'Dry run (kernel not removed):\n${plan.message}', data)
	}
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'remove', 'horneroctl kernel remove ${opts.target} --yes',
		false)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('kernel', false) or { return fail_result(cmd, err.msg()) }
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}
	mut rm_args := ['-Rns']
	rm_args << plan.data['packages'].split(',').filter(it.len > 0)
	exec_prog, exec_args := build_privileged_exec(pkexec, pacman, rm_args)
	rep := run_exec(ExecSpec{
		prog: exec_prog
		args: exec_args
	})
	if !rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel remove ${opts.target} --yes',
			rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'kernel remove failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	mut data := plan.data.clone()
	data['command_line'] = rep.command_line
	return ok_result(cmd, 'Removed kernel ${opts.target}.\n${rep.output}', data)
}

pub fn kernel_remove_report(opts KernelOptions) CommandResult {
	return kernel_remove_report_from(probe_kernel_state(), opts)
}

// kernel_migrate_report_from creates a reversible migration plan for existing
// Arch/Hornero installations (preserving udev+encrypt or systemd+sd-encrypt
// mkinitcpio hooks, keeping an Arch fallback kernel, and synchronizing full
// packages + bootloader entries).
pub fn kernel_migrate_report_from(p KernelProbe, opts KernelOptions) CommandResult {
	cmd := 'kernel migrate'
	target := if opts.target.len > 0 { opts.target } else { 'linux-cachyos' }
	entry := find_kernel_entry(target) or {
		return fail_result(cmd, 'unknown migration target kernel: ${target}.\nRun: horneroctl kernel list')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result_data(cmd, 'refusing to migrate kernel installation without --yes (preview with --dry-run).\nExample: horneroctl kernel migrate --target ${target} --dry-run',
			{
				'requires_yes': 'true'
			})
	}
	has_luks_udev := 'udev' in p.mkinitcpio_hooks && 'encrypt' in p.mkinitcpio_hooks
	has_luks_sd := 'systemd' in p.mkinitcpio_hooks && 'sd-encrypt' in p.mkinitcpio_hooks
	initramfs_style := if has_luks_sd {
		'systemd+sd-encrypt'
	} else if has_luks_udev {
		'udev+encrypt (preserved)'
	} else {
		'standard'
	}
	has_arch_fallback := 'linux' in p.installed_kernels || 'linux-lts' in p.installed_kernels
	mut steps := []string{}
	if !has_arch_fallback {
		steps << 'install official Arch fallback kernel (linux-lts + linux-lts-headers)'
	}
	if entry.provider == 'cachyos' && !p.cachyos_repo_enabled {
		steps << 'horneroctl repo apply level1 --yes (enable allowlisted CachyOS kernel repo)'
	}
	steps << 'pacman -Syu --needed ${target} ${entry.headers} (full sync upgrade)'
	steps << 'mkinitcpio -P (rebuild initramfs preserving ${initramfs_style} hooks)'
	if p.bootloader == 'grub' {
		steps << 'grub-mkconfig -o /boot/grub/grub.cfg'
	} else {
		steps << 'verify /boot/loader/entries/ retains Arch fallback entry alongside ${target}'
	}
	if opts.dry_run {
		return ok_result(cmd, 'Dry run migration plan -> ${target} (bootloader=${p.bootloader}, hooks=${initramfs_style}, recovery=${p.recovery_mode}):\n  - ${steps.join('\n  - ')}',
			{
				'target':          target
				'bootloader':      p.bootloader
				'initramfs_style': initramfs_style
				'recovery_mode':   p.recovery_mode
				'arch_fallback':   has_arch_fallback.str()
				'dry_run':         'true'
				'steps':           steps.join('; ')
			})
	}
	pkexec, elev_err := resolve_pkexec_for_exec(cmd, 'migrate', 'horneroctl kernel migrate --target ${target} --yes',
		false)
	if err_res := elev_err {
		return err_res
	}
	pacman := pacman_or_fail('kernel', false) or { return fail_result(cmd, err.msg()) }
	blocker := upgrade_preflight_blocker()
	if blocker.len > 0 {
		return fail_result(cmd, 'preflight refused: ${blocker}')
	}
	mk_bin := resolve_mkinitcpio_bin()
	if mk_bin.len == 0 {
		return fail_result(cmd, 'mkinitcpio not found on PATH; cannot rebuild initramfs during migration')
	}
	boot_dir := os.getenv_opt('HORNERO_BOOT_DIR') or { '/boot' }
	mut gb_bin := ''
	if p.bootloader == 'grub' {
		gb_bin = resolve_grub_mkconfig_bin()
		if gb_bin.len == 0 {
			return fail_result(cmd, 'grub-mkconfig not found on PATH; cannot regenerate GRUB config during migration')
		}
	}

	mut executed := []string{}
	if entry.provider == 'cachyos' && !p.cachyos_repo_enabled {
		repo_res := repo_apply_report_from(probe_repo_state(), RepoOptions{
			action: 'apply'
			target: 'level1'
			isa:    'auto'
			yes:    true
		})
		if !repo_res.ok {
			return repo_res
		}
		if repo_cmd := repo_res.data['command_line'] {
			executed << repo_cmd
		}
	}

	post_repo_probe := KernelProbe{
		...p
		cachyos_repo_enabled: p.cachyos_repo_enabled || entry.provider == 'cachyos'
	}
	plan := kernel_plan_report_from(post_repo_probe, KernelOptions{
		action:  'plan'
		plan_op: 'install'
		target:  target
	})
	if !plan.ok {
		return plan
	}
	mut pac_args := ['-Syu', '--needed']
	if !has_arch_fallback && target !in ['linux', 'linux-lts'] {
		pac_args << 'linux-lts'
		pac_args << 'linux-lts-headers'
	}
	for pkg in plan.data['packages'].split(',').filter(it.len > 0) {
		if pkg !in pac_args {
			pac_args << pkg
		}
	}
	pac_prog, pac_exec_args := build_privileged_exec(pkexec, pacman, pac_args)
	pac_rep := run_exec(ExecSpec{
		prog: pac_prog
		args: pac_exec_args
	})
	if !pac_rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel migrate --target ${target} --yes',
			pac_rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'kernel migrate package sync failed (exit ${pac_rep.exit_code}):\n${pac_rep.output}')
	}
	executed << pac_rep.command_line

	mk_prog, mk_args := build_privileged_exec(pkexec, mk_bin, ['-P'])
	mk_rep := run_exec(ExecSpec{
		prog: mk_prog
		args: mk_args
	})
	if !mk_rep.ok {
		if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel migrate --target ${target} --yes',
			mk_rep)
		{
			return elev_fail
		}
		return fail_result(cmd, 'kernel migrate mkinitcpio -P failed (exit ${mk_rep.exit_code}):\n${mk_rep.output}')
	}
	executed << mk_rep.command_line

	if p.bootloader == 'grub' {
		g_prog, g_args := build_privileged_exec(pkexec, gb_bin, ['-o', os.join_path(boot_dir,
			'grub', 'grub.cfg')])
		g_rep := run_exec(ExecSpec{
			prog: g_prog
			args: g_args
		})
		if !g_rep.ok {
			if elev_fail := pkexec_failure_result(cmd, 'horneroctl kernel migrate --target ${target} --yes',
				g_rep)
			{
				return elev_fail
			}
			return fail_result(cmd, 'kernel migrate grub-mkconfig failed (exit ${g_rep.exit_code}):\n${g_rep.output}')
		}
		executed << g_rep.command_line
	}

	return ok_result(cmd, 'Migrated kernel installation to ${target} (bootloader=${p.bootloader}, hooks=${initramfs_style}). Reboot to boot ${target}.',
		{
			'target':          target
			'bootloader':      p.bootloader
			'initramfs_style': initramfs_style
			'recovery_mode':   p.recovery_mode
			'arch_fallback':   (has_arch_fallback || target in ['linux', 'linux-lts'] || 'linux-lts' in pac_args).str()
			'command_line':    executed.join(' && ')
			'steps':           steps.join('; ')
		})
}

pub fn kernel_migrate_report(opts KernelOptions) CommandResult {
	return kernel_migrate_report_from(probe_kernel_state(), opts)
}
