module hornero_core

import os

// isolate_broker_env keeps broker tests (which append to the audit log
// and read the policy) away from the developer's real ~/.config/hornero.
fn isolate_broker_env() {
	root := os.join_path(os.temp_dir(), 'hornero-broker-test-${os.getpid()}')
	os.mkdir_all(os.join_path(root, 'config')) or {}
	os.setenv('HOME', root, true)
	os.setenv('XDG_CONFIG_HOME', os.join_path(root, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(root, 'state'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(root, 'data'), true)
	os.setenv('HORNERO_ASSISTANT_LOG_FILE', os.join_path(root, 'assistant.log'), true)
}

fn test_broker_catalogue_is_typed_and_closed() {
	_, found := assistant_broker_tool('shell')
	assert !found
	_, found2 := assistant_broker_tool('run_command')
	assert !found2
	t, found3 := assistant_broker_tool('theme_set')
	assert found3 && t.action == 'appearance.modify' && t.mutating
}

fn test_broker_argv_validation() {
	keys := ['NIRI_SOCKET', 'HYPRLAND_INSTANCE_SIGNATURE', 'XDG_CURRENT_DESKTOP', 'WAYLAND_DISPLAY',
		'XDG_RUNTIME_DIR', 'HORNERO_HYPRCTL_BIN', 'HORNERO_NIRI_BIN']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	defer {
		for k in keys {
			if saved[k].len == 0 {
				os.unsetenv(k)
			} else {
				os.setenv(k, saved[k], true)
			}
		}
	}

	argv := assistant_broker_argv('theme_set', 'hornero-signal-day') or { panic(err) }
	assert argv == ['horneroctl', 'appearance', 'theme', 'set', 'hornero-signal-day', '--yes']
	if _ := assistant_broker_argv('theme_set', 'vapor-dreams') {
		assert false, 'non-official theme must be rejected'
	}
	if _ := assistant_broker_argv('theme_set', 'hornero-signal-day; rm -rf /') {
		assert false, 'injection-shaped theme must be rejected'
	}
	if _ := assistant_broker_argv('notify', '') {
		assert false, 'empty notify must be rejected'
	}

	// Hyprland routing via compositor.v
	os.setenv('HYPRLAND_INSTANCE_SIGNATURE', 'test-sig', true)
	h_list := assistant_broker_argv('window_list', '') or { panic(err) }
	assert h_list[1..] == ['clients', '-j']
	if _ := assistant_broker_argv('window_focus', 'window:1;evil') {
		assert false, 'non-hex window address must be rejected'
	}
	h_focus := assistant_broker_argv('window_focus', '0x1a2b') or { panic(err) }
	assert h_focus[1..] == ['dispatch', 'focuswindow', 'address:0x1a2b']

	// Niri routing via compositor.v (takes precedence over inherited Hyprland env)
	os.setenv('NIRI_SOCKET', '/tmp/niri-test.sock', true)
	n_list := assistant_broker_argv('window_list', '') or { panic(err) }
	assert n_list[1..] == ['msg', '--json', 'windows']
	if _ := assistant_broker_argv('window_focus', 'window:1;evil') {
		assert false, 'non-numeric Niri window id must be rejected'
	}
	n_focus := assistant_broker_argv('window_focus', '42') or { panic(err) }
	assert n_focus[1..] == ['msg', 'action', 'focus-window', '--id', '42']

	// Unsupported compositor returns clean capability error (never raw hyprctl)
	if _ := assistant_broker_argv_for(.sway, 'window_list', '') {
		assert false, 'sway window_list must fail cleanly'
	} else {
		assert !err.msg().contains('hyprctl')
	}
}

fn test_broker_policy_gate_denies_without_preset() {
	isolate_broker_env()
	// Default (no policy file) is the read-only preset: mutations denied,
	// and dry-run proves nothing executed even when policy would allow.
	denied := assistant_broker_exec_report('theme_set', 'hornero-signal-day', 'agent', false, false)
	assert !denied.ok
	assert denied.data['decision'] == 'deny' || denied.data['decision'] == 'require_approval'
	unknown := assistant_broker_exec_report('rm_rf', '/', 'agent', false, false)
	assert !unknown.ok
	// Ask mode can never mutate, regardless of approval flag at this layer.
	ask := assistant_broker_exec_report('theme_set', 'hornero-signal-day', 'ask', true, false)
	assert !ask.ok
}

fn test_broker_screenshot_is_policy_gated() {
	isolate_broker_env()
	t, found := assistant_broker_tool('screenshot')
	assert found && t.action == 'desktop.screenshot'
	// Read-only preset denies screenshots outright: nothing is captured.
	denied := assistant_broker_exec_report('screenshot', '', 'agent', false, false)
	assert !denied.ok
}
