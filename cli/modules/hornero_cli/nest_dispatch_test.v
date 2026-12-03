module hornero_cli

import os

const nest_dispatch_test_root = '/tmp/hx-nest-dispatch-test'

fn nest_dispatch_setup() string {
	root := nest_dispatch_test_root
	if os.exists(root) {
		os.rmdir_all(root) or {}
	}
	os.mkdir_all('${root}/config/hornero/nests') or { assert false }
	os.mkdir_all('${root}/data/hornero/snapshots') or { assert false }
	os.mkdir_all('${root}/data/themes/Hornero-Signal/gtk-3.0') or { assert false }
	os.mkdir_all('${root}/data/themes/Orchis-Dark/gtk-3.0') or { assert false }
	os.mkdir_all('${root}/state/hornero') or { assert false }
	os.mkdir_all('${root}/cache/hornero') or { assert false }
	os.mkdir_all('${root}/presets') or { assert false }
	os.write_file('${root}/presets/hornero-left.json', '{"_name":"Hornero Left","bar":{"persistent":true,"showOnHover":true,"sizes":{"innerWidth":40},"bars":[{"edge":"left","style":"attached","reserve":true,"margin":14,"thickness":40,"groups":{"start":[{"id":"workspaces","enabled":true}],"center":[{"id":"clock","enabled":true}],"end":[]}}]},"border":{"frameEnabled":true},"appearance":{"rounding":{"scale":1.0},"padding":{"scale":1.0},"spacing":{"scale":1.0}}}') or {
		assert false
	}
	os.write_file('${root}/config/hornero/nests/cozy-desktop.json', '{
  "schemaVersion": 1,
  "id": "cozy-desktop",
  "name": "Cozy Desktop",
  "author": "HorneroOS",
  "license": "MIT",
  "description": "Warm ceramic balance.",
  "personality": "cozy",
  "theme": "hornero-signal-night",
  "chromatic": { "enabled": false, "variant": "balanced" },
  "layoutPreset": "hornero-left",
  "experienceMode": "everyday",
  "workspaceFace": "morph"
}\n') or { assert false }
	os.setenv('XDG_CONFIG_HOME', '${root}/config', true)
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('XDG_STATE_HOME', '${root}/state', true)
	os.setenv('XDG_CACHE_HOME', '${root}/cache', true)
	os.setenv('HORNERO_NESTS_DIR', '${root}/config/hornero/nests', true)
	os.setenv('HORNERO_SNAPSHOTS_DIR', '${root}/data/hornero/snapshots', true)
	os.setenv('HORNERO_PRESETS_DIR', '${root}/presets', true)
	os.setenv('HORNERO_THEMES_DIR', os.join_path(os.dir(@FILE), '..', '..', 'testdata',
		'signal-themes'), true)
	os.setenv('HORNERO_GTK2_FILE', '${root}/gtkrc-2.0', true)
	os.setenv('HORNERO_GTK3_FILE', '${root}/gtk3.ini', true)
	os.setenv('HORNERO_GTK4_FILE', '${root}/gtk4.ini', true)
	os.setenv('HORNERO_GSETTINGS_BIN', '/nonexistent-gsettings-test', true)
	os.setenv('HORNERO_HYPRCTL_BIN', '/nonexistent-hyprctl-test', true)
	os.setenv('HORNERO_PKILL_BIN', '/nonexistent-pkill-test', true)
	os.setenv('HORNERO_NOTIFY_BIN', '/nonexistent-notify-test', true)
	os.setenv('HORNERO_BYPASS_QUICKSHELL', '1', true)
	os.setenv('HORNERO_SHELL_RUNNING', '0', true)
	return root
}

fn nest_dispatch_teardown() {
	for k in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME',
		'HORNERO_NESTS_DIR', 'HORNERO_SNAPSHOTS_DIR', 'HORNERO_PRESETS_DIR', 'HORNERO_THEMES_DIR',
		'HORNERO_GTK2_FILE', 'HORNERO_GTK3_FILE', 'HORNERO_GTK4_FILE', 'HORNERO_GSETTINGS_BIN',
		'HORNERO_HYPRCTL_BIN', 'HORNERO_PKILL_BIN', 'HORNERO_NOTIFY_BIN', 'HORNERO_BYPASS_QUICKSHELL',
		'HORNERO_SHELL_RUNNING'] {
		os.unsetenv(k)
	}
	os.rmdir_all(nest_dispatch_test_root) or {}
}

fn test_nest_help_and_completions() {
	assert root_help().contains('nest')
	assert bash_completion().contains('nest')
	assert zsh_completion().contains('nest')
	assert fish_completion().contains('-a nest ')
	for topic in ['nest', 'nest list', 'nest show', 'nest export', 'nest apply', 'welcome preview-tx'] {
		h := command_help(topic)
		assert h.contains('Examples:'), '${topic} help missing Examples:'
	}
	assert dispatch(['horneroctl', 'nest', '--help']) == 0
	assert dispatch(['horneroctl', 'nest', 'list', '--help']) == 0
	assert dispatch(['horneroctl', 'nest', 'show', '--help']) == 0
	assert dispatch(['horneroctl', 'nest', 'export', '--help']) == 0
	assert dispatch(['horneroctl', 'nest', 'apply', '--help']) == 0
}

fn test_nest_usage_errors_exit_two() {
	assert dispatch(['horneroctl', 'nest']) == 2
	assert dispatch(['horneroctl', 'nest', 'bogus']) == 2
	assert dispatch(['horneroctl', 'nest', 'list', '--bogus']) == 2
	assert dispatch(['horneroctl', 'nest', 'show']) == 2
	assert dispatch(['horneroctl', 'nest', 'export']) == 2
	assert dispatch(['horneroctl', 'nest', 'apply']) == 2
}

fn test_nest_dispatch_lifecycle() {
	root := nest_dispatch_setup()
	defer {
		nest_dispatch_teardown()
	}
	assert dispatch(['horneroctl', '--json', 'nest', 'list']) == 0
	assert dispatch(['horneroctl', '--json', 'nest', 'show', 'cozy-desktop']) == 0
	assert dispatch(['horneroctl', '--quiet', 'nest', 'show', 'missing']) == 1

	exp := '${root}/out.json'
	assert dispatch(['horneroctl', '--quiet', 'nest', 'export', exp]) == 1
	assert dispatch(['horneroctl', '--json', 'nest', 'export', exp, '--dry-run']) == 0
	assert !os.exists(exp)
	assert dispatch(['horneroctl', '--json', 'nest', 'export', exp, '--yes']) == 0
	assert os.is_file(exp)

	assert dispatch(['horneroctl', '--quiet', 'nest', 'apply', 'cozy-desktop']) == 1
	assert dispatch(['horneroctl', '--json', 'nest', 'apply', 'cozy-desktop', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'nest', 'apply', 'cozy-desktop', '--yes']) == 0
}
