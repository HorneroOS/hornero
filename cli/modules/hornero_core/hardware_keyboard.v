module hornero_core

import os
import x.json2

// Keyboard backend: layout toggle/readout (Hyprland or X11, mirroring
// horneroctl hardware keyboard), the LXQt settings GUI opener (mirroring
// horneroctl hardware keyboard settings), and the keybindings readout (mirroring
// horneroctl shortcuts).

// resolve_hyprctl_bin lives in hypr.v (same HORNERO_HYPRCTL_BIN contract);
// keyboard layout reuses it.

// resolve_setxkbmap_bin locates setxkbmap.
// Override with HORNERO_SETXKBMAP_BIN.
pub fn resolve_setxkbmap_bin() string {
	env := os.getenv('HORNERO_SETXKBMAP_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('setxkbmap')
}

// resolve_lxqt_bin locates lxqt-config-input.
// Override with HORNERO_LXQT_CONFIG_INPUT_BIN.
pub fn resolve_lxqt_bin() string {
	env := os.getenv('HORNERO_LXQT_CONFIG_INPUT_BIN')
	if env.len > 0 {
		return env
	}
	return find_on_path('lxqt-config-input')
}

// resolve_keyboard_settings_bin locates the keyboard settings GUI:
// the HORNERO_KEYBOARD_SETTINGS_BIN pin (the horneroctl hardware keyboard settings
// cycle guard pins it at the real lxqt-config-input binary), else
// lxqt-config-input. The horneroctl hardware keyboard settings wrapper is retired.
pub fn resolve_keyboard_settings_bin() string {
	env := os.getenv('HORNERO_KEYBOARD_SETTINGS_BIN')
	if env.len > 0 {
		return env
	}
	return resolve_lxqt_bin()
}

// keyboard_settings_native_bin validates the opener: explicit paths
// must exist (a broken override fails closed instead of spawning
// async, which would hide the failure like bash `&` does).
fn keyboard_settings_native_bin() string {
	for cand in [resolve_keyboard_settings_bin(), resolve_lxqt_bin()] {
		if cand.len == 0 {
			continue
		}
		if !cand.contains('/') || os.is_file(cand) {
			return cand
		}
	}
	return ''
}

// detect_session mirrors horneroctl hardware keyboard session detection:
// Hyprland signature first, then Wayland, i3, else X11.
fn detect_session() string {
	comp := detect_compositor()
	if comp == .niri {
		return 'wayland'
	}
	if comp == .hyprland || os.getenv('HYPRLAND_INSTANCE_SIGNATURE').len > 0 {
		return 'hyprland'
	}
	if os.getenv('WAYLAND_DISPLAY').len > 0 {
		return 'wayland'
	}
	if os.getenv('I3SOCK').len > 0 {
		return 'i3'
	}
	return 'x11'
}

// kb_layout_names mirrors the LAYOUT_NAMES display names in
// horneroctl hardware keyboard.
fn kb_layout_names() map[string]string {
	return {
		'us:':     'US'
		'us:intl': 'US International'
		'es:':     'Spanish'
		'latam:':  'Spanish LATAM'
		'gb:':     'UK'
		'de:':     'German'
		'fr:':     'French'
	}
}

// kb_preferred_layouts mirrors the PREFERRED_LAYOUTS toggle cycle in
// horneroctl hardware keyboard ("layout:variant", empty variant unqualified).
fn kb_preferred_layouts() []string {
	return ['us:', 'latam:']
}

// hypr_option_str mirrors one `hyprctl getoption -j` response object;
// unknown keys decode-ignored, so only `str` is declared.
pub struct HyprOptionStr {
pub:
	str string
}

// hypr_opt_str extracts the `str` value from `hyprctl getoption -j`
// output (or the plain `str: value` form).
fn hypr_opt_str(output string) string {
	trimmed := output.trim_space()
	if trimmed.starts_with('{') {
		opt := json2.decode[HyprOptionStr](trimmed) or { HyprOptionStr{} }
		if opt.str.len > 0 {
			return opt.str
		}
	}
	key := '"str"'
	i := output.index(key) or {
		j := output.index('str:') or { return '' }
		rest := output[j + 4..].trim_space()
		if rest.starts_with('"') {
			k := rest[1..].index('"') or { return '' }
			return rest[1..1 + k]
		}
		return rest.split(' ')[0].trim_space()
	}
	mut rest := output[i + key.len..].trim_space()
	if !rest.starts_with(':') {
		return ''
	}
	rest = rest[1..].trim_space()
	if rest.starts_with('"') {
		k := rest[1..].index('"') or { return '' }
		return rest[1..1 + k]
	}
	return rest.split(' ')[0].trim_space().trim('},')
}

// xkb_field extracts a `field: value` line from `setxkbmap -query`.
fn xkb_field(output string, field string) string {
	for line in output.split_into_lines() {
		t := line.trim_space()
		if t.starts_with(field + ':') {
			return t[field.len + 1..].trim_space()
		}
	}
	return ''
}

// current_layout returns the active layout name for a session kind.
fn current_layout(session string) !string {
	if session == 'hyprland' {
		bin := resolve_hyprctl_bin()
		if bin.len == 0 {
			return error('hyprctl not found on PATH. Set HORNERO_HYPRCTL_BIN.\nExample: horneroctl hardware keyboard layout --get')
		}
		rep := run_exec(ExecSpec{
			prog: bin
			args: ['getoption',
				if hypr_lua_config_enabled() { 'input.kb_layout' } else { 'input:kb_layout' },
				'-j']
		})
		if !rep.ok {
			return error('hyprctl backend failed (exit ${rep.exit_code}):\n${rep.output}')
		}
		val := hypr_opt_str(rep.output)
		if val.len == 0 {
			return error('could not parse hyprctl layout output:\n${rep.output}')
		}
		return val
	}
	bin := resolve_setxkbmap_bin()
	if bin.len == 0 {
		return error('setxkbmap not found on PATH. Set HORNERO_SETXKBMAP_BIN.\nExample: horneroctl hardware keyboard layout --get')
	}
	rep := run_exec(ExecSpec{
		prog: bin
		args: ['-query']
	})
	if !rep.ok {
		return error('setxkbmap backend failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	val := xkb_field(rep.output, 'layout')
	if val.len == 0 {
		return error('could not parse setxkbmap layout output:\n${rep.output}')
	}
	return val
}

// current_variant returns the active layout variant for a session kind
// ('' when unset).
fn current_variant(session string) !string {
	if session == 'hyprland' {
		bin := resolve_hyprctl_bin()
		if bin.len == 0 {
			return error('hyprctl not found on PATH. Set HORNERO_HYPRCTL_BIN.\nExample: horneroctl hardware keyboard layout --current')
		}
		rep := run_exec(ExecSpec{
			prog: bin
			args: ['getoption',
				if hypr_lua_config_enabled() { 'input.kb_variant' } else { 'input:kb_variant' },
				'-j']
		})
		if !rep.ok {
			return error('hyprctl backend failed (exit ${rep.exit_code}):\n${rep.output}')
		}
		return hypr_opt_str(rep.output)
	}
	bin := resolve_setxkbmap_bin()
	if bin.len == 0 {
		return error('setxkbmap not found on PATH. Set HORNERO_SETXKBMAP_BIN.\nExample: horneroctl hardware keyboard layout --current')
	}
	rep := run_exec(ExecSpec{
		prog: bin
		args: ['-query']
	})
	if !rep.ok {
		return error('setxkbmap backend failed (exit ${rep.exit_code}):\n${rep.output}')
	}
	return xkb_field(rep.output, 'variant')
}

// layout_read_cmd names the layout probe for dry-run previews.
fn layout_read_cmd(session string) string {
	if session == 'hyprland' {
		bin := resolve_hyprctl_bin()
		prog := if bin.len > 0 { bin } else { 'hyprctl' }
		return command_line(prog, ['getoption',
			if hypr_lua_config_enabled() { 'input.kb_layout' } else { 'input:kb_layout' }, '-j'])
	}
	bin := resolve_setxkbmap_bin()
	prog := if bin.len > 0 { bin } else { 'setxkbmap' }
	return command_line(prog, ['-query'])
}

fn keyboard_layout_lua_expression(layout string, variant string) string {
	return 'hl.config({input={kb_layout=' + hypr_lua_string(layout) + ', kb_variant=' + hypr_lua_string(variant) + '}})'
}

pub struct KeyboardLayoutOptions {
pub:
	mode    string // toggle | get | current
	dry_run bool
	yes     bool
}

// keyboard_layout_report implements `hardware keyboard layout`: toggle
// the preferred-layout cycle by default (mutating: needs --yes),
// --get prints the layout name, --current prints the full info readout.
pub fn keyboard_layout_report(opts KeyboardLayoutOptions) CommandResult {
	session := detect_session()
	if opts.mode == 'get' {
		if opts.dry_run {
			return ok_result('hardware keyboard layout', 'would run: ${layout_read_cmd(session)}',
				{
					'command_line': layout_read_cmd(session)
					'dry_run':      'true'
				})
		}
		cur := current_layout(session) or {
			return fail_result('hardware keyboard layout', err.msg())
		}
		return ok_result('hardware keyboard layout', cur, {
			'layout':  cur
			'session': session
		})
	}
	if opts.mode == 'current' {
		if opts.dry_run {
			return ok_result('hardware keyboard layout', 'would run: ${layout_read_cmd(session)}',
				{
					'command_line': layout_read_cmd(session)
					'dry_run':      'true'
				})
		}
		layout := current_layout(session) or {
			return fail_result('hardware keyboard layout', err.msg())
		}
		variant := current_variant(session) or {
			return fail_result('hardware keyboard layout', err.msg())
		}
		full := '${layout}:${variant}'
		display := kb_layout_names()[full] or {
			if variant.len > 0 { '${layout} (${variant})}' } else { layout }
		}
		mut lines := []string{}
		mut data := map[string]string{}
		lines << 'Session: ${session}'
		lines << 'Layout: ${layout}'
		data['session'] = session
		data['layout'] = layout
		if variant.len > 0 {
			lines << 'Variant: ${variant}'
			data['variant'] = variant
		}
		lines << 'Display: ${display}'
		data['display'] = display
		return ok_result('hardware keyboard layout', lines.join('\n'), data)
	}
	if opts.mode != 'toggle' {
		return fail_result('hardware keyboard layout', 'unknown keyboard layout mode: ${opts.mode}.\nRun: horneroctl hardware keyboard --help')
	}
	if !opts.yes && !opts.dry_run {
		return fail_result('hardware keyboard layout', 'refusing to switch layout without --yes (preview with --dry-run).\nExample: horneroctl hardware keyboard layout --dry-run')
	}
	if opts.dry_run {
		return ok_result('hardware keyboard layout', 'would run: ${layout_read_cmd(session)}, then apply next of us, latam',
			{
				'read_command': layout_read_cmd(session)
				'session':      session
				'dry_run':      'true'
			})
	}
	layout := current_layout(session) or {
		return fail_result('hardware keyboard layout', err.msg())
	}
	variant := current_variant(session) or {
		return fail_result('hardware keyboard layout', err.msg())
	}
	full := '${layout}:${variant}'
	prefs := kb_preferred_layouts()
	mut idx := -1
	for i, p in prefs {
		if p == full {
			idx = i
			break
		}
	}
	next := prefs[(idx + 1) % prefs.len]
	parts := next.split(':')
	nlayout := parts[0]
	nvariant := if parts.len > 1 { parts[1] } else { '' }
	if session == 'hyprland' {
		bin := resolve_hyprctl_bin()
		if bin.len == 0 {
			return fail_result('hardware keyboard layout', 'hyprctl not found on PATH. Set HORNERO_HYPRCTL_BIN.\nExample: horneroctl hardware keyboard layout --dry-run')
		}
		if hypr_lua_config_enabled() {
			expr := keyboard_layout_lua_expression(nlayout, nvariant)
			rep := hypr_lua_eval(bin, expr, false) or {
				return fail_result('hardware keyboard layout', err.msg())
			}
			if !rep.ok {
				return fail_result('hardware keyboard layout', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
			}
		} else {
			rep := run_exec(ExecSpec{
				prog: bin
				args: ['keyword', 'input:kb_layout', nlayout]
			})
			if !rep.ok {
				return fail_result('hardware keyboard layout', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
			}
			rep2 := run_exec(ExecSpec{
				prog: bin
				args: ['keyword', 'input:kb_variant', nvariant]
			})
			if !rep2.ok {
				return fail_result('hardware keyboard layout', 'backend failed (exit ${rep2.exit_code}):\n${rep2.output}')
			}
		}
	} else {
		bin := resolve_setxkbmap_bin()
		if bin.len == 0 {
			return fail_result('hardware keyboard layout', 'setxkbmap not found on PATH. Set HORNERO_SETXKBMAP_BIN.\nExample: horneroctl hardware keyboard layout --dry-run')
		}
		args := if nvariant.len > 0 { [nlayout, nvariant] } else { [nlayout] }
		rep := run_exec(ExecSpec{
			prog: bin
			args: args
		})
		if !rep.ok {
			return fail_result('hardware keyboard layout', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
		}
	}
	names := kb_layout_names()
	display := names[next] or {
		if nvariant.len > 0 { '${nlayout} (${nvariant})' } else { nlayout }
	}
	nb := resolve_notify_bin()
	if nb.len > 0 {
		run_exec(ExecSpec{
			prog: nb
			args: ['-u', 'low', '-i', 'input-keyboard', 'Keyboard Layout', 'Switched to ${display}']
		})
	}
	return ok_result('hardware keyboard layout', 'Switched to ${display}', {
		'layout':  nlayout
		'variant': nvariant
		'display': display
		'session': session
	})
}

pub struct KeyboardSettingsOptions {
pub:
	dry_run bool
}

// keyboard_settings_report implements `hardware keyboard settings`: open
// the LXQt keyboard configuration GUI natively (detached, like the
// script's `lxqt-config-input &`). Opening a GUI needs no --yes
// (config gui precedent); --dry-run only previews.
pub fn keyboard_settings_report(opts KeyboardSettingsOptions) CommandResult {
	bin := keyboard_settings_native_bin()
	if bin.len == 0 {
		if opts.dry_run {
			return ok_result('hardware keyboard settings', 'would run: lxqt-config-input',
				{
					'command_line': 'lxqt-config-input'
					'dry_run':      'true'
				})
		}
		return fail_result('hardware keyboard settings', 'lxqt-config-input not installed. Install it with: sudo pacman -S lxqt-config-input')
	}
	if opts.dry_run {
		rep := spawn_detached(bin, [], true)
		return ok_result('hardware keyboard settings', 'would run: ${rep.command_line}',
			{
				'command_line': rep.command_line
				'dry_run':      'true'
			})
	}
	rep := spawn_detached(bin, [], false)
	if rep.ok {
		return ok_result('hardware keyboard settings', 'keyboard settings opened', {
			'command_line': rep.command_line
		})
	}
	return fail_result('hardware keyboard settings', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
}

// keybindings_path resolves the Hyprland keybindings file: explicit
// HORNERO_KEYBINDINGS_FILE override, else the XDG config path the shim
// reads.
fn keybindings_path() string {
	env := os.getenv('HORNERO_KEYBINDINGS_FILE')
	if env.len > 0 {
		return env
	}
	mut base := os.getenv('XDG_CONFIG_HOME')
	if base.len == 0 {
		base = os.join_path(os.home_dir(), '.config')
	}
	// Lua-active sessions (hornero#176) source binds from the Lua
	// fragment; legacy hyprlang sessions keep the .conf path.
	if hypr_lua_config_enabled() {
		return os.join_path(base, 'hypr', 'hyprland.lua.d', 'keybindings.lua')
	}
	return os.join_path(base, 'hypr', 'hyprland.conf.d', 'keybindings.conf')
}

// lua_paren_balance counts parentheses outside double-quoted strings.
// Formatters (stylua) wrap long hl.bind calls across lines; the parser
// joins those physical lines back into one logical bind first.
fn lua_paren_balance(line string) int {
	mut balance := 0
	mut in_string := false
	mut escaped := false
	for c in line {
		if in_string {
			if escaped {
				escaped = false
			} else if c == `\\` {
				escaped = true
			} else if c == `"` {
				in_string = false
			}
			continue
		}
		if c == `"` {
			in_string = true
		} else if c == `(` {
			balance++
		} else if c == `)` {
			balance--
		}
	}
	return balance
}

// parse_keybindings_lua renders `hl.bind("MODS + key", dispatcher)`
// lines in the same `[cat] mods + key -> action` shape as the legacy
// parser, with `-- ===` / `-- Title` comment headers as categories.
// Dispatcher expressions are shown verbatim (trimmed of the call's
// trailing parenthesis) — help must read what the session runs.
fn parse_keybindings_lua(text string) []string {
	return parse_keybindings_lua_ctx(text).map(it.line)
}

// LuaBindLine is one rendered bind plus the submap it was defined in
// (hl.define_submap("name", function() ... end) blocks; '' is global).
struct LuaBindLine {
	line   string
	submap string
}

fn parse_keybindings_lua_ctx(text string) []LuaBindLine {
	mut out := []LuaBindLine{}
	mut submap := ''
	mut stage := 0
	mut candidate := ''
	mut cat := ''
	// Join formatter-wrapped hl.bind calls into single logical lines.
	mut logical := []string{}
	mut pending := ''
	for raw_line in text.split_into_lines() {
		physical := raw_line.trim_space()
		if pending.len > 0 {
			pending += ' ' + physical
			if lua_paren_balance(pending) <= 0 {
				logical << pending
				pending = ''
			}
			continue
		}
		if physical.starts_with('hl.bind(') && lua_paren_balance(physical) > 0 {
			pending = physical
			continue
		}
		logical << physical
	}
	if pending.len > 0 {
		logical << pending
	}
	for line in logical {
		if line.starts_with('--') {
			rest := line[2..].trim_space()
			mut is_sep := rest.len > 0
			for c in rest {
				if c != `=` {
					is_sep = false
				}
			}
			if is_sep {
				if stage == 2 {
					cat = candidate
				}
				stage = 1
				continue
			}
			if stage == 1 && rest.len > 0 {
				candidate = rest
				stage = 2
			} else {
				stage = 0
			}
			continue
		}
		if line.starts_with('hl.define_submap(') {
			q := line.index('"') or { -1 }
			if q >= 0 {
				rest := line[q + 1..]
				submap = rest.all_before('"')
			}
			stage = 0
			continue
		}
		if line == 'end)' {
			submap = ''
			stage = 0
			continue
		}
		if !line.starts_with('hl.bind(') {
			stage = 0
			continue
		}
		stage = 0
		q1 := line.index('"') or { continue }
		rest1 := line[q1 + 1..]
		q2 := rest1.index('"') or { continue }
		combo := rest1[..q2].trim_space()
		mut action := rest1[q2 + 1..].trim_space()
		if action.starts_with(',') {
			action = action[1..].trim_space()
		}
		if action.ends_with(')') {
			action = action[..action.len - 1].trim_space()
		}
		parts := combo.split('+').map(it.trim_space()).filter(it.len > 0)
		if parts.len == 0 {
			continue
		}
		key := parts[parts.len - 1]
		mods := parts[..parts.len - 1].join(' + ')
		shown := if mods.len > 0 { '${mods} + ${key}' } else { key }
		rendered := if cat.len > 0 {
			'[${cat}] ${shown} -> ${action}'
		} else {
			'${shown} -> ${action}'
		}
		out << LuaBindLine{
			line:   rendered
			submap: submap
		}
	}
	return out
}

// parse_keybindings_auto selects the parser by file suffix so the
// HORNERO_KEYBINDINGS_FILE override works for both formats.
fn parse_keybindings_auto(path string, text string) []string {
	if path.ends_with('.lua') {
		return parse_keybindings_lua(text)
	}
	return parse_keybindings_text(text)
}

// is_keybindings_sep matches the `# ===` section separator lines.
fn is_keybindings_sep(line string) bool {
	if !line.starts_with('# ') {
		return false
	}
	rest := line[2..]
	if rest.len == 0 {
		return false
	}
	for c in rest {
		if c != `=` {
			return false
		}
	}
	return true
}

// split_bind_rest strips a `bind[a-z]* = ` prefix, returning the fields
// that follow (or '' when the line is no bind line).
fn split_bind_rest(line string) string {
	if !line.starts_with('bind') {
		return ''
	}
	rest := line[4..]
	mut j := 0
	for j < rest.len && rest[j] >= `a` && rest[j] <= `z` {
		j++
	}
	tail := rest[j..]
	if !tail.starts_with(' = ') {
		return ''
	}
	return tail[3..]
}

// parse_keybindings_text ports the horneroctl shortcuts awk parser: 3-line
// `# ===` headers set the category, bind lines render as
// `[cat] mods + key -> action` with $mainMod rewritten to SUPER.
fn parse_keybindings_text(text string) []string {
	mut out := []string{}
	mut stage := 0
	mut candidate := ''
	mut cat := ''
	for raw in text.split_into_lines() {
		line := raw
		if is_keybindings_sep(line) {
			if stage == 2 {
				cat = candidate
			}
			stage = 1
			continue
		}
		if line.starts_with('# ') {
			if stage == 1 {
				candidate = line[2..]
				stage = 2
			} else {
				stage = 0
			}
			continue
		}
		rest := split_bind_rest(line)
		if rest.len == 0 {
			stage = 0
			continue
		}
		stage = 0
		parts := rest.split(',')
		if parts.len < 3 {
			continue
		}
		mods := parts[0].trim_space()
		key := parts[1].trim_space()
		idx := rest.index(parts[2]) or { continue }
		action := rest[idx..].trim_space()
		mut shown := mods.replace('\$mainMod', 'SUPER')
		mut bits := []string{}
		for b in shown.split(' ') {
			if b.len > 0 {
				bits << b
			}
		}
		shown = bits.join(' + ')
		if cat.len > 0 {
			out << '[${cat}] ${shown} + ${key} -> ${action}'
		} else {
			out << '${shown} + ${key} -> ${action}'
		}
	}
	return out
}

// quickshell_running mirrors the horneroctl shortcuts quickshell branch.
fn quickshell_running() bool {
	pg := find_on_path('pgrep')
	if pg.len == 0 {
		return false
	}
	r1 := run_exec(ExecSpec{
		prog: pg
		args: ['-x', 'qs']
	})
	if r1.ok {
		return true
	}
	r2 := run_exec(ExecSpec{
		prog: pg
		args: ['-x', 'quickshell']
	})
	return r2.ok
}

pub struct KeyboardKeysOptions {
pub:
	category string
	search   string
	dry_run  bool
}

// keyboard_keys_report implements `hardware keyboard keys`: when the
// Hornero Shell is running and IPC is enabled, it opens the System pane;
// otherwise it parses the Hyprland
// keybindings file with optional category/search filters. Read-only;
// --dry-run only previews.
pub fn keyboard_keys_report(opts KeyboardKeysOptions) CommandResult {
	if !shell_ipc_bypassed() && quickshell_running() {
		// The keybinding overlay (shell `keybinds` IPC target) first;
		// shells without it fall back to the Settings pane.
		overlay := ipc_report(IpcOptions{
			passthrough: ['call', 'keybinds', 'toggle']
			dry_run:     opts.dry_run
		})
		if overlay.ok && !overlay.message.contains('error') && !overlay.message.contains('not found') {
			return ok_result('hardware keyboard keys', if opts.dry_run {
				overlay.message
			} else {
				'keybinding overlay toggled'
			}, overlay.data)
		}
		result := settings_gui_report(SettingsGuiOptions{
			pane:    'system'
			dry_run: opts.dry_run
		})
		if result.ok {
			return ok_result('hardware keyboard keys', result.message, result.data)
		}
		return fail_result('hardware keyboard keys', 'Could not open Hornero System Settings.\n${result.message}')
	}
	path := keybindings_path()
	if opts.dry_run {
		return ok_result('hardware keyboard keys', 'would parse: ${path}', {
			'file':    path
			'dry_run': 'true'
		})
	}
	text := os.read_file(path) or {
		return fail_result('hardware keyboard keys', '[ERROR] Keybindings configuration not found (${path}).')
	}
	mut lines := parse_keybindings_auto(path, text)
	if path.ends_with('.lua') {
		lines = apply_lua_remaps_to_lines(lines, read_keybinds_overlay())
	} else {
		user_text := os.read_file(keybindings_user_path()) or { '' }
		if user_text.trim_space().len > 0 {
			lines = apply_overrides_to_lines(lines, user_text)
		}
	}
	if opts.category.len > 0 {
		c := opts.category.to_lower()
		mut kept := []string{}
		for l in lines {
			if l.to_lower().contains('[' + c) {
				kept << l
			}
		}
		lines = kept.clone()
	}
	if opts.search.len > 0 {
		s := opts.search.to_lower()
		mut kept := []string{}
		for l in lines {
			if l.to_lower().contains(s) {
				kept << l
			}
		}
		lines = kept.clone()
	}
	if lines.len == 0 {
		return fail_result('hardware keyboard keys', '[WARN] No keybindings found')
	}
	return ok_result('hardware keyboard keys', lines.join('\n'), {
		'file':  path
		'count': '${lines.len}'
	})
}

// apply_lua_remaps_to_lines rewrites rendered `[cat] combo -> action`
// lines to the combos the managed overlay moved them to (dropping
// disabled ones), so `keys` shows what the session runs.
fn apply_lua_remaps_to_lines(lines []string, remaps []KeybindRemap) []string {
	if remaps.len == 0 {
		return lines
	}
	mut out := []string{}
	for line in lines {
		mut prefix := ''
		mut body := line
		if line.starts_with('[') {
			end := line.index('] ') or { -1 }
			if end > 0 {
				prefix = line[..end + 2]
				body = line[end + 2..]
			}
		}
		arrow := body.index(' -> ') or {
			out << line
			continue
		}
		target, remapped := remap_target(remaps, body[..arrow])
		if !remapped {
			out << line
			continue
		}
		if target.len == 0 {
			continue
		}
		out << prefix + display_combo(target) + body[arrow..]
	}
	return out
}
