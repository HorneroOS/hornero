module hornero_core

import os
import x.json2

// Declarative rootless Podman developer environments (`horneroctl devbox`).
// Security boundary: containers run in a rootless Podman user namespace with
// `--userns=keep-id`, `--security-opt no-new-privileges:true`, and an explicit
// workspace bind mount. This is rootless container isolation (namespaces +
// unprivileged UID mapping), NOT VM-level isolation, and is distinct from
// `horneroctl agent run --sandbox` (Bubblewrap host-filesystem cage). Host
// Docker socket passthrough (`docker.sock`) and `--privileged` are forbidden.

pub const devbox_label = 'io.hornero.devbox=true'
pub const devbox_label_key = 'io.hornero.devbox'
pub const devbox_label_value = 'true'
pub const devbox_workspace_label_key = 'io.hornero.devbox.workspace'
pub const devbox_init_packages_label_key = 'io.hornero.devbox.init_packages'
pub const devbox_shims_label_key = 'io.hornero.devbox.shims'
pub const devbox_max_name_len = 64
pub const devbox_max_image_len = 256

pub struct DevboxEntry {
pub:
	name      string
	id        string
	image     string
	status    string
	state     string
	workspace string
}

pub struct DevboxMount {
pub:
	source      string
	destination string
	mode        string
	rw          bool
}

pub struct DevboxInspectInfo {
pub:
	name              string
	id                string
	image             string
	state             string
	running           bool
	workspace         string
	managed           bool
	labels            map[string]string
	mounts            []DevboxMount
	has_docker_socket bool
}

pub struct DevboxCreateOptions {
pub:
	name          string
	image         string
	workspace     string
	init_packages []string
	extra_mounts  []string
	privileged    bool
	dry_run       bool
	yes           bool
}

fn devbox_env_or(key string, fallback string) string {
	val := os.getenv(key).trim_space()
	if val != '' {
		return val
	}
	return fallback
}

fn devbox_resolve_exec(env_key string, default_name string) string {
	env := os.getenv(env_key).trim_space()
	if env != '' {
		if env.contains('/') {
			return if os.is_file(env) { env } else { '' }
		}
		return find_on_path(env)
	}
	return find_on_path(default_name)
}

fn devbox_current_user() string {
	for k in ['HORNERO_DEVBOX_USER', 'USER', 'LOGNAME'] {
		val := os.getenv(k).trim_space()
		if val != '' {
			return val
		}
	}
	return ''
}

fn devbox_has_control_chars(s string) bool {
	for c in s.bytes() {
		if c < 0x20 || c == 0x7f {
			return true
		}
	}
	return false
}

fn devbox_contains_docker_socket(s string) bool {
	lower := s.to_lower()
	return lower.contains('docker.sock') || lower.contains('/var/run/docker')
}

// validate_devbox_name validates a devbox container name against a strict
// allowlist (`[a-zA-Z0-9][a-zA-Z0-9_.-]*`), rejecting control chars and
// oversized names.
pub fn validate_devbox_name(raw string) !string {
	if raw == '' {
		return error('devbox name must not be empty')
	}
	if raw.len > devbox_max_name_len {
		return error('devbox name exceeds maximum length (${devbox_max_name_len})')
	}
	if devbox_has_control_chars(raw) {
		return error('devbox name contains control characters')
	}
	if raw.contains('..') {
		return error('devbox name must not contain ".."')
	}
	bytes := raw.bytes()
	if !bytes[0].is_alnum() {
		return error('invalid devbox name "${raw}": must start with [a-zA-Z0-9] (allowed: [a-zA-Z0-9][a-zA-Z0-9_.-]*)')
	}
	for c in bytes[1..] {
		if !(c.is_alnum() || c in [`_`, `.`, `-`]) {
			return error('invalid devbox name "${raw}": allowed pattern [a-zA-Z0-9][a-zA-Z0-9_.-]*')
		}
	}
	return raw
}

// validate_devbox_image validates an OCI container image reference, rejecting
// leading flags (such as `--privileged`), whitespace, control chars, and
// docker.sock references.
pub fn validate_devbox_image(raw string) !string {
	if raw == '' {
		return error('image reference is required (--image <ref>)')
	}
	if raw.len > devbox_max_image_len {
		return error('image reference exceeds maximum length (${devbox_max_image_len})')
	}
	if devbox_has_control_chars(raw) {
		return error('image reference contains control characters')
	}
	if raw.starts_with('-') {
		return error('invalid image reference "${raw}": must not start with "-"')
	}
	if devbox_contains_docker_socket(raw) {
		return error('invalid image reference "${raw}": hostDockerSocket is forbidden')
	}
	if raw.contains('..') {
		return error('invalid image reference "${raw}": must not contain ".."')
	}
	mut has_alnum := false
	for c in raw.bytes() {
		if c.is_alnum() {
			has_alnum = true
			continue
		}
		if c !in [`.`, `_`, `:`, `/`, `@`, `-`] {
			return error('invalid image reference "${raw}": disallowed character "${c.ascii_str()}"')
		}
	}
	if !has_alnum {
		return error('invalid image reference "${raw}"')
	}
	return raw
}

// validate_devbox_workspace validates and canonicalizes the host workspace
// directory bound into a devbox, refusing `/`, control chars, `:`, and any
// host Docker socket path.
pub fn validate_devbox_workspace(raw string) !string {
	if raw == '' {
		return error('workspace path must not be empty')
	}
	if devbox_has_control_chars(raw) {
		return error('workspace path contains control characters')
	}
	if devbox_contains_docker_socket(raw) {
		return error('refusing workspace "${raw}": host Docker socket passthrough is forbidden')
	}
	clean := strip_trailing_slashes(agent_config_canonical(raw))
	if clean == '' || clean == '/' {
		return error('workspace cannot be "/"')
	}
	if devbox_contains_docker_socket(clean) {
		return error('refusing workspace "${clean}": host Docker socket passthrough is forbidden')
	}
	if clean.contains(':') {
		return error('workspace path cannot contain ":" (Podman volume delimiter): ${clean}')
	}
	return clean
}

// validate_devbox_init_packages validates optional package names passed to
// `--init-packages`, rejecting flags, whitespace, and control characters.
pub fn validate_devbox_init_packages(pkgs []string) ![]string {
	mut out := []string{}
	mut seen := map[string]bool{}
	for raw in pkgs {
		if raw == '' {
			return error('package name in --init-packages must not be empty')
		}
		if raw.len > 128 {
			return error('package name in --init-packages exceeds maximum length (128)')
		}
		if devbox_has_control_chars(raw) {
			return error('package name in --init-packages contains control characters')
		}
		if raw.starts_with('-') {
			return error('invalid package name "${raw}" in --init-packages: flags are not allowed')
		}
		if devbox_contains_docker_socket(raw) {
			return error('invalid package name "${raw}" in --init-packages')
		}
		bytes := raw.bytes()
		if !bytes[0].is_alnum() {
			return error('invalid package name "${raw}" in --init-packages')
		}
		for c in bytes[1..] {
			if !(c.is_alnum() || c in [`+`, `.`, `_`, `-`]) {
				return error('invalid package name "${raw}" in --init-packages')
			}
		}
		if raw !in seen {
			seen[raw] = true
			out << raw
		}
	}
	return out
}

// parse_devbox_init_packages_csv parses a comma-separated `--init-packages`
// value and validates every package name.
pub fn parse_devbox_init_packages_csv(raw string) ![]string {
	if raw.trim_space() == '' {
		return error('--init-packages requires a non-empty comma-separated list')
	}
	parts := raw.split(',')
	mut items := []string{}
	for part in parts {
		trimmed := part.trim_space()
		if trimmed == '' {
			return error('--init-packages contains an empty package entry')
		}
		items << trimmed
	}
	return validate_devbox_init_packages(items)
}

fn validate_devbox_extra_mounts(mounts []string) ! {
	for m in mounts {
		if devbox_has_control_chars(m) {
			return error('mount specification contains control characters')
		}
		if devbox_contains_docker_socket(m) {
			return error('refusing host Docker socket mount (${m}): hostDockerSocket is forbidden')
		}
		return error('custom mount "${m}" is not supported; use --workspace <dir>')
	}
}

fn devbox_init_packages_args(name string, image string, pkgs []string) []string {
	if pkgs.len == 0 {
		return []string{}
	}
	lower_img := image.to_lower()
	mut args := ['exec', name]
	if lower_img.contains('alpine') {
		args << ['apk', 'add', '--no-cache']
	} else if lower_img.contains('ubuntu') || lower_img.contains('debian') {
		args << ['env', 'DEBIAN_FRONTEND=noninteractive', 'apt-get', 'install', '-y']
	} else if lower_img.contains('fedora') || lower_img.contains('centos')
		|| lower_img.contains('rocky') || lower_img.contains('alma')
		|| lower_img.contains('rhel') {
		args << ['dnf', 'install', '-y']
	} else {
		args << ['pacman', '-S', '--noconfirm', '--needed']
	}
	for pkg in pkgs {
		args << pkg
	}
	return args
}

fn devbox_check_subid_file(path string, user string) (bool, string) {
	if user == '' {
		return false, 'current user unknown (cannot verify ${path})'
	}
	if !os.is_file(path) {
		return false, '${path} not found'
	}
	content := os.read_file(path) or { return false, 'cannot read ${path}: ${err.msg()}' }
	for raw_line in content.split_into_lines() {
		line := raw_line.trim_space()
		if line == '' || line.starts_with('#') {
			continue
		}
		parts := line.split(':')
		if parts.len >= 3 && parts[0] == user && parts[2].int() > 0 {
			return true, '${user}:${parts[1]}:${parts[2]} in ${path}'
		}
	}
	return false, 'no subordinate ID mapping for user "${user}" in ${path}'
}

fn devbox_parse_podman_info_rootless(raw string) !(bool, string) {
	trimmed := raw.trim_space()
	if trimmed == '' {
		return error('empty output from podman info')
	}
	decoded := json2.decode[json2.Any](trimmed) or {
		return error('invalid JSON from podman info: ${err.msg()}')
	}
	if decoded !is map[string]json2.Any {
		return error('unexpected JSON shape from podman info')
	}
	root := decoded.as_map()
	mut version := ''
	if ver_any := root['version'] {
		if ver_any is map[string]json2.Any {
			version = j_str(ver_any.as_map(), 'Version')
		}
	}
	if host_any := root['host'] {
		if host_any is map[string]json2.Any {
			host := host_any.as_map()
			if sec_any := host['security'] {
				if sec_any is map[string]json2.Any {
					sec := sec_any.as_map()
					if 'rootless' in sec {
						return j_bool(sec, 'rootless'), version
					}
				}
			}
			if 'rootless' in host {
				return j_bool(host, 'rootless'), version
			}
		}
	}
	if 'rootless' in root {
		return j_bool(root, 'rootless'), version
	}
	return false, version
}

fn devbox_extract_labels(obj map[string]json2.Any) map[string]string {
	mut labels := map[string]string{}
	if cfg_any := obj['Config'] {
		if cfg_any is map[string]json2.Any {
			cfg := cfg_any.as_map()
			if lbl_any := cfg['Labels'] {
				if lbl_any is map[string]json2.Any {
					for k, v in lbl_any.as_map() {
						labels[k] = v.str()
					}
				}
			}
		}
	}
	if labels.len == 0 {
		if lbl_any := obj['Labels'] {
			if lbl_any is map[string]json2.Any {
				for k, v in lbl_any.as_map() {
					labels[k] = v.str()
				}
			}
		}
	}
	return labels
}

fn devbox_parse_ps_json(raw string) ![]DevboxEntry {
	trimmed := raw.trim_space()
	if trimmed == '' || trimmed == 'null' || trimmed == '[]' {
		return []DevboxEntry{}
	}
	decoded := json2.decode[json2.Any](trimmed) or {
		return error('invalid JSON from podman ps: ${err.msg()}')
	}
	if decoded is json2.Null {
		return []DevboxEntry{}
	}
	if decoded !is []json2.Any {
		return error('unexpected JSON shape from podman ps (expected array)')
	}
	mut entries := []DevboxEntry{}
	for item in decoded.as_array() {
		if item !is map[string]json2.Any {
			continue
		}
		m := item.as_map()
		labels := devbox_extract_labels(m)
		if labels.len > 0 && (labels[devbox_label_key] or { '' }) != devbox_label_value {
			continue
		}
		mut name := ''
		names := j_str_list(m, 'Names')
		if names.len > 0 {
			name = names[0].trim_left('/')
		} else {
			name = j_str(m, 'Name').trim_left('/')
		}
		if name == '' {
			continue
		}
		mut workspace := labels[devbox_workspace_label_key] or { '' }
		if workspace == '' {
			if mounts_any := m['Mounts'] {
				if mounts_any is []json2.Any {
					for mt in mounts_any.as_array() {
						if mt is map[string]json2.Any {
							src := j_str(mt.as_map(), 'Source')
							if src != '' {
								workspace = src
								break
							}
						} else {
							s := mt.str()
							if s != '' {
								workspace = s
								break
							}
						}
					}
				}
			}
		}
		status := j_str(m, 'Status')
		state := j_str(m, 'State')
		entries << DevboxEntry{
			name:      name
			id:        j_str(m, 'Id')
			image:     j_str(m, 'Image')
			status:    if status != '' { status } else { state }
			state:     if state != '' { state } else { status }
			workspace: workspace
		}
	}
	return entries
}

fn devbox_inspect(podman_bin string, name string) !DevboxInspectInfo {
	rep := run_exec(ExecSpec{
		prog:        podman_bin
		args:        ['inspect', name]
		dry_run:     false
		timeout_sec: 15
	})
	if !rep.ok {
		detail := if rep.output != '' { rep.output } else { 'exit ${rep.exit_code}' }
		return error('devbox "${name}" not found or inspect failed: ${detail}')
	}
	trimmed := rep.output.trim_space()
	if trimmed == '' || trimmed == '[]' || trimmed == 'null' {
		return error('devbox "${name}" not found')
	}
	decoded := json2.decode[json2.Any](trimmed) or {
		return error('invalid JSON from podman inspect: ${err.msg()}')
	}
	mut obj := map[string]json2.Any{}
	if decoded is []json2.Any {
		arr := decoded.as_array()
		if arr.len == 0 || arr[0] !is map[string]json2.Any {
			return error('devbox "${name}" not found')
		}
		obj = arr[0].as_map()
	} else if decoded is map[string]json2.Any {
		obj = decoded.as_map()
	} else {
		return error('unexpected JSON shape from podman inspect')
	}

	labels := devbox_extract_labels(obj)
	managed := (labels[devbox_label_key] or { '' }) == devbox_label_value
	mut state_str := ''
	mut running := false
	if st_any := obj['State'] {
		if st_any is map[string]json2.Any {
			st := st_any.as_map()
			state_str = j_str(st, 'Status')
			running = j_bool(st, 'Running')
			if state_str == '' && running {
				state_str = 'running'
			}
		} else {
			state_str = st_any.str()
			running = state_str.to_lower() == 'running'
		}
	}
	mut image := j_str(obj, 'ImageName')
	if image == '' {
		if cfg_any := obj['Config'] {
			if cfg_any is map[string]json2.Any {
				image = j_str(cfg_any.as_map(), 'Image')
			}
		}
	}
	if image == '' {
		image = j_str(obj, 'Image')
	}

	mut mounts := []DevboxMount{}
	mut has_docker_sock := false
	if mounts_any := obj['Mounts'] {
		if mounts_any is []json2.Any {
			for mt in mounts_any.as_array() {
				if mt is map[string]json2.Any {
					mm := mt.as_map()
					src := j_str(mm, 'Source')
					dst := j_str(mm, 'Destination')
					if devbox_contains_docker_socket(src) || devbox_contains_docker_socket(dst) {
						has_docker_sock = true
					}
					mounts << DevboxMount{
						source:      src
						destination: dst
						mode:        j_str(mm, 'Mode')
						rw:          if 'RW' in mm { j_bool(mm, 'RW') } else { true }
					}
				}
			}
		}
	}
	mut workspace := labels[devbox_workspace_label_key] or { '' }
	if workspace == '' && mounts.len > 0 {
		workspace = mounts[0].source
	}
	inspected_name := j_str(obj, 'Name').trim_left('/')
	return DevboxInspectInfo{
		name:              if inspected_name != '' { inspected_name } else { name }
		id:                j_str(obj, 'Id')
		image:             image
		state:             if state_str != '' { state_str } else { 'unknown' }
		running:           running
		workspace:         workspace
		managed:           managed
		labels:            labels
		mounts:            mounts
		has_docker_socket: has_docker_sock
	}
}

fn devbox_shim_dir() string {
	override := os.getenv('HORNERO_DEVBOX_SHIM_DIR').trim_space()
	if override != '' {
		return override
	}
	home := os.home_dir()
	if home == '' {
		return ''
	}
	return os.join_path(home, '.local', 'bin')
}

fn devbox_find_host_shims(name string, labels map[string]string) []string {
	mut shims := []string{}
	mut seen := map[string]bool{}
	raw_meta := labels[devbox_shims_label_key] or { '' }
	if raw_meta != '' {
		for item in raw_meta.split(',') {
			trimmed := item.trim_space()
			if trimmed != '' && trimmed !in seen {
				seen[trimmed] = true
				shims << trimmed
			}
		}
	}
	shim_dir := devbox_shim_dir()
	if shim_dir != '' && os.is_dir(shim_dir) {
		entries := os.ls(shim_dir) or { []string{} }
		for entry in entries {
			path := os.join_path(shim_dir, entry)
			if os.is_link(path) || !os.is_file(path) {
				continue
			}
			if os.file_size(path) > 65536 {
				continue
			}
			body := os.read_file(path) or { continue }
			is_hornero_shim := body.contains('# hornero-devbox-shim: ${name}')
			is_exec_shim := (body.contains('podman exec') || body.contains('distrobox-enter'))
				&& (body.contains(' ${name} ') || body.contains('"${name}"')
					|| body.contains("'${name}'"))
			if (is_hornero_shim || is_exec_shim) && entry !in seen {
				seen[entry] = true
				shims << entry
			}
		}
	}
	shims.sort()
	return shims
}

// devbox_doctor_result runs strictly read-only environment probes for rootless
// Podman, /etc/subuid + /etc/subgid mappings, optional distrobox availability,
// and absence of host Docker socket passthrough.
pub fn devbox_doctor_result() CommandResult {
	mut checks := []DoctorCheck{}
	mut rootless := false
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')

	if podman_bin == '' {
		checks << DoctorCheck{
			name:   'podman'
			ok:     false
			detail: 'podman not found on PATH (set HORNERO_PODMAN_BIN or install podman)'
		}
	} else {
		rep := run_exec(ExecSpec{
			prog:        podman_bin
			args:        ['info', '--format', 'json']
			dry_run:     false
			timeout_sec: 10
		})
		if !rep.ok {
			detail := if rep.output != '' { rep.output } else { 'exit ${rep.exit_code}' }
			checks << DoctorCheck{
				name:   'podman'
				ok:     false
				detail: '${podman_bin} info failed: ${detail}'
			}
		} else {
			is_rootless, ver := devbox_parse_podman_info_rootless(rep.output) or {
				checks << DoctorCheck{
					name:   'podman'
					ok:     false
					detail: err.msg()
				}
				false, ''
			}
			if checks.len == 0 {
				rootless = is_rootless
				ver_tag := if ver != '' { ' v${ver}' } else { '' }
				checks << DoctorCheck{
					name:   'podman'
					ok:     is_rootless
					detail: if is_rootless {
						'${podman_bin}${ver_tag} (rootless=true)'
					} else {
						'${podman_bin}${ver_tag} is not running in rootless mode (host.security.rootless=false)'
					}
				}
			}
		}
	}

	user := devbox_current_user()
	subuid_file := devbox_env_or('HORNERO_SUBUID_FILE', '/etc/subuid')
	subgid_file := devbox_env_or('HORNERO_SUBGID_FILE', '/etc/subgid')
	subuid_ok, subuid_detail := devbox_check_subid_file(subuid_file, user)
	checks << DoctorCheck{
		name:   'subuid'
		ok:     subuid_ok
		detail: subuid_detail
	}
	subgid_ok, subgid_detail := devbox_check_subid_file(subgid_file, user)
	checks << DoctorCheck{
		name:   'subgid'
		ok:     subgid_ok
		detail: subgid_detail
	}

	distrobox_bin := devbox_resolve_exec('HORNERO_DISTROBOX_BIN', 'distrobox')
	checks << DoctorCheck{
		name:   'distrobox'
		ok:     true
		warn:   distrobox_bin == ''
		detail: if distrobox_bin != '' {
			'${distrobox_bin} (optional wrapper available)'
		} else {
			'distrobox not found on PATH (optional; rootless podman backend remains available)'
		}
	}

	mut passthrough_detail := ''
	mut passthrough_ok := true
	for env_name in ['DOCKER_HOST', 'CONTAINER_HOST'] {
		val := os.getenv(env_name).trim_space()
		if val != '' && devbox_contains_docker_socket(val) {
			passthrough_ok = false
			passthrough_detail = 'host Docker socket passthrough detected in ${env_name}=${val} (hostDockerSocket is forbidden)'
			break
		}
	}
	if passthrough_ok && podman_bin != '' {
		ps_rep := run_exec(ExecSpec{
			prog:        podman_bin
			args:        ['ps', '-a', '--filter', 'label=${devbox_label}', '--format', 'json']
			dry_run:     false
			timeout_sec: 10
		})
		if ps_rep.ok {
			entries := devbox_parse_ps_json(ps_rep.output) or { []DevboxEntry{} }
			for e in entries {
				if devbox_contains_docker_socket(e.workspace) {
					passthrough_ok = false
					passthrough_detail = 'host Docker socket mount detected on devbox "${e.name}" (hostDockerSocket is forbidden)'
					break
				}
			}
		}
	}
	if passthrough_ok {
		docker_sock := devbox_env_or('HORNERO_DOCKER_SOCK_PATH', '/var/run/docker.sock')
		passthrough_detail = if os.exists(docker_sock) {
			'no host Docker socket passthrough configured (host ${docker_sock} is blocked from devboxes)'
		} else {
			'no host Docker socket passthrough configured (${docker_sock} absent; hostDockerSocket: forbidden)'
		}
	}
	checks << DoctorCheck{
		name:   'docker-socket-passthrough'
		ok:     passthrough_ok
		detail: passthrough_detail
	}

	mut lines := []string{}
	mut failed := 0
	mut warnings := 0
	mut data := map[string]string{}
	mut payload_checks := []json2.Any{}
	for c in checks {
		status := if !c.ok {
			'fail'
		} else if c.warn {
			'warn'
		} else {
			'ok'
		}
		mark := if !c.ok {
			'FAIL'
		} else if c.warn {
			'warn'
		} else {
			'ok'
		}
		if !c.ok {
			failed++
		} else if c.warn {
			warnings++
		}
		clean_detail := redact_secrets(c.detail)
		lines << '${mark}  ${c.name}: ${clean_detail}'
		data[c.name] = status
		payload_checks << json2.Any({
			'name':   json2.Any(c.name)
			'status': json2.Any(status)
			'ok':     json2.Any(c.ok)
			'warn':   json2.Any(c.warn)
			'detail': json2.Any(clean_detail)
		})
	}
	passed := checks.len - failed
	data['rootless'] = rootless.str()
	data['user'] = user
	data['distrobox_present'] = (distrobox_bin != '').str()
	data['failed'] = failed.str()
	data['warnings'] = warnings.str()
	data['passed'] = passed.str()
	if failed == 0 {
		lines << 'devbox doctor: ${checks.len} checks passed (${warnings} warning(s))'
	} else {
		lines << 'devbox doctor: ${failed}/${checks.len} checks failed (${warnings} warning(s))'
	}
	payload := {
		'ok':                json2.Any(failed == 0)
		'rootless':          json2.Any(rootless)
		'user':              json2.Any(user)
		'distrobox_present': json2.Any(distrobox_bin != '')
		'failed':            json2.Any(failed)
		'warnings':          json2.Any(warnings)
		'passed':            json2.Any(passed)
		'checks':            json2.Any(payload_checks)
	}
	return CommandResult{
		command: 'devbox doctor'
		ok:      failed == 0
		message: lines.join('\n')
		data:    data
		payload: payload
	}
}

// devbox_list_result lists Hornero-managed rootless devboxes (`io.hornero.devbox=true`).
pub fn devbox_list_result() CommandResult {
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')
	if podman_bin == '' {
		return fail_result('devbox list', 'podman not found on PATH. Set HORNERO_PODMAN_BIN or install podman.')
	}
	rep := run_exec(ExecSpec{
		prog:        podman_bin
		args:        ['ps', '-a', '--filter', 'label=${devbox_label}', '--format', 'json']
		dry_run:     false
		timeout_sec: 15
	})
	if !rep.ok {
		detail := if rep.output != '' { rep.output } else { 'exit ${rep.exit_code}' }
		return fail_result('devbox list', 'podman ps failed: ${detail}')
	}
	entries := devbox_parse_ps_json(rep.output) or {
		return fail_result('devbox list', err.msg())
	}

	mut lines := []string{}
	mut payload_entries := []json2.Any{}
	if entries.len == 0 {
		lines << 'No Hornero-managed devboxes found (label ${devbox_label}).'
	} else {
		lines << 'Hornero-managed devboxes (${entries.len}):'
		for e in entries {
			ws := if e.workspace != '' { e.workspace } else { '(none)' }
			lines << '  ${e.name:-20s}  ${e.status:-18s}  ${e.image:-28s}  workspace=${ws}'
			payload_entries << json2.Any({
				'name':      json2.Any(e.name)
				'id':        json2.Any(e.id)
				'image':     json2.Any(e.image)
				'status':    json2.Any(e.status)
				'state':     json2.Any(e.state)
				'workspace': json2.Any(e.workspace)
			})
		}
	}
	encoded := json2.encode(entries, escape_unicode: true)
	data := {
		'count':        entries.len.str()
		'label':        devbox_label
		'command_line': rep.command_line
		'devboxes':     encoded
	}
	payload := {
		'count':    json2.Any(entries.len)
		'label':    json2.Any(devbox_label)
		'devboxes': json2.Any(payload_entries)
	}
	return ok_result_payload('devbox list', lines.join('\n'), data, payload)
}

// devbox_status_result inspects a Hornero-managed devbox and reports its
// state, image, mounts, and exported host shims.
pub fn devbox_status_result(raw_name string) CommandResult {
	name := validate_devbox_name(raw_name) or { return fail_result('devbox status', err.msg()) }
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')
	if podman_bin == '' {
		return fail_result('devbox status', 'podman not found on PATH. Set HORNERO_PODMAN_BIN or install podman.')
	}
	info := devbox_inspect(podman_bin, name) or { return fail_result('devbox status', err.msg()) }
	if !info.managed {
		return fail_result('devbox status', 'container "${name}" is not managed by Hornero (missing label ${devbox_label})')
	}
	shims := devbox_find_host_shims(info.name, info.labels)

	mut mount_lines := []string{}
	mut payload_mounts := []json2.Any{}
	for m in info.mounts {
		rw_tag := if m.rw { 'rw' } else { 'ro' }
		mount_lines << '${m.source} -> ${m.destination} (${rw_tag})'
		payload_mounts << json2.Any({
			'source':      json2.Any(m.source)
			'destination': json2.Any(m.destination)
			'mode':        json2.Any(m.mode)
			'rw':          json2.Any(m.rw)
		})
	}
	mut payload_shims := []json2.Any{}
	for s in shims {
		payload_shims << json2.Any(s)
	}

	ws := if info.workspace != '' { info.workspace } else { '(none)' }
	mounts_txt := if mount_lines.len > 0 { mount_lines.join(', ') } else { 'none' }
	shims_txt := if shims.len > 0 { shims.join(', ') } else { 'none' }
	msg := 'devbox ${info.name}: state=${info.state} image=${info.image} workspace=${ws}\n  mounts: ${mounts_txt}\n  exported_shims: ${shims_txt}'

	data := {
		'name':              info.name
		'id':                info.id
		'managed':           'true'
		'state':             info.state
		'running':           info.running.str()
		'image':             info.image
		'workspace':         info.workspace
		'has_docker_socket': info.has_docker_socket.str()
		'mounts':            json2.encode(info.mounts, escape_unicode: true)
		'shims':             json2.encode(shims, escape_unicode: true)
	}
	payload := {
		'name':              json2.Any(info.name)
		'id':                json2.Any(info.id)
		'managed':           json2.Any(true)
		'state':             json2.Any(info.state)
		'running':           json2.Any(info.running)
		'image':             json2.Any(info.image)
		'workspace':         json2.Any(info.workspace)
		'has_docker_socket': json2.Any(info.has_docker_socket)
		'mounts':            json2.Any(payload_mounts)
		'shims':             json2.Any(payload_shims)
	}
	return ok_result_payload('devbox status', msg, data, payload)
}

// devbox_create_result builds (and when `--yes` is explicitly passed without
// `--dry-run`, executes) a rootless Podman devbox with `--label io.hornero.devbox=true`.
pub fn devbox_create_result(opts DevboxCreateOptions) CommandResult {
	name := validate_devbox_name(opts.name) or { return fail_result('devbox create', err.msg()) }
	if opts.privileged {
		return fail_result('devbox create', 'refusing --privileged: host privilege escalation is forbidden in Hornero devboxes')
	}
	validate_devbox_extra_mounts(opts.extra_mounts) or {
		return fail_result('devbox create', err.msg())
	}
	image := validate_devbox_image(opts.image) or { return fail_result('devbox create', err.msg()) }
	raw_ws := if opts.workspace != '' { opts.workspace } else { os.getwd() }
	workspace := validate_devbox_workspace(raw_ws) or {
		return fail_result('devbox create', err.msg())
	}
	init_pkgs := validate_devbox_init_packages(opts.init_packages) or {
		return fail_result('devbox create', err.msg())
	}

	effective_dry_run := opts.dry_run || !opts.yes
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')
	podman_prog := if podman_bin != '' { podman_bin } else { 'podman' }

	mut create_args := [
		'run',
		'-d',
		'--name',
		name,
		'--label',
		devbox_label,
		'--label',
		'${devbox_workspace_label_key}=${workspace}',
	]
	if init_pkgs.len > 0 {
		create_args << ['--label', '${devbox_init_packages_label_key}=${init_pkgs.join(',')}']
	}
	create_args << [
		'--security-opt',
		'no-new-privileges:true',
		'--userns=keep-id',
		'-v',
		'${workspace}:${workspace}:rw',
		'-w',
		workspace,
		image,
		'sleep',
		'infinity',
	]
	mut full_argv := [podman_prog]
	full_argv << create_args
	cmd_line := command_line(podman_prog, create_args)

	init_args := devbox_init_packages_args(name, image, init_pkgs)
	mut init_full_argv := []string{}
	mut init_cmd_line := ''
	if init_args.len > 0 {
		init_full_argv << podman_prog
		init_full_argv << init_args
		init_cmd_line = command_line(podman_prog, init_args)
	}

	mut payload_argv := []json2.Any{}
	for a in full_argv {
		payload_argv << json2.Any(a)
	}
	mut payload_init_argv := []json2.Any{}
	for a in init_full_argv {
		payload_init_argv << json2.Any(a)
	}
	mut payload_pkgs := []json2.Any{}
	for p in init_pkgs {
		payload_pkgs << json2.Any(p)
	}

	mut data := {
		'name':          name
		'image':         image
		'workspace':     workspace
		'label':         devbox_label
		'rootless':      'true'
		'privileged':    'false'
		'dry_run':       effective_dry_run.str()
		'executed':      'false'
		'command_line':  cmd_line
		'argv_json':     json2.encode(full_argv, escape_unicode: true)
		'init_packages': init_pkgs.join(',')
	}
	if init_cmd_line != '' {
		data['init_command_line'] = init_cmd_line
		data['init_argv_json'] = json2.encode(init_full_argv, escape_unicode: true)
	}
	mut payload := {
		'name':          json2.Any(name)
		'image':         json2.Any(image)
		'workspace':     json2.Any(workspace)
		'label':         json2.Any(devbox_label)
		'rootless':      json2.Any(true)
		'privileged':    json2.Any(false)
		'dry_run':       json2.Any(effective_dry_run)
		'executed':      json2.Any(false)
		'command_line':  json2.Any(cmd_line)
		'argv':          json2.Any(payload_argv)
		'init_packages': json2.Any(payload_pkgs)
	}
	if init_cmd_line != '' {
		payload['init_command_line'] = json2.Any(init_cmd_line)
		payload['init_argv'] = json2.Any(payload_init_argv)
	}

	if effective_dry_run {
		mut msg := 'Dry run: would create rootless Hornero devbox "${name}" (${image}, workspace=${workspace}).\nCommand: ${cmd_line}'
		if init_cmd_line != '' {
			msg += '\nInit packages: ${init_cmd_line}'
		}
		if !opts.yes && !opts.dry_run {
			msg += '\nPass --yes to execute.'
		}
		return ok_result_payload('devbox create', msg, data, payload)
	}

	if podman_bin == '' {
		return fail_result_data('devbox create', 'podman not found on PATH. Set HORNERO_PODMAN_BIN or preview with --dry-run.',
			data)
	}
	if !os.is_dir(workspace) {
		return fail_result_data('devbox create', 'workspace directory does not exist: ${workspace}',
			data)
	}

	rep := run_exec(ExecSpec{
		prog:        podman_bin
		args:        create_args
		dry_run:     false
		timeout_sec: 120
	})
	data['executed'] = 'true'
	data['exit_code'] = rep.exit_code.str()
	payload['executed'] = json2.Any(true)
	payload['exit_code'] = json2.Any(rep.exit_code)
	if rep.output != '' {
		data['output'] = rep.output
	}
	if !rep.ok {
		err_msg := if rep.output != '' {
			'podman run failed (exit ${rep.exit_code}): ${rep.output}'
		} else {
			'podman run failed with exit code ${rep.exit_code}'
		}
		return fail_result_data('devbox create', err_msg, data)
	}

	if init_args.len > 0 {
		init_rep := run_exec(ExecSpec{
			prog:        podman_bin
			args:        init_args
			dry_run:     false
			timeout_sec: 300
		})
		data['init_exit_code'] = init_rep.exit_code.str()
		payload['init_exit_code'] = json2.Any(init_rep.exit_code)
		if init_rep.output != '' {
			data['init_output'] = init_rep.output
		}
		if !init_rep.ok {
			err_msg := if init_rep.output != '' {
				'devbox "${name}" created, but --init-packages failed (exit ${init_rep.exit_code}): ${init_rep.output}'
			} else {
				'devbox "${name}" created, but --init-packages failed with exit code ${init_rep.exit_code}'
			}
			return fail_result_data('devbox create', err_msg, data)
		}
	}

	return ok_result_payload('devbox create', 'Created rootless Hornero devbox "${name}" (${image}, workspace=${workspace}).',
		data, payload)
}

// devbox_enter_result previews the interactive `podman exec -it` command
// under `--dry-run`, or verifies `io.hornero.devbox=true` and attaches.
pub fn devbox_enter_result(raw_name string, dry_run bool) CommandResult {
	name := validate_devbox_name(raw_name) or { return fail_result('devbox enter', err.msg()) }
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')
	podman_prog := if podman_bin != '' { podman_bin } else { 'podman' }
	enter_args := ['exec', '-it', name, 'sh']
	mut full_argv := [podman_prog]
	full_argv << enter_args
	cmd_line := command_line(podman_prog, enter_args)

	mut payload_argv := []json2.Any{}
	for a in full_argv {
		payload_argv << json2.Any(a)
	}
	mut data := {
		'name':         name
		'label':        devbox_label
		'dry_run':      dry_run.str()
		'executed':     'false'
		'command_line': cmd_line
		'argv_json':    json2.encode(full_argv, escape_unicode: true)
	}
	mut payload := {
		'name':         json2.Any(name)
		'label':        json2.Any(devbox_label)
		'dry_run':      json2.Any(dry_run)
		'executed':     json2.Any(false)
		'command_line': json2.Any(cmd_line)
		'argv':         json2.Any(payload_argv)
	}

	if dry_run {
		return ok_result_payload('devbox enter', 'Dry run: would enter Hornero devbox "${name}".\nCommand: ${cmd_line}',
			data, payload)
	}

	if podman_bin == '' {
		return fail_result_data('devbox enter', 'podman not found on PATH. Set HORNERO_PODMAN_BIN or preview with --dry-run.',
			data)
	}
	info := devbox_inspect(podman_bin, name) or {
		return fail_result_data('devbox enter', err.msg(), data)
	}
	if !info.managed {
		return fail_result_data('devbox enter', 'refusing to enter "${name}": container is not managed by Hornero (missing label ${devbox_label})',
			data)
	}
	if !info.running && info.state.to_lower() != 'running' {
		return fail_result_data('devbox enter', 'devbox "${name}" is not running (state: ${info.state})',
			data)
	}

	rep := run_interactive_exec(ExecSpec{
		prog:    podman_bin
		args:    enter_args
		dry_run: false
	})
	data['executed'] = 'true'
	data['exit_code'] = rep.exit_code.str()
	payload['executed'] = json2.Any(true)
	payload['exit_code'] = json2.Any(rep.exit_code)
	if rep.output != '' {
		data['output'] = rep.output
	}
	if !rep.ok {
		err_msg := if rep.output != '' {
			rep.output
		} else {
			'podman exec exited with code ${rep.exit_code}'
		}
		return fail_result_data('devbox enter', err_msg, data)
	}
	return ok_result_payload('devbox enter', 'Exited Hornero devbox "${name}".', data,
		payload)
}

// devbox_remove_result verifies a container carries `io.hornero.devbox=true`
// before removing it, defaulting to dry-run unless `--yes` is passed.
pub fn devbox_remove_result(raw_name string, dry_run bool, yes bool) CommandResult {
	name := validate_devbox_name(raw_name) or { return fail_result('devbox remove', err.msg()) }
	effective_dry_run := dry_run || !yes
	podman_bin := devbox_resolve_exec('HORNERO_PODMAN_BIN', 'podman')
	podman_prog := if podman_bin != '' { podman_bin } else { 'podman' }
	rm_args := ['rm', '-f', name]
	mut full_argv := [podman_prog]
	full_argv << rm_args
	cmd_line := command_line(podman_prog, rm_args)

	mut payload_argv := []json2.Any{}
	for a in full_argv {
		payload_argv << json2.Any(a)
	}
	mut data := {
		'name':           name
		'requires_label': devbox_label
		'dry_run':        effective_dry_run.str()
		'executed':       'false'
		'command_line':   cmd_line
		'argv_json':      json2.encode(full_argv, escape_unicode: true)
	}
	mut payload := {
		'name':           json2.Any(name)
		'requires_label': json2.Any(devbox_label)
		'dry_run':        json2.Any(effective_dry_run)
		'executed':       json2.Any(false)
		'command_line':   json2.Any(cmd_line)
		'argv':           json2.Any(payload_argv)
	}

	if effective_dry_run {
		mut msg := 'Dry run: would verify label ${devbox_label} and remove Hornero devbox "${name}".\nCommand: ${cmd_line}'
		if !yes && !dry_run {
			msg += '\nPass --yes to execute.'
		}
		return ok_result_payload('devbox remove', msg, data, payload)
	}

	if podman_bin == '' {
		return fail_result_data('devbox remove', 'podman not found on PATH. Set HORNERO_PODMAN_BIN or preview with --dry-run.',
			data)
	}
	info := devbox_inspect(podman_bin, name) or {
		return fail_result_data('devbox remove', err.msg(), data)
	}
	if !info.managed {
		return fail_result_data('devbox remove', 'refusing to remove "${name}": container does not carry label ${devbox_label}',
			data)
	}

	rep := run_exec(ExecSpec{
		prog:        podman_bin
		args:        rm_args
		dry_run:     false
		timeout_sec: 30
	})
	data['executed'] = 'true'
	data['exit_code'] = rep.exit_code.str()
	payload['executed'] = json2.Any(true)
	payload['exit_code'] = json2.Any(rep.exit_code)
	if rep.output != '' {
		data['output'] = rep.output
	}
	if !rep.ok {
		err_msg := if rep.output != '' {
			'podman rm failed (exit ${rep.exit_code}): ${rep.output}'
		} else {
			'podman rm failed with exit code ${rep.exit_code}'
		}
		return fail_result_data('devbox remove', err_msg, data)
	}
	return ok_result_payload('devbox remove', 'Removed Hornero devbox "${name}".', data,
		payload)
}
