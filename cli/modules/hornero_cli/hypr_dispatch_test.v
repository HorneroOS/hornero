module hornero_cli

import os

// Hypr dispatch fixtures reuse the /tmp/hx-hypr-test tree (written
// idempotently here so this module's test binary is self-sufficient).
fn hypr_dispatch_setup() {
	os.mkdir_all('/tmp/hx-hypr-test/config/hypr/hyprland.conf.d') or { assert false }
	os.write_file('/tmp/hx-hypr-test/config/hypr/hyprland.conf.d/animations.conf', 'bezier = easeOut, 0.22, 1, 0.36, 1\nanimation = windows, 1, 3, easeOut\n') or {
		assert false
	}
	os.write_file('/tmp/hx-hypr-test/config/hypr/hyprland.conf.d/animations-cozy.conf',
		'bezier = cozy, 0.34, 1.3, 0.64, 1\nanimation = windows, 1, 5, cozy\n') or { assert false }
	os.mkdir_all('/tmp/hx-hypr-test/state') or { assert false }
	os.rm('/tmp/hx-hypr-test/state/hornero/hypr/animations/current') or {}
	os.rm('/tmp/hx-hypr-test/config/hypr/hyprland.lua') or {}
	os.setenv('XDG_CONFIG_HOME', '/tmp/hx-hypr-test/config', true)
	os.setenv('XDG_STATE_HOME', '/tmp/hx-hypr-test/state', true)
	os.setenv('HORNERO_HYPRCTL_BIN', '/nonexistent-hyprctl-hornero-test', true)
	os.setenv('HORNERO_HYPRPM_BIN', '/nonexistent-hyprpm-hornero-test', true)
	os.setenv('HORNERO_I3_MSG_BIN', '/nonexistent-i3-msg-hornero-test', true)
}

fn hypr_dispatch_teardown() {
	os.unsetenv('XDG_CONFIG_HOME')
	os.unsetenv('XDG_STATE_HOME')
	os.unsetenv('HORNERO_HYPRCTL_BIN')
	os.unsetenv('HORNERO_HYPRPM_BIN')
	os.unsetenv('HORNERO_I3_MSG_BIN')
}

fn test_dispatch_hypr_reads() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', 'hypr', 'animations', 'list']) == 0
	assert dispatch(['horneroctl', 'hypr', 'animations', 'current']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', 'current']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', 'status']) == 0
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'status']) == 0
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'status']) == 0
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'list']) == 1
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'list']) == 1
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_mutations_need_yes() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set', 'cozy', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'animations', 'next', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'animations', 'restore', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', 'set', 'scrolling', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', 'toggle', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', 'restore', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'set', 'mirror', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'next', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'prev', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'install', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'install', '--no-update', '--dry-run']) == 0
	// Mutations without --yes fail (exit 1), even as dry-runnable previews.
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set', 'cozy']) == 1
	assert dispatch(['horneroctl', 'hypr', 'animations', 'next']) == 1
	assert dispatch(['horneroctl', 'hypr', 'layout', 'set', 'scrolling']) == 1
	assert dispatch(['horneroctl', 'hypr', 'layout', 'toggle']) == 1
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'set', 'mirror']) == 1
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'next']) == 1
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'install']) == 1
	// Unknown values fail as command errors (exit 1).
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set', 'neon', '--dry-run']) == 1
	assert dispatch(['horneroctl', 'hypr', 'layout', 'set', 'tiling', '--dry-run']) == 1
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'set', 'sideways', '--dry-run']) == 1
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_monitors_all_modes_dry_run() {
	hypr_dispatch_setup()
	// Every arrangement the horneroctl hypr monitors menu can pick must parse
	// and preview (exit 0); the menu choice itself is the confirmation,
	// so horneroctl only ever sees `set <mode> --yes`.
	for mode in ['internal-only', 'external-only', 'extend-right', 'extend-left', 'extend-above',
		'extend-below', 'mirror', 'disable-external'] {
		assert dispatch(['horneroctl', 'hypr', 'monitors', 'set', mode, '--dry-run']) == 0
	}
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_usage_errors() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', 'hypr']) == 2
	assert dispatch(['horneroctl', 'hypr', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set', 'cozy', '--bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations', 'set', 'cozy', 'extra', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'animations', 'list', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'layout', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'layout', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'layout', 'current', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'monitors', 'list', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'workspace']) == 2
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'next', '--bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'plugins']) == 2
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'status', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'install', '--force', '--no-update', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'plugins', 'install', '--bogus']) == 2
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_workspace_prev_alias() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'next', '--previous', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'workspace', 'next', '--left', '--dry-run']) == 2
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_help() {
	assert dispatch(['horneroctl', 'hypr', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'animations', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'layout', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'monitors', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'workspace', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'plugins', '--help']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', '--help']) == 0
	assert dispatch(['horneroctl', 'help', 'hypr']) == 0
}

fn test_hypr_help_has_examples() {
	for cmd in ['hypr', 'hypr animations', 'hypr layout', 'hypr monitors', 'hypr workspace',
		'hypr plugins', 'hypr windows'] {
		h := command_help(cmd)
		assert h.contains('Examples:')
	}
}

fn test_hypr_json_and_quiet_modes() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', '--json', 'hypr', 'animations', 'list']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'animations', 'current']) == 0
	assert dispatch(['horneroctl', '--json', 'hypr', 'layout', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'layout', 'set', 'scrolling', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'hypr', 'monitors', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'monitors', 'set', 'mirror', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'hypr', 'workspace', 'next', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'plugins', 'status']) == 0
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_input() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', 'hypr', 'input', '--help']) == 0
	assert dispatch(['horneroctl', '--json', 'hypr', 'input', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'input', 'set', '--sensitivity', '0.2',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'input', 'set', '--sensitivity', '0.2']) == 1
	assert dispatch(['horneroctl', 'hypr', 'input', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'input', 'set', '--sensitivity', 'abc', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'input', 'set', '--accel-profile', 'custom', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'input', 'set', '--natural-scroll', 'maybe', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'input', 'status', '--yes']) == 2
	assert dispatch(['horneroctl', 'hypr', 'input', 'restore', '--repeat-rate', '40', '--yes']) == 2
	inp := parse_hypr_input(['set', '--repeat-rate', '40', '--tap-to-click', 'false', '--yes']) or {
		panic(err)
	}
	assert inp.repeat_rate == 40 && inp.tap_to_click == 0 && inp.sensitivity == 999
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_windows() {
	hypr_dispatch_setup()
	assert dispatch(['horneroctl', '--json', 'hypr', 'windows', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'windows', 'set', '--gaps-in', '8', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set', '--gaps-in', '8']) == 1
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set', '--gaps-in', 'abc', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'status', '--yes']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'restore', '--gaps-in', '3', '--yes']) == 2
	assert dispatch(['horneroctl', '--quiet', 'hypr', 'windows', 'set', '--blur', 'on', '--blur-size',
		'6', '--blur-passes', '2', '--shadow', 'true', '--shadow-range', '14', '--active-opacity',
		'0.98', '--inactive-opacity', '0.94', '--rounding-power', '2.2', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set', '--blur', 'maybe', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set', '--active-opacity', 'abc', '--dry-run']) == 2
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_cursor() {
	hypr_dispatch_setup()
	os.mkdir_all('/tmp/hx-hypr-test/bin') or { assert false }
	os.write_file('/tmp/hx-hypr-test/bin/hyprctl', '#!/bin/sh\nexit 0\n') or { assert false }
	os.chmod('/tmp/hx-hypr-test/bin/hyprctl', 0o755) or { assert false }
	os.setenv('HORNERO_HYPRCTL_BIN', '/tmp/hx-hypr-test/bin/hyprctl', true)
	os.setenv('HORNERO_CURSOR_STATE_FILE', '/tmp/hx-hypr-test/cursor-state', true)
	os.rm('/tmp/hx-hypr-test/cursor-state') or {}
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'status']) == 0
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'set', '--size', '32', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'set', '--size', '32']) == 1
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'set', '--size', '32', '--yes']) == 0
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'restore', '--yes']) == 0
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'set']) == 2
	assert dispatch(['horneroctl', 'hypr', 'cursor', 'bogus']) == 2
	os.unsetenv('HORNERO_CURSOR_STATE_FILE')
	hypr_dispatch_teardown()
}

fn test_dispatch_hypr_windows_rules() {
	hypr_dispatch_setup()
	os.setenv('HORNERO_WINDOW_RULES_USER_FILE', '/tmp/hx-hypr-test/rules-user.conf', true)
	os.setenv('XDG_CONFIG_HOME', '/tmp/hx-hypr-test/config', true)
	os.rm('/tmp/hx-hypr-test/rules-user.conf') or {}
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'list']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'add', '--match', 'class', '--pattern',
		'kitty', '--effect', 'float', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'add', '--match', 'class', '--pattern',
		'kitty', '--effect', 'float']) == 1
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'add', '--match', 'class', '--pattern',
		'kitty', '--effect', 'float', '--yes']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'remove', '--name', 'hornero-user-kitty',
		'--yes']) == 0
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'bogus']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'rules', 'add', '--match', 'class']) == 2
	assert dispatch(['horneroctl', 'hypr', 'windows', 'set', '--follow-mouse', '2', '--dry-run']) == 0
	os.unsetenv('HORNERO_WINDOW_RULES_USER_FILE')
	hypr_dispatch_teardown()
}

fn test_appearance_hyprland_help_and_parser() {
	h := command_help('appearance hyprland')
	assert h.contains('Examples:')
	assert h.contains('horneroctl appearance hyprland --yes')
	assert dispatch(['horneroctl', 'appearance', 'hyprland', '--help']) == 0
	opts := parse_appearance_hyprland(['--dry-run']) or { panic(err) }
	assert opts.dry_run && !opts.yes
	if _ := parse_appearance_hyprland(['--bogus']) {
		assert false
	}
}
