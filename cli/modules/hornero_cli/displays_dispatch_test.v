module hornero_cli

import os
import time

fn displays_dispatch_setup(tmp string) map[string]string {
	keys := ['XDG_CONFIG_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'HYPRLAND_INSTANCE_SIGNATURE',
		'NIRI_SOCKET', 'XDG_CURRENT_DESKTOP', 'HORNERO_HYPRCTL_BIN', 'HORNERO_NIRI_BIN',
		'HORNERO_XRANDR_BIN', 'HORNERO_DISPLAY_PROFILES_FILE']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.mkdir_all(tmp) or {}
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	return saved
}

fn displays_dispatch_teardown(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_displays_help_and_completions() {
	for cmd in ['displays', 'displays persist', 'displays profile'] {
		h := command_help(cmd)
		assert h.contains('Examples:'), 'missing Examples in ${cmd}'
	}
	assert root_help().contains('displays')
	assert bash_completion().contains('displays')
	assert zsh_completion().contains('displays')
	assert fish_completion().contains('-a displays ')
	assert dispatch(['horneroctl', 'displays', '--help']) == 0
	assert dispatch(['horneroctl', 'displays', 'persist', '--help']) == 0
	assert dispatch(['horneroctl', 'displays', 'profile', '--help']) == 0
	assert dispatch(['horneroctl', 'help', 'displays']) == 0
}

fn test_displays_dispatch_exit_codes_and_modes() {
	tmp := os.join_path(os.temp_dir(), 'hornero-disp-cli-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	saved := displays_dispatch_setup(tmp)
	defer { displays_dispatch_teardown(saved) }

	// Usage errors -> exit 2
	assert dispatch(['horneroctl', 'displays']) == 2
	assert dispatch(['horneroctl', 'displays', 'bogus']) == 2
	assert dispatch(['horneroctl', 'displays', 'status', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'displays', 'persist', '--bogus']) == 2
	assert dispatch(['horneroctl', 'displays', 'profile']) == 2
	assert dispatch(['horneroctl', 'displays', 'profile', 'bogus']) == 2
	assert dispatch(['horneroctl', 'displays', 'profile', 'show']) == 2
	assert dispatch(['horneroctl', 'displays', 'profile', 'save', '../bad']) == 2
	assert dispatch(['horneroctl', 'displays', 'profile', 'list', '--yes']) == 2

	// Read-only status/list/match -> exit 0
	assert dispatch(['horneroctl', '--json', 'displays', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'displays', 'profile', 'list']) == 0
	assert dispatch(['horneroctl', '--json', 'displays', 'profile', 'match']) == 0

	// Mutations without --yes -> exit 1
	assert dispatch(['horneroctl', 'displays', 'persist']) == 1
	assert dispatch(['horneroctl', 'displays', 'profile', 'save', 'desk']) == 1
	assert dispatch(['horneroctl', 'displays', 'profile', 'apply', 'desk']) == 1
	assert dispatch(['horneroctl', 'displays', 'profile', 'delete', 'desk']) == 1

	// Dry-run previews -> exit 0 (save/persist with spec)
	spec := '[{"name":"eDP-1","width":1920,"height":1080,"refresh":60,"x":0,"y":0,"scale":1}]'
	assert dispatch(['horneroctl', '--json', 'displays', 'persist', '--spec-json', spec, '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'displays', 'profile', 'save', 'desk', '--name', 'Desk',
		'--spec-json', spec, '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'displays', 'profile', 'save', 'desk', '--name',
		'Desk', '--spec-json', spec, '--yes']) == 0
	assert dispatch(['horneroctl', '--json', 'displays', 'profile', 'show', 'desk']) == 0
	assert dispatch(['horneroctl', '--json', 'displays', 'profile', 'apply', 'desk', '--persist',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'displays', 'profile', 'delete', 'desk', '--yes']) == 0
}
