module hornero_core

import os
import x.json2

// Gaming selection state and read-only diagnostics (HorneroOS/hornero#328).
// The canonical specialization/application model lives in
// editions/catalogue.yaml; this module validates stable IDs only and never
// duplicates package lists. `gaming doctor` reports readiness and
// capability only: it never claims game compatibility, hardware
// qualification, measured performance, or latency, and it never changes
// anything. GPU driver stacks are a hardware decision made by the
// installer and first-boot diagnostics, not by this module.

pub const gaming_schema_version = 1

pub const gaming_specialization_ids = [
	'desktop-gaming',
	'handheld',
	'streaming',
	'multi-launcher',
	'vr',
	'advanced-compat',
]

pub const gaming_application_ids = [
	'steam',
	'lutris',
	'bottles',
	'wine',
	'vkbasalt',
	'obs-studio',
	'heroic-games-launcher',
	'epic-games-launcher',
	'fortnite',
	'steamvr',
]

// Proprietary or reference-only applications that a specialization must
// never pull in silently; they need an explicit application selection.
pub const gaming_opt_in_application_ids = [
	'steam',
	'heroic-games-launcher',
	'epic-games-launcher',
	'fortnite',
	'steamvr',
]

pub struct GamingSelection {
pub:
	schema_version  int
	specializations []string
	applications    []string
}

pub fn gaming_selection_file() string {
	override := os.getenv('HORNERO_GAMING_SELECTION_FILE')
	if override.len > 0 {
		return override
	}
	p := resolve_paths()
	return os.join_path(p.config_dir, 'hornero', 'gaming-selection.json')
}

fn gaming_string_list(value json2.Any, key string) ![]string {
	if value !is []json2.Any {
		return error('${key} must be an array of strings')
	}
	mut items := []string{}
	for item in value.as_array() {
		if item !is string {
			return error('${key} must be an array of strings')
		}
		text := item.str().trim_space()
		if text.len == 0 {
			return error('${key} must not contain empty ids')
		}
		if text in items {
			return error('${key} contains duplicate id ${text}')
		}
		items << text
	}
	return items
}

pub fn gaming_validate_selection(sel GamingSelection) ! {
	if sel.schema_version != gaming_schema_version {
		return error('unsupported gaming selection schemaVersion ${sel.schema_version} (expected ${gaming_schema_version})')
	}
	for id in sel.specializations {
		if id !in gaming_specialization_ids {
			return error('unknown gaming specialization ${id}')
		}
	}
	for id in sel.applications {
		if id !in gaming_application_ids {
			return error('unknown gaming application ${id}')
		}
	}
}

// parse_gaming_selection decodes the canonical selection file. It fails
// closed: malformed JSON, unknown IDs, or a wrong schema never produce a
// partial selection.
pub fn parse_gaming_selection(raw string) !GamingSelection {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid JSON: ${err.msg()}') }
	if decoded !is map[string]json2.Any {
		return error('gaming selection must be a JSON object')
	}
	root := decoded.as_map()
	version_any := root['schemaVersion'] or { return error('gaming selection needs schemaVersion') }
	version := version_any.i64()
	if version_any !is i64 && version_any !is int && version_any !is f64 {
		return error('schemaVersion must be an integer')
	}
	if f64(version) != version_any.f64() {
		return error('schemaVersion must be an integer')
	}
	specializations := gaming_string_list(root['specializations'] or {
		return error('gaming selection needs specializations')
	}, 'specializations')!
	applications := gaming_string_list(root['applications'] or {
		return error('gaming selection needs applications')
	}, 'applications')!
	sel := GamingSelection{
		schema_version:  int(version)
		specializations: specializations
		applications:    applications
	}
	gaming_validate_selection(sel)!
	return sel
}

pub fn gaming_encode_selection(sel GamingSelection) string {
	spec_json := sel.specializations.map('"${it}"').join(', ')
	app_json := sel.applications.map('"${it}"').join(', ')
	lines := [
		'{',
		'  "schemaVersion": ${sel.schema_version},',
		'  "specializations": [${spec_json}],',
		'  "applications": [${app_json}]',
		'}',
	]
	return lines.join('\n') + '\n'
}

// load_gaming_selection returns (selection, present). A missing file is a
// valid "nothing selected" state; a present but invalid file is an error.
pub fn load_gaming_selection() !(GamingSelection, bool) {
	path := gaming_selection_file()
	if !os.is_file(path) {
		return GamingSelection{
			schema_version: gaming_schema_version
		}, false
	}
	raw := os.read_file(path) or { return error('cannot read gaming selection: ${err.msg()}') }
	sel := parse_gaming_selection(raw)!
	return sel, true
}

fn file_check(name string, path string, present_detail string) DoctorCheck {
	if os.is_file(path) {
		return DoctorCheck{
			name:   name
			ok:     true
			detail: present_detail
		}
	}
	return DoctorCheck{
		name:   name
		ok:     false
		detail: '${path} not found'
	}
}

pub fn write_gaming_selection(sel GamingSelection) !string {
	gaming_validate_selection(sel)!
	path := gaming_selection_file()
	dir := os.dir(path)
	os.mkdir_all(dir) or { return error('cannot create ${dir}: ${err.msg()}') }
	tmp := os.join_path(dir, '.gaming-selection.json.tmp')
	os.write_file(tmp, gaming_encode_selection(sel)) or {
		return error('cannot write ${tmp}: ${err.msg()}')
	}
	os.mv(tmp, path) or { return error('cannot move ${tmp} to ${path}: ${err.msg()}') }
	return path
}

fn gaming_selection_data(sel GamingSelection, present bool, path string) map[string]string {
	return {
		'state':           if present { 'recorded' } else { 'not-selected' }
		'file':            path
		'schema_version':  '${sel.schema_version}'
		'specializations': sel.specializations.join(',')
		'applications':    sel.applications.join(',')
		'package_apply':   'not-executed'
	}
}

pub fn gaming_selection_result() CommandResult {
	sel, present := load_gaming_selection() or {
		return fail_result('gaming selection', err.msg())
	}
	path := gaming_selection_file()
	if !present {
		return ok_result('gaming selection',
			'No Gaming selection recorded at ${path}. Use horneroctl gaming selection set --specialization <id> [--application <id>] to record one; nothing is installed by recording a selection.',
			gaming_selection_data(sel, present, path))
	}
	return ok_result('gaming selection',
		'Gaming selection recorded at ${path}: specializations=${sel.specializations.join(', ')} applications=${sel.applications.join(', ')} (package apply not executed).',
		gaming_selection_data(sel, present, path))
}

pub fn gaming_selection_set_result(specializations []string, applications []string, dry_run bool) CommandResult {
	sel := GamingSelection{
		schema_version:  gaming_schema_version
		specializations: specializations
		applications:    applications
	}
	gaming_validate_selection(sel) or { return fail_result('gaming selection set', err.msg()) }
	if dry_run {
		return ok_result('gaming selection set',
			'Dry run: would record specializations=${specializations.join(', ')} applications=${applications.join(', ')} at ${gaming_selection_file()}; nothing written, no packages installed.',
			gaming_selection_data(sel, false, gaming_selection_file()))
	}
	path := write_gaming_selection(sel) or { return fail_result('gaming selection set', err.msg()) }
	return ok_result('gaming selection set',
		'Recorded Gaming selection at ${path}: specializations=${specializations.join(', ')} applications=${applications.join(', ')}. Package installation is not executed by this command.',
		gaming_selection_data(sel, true, path))
}

// GpuCoherence carries probed facts about the NVIDIA/kernel state so
// the diagnosis logic stays pure and unit-testable (pelicano P0-08/P1-13:
// nvidia-utils present with no kernel module must be an actionable
// failure, and a kernel updated-but-not-rebooted must not be diagnosed
// as a broken driver).
pub struct GpuCoherence {
pub:
	has_nvidia        bool
	module_version    string
	has_userspace     bool
	running_kernel    string
	installed_kernels []string
}

// gpu_coherence_check turns probed GPU/kernel facts into one actionable
// diagnosis. It never claims NVENC, Vulkan, or hardware qualification.
pub fn gpu_coherence_check(p GpuCoherence) DoctorCheck {
	name := 'gpu-driver-coherence'
	if !p.has_nvidia {
		return DoctorCheck{
			name:   name
			ok:     true
			detail: 'no NVIDIA GPU detected (PCI vendor 10de); graphics stack stays hardware-neutral'
		}
	}
	if p.installed_kernels.len > 0 && p.running_kernel !in p.installed_kernels {
		return DoctorCheck{
			name:   name
			ok:     false
			detail: 'kernel updated but not rebooted: running ${p.running_kernel}, installed kernels: ${p.installed_kernels.join(', ')}; reboot before diagnosing the NVIDIA driver'
		}
	}
	if p.module_version.len == 0 && p.has_userspace {
		return DoctorCheck{
			name:   name
			ok:     false
			detail: 'NVIDIA GPU present and userspace installed, but the kernel module is not loaded: install the module matching your kernel (nvidia-open for linux, nvidia-open-lts for linux-lts, or nvidia-open-dkms) and reboot; never use the NVIDIA .run installer'
		}
	}
	if p.module_version.len == 0 {
		return DoctorCheck{
			name:   name
			ok:     false
			detail: 'NVIDIA GPU present but no NVIDIA driver installed: install nvidia-utils plus the module matching your kernel (nvidia-open, nvidia-open-lts, or nvidia-open-dkms), then reboot'
		}
	}
	return DoctorCheck{
		name:   name
		ok:     true
		detail: 'NVIDIA kernel module ${p.module_version} loaded on kernel ${p.running_kernel} (module presence is not NVENC/Vulkan qualification; validate encoding separately)'
	}
}

// GpuPciDevice is one injected PCI fact for topology classification.
// vendor_id/class_id accept sysfs spellings ('0x10de', '0x030200') or
// bare hex; the pure logic below normalizes them.
pub struct GpuPciDevice {
pub:
	vendor_id string
	class_id  string
	boot_vga  bool
}

// GpuTopology carries probed PCI display facts so topology diagnosis
// stays pure and unit-testable, mirroring GpuCoherence. The sysfs read
// lives only in gaming_gpu_topology_probe.
pub struct GpuTopology {
pub:
	devices []GpuPciDevice
}

fn gpu_normalize_hex(value string) string {
	normalized := value.trim_space().to_lower()
	if normalized.starts_with('0x') {
		return normalized[2..]
	}
	return normalized
}

fn gpu_vendor_key(vendor_id string) string {
	return gpu_normalize_hex(vendor_id)
}

// gpu_is_display_class reports PCI base class 0x03 (display controller).
fn gpu_is_display_class(class_id string) bool {
	normalized := gpu_normalize_hex(class_id)
	return normalized.len >= 2 && normalized[0..2] == '03'
}

fn gpu_vendor_label(vendor_id string) string {
	return match gpu_vendor_key(vendor_id) {
		'10de' { 'nvidia' }
		'1002' { 'amd' }
		'8086' { 'intel' }
		'1234', '1af4', '1b36', '15ad', '80ee', '1414' { 'virtual' }
		else { 'other' }
	}
}

// gpu_topology_class classifies display-class devices by vendor only:
// Intel counts as integrated and NVIDIA/AMD as discrete, which cannot
// distinguish e.g. an AMD APU or Intel Arc by vendor alone. It is an
// observation for diagnostics, never a qualification.
pub fn gpu_topology_class(p GpuTopology) string {
	mut integrated := 0
	mut discrete := 0
	mut virtual := 0
	mut display := 0
	for d in p.devices {
		if !gpu_is_display_class(d.class_id) {
			continue
		}
		display++
		match gpu_vendor_label(d.vendor_id) {
			'intel' { integrated++ }
			'nvidia', 'amd' { discrete++ }
			'virtual' { virtual++ }
			else {}
		}
	}
	if display == 0 {
		return 'unknown'
	}
	if virtual == display {
		return 'virtual'
	}
	if integrated > 0 && discrete > 0 {
		return 'hybrid'
	}
	if integrated > 0 {
		return 'integrated-only'
	}
	if discrete == 1 {
		return 'single-dGPU'
	}
	return 'unknown'
}

// gpu_topology_check is always ok: topology is an observation, and no
// package, env, PRIME, or session decision is made from it here.
pub fn gpu_topology_check(p GpuTopology) DoctorCheck {
	mut nvidia := 0
	mut amd := 0
	mut intel := 0
	mut virtual := 0
	mut other := 0
	mut display := 0
	mut boot_vga := 0
	for d in p.devices {
		if !gpu_is_display_class(d.class_id) {
			continue
		}
		display++
		if d.boot_vga {
			boot_vga++
		}
		match gpu_vendor_label(d.vendor_id) {
			'nvidia' { nvidia++ }
			'amd' { amd++ }
			'intel' { intel++ }
			'virtual' { virtual++ }
			else { other++ }
		}
	}
	return DoctorCheck{
		name:   'gpu-topology'
		ok:     true
		detail: '${gpu_topology_class(p)}: ${display} display-class device(s) (nvidia=${nvidia} amd=${amd} intel=${intel} virtual=${virtual} other=${other}), boot_vga=${boot_vga} (detection is not qualification; topology observation only, no PRIME/session change)'
	}
}

fn gaming_gpu_topology_probe() GpuTopology {
	mut devices := []GpuPciDevice{}
	for entry in os.ls('/sys/bus/pci/devices') or { []string{} } {
		base := '/sys/bus/pci/devices/${entry}'
		class_id := (os.read_file('${base}/class') or { '' }).trim_space()
		if !gpu_is_display_class(class_id) {
			continue
		}
		devices << GpuPciDevice{
			vendor_id: (os.read_file('${base}/vendor') or { '' }).trim_space()
			class_id:  class_id
			boot_vga:  (os.read_file('${base}/boot_vga') or { '' }).trim_space() == '1'
		}
	}
	return GpuTopology{
		devices: devices
	}
}

fn gaming_gpu_probe() GpuCoherence {
	mut has_nvidia := false
	for entry in os.ls('/sys/bus/pci/devices') or { []string{} } {
		vendor := os.read_file('/sys/bus/pci/devices/${entry}/vendor') or { '' }
		if vendor.trim_space() == '0x10de' {
			has_nvidia = true
			break
		}
	}
	module_version := (os.read_file('/sys/module/nvidia/version') or { '' }).trim_space()
	return GpuCoherence{
		has_nvidia:        has_nvidia
		module_version:    module_version
		has_userspace:     os.is_file('/usr/bin/nvidia-smi')
		running_kernel:    os.uname().release
		installed_kernels: os.ls('/usr/lib/modules') or { []string{} }
	}
}

// gaming_selection_state never fails: it returns the selection, whether
// a file was present, and the load error (empty when readable). Doctor
// uses it so one broken state file cannot hide independent checks.
fn gaming_selection_state() (GamingSelection, bool, string) {
	sel, present := load_gaming_selection() or {
		return GamingSelection{
			schema_version: gaming_schema_version
		}, false, err.msg()
	}
	return sel, present, ''
}

// gaming_doctor_checks is read-only. Platform probes report whether the
// hardware-neutral Gaming platform is usable; application probes (Steam)
// report capability only. A missing controller never fails Desktop
// Gaming readiness; it is reported as an observation because only the
// Handheld specialization requires one, on qualified hardware.
// lts_fallback_from_names reports whether an LTS kernel is present given the
// names seen in /boot and under /usr/lib/modules. /boot alone is not enough:
// a standard Arch ESP mounts vfat with fmask=0077, so an unprivileged doctor
// cannot list it even when the LTS kernel is installed (or running).
fn lts_fallback_from_names(boot_names []string, module_names []string) bool {
	for name in boot_names {
		if name.starts_with('vmlinuz-linux-lts') {
			return true
		}
	}
	for name in module_names {
		if name.contains('-lts') {
			return true
		}
	}
	return false
}

fn lts_fallback_present() bool {
	boot := os.ls('/boot') or { []string{} }
	mods := os.ls('/usr/lib/modules') or { []string{} }
	return lts_fallback_from_names(boot, mods)
}

pub fn gaming_doctor_checks() []DoctorCheck {
	mut checks := []DoctorCheck{}
	// An invalid selection fails its own check but never hides the
	// independent capability checks below: diagnostics matter most
	// precisely when state is broken. Without a readable selection,
	// Steam is treated as not selected (informational only).
	sel, present, load_error := gaming_selection_state()
	if load_error.len > 0 {
		checks << DoctorCheck{
			name:   'gaming-selection'
			ok:     false
			detail: 'invalid selection state: ${load_error}'
		}
	} else {
		checks << DoctorCheck{
			name:   'gaming-selection'
			ok:     true
			detail: if present {
				'recorded: ${sel.specializations.len} specialization(s), ${sel.applications.len} application(s)'
			} else {
				'no selection recorded (Gaming is Supported; optional selections are explicit opt-ins)'
			}
		}
	}
	checks << bin_check('vulkan-tools', 'vulkaninfo')
	icd_dir := '/usr/share/vulkan/icd.d'
	icd_entries := os.ls(icd_dir) or { []string{} }
	checks << DoctorCheck{
		name:   'vulkan-icd'
		ok:     icd_entries.len > 0
		detail: if icd_entries.len > 0 {
			'${icd_entries.len} Vulkan ICD(s) registered in ${icd_dir} (registration is not hardware qualification)'
		} else {
			'no Vulkan ICD registered in ${icd_dir}'
		}
	}
	checks << file_check('vulkan-32bit-loader', '/usr/lib32/libvulkan.so.1',
		'32-bit Vulkan loader present (driver qualification is a hardware decision, not checked here)')
	checks << gpu_coherence_check(gaming_gpu_probe())
	checks << gpu_topology_check(gaming_gpu_topology_probe())
	// Steam is proprietary opt-in: missing Steam only fails readiness
	// when the recorded selection actually selected it.
	mut steam_check := bin_check('steam', 'steam')
	if !steam_check.ok && 'steam' !in sel.applications {
		steam_check = DoctorCheck{
			name:   steam_check.name
			ok:     true
			detail: 'not selected (explicit opt-in only); ${steam_check.detail}'
		}
	}
	checks << steam_check
	checks << bin_check('gamemode', 'gamemoderun')
	// Gamescope is required only by the Handheld session; MangoHud is an
	// optional overlay. Absent is a warning elsewhere, never a failure.
	if 'handheld' in sel.specializations {
		checks << bin_check('gamescope', 'gamescope')
	} else {
		checks << optional_bin_check('gamescope', 'gamescope', 'only the Handheld session needs it; also usable per game with horneroctl gaming launch-options')
	}
	checks << optional_bin_check('mangohud', 'mangohud', 'optional frametime overlay')
	checks << gaming_probe_checks(sel)
	checks << bin_check('pipewire', 'pipewire')
	checks << bin_check('wireplumber', 'wireplumber')
	portal := '/usr/lib/xdg-desktop-portal'
	checks << file_check('xdg-desktop-portal', portal, portal)
	mut controllers := 0
	for entry in os.ls('/dev/input') or { []string{} } {
		if entry.starts_with('js') {
			controllers++
		}
	}
	checks << DoctorCheck{
		name:   'controllers'
		ok:     true
		detail: if controllers > 0 {
			'${controllers} controller device(s) visible in /dev/input (detection is not Handheld qualification)'
		} else {
			'no controller detected (optional for Desktop Gaming; required only by the Handheld specialization on qualified hardware)'
		}
	}
	// Recovery readiness is probed, never asserted: a fallback kernel
	// image or a snapshot tool must actually be present.
	lts_kernel := lts_fallback_present()
	snapshot_tool := bin_check('snapper', 'snapper').ok || bin_check('timeshift', 'timeshift').ok
	checks << DoctorCheck{
		name:   'recovery-readiness'
		ok:     lts_kernel || snapshot_tool
		detail: if lts_kernel {
			'LTS fallback kernel present in /boot; graphics recovery uses the system update/snapshot path and gaming doctor changes nothing'
		} else if snapshot_tool {
			'snapshot tool present; graphics recovery uses the system update/snapshot path and gaming doctor changes nothing'
		} else {
			'no LTS fallback kernel or snapshot tool detected; install linux-lts or configure snapshots before graphics-sensitive updates'
		}
	}
	return checks
}

pub fn gaming_doctor_result() CommandResult {
	checks := gaming_doctor_checks()
	mut lines := []string{}
	mut failed := 0
	mut data := map[string]string{}
	for c in checks {
		mark := if !c.ok {
			'FAIL'
		} else if c.warn {
			'WARN'
		} else {
			'ok'
		}
		if !c.ok {
			failed++
		}
		lines << '${mark}  ${c.name}: ${redact_secrets(c.detail)}'
		data[c.name] = if !c.ok {
			'fail'
		} else if c.warn {
			'warn'
		} else {
			'ok'
		}
	}
	if failed == 0 {
		lines << 'gaming doctor: all ${checks.len} checks passed'
	} else {
		lines << 'gaming doctor: ${failed}/${checks.len} checks failed'
	}
	return CommandResult{
		command: 'gaming doctor'
		ok:      failed == 0
		message: lines.join('\n')
		data:    data
	}
}
