module hornero_core

import os
import x.json2

// Compositor abstraction for the seven supported Wayland compositors.
// Detection is socket-owner first (/proc/net/unix) with a liveness-verified
// environment fallback; monitor/window adapters exist only where noted.

pub enum CompositorKind {
	unknown
	hyprland
	niri
	mango
	sway
	scroll
	miracle
	labwc
}

pub fn (k CompositorKind) str() string {
	return match k {
		.hyprland { 'hyprland' }
		.niri { 'niri' }
		.mango { 'mango' }
		.sway { 'sway' }
		.scroll { 'scroll' }
		.miracle { 'miracle' }
		.labwc { 'labwc' }
		.unknown { 'unknown' }
	}
}

// compositor_kind_from_name maps a canonical backend id to its kind.
pub fn compositor_kind_from_name(name string) CompositorKind {
	return match name.trim_space().to_lower() {
		'hyprland' { .hyprland }
		'niri' { .niri }
		'mango', 'mangowc' { .mango }
		'sway' { .sway }
		'scroll' { .scroll }
		'miracle', 'miracle-wm', 'miraclewm' { .miracle }
		'labwc' { .labwc }
		else { .unknown }
	}
}

// compositor_kind_from_comm maps a /proc/<pid>/comm value to its kind.
pub fn compositor_kind_from_comm(comm string) CompositorKind {
	return compositor_kind_from_name(comm)
}

pub struct CompositorMonitor {
pub:
	name    string
	width   int
	height  int
	scale   f64 = 1.0
	focused bool
}

pub struct CompositorWindow {
pub:
	id        string
	title     string
	app_id    string
	workspace string
	focused   bool
}

pub struct CompositorWorkspace {
pub:
	id      string
	name    string
	output  string
	focused bool
}

// CompositorBackend is the typed IPC abstraction for Wayland compositors
// implemented by Hyprland and Niri (plus honest unsupported fallbacks).
pub interface CompositorBackend {
	kind() CompositorKind
	capabilities() []string
	list_monitors() ![]CompositorMonitor
	list_windows() ![]CompositorWindow
	focus_window(id string) !
	active_workspace() !CompositorWorkspace
}

pub struct HyprlandCompositorBackend {}

pub fn (_ HyprlandCompositorBackend) kind() CompositorKind {
	return .hyprland
}

pub fn (_ HyprlandCompositorBackend) capabilities() []string {
	return compositor_capabilities(.hyprland)
}

pub fn (_ HyprlandCompositorBackend) list_monitors() ![]CompositorMonitor {
	return compositor_list_monitors(.hyprland)
}

pub fn (_ HyprlandCompositorBackend) list_windows() ![]CompositorWindow {
	return compositor_list_windows(.hyprland)
}

pub fn (_ HyprlandCompositorBackend) focus_window(id string) ! {
	compositor_focus_window(.hyprland, id)!
}

pub fn (_ HyprlandCompositorBackend) active_workspace() !CompositorWorkspace {
	return compositor_active_workspace(.hyprland)
}

pub struct NiriCompositorBackend {}

pub fn (_ NiriCompositorBackend) kind() CompositorKind {
	return .niri
}

pub fn (_ NiriCompositorBackend) capabilities() []string {
	return compositor_capabilities(.niri)
}

pub fn (_ NiriCompositorBackend) list_monitors() ![]CompositorMonitor {
	return compositor_list_monitors(.niri)
}

pub fn (_ NiriCompositorBackend) list_windows() ![]CompositorWindow {
	return compositor_list_windows(.niri)
}

pub fn (_ NiriCompositorBackend) focus_window(id string) ! {
	compositor_focus_window(.niri, id)!
}

pub fn (_ NiriCompositorBackend) active_workspace() !CompositorWorkspace {
	return compositor_active_workspace(.niri)
}

pub struct UnsupportedCompositorBackend {
pub:
	detected CompositorKind
}

pub fn (b UnsupportedCompositorBackend) kind() CompositorKind {
	return b.detected
}

pub fn (b UnsupportedCompositorBackend) capabilities() []string {
	return compositor_capabilities(b.detected)
}

pub fn (b UnsupportedCompositorBackend) list_monitors() ![]CompositorMonitor {
	return compositor_list_monitors(b.detected)
}

pub fn (b UnsupportedCompositorBackend) list_windows() ![]CompositorWindow {
	return compositor_list_windows(b.detected)
}

pub fn (b UnsupportedCompositorBackend) focus_window(id string) ! {
	compositor_focus_window(b.detected, id)!
}

pub fn (b UnsupportedCompositorBackend) active_workspace() !CompositorWorkspace {
	return compositor_active_workspace(b.detected)
}

// compositor_backend returns the CompositorBackend implementation for `kind`.
pub fn compositor_backend(kind CompositorKind) CompositorBackend {
	return match kind {
		.hyprland { HyprlandCompositorBackend{} }
		.niri { NiriCompositorBackend{} }
		else {
			UnsupportedCompositorBackend{
				detected: kind
			}
		}
	}
}

// active_compositor_backend resolves the running session's CompositorBackend.
// Env-presence detection runs first so nested sessions (Niri inside Hyprland)
// and test overrides are never shadowed by a parent Wayland socket owner.
pub fn active_compositor_backend() CompositorBackend {
	env_kind := detect_compositor()
	if env_kind != .unknown {
		return compositor_backend(env_kind)
	}
	return compositor_backend(detect_compositor_detailed().kind)
}

// compositor_allows_hyprctl_live reports whether Hyprland-only live IPC
// (`hyprctl reload` / `hyprctl keyword`) is permitted in this session.
// Explicit non-Hyprland compositors (Niri, Sway, Mango, etc.) return false.
pub fn compositor_allows_hyprctl_live() bool {
	return active_compositor_backend().kind() in [.hyprland, .unknown]
}

// CompositorEnv carries every session hint used by verified detection.
pub struct CompositorEnv {
pub:
	mango_sig       string
	niri_socket     string
	scrollsock      string
	miraclesock     string
	i3sock          string
	swaysock        string
	labwc_pid       string
	hypr_sig        string
	xdg_runtime_dir string
	wayland_display string
	current_desktop string
}

// CompositorDetection is the honest result of one detection pass.
pub struct CompositorDetection {
pub:
	kind         CompositorKind
	socket       string
	pid          int
	comm         string
	env_fallback bool
	source       string
}

pub fn (d CompositorDetection) backend() string {
	return d.kind.str()
}

// compositor_env_from_os snapshots the live session environment.
pub fn compositor_env_from_os() CompositorEnv {
	return CompositorEnv{
		mango_sig:       os.getenv('MANGO_INSTANCE_SIGNATURE')
		niri_socket:     os.getenv('NIRI_SOCKET')
		scrollsock:      os.getenv('SCROLLSOCK')
		miraclesock:     os.getenv('MIRACLESOCK')
		i3sock:          os.getenv('I3SOCK')
		swaysock:        os.getenv('SWAYSOCK')
		labwc_pid:       os.getenv('LABWC_PID')
		hypr_sig:        os.getenv('HYPRLAND_INSTANCE_SIGNATURE')
		xdg_runtime_dir: os.getenv('XDG_RUNTIME_DIR')
		wayland_display: os.getenv('WAYLAND_DISPLAY')
		current_desktop: os.getenv('XDG_CURRENT_DESKTOP')
	}
}

// wayland_socket_path resolves WAYLAND_DISPLAY to an absolute socket path.
pub fn wayland_socket_path(env CompositorEnv) string {
	display := if env.wayland_display.trim_space().len > 0 {
		env.wayland_display.trim_space()
	} else {
		'wayland-0'
	}
	if display.starts_with('/') {
		return display
	}
	if env.xdg_runtime_dir.trim_space().len == 0 {
		return display
	}
	return os.join_path(env.xdg_runtime_dir.trim_space(), display)
}

// parse_proc_net_unix_inode returns the listening inode for socket_path
// from /proc/net/unix contents, or '' when absent.
pub fn parse_proc_net_unix_inode(content string, socket_path string) string {
	for line in content.split_into_lines() {
		fields := line.fields()
		if fields.len < 8 {
			continue
		}
		// Columns: Num RefCount Protocol Flags Type St Inode Path
		if fields[7..].join(' ') == socket_path && fields[5] == '01' {
			return fields[6]
		}
	}
	return ''
}

// pid_for_socket_inode finds the pid owning socket:[inode] among fd targets.
pub fn pid_for_socket_inode(fd_targets map[int][]string, inode string) int {
	if inode.len == 0 {
		return 0
	}
	needle := 'socket:[${inode}]'
	mut pids := fd_targets.keys()
	pids.sort()
	for pid in pids {
		for target in fd_targets[pid] {
			if target == needle {
				return pid
			}
		}
	}
	return 0
}

// detect_from_verified_env applies the strict-priority, liveness-verified
// environment fallback. live_sockets holds socket paths proven to exist;
// pid_comms maps pid strings to verified /proc/<pid>/comm values.
pub fn detect_from_verified_env(env CompositorEnv, live_sockets []string, pid_comms map[string]string) CompositorDetection {
	desktop := env.current_desktop.to_lower()
	live := fn [live_sockets] (p string) bool {
		return p.trim_space().len > 0 && p.trim_space() in live_sockets
	}
	if live(env.mango_sig) {
		return CompositorDetection{
			kind:         .mango
			socket:       env.mango_sig.trim_space()
			env_fallback: true
			source:       'env:MANGO_INSTANCE_SIGNATURE'
		}
	}
	if live(env.niri_socket) {
		return CompositorDetection{
			kind:         .niri
			socket:       env.niri_socket.trim_space()
			env_fallback: true
			source:       'env:NIRI_SOCKET'
		}
	}
	if live(env.scrollsock) {
		return CompositorDetection{
			kind:         .scroll
			socket:       env.scrollsock.trim_space()
			env_fallback: true
			source:       'env:SCROLLSOCK'
		}
	}
	if live(env.miraclesock) {
		return CompositorDetection{
			kind:         .miracle
			socket:       env.miraclesock.trim_space()
			env_fallback: true
			source:       'env:MIRACLESOCK'
		}
	}
	if live(env.i3sock) && desktop.contains('miracle') {
		return CompositorDetection{
			kind:         .miracle
			socket:       env.i3sock.trim_space()
			env_fallback: true
			source:       'env:I3SOCK'
		}
	}
	if live(env.swaysock) {
		kind := if desktop.contains('scroll') {
			CompositorKind.scroll
		} else if desktop.contains('miracle') {
			CompositorKind.miracle
		} else {
			CompositorKind.sway
		}
		return CompositorDetection{
			kind:         kind
			socket:       env.swaysock.trim_space()
			env_fallback: true
			source:       'env:SWAYSOCK'
		}
	}
	pid_key := env.labwc_pid.trim_space()
	if pid_key.len > 0 && (pid_comms[pid_key] or { '' }).trim_space() == 'labwc' {
		return CompositorDetection{
			kind:         .labwc
			pid:          pid_key.int()
			comm:         'labwc'
			env_fallback: true
			source:       'env:LABWC_PID'
		}
	}
	if env.hypr_sig.trim_space().len > 0 && env.xdg_runtime_dir.trim_space().len > 0 {
		hypr_socket := os.join_path(env.xdg_runtime_dir.trim_space(), 'hypr',
			env.hypr_sig.trim_space(), '.socket.sock')
		if live(hypr_socket) {
			return CompositorDetection{
				kind:         .hyprland
				socket:       hypr_socket
				env_fallback: true
				source:       'env:HYPRLAND_INSTANCE_SIGNATURE'
			}
		}
	}
	// Desktop hint only: never overrides a live socket owner.
	kind := compositor_kind_from_desktop_hint(desktop)
	if kind != .unknown {
		return CompositorDetection{
			kind:         kind
			env_fallback: true
			source:       'env:XDG_CURRENT_DESKTOP'
		}
	}
	return CompositorDetection{
		kind:   .unknown
		source: 'none'
	}
}

fn compositor_kind_from_desktop_hint(lower_desktop string) CompositorKind {
	for name in ['hyprland', 'scroll', 'miracle', 'mango', 'niri', 'sway', 'labwc'] {
		if lower_desktop.contains(name) {
			return compositor_kind_from_name(name)
		}
	}
	return .unknown
}

// detect_socket_owner performs the primary /proc/net/unix owner probe.
pub fn detect_socket_owner(env CompositorEnv) CompositorDetection {
	socket_path := wayland_socket_path(env)
	content := os.read_file('/proc/net/unix') or { return CompositorDetection{ kind: .unknown, source: 'none' } }
	inode := parse_proc_net_unix_inode(content, socket_path)
	if inode.len == 0 {
		return CompositorDetection{ kind: .unknown, source: 'none' }
	}
	needle := 'socket:[${inode}]'
	entries := os.ls('/proc') or { return CompositorDetection{ kind: .unknown, source: 'none' } }
	for entry in entries {
		if !entry.bytes().all(it >= `0` && it <= `9`) || entry.len == 0 {
			continue
		}
		fd_dir := '/proc/${entry}/fd'
		fds := os.ls(fd_dir) or { continue }
		for fd in fds {
			target := os.readlink(os.join_path(fd_dir, fd)) or { continue }
			if target != needle {
				continue
			}
			comm := (os.read_file('/proc/${entry}/comm') or { '' }).trim_space()
			kind := compositor_kind_from_comm(comm)
			if kind == .unknown {
				continue
			}
			return CompositorDetection{
				kind:   kind
				socket: socket_path
				pid:    entry.int()
				comm:   comm
				source: 'socket-owner:/proc/net/unix'
			}
		}
	}
	return CompositorDetection{ kind: .unknown, source: 'none' }
}

// detect_compositor_detailed runs socket-owner first, then verified env.
pub fn detect_compositor_detailed() CompositorDetection {
	env := compositor_env_from_os()
	owner := detect_socket_owner(env)
	if owner.kind != .unknown {
		return owner
	}
	mut live_sockets := []string{}
	for cand in [env.mango_sig, env.niri_socket, env.scrollsock, env.miraclesock, env.i3sock,
		env.swaysock] {
		p := cand.trim_space()
		if p.len > 0 && os.exists(p) {
			live_sockets << p
		}
	}
	if env.hypr_sig.trim_space().len > 0 && env.xdg_runtime_dir.trim_space().len > 0 {
		hypr_socket := os.join_path(env.xdg_runtime_dir.trim_space(), 'hypr',
			env.hypr_sig.trim_space(), '.socket.sock')
		if os.exists(hypr_socket) {
			live_sockets << hypr_socket
		}
	}
	mut pid_comms := map[string]string{}
	pid_key := env.labwc_pid.trim_space()
	if pid_key.len > 0 {
		comm := (os.read_file('/proc/${pid_key}/comm') or { '' }).trim_space()
		if comm.len > 0 {
			pid_comms[pid_key] = comm
		}
	}
	return detect_from_verified_env(env, live_sockets, pid_comms)
}

// active_compositor keeps the legacy env-presence contract used by
// system profile and display persistence callers. Strict socket-owner
// detection lives in detect_compositor_detailed (compositor detect,
// doctor --compositors).
pub fn active_compositor() string {
	return detect_compositor_from_env(os.getenv('HYPRLAND_INSTANCE_SIGNATURE'),
		os.getenv('NIRI_SOCKET'), os.getenv('XDG_CURRENT_DESKTOP')).str()
}

// detect_compositor_from_env determines the active Wayland compositor from
// session environment variables without mutating process state.
// Prefers Niri when nested sessions inherit a parent's Hyprland signature.
pub fn detect_compositor_from_env(hypr_sig string, niri_sock string, current_desktop string) CompositorKind {
	if niri_sock.trim_space().len > 0 {
		return .niri
	}
	if hypr_sig.trim_space().len > 0 {
		return .hyprland
	}
	lower := current_desktop.to_lower()
	if lower.contains('niri') {
		return .niri
	}
	if lower.contains('hyprland') {
		return .hyprland
	}
	return .unknown
}

// detect_compositor keeps the legacy env-presence contract for existing
// callers; new surfaces use detect_compositor_detailed.
pub fn detect_compositor() CompositorKind {
	return detect_compositor_from_env(os.getenv('HYPRLAND_INSTANCE_SIGNATURE'),
		os.getenv('NIRI_SOCKET'), os.getenv('XDG_CURRENT_DESKTOP'))
}

// compositor_capabilities lists honestly implemented horneroctl capabilities.
// wlr-* protocol clients are not implemented yet and never appear here.
pub fn compositor_capabilities(kind CompositorKind) []string {
	return match kind {
		.hyprland {
			['workspaces', 'windows', 'outputs', 'keyboard-layouts', 'screenshot', 'screencast']
		}
		.niri {
			['workspaces', 'windows', 'outputs', 'keyboard-layouts', 'screenshot', 'screencast']
		}
		.mango, .sway, .scroll, .miracle, .labwc { ['detection'] }
		.unknown { []string{} }
	}
}

// compositor_ipc_binary names the native IPC client for a backend, if any.
pub fn compositor_ipc_binary(kind CompositorKind) string {
	return match kind {
		.hyprland { 'hyprctl' }
		.niri { 'niri' }
		.mango { 'mmsg' }
		.sway { 'swaymsg' }
		.scroll { 'scrollmsg' }
		.miracle { 'miraclemsg' }
		.labwc { 'labwc' }
		.unknown { '' }
	}
}

// compositor_detect_result renders one verified detection pass.
// Detection itself always succeeds; an unknown backend is data, not failure.
pub fn compositor_detect_result() CommandResult {
	return compositor_detect_result_for(detect_compositor_detailed())
}

pub fn compositor_detect_result_for(d CompositorDetection) CommandResult {
	backend := d.backend()
	msg := 'backend: ${backend} (source: ${d.source})'
	data := {
		'backend':               backend
		'socket':                d.socket
		'pid':                   d.pid.str()
		'comm':                  d.comm
		'env_fallback':          d.env_fallback.str()
		'source':                d.source
		'capabilities':          compositor_capabilities(d.kind).join(',')
		'ipc_binary':            compositor_ipc_binary(d.kind)
		'wlr_output_management': 'not-implemented'
		'wlr_output_power':      'not-implemented'
		'wlr_gamma_control':     'not-implemented'
		'wlr_screencopy':        'not-implemented'
	}
	return ok_result('compositor detect', msg, data)
}

// parse_hypr_monitors_json parses the JSON output of `hyprctl monitors -j`.
pub fn parse_hypr_monitors_json(raw string) ![]CompositorMonitor {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse hyprctl monitors JSON: ${err}')
	}
	arr := decoded.as_array()
	mut out := []CompositorMonitor{}
	for item in arr {
		m := item.as_map()
		name := m['name'] or { json2.Any('') }.str()
		if name.len == 0 {
			continue
		}
		width := m['width'] or { json2.Any(0) }.int()
		height := m['height'] or { json2.Any(0) }.int()
		mut scale := m['scale'] or { json2.Any(1.0) }.f64()
		if scale <= 0 {
			scale = 1.0
		}
		focused := m['focused'] or { json2.Any(false) }.bool()
		out << CompositorMonitor{
			name:    name
			width:   width
			height:  height
			scale:   scale
			focused: focused
		}
	}
	return out
}

// parse_niri_outputs_json parses the JSON output of `niri msg --json outputs`.
pub fn parse_niri_outputs_json(raw string) ![]CompositorMonitor {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse niri outputs JSON: ${err}')
	}
	obj := decoded.as_map()
	mut out := []CompositorMonitor{}
	for key, val in obj {
		m := val.as_map()
		mut name := m['name'] or { json2.Any(key) }.str()
		if name.len == 0 {
			name = key
		}
		mut width := 0
		mut height := 0
		mut scale := 1.0
		if logical_any := m['logical'] {
			logical := logical_any.as_map()
			width = logical['width'] or { json2.Any(0) }.int()
			height = logical['height'] or { json2.Any(0) }.int()
			s := logical['scale'] or { json2.Any(1.0) }.f64()
			if s > 0 {
				scale = s
			}
		}
		focused := m['focused'] or { json2.Any(false) }.bool()
		out << CompositorMonitor{
			name:    name
			width:   width
			height:  height
			scale:   scale
			focused: focused
		}
	}
	return out
}

// parse_hypr_windows_json parses the JSON output of `hyprctl clients -j`.
pub fn parse_hypr_windows_json(raw string) ![]CompositorWindow {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse hyprctl clients JSON: ${err}')
	}
	arr := decoded.as_array()
	mut out := []CompositorWindow{}
	for item in arr {
		m := item.as_map()
		addr := m['address'] or { json2.Any('') }.str()
		if addr.len == 0 {
			continue
		}
		title := m['title'] or { json2.Any('') }.str()
		app_id := m['class'] or { json2.Any('') }.str()
		mut ws_name := ''
		if ws_any := m['workspace'] {
			ws_map := ws_any.as_map()
			ws_name = ws_map['name'] or { json2.Any('') }.str()
			if ws_name.len == 0 {
				ws_id := ws_map['id'] or { json2.Any(0) }.int()
				if ws_id != 0 {
					ws_name = '${ws_id}'
				}
			}
		}
		focus_hist := m['focusHistoryID'] or { json2.Any(-1) }.int()
		out << CompositorWindow{
			id:        addr
			title:     title
			app_id:    app_id
			workspace: ws_name
			focused:   focus_hist == 0
		}
	}
	return out
}

// parse_niri_windows_json parses the JSON output of `niri msg --json windows`.
pub fn parse_niri_windows_json(raw string) ![]CompositorWindow {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse niri windows JSON: ${err}')
	}
	arr := decoded.as_array()
	mut out := []CompositorWindow{}
	for item in arr {
		m := item.as_map()
		id_val := m['id'] or { json2.Any('') }.str()
		if id_val.len == 0 {
			continue
		}
		title := m['title'] or { json2.Any('') }.str()
		app_id := m['app_id'] or { json2.Any('') }.str()
		ws_id := m['workspace_id'] or { json2.Any('') }.str()
		focused := m['is_focused'] or { json2.Any(false) }.bool()
		out << CompositorWindow{
			id:        id_val
			title:     title
			app_id:    app_id
			workspace: ws_id
			focused:   focused
		}
	}
	return out
}

// compositor_list_windows_argv builds the command argv to list open windows
// on the given compositor.
pub fn compositor_list_windows_argv(kind CompositorKind) ![]string {
	match kind {
		.hyprland {
			bin := resolve_hyprctl_bin()
			exe := if bin.len > 0 { bin } else { 'hyprctl' }
			return [exe, 'clients', '-j']
		}
		.niri {
			bin := resolve_niri_bin()
			exe := if bin.len > 0 { bin } else { 'niri' }
			return [exe, 'msg', '--json', 'windows']
		}
		.mango, .sway, .scroll, .miracle, .labwc {
			return error('compositor ${kind} detected; window listing is not implemented yet')
		}
		.unknown {
			return error('unsupported or undetected compositor')
		}
	}
}

fn compositor_validate_hypr_window_id(id string) ! {
	if id.len < 3 || !id.starts_with('0x') {
		return error('window_focus needs a Hyprland window address like 0x1234abcd')
	}
	for ch in id[2..] {
		if !ch.is_digit() && !(ch >= `a` && ch <= `f`) && !(ch >= `A` && ch <= `F`) {
			return error('window_focus address must be hex')
		}
	}
}

fn compositor_validate_niri_window_id(id string) ! {
	if id.len == 0 || !id.bytes().all(it >= `0` && it <= `9`) {
		return error('window_focus on Niri needs a numeric window id like 42')
	}
}

// compositor_focus_window_argv builds the command argv to focus a window on the given compositor.
pub fn compositor_focus_window_argv(kind CompositorKind, id string) ![]string {
	clean_id := id.trim_space()
	if clean_id.len == 0 {
		return error('window id must not be empty')
	}
	match kind {
		.hyprland {
			compositor_validate_hypr_window_id(clean_id)!
			bin := resolve_hyprctl_bin()
			exe := if bin.len > 0 { bin } else { 'hyprctl' }
			return [exe, 'dispatch', 'focuswindow', 'address:${clean_id}']
		}
		.niri {
			compositor_validate_niri_window_id(clean_id)!
			bin := resolve_niri_bin()
			exe := if bin.len > 0 { bin } else { 'niri' }
			return [exe, 'msg', 'action', 'focus-window', '--id', clean_id]
		}
		.mango, .sway, .scroll, .miracle, .labwc {
			return error('compositor ${kind} detected; window focus is not implemented yet')
		}
		.unknown {
			return error('unsupported or undetected compositor')
		}
	}
}

// parse_hypr_active_workspace_json parses `hyprctl activeworkspace -j`.
pub fn parse_hypr_active_workspace_json(raw string) !CompositorWorkspace {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse hyprctl activeworkspace JSON: ${err}')
	}
	m := decoded.as_map()
	id_val := m['id'] or { json2.Any('') }.str()
	mut name := m['name'] or { json2.Any('') }.str()
	if name.len == 0 {
		name = id_val
	}
	if id_val.len == 0 && name.len == 0 {
		return error('hyprctl activeworkspace JSON missing workspace id/name')
	}
	output := m['monitor'] or { json2.Any('') }.str()
	return CompositorWorkspace{
		id:      id_val
		name:    name
		output:  output
		focused: true
	}
}

// parse_niri_workspaces_json parses `niri msg --json workspaces` and returns
// the uniquely focused workspace across outputs, falling back to an active
// workspace only when none is focused.
pub fn parse_niri_workspaces_json(raw string) !CompositorWorkspace {
	decoded := json2.decode[json2.Any](raw) or {
		return error('failed to parse niri workspaces JSON: ${err}')
	}
	arr := decoded.as_array()
	mut fallback_active := ?CompositorWorkspace(none)
	for item in arr {
		m := item.as_map()
		is_focused := m['is_focused'] or { json2.Any(false) }.bool()
		is_active := m['is_active'] or { json2.Any(false) }.bool()
		if !is_focused && !is_active {
			continue
		}
		id_val := m['id'] or { json2.Any('') }.str()
		mut name := ''
		if name_any := m['name'] {
			if name_any !is json2.Null {
				name = name_any.str()
			}
		}
		if name.len == 0 {
			idx := m['idx'] or { json2.Any('') }.str()
			name = if idx.len > 0 { idx } else { id_val }
		}
		output := m['output'] or { json2.Any('') }.str()
		ws := CompositorWorkspace{
			id:      id_val
			name:    name
			output:  output
			focused: is_focused
		}
		if is_focused {
			return ws
		}
		if fallback_active == none {
			fallback_active = ws
		}
	}
	if active_ws := fallback_active {
		return active_ws
	}
	return error('niri workspaces JSON has no active/focused workspace')
}

// compositor_active_workspace queries the active workspace on the given compositor.
pub fn compositor_active_workspace(kind CompositorKind) !CompositorWorkspace {
	match kind {
		.hyprland {
			bin := resolve_hyprctl_bin()
			if bin.len == 0 {
				return error('hyprctl not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['activeworkspace', '-j']
			})
			if res.exit_code != 0 {
				return error('hyprctl activeworkspace -j failed: ${res.output.trim_space()}')
			}
			return parse_hypr_active_workspace_json(res.output)
		}
		.niri {
			bin := resolve_niri_bin()
			if bin.len == 0 {
				return error('niri not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['msg', '--json', 'workspaces']
			})
			if res.exit_code != 0 {
				return error('niri msg --json workspaces failed: ${res.output.trim_space()}')
			}
			return parse_niri_workspaces_json(res.output)
		}
		.mango, .sway, .scroll, .miracle, .labwc {
			return error('compositor ${kind} detected; workspace query is not implemented yet')
		}
		.unknown {
			return error('unsupported or undetected compositor')
		}
	}
}

// compositor_list_monitors queries the active compositor for connected monitors/outputs.
pub fn compositor_list_monitors(kind CompositorKind) ![]CompositorMonitor {
	match kind {
		.hyprland {
			bin := resolve_hyprctl_bin()
			if bin.len == 0 {
				return error('hyprctl not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['monitors', '-j']
			})
			if res.exit_code != 0 {
				return error('hyprctl monitors -j failed: ${res.output.trim_space()}')
			}
			return parse_hypr_monitors_json(res.output)
		}
		.niri {
			bin := resolve_niri_bin()
			if bin.len == 0 {
				return error('niri not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['msg', '--json', 'outputs']
			})
			if res.exit_code != 0 {
				return error('niri msg --json outputs failed: ${res.output.trim_space()}')
			}
			return parse_niri_outputs_json(res.output)
		}
		.mango, .sway, .scroll, .miracle, .labwc {
			return error('compositor ${kind} detected; monitor listing is not implemented yet')
		}
		.unknown {
			return error('unsupported or undetected compositor')
		}
	}
}

// compositor_list_windows queries the active compositor for open windows.
pub fn compositor_list_windows(kind CompositorKind) ![]CompositorWindow {
	match kind {
		.hyprland {
			bin := resolve_hyprctl_bin()
			if bin.len == 0 {
				return error('hyprctl not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['clients', '-j']
			})
			if res.exit_code != 0 {
				return error('hyprctl clients -j failed: ${res.output.trim_space()}')
			}
			return parse_hypr_windows_json(res.output)
		}
		.niri {
			bin := resolve_niri_bin()
			if bin.len == 0 {
				return error('niri not found on PATH')
			}
			res := run_exec(ExecSpec{
				prog: bin
				args: ['msg', '--json', 'windows']
			})
			if res.exit_code != 0 {
				return error('niri msg --json windows failed: ${res.output.trim_space()}')
			}
			return parse_niri_windows_json(res.output)
		}
		.mango, .sway, .scroll, .miracle, .labwc {
			return error('compositor ${kind} detected; window listing is not implemented yet')
		}
		.unknown {
			return error('unsupported or undetected compositor')
		}
	}
}

// compositor_focus_window focuses a window by compositor-specific ID.
pub fn compositor_focus_window(kind CompositorKind, id string) ! {
	argv := compositor_focus_window_argv(kind, id)!
	match kind {
		.hyprland {
			if resolve_hyprctl_bin().len == 0 {
				return error('hyprctl not found on PATH')
			}
		}
		.niri {
			if resolve_niri_bin().len == 0 {
				return error('niri not found on PATH')
			}
		}
		else {}
	}
	res := run_exec(ExecSpec{
		prog: argv[0]
		args: argv[1..]
	})
	if res.exit_code != 0 {
		return error('focus window failed (${kind}): ${res.output.trim_space()}')
	}
}
