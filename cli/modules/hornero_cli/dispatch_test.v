module hornero_cli

import os

fn test_dispatch_version_exit_zero() {
	assert dispatch(['horneroctl', 'version']) == 0
}

fn test_dispatch_help_exit_zero() {
	assert dispatch(['horneroctl', '--help']) == 0
	assert dispatch(['horneroctl', 'help', 'doctor']) == 0
	assert dispatch(['horneroctl', 'doctor', '--help']) == 0
}

fn test_plugin_help_and_validation_examples() {
	assert command_help('plugin').contains('Examples:')
	assert command_help('plugin install').contains('horneroctl plugin install')
	assert command_help('plugin new').contains('--dry-run')
	assert dispatch(['horneroctl', 'plugin', '--help']) == 0
	assert dispatch(['horneroctl', 'plugin', 'validate', '--help']) == 0
	assert dispatch(['horneroctl', 'plugin', 'new', '--help']) == 0
}

fn test_plugin_new_parser_and_dry_run_dispatch() {
	args := ['new', 'example-clock', '--name', 'Example Clock', '--author', 'Your Name', '--description',
		'A clock widget', '--license', 'MIT', '--dir', '/tmp/example-clock', '--dry-run']
	opts := parse_plugin(args) or {
		assert false, err.msg()
		return
	}
	assert opts.leaf == 'new'
	assert opts.value == 'example-clock'
	assert opts.name == 'Example Clock'
	assert opts.author == 'Your Name'
	assert opts.desc == 'A clock widget'
	assert opts.license == 'MIT'
	assert opts.dir == '/tmp/example-clock'
	assert opts.dry_run
	mut dispatch_args := ['horneroctl', 'plugin']
	for arg in args {
		dispatch_args << arg
	}
	assert dispatch(dispatch_args) == 0
	assert dispatch(['horneroctl', 'plugin', 'new', 'bad_ID', '--name', 'Name', '--author', 'Author',
		'--description', 'Description', '--license', 'MIT', '--dir', '/tmp/new-plugin', '--dry-run']) == 1
	assert dispatch(['horneroctl', 'plugin', 'new', 'example-clock', '--name', 'Name', '--author',
		'Author', '--description', 'Description', '--license', 'GPL-3.0', '--dir', '/tmp/new-plugin',
		'--dry-run']) == 2
	assert dispatch(['horneroctl', 'plugin', 'new', 'example-clock', '--name', 'Name', '--author',
		'Author', '--description', 'Description', '--license', 'MIT', '--dir', '/tmp/new-plugin']) == 2
	assert dispatch(['horneroctl', 'plugin', 'new', 'example-clock', '--name', 'Name', '--author',
		'Author', '--description', 'Description', '--license', 'MIT', '--dir', '/tmp/new-plugin',
		'--dry-run', '--yes']) == 2
}

fn test_plugin_parser_and_dry_run_dispatch() {
	opts := parse_plugin(['install', 'https://github.com/example/plugin.git', '--dry-run']) or {
		assert false, err.msg()
		return
	}
	assert opts.leaf == 'install'
	assert opts.value == 'https://github.com/example/plugin.git'
	assert opts.dry_run
	assert dispatch(['horneroctl', 'plugin', 'install', 'https://github.com/example/plugin.git',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'plugin', 'install', 'https://user:secret@example.com/plugin.git',
		'--dry-run']) == 1
	assert dispatch(['horneroctl', 'plugin', 'remove', '../outside', '--dry-run']) == 1
	assert dispatch(['horneroctl', 'plugin', 'validate', '--bogus']) == 2
}

fn test_plugin_install_local_parser_help_and_dry_run_dispatch() {
	opts := parse_plugin(['install-local', './my-plugin', '--dry-run']) or {
		assert false, err.msg()
		return
	}
	assert opts.leaf == 'install-local'
	assert opts.value == './my-plugin'
	assert opts.dry_run
	assert command_help('plugin install-local').contains('Examples:')
	assert command_help('plugin install-local').contains('horneroctl plugin install-local ./my-plugin --yes')
	assert command_help('plugin').contains('plugin install-local ./my-plugin --dry-run')
	assert dispatch(['horneroctl', 'plugin', 'install-local', '--help']) == 0
	assert dispatch(['horneroctl', 'plugin', 'install-local', '/nonexistent-hornero-plugin', '--dry-run']) == 1
	assert dispatch(['horneroctl', 'plugin', 'install-local', '/tmp']) == 1
	assert dispatch(['horneroctl', 'plugin', 'install-local']) == 2
}

fn test_plugin_catalog_action_parser_accepts_expected_revision_only_for_install_update() {
	opts := parse_plugin(['catalog', 'install', 'hornero-pomodoro', '--revision',
		'0123456789abcdef0123456789abcdef01234567', '--yes']) or {
		assert false, err.msg()
		return
	}
	assert opts.leaf == 'catalog'
	assert opts.value == 'install'
	assert opts.name == 'hornero-pomodoro'
	assert opts.expected_revision == '0123456789abcdef0123456789abcdef01234567'
	mut invalid_flag_accepted := false
	if _ := parse_plugin(['catalog', 'list', '--revision', '0123456789abcdef0123456789abcdef01234567']) {
		invalid_flag_accepted = true
	}
	assert !invalid_flag_accepted
}

fn test_plugin_community_list_parser_and_help() {
	opts := parse_plugin(['community', 'list']) or {
		assert false, err.msg()
		return
	}
	assert opts.leaf == 'community'
	assert opts.value == 'list'
	assert !opts.dry_run && !opts.yes
	assert command_help('plugin community').contains('/etc/hornero/registry.pub')
	assert command_help('plugin community').contains('Examples:')
	assert command_help('plugin').contains('plugin community list --json')
	assert dispatch(['horneroctl', 'plugin', 'community', '--help']) == 0
	if _ := parse_plugin(['community', 'install']) {
		assert false, 'community install must wait for provenance-preserving lifecycle support'
	} else {
		assert err.msg().contains('only the read/list command')
	}
}

fn test_system_help_has_machine_readable_examples() {
	assert command_help('system').contains('Examples:')
	assert command_help('system info').contains('horneroctl system info --json')
	assert dispatch(['horneroctl', 'system', '--help']) == 0
	assert dispatch(['horneroctl', 'system', 'info', '--help']) == 0
}

fn test_package_help_documents_repository_and_aur_update_sources() {
	help := command_help('package')
	assert help.contains('checkupdates')
	assert help.contains('yay -Qua')
	assert help.contains('paru -Qua')
	assert help.contains('pacman-conf')
	assert help.contains('IgnorePkg, IgnoreGroup, and HoldPkg')
	assert help.contains('AUR checks are read-only')
	assert help.contains('Examples:')
}

fn test_doctor_help_names_each_wayland_backend_without_defining_the_desktop_by_one() {
	help := command_help('doctor')
	assert help.contains('recognized Wayland compositor session')
	assert help.contains('Hyprland or Niri')
	assert help.contains('installed terminal')
	assert help.contains('selected Hornero Shell terminal')
	assert !help.contains('Wayland/Hyprland session')
}

fn test_scheme_parser_accepts_only_read_only_views() {
	for leaf in ['status', 'current'] {
		opts := parse_appearance_scheme([leaf]) or { panic(err) }
		assert opts.leaf == leaf
	}
	for leaf in ['set-mode', 'set-variant', 'regenerate', 'sync-state', 'list'] {
		if _ := parse_appearance_scheme([leaf]) {
			assert false, 'retired scheme verb ${leaf} must be rejected'
		}
	}
}

fn test_dispatch_unknown_command_exit_one() {
	assert dispatch(['horneroctl', 'not-a-real-command']) == 2
}

fn test_dispatch_unknown_flag_exit_two() {
	assert dispatch(['horneroctl', '--bogus-flag']) == 2
	assert dispatch(['horneroctl', 'shell', 'ipc', '--bogus']) == 2
}

fn test_dispatch_leading_json_before_command() {
	assert dispatch(['horneroctl', '--json', 'version']) == 0
}

fn test_dispatch_leading_quiet_before_command() {
	assert dispatch(['horneroctl', '--quiet', 'version']) == 0
}

fn test_dispatch_shell_status_codes() {
	code := dispatch(['horneroctl', 'shell', 'status'])
	assert code == 0
}

fn test_dispatch_unknown_shell_preset_is_usage_error() {
	old_presets := os.getenv('HORNERO_PRESETS_DIR')
	os.setenv('HORNERO_PRESETS_DIR', '/nonexistent-presets-hornero-test', true)
	assert dispatch(['horneroctl', 'shell', 'preset', 'apply', 'hornero-lft', '--dry-run']) == 2
	os.setenv('HORNERO_PRESETS_DIR', old_presets, true)
}

fn test_dispatch_shell_lock_process() {
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'status']) == 0
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'enable', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'disable', '--dry-run']) == 0
	// Mutations without --yes refuse (exit 1); usage errors exit 2.
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'enable']) == 1
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'disable']) == 1
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'bogus']) == 2
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'status', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'shell', 'lock-process', 'enable', '--bogus']) == 2
	assert command_help('shell lock-process').contains('Examples:')
	assert command_help('shell').contains('lock-process')
}

fn test_dispatch_config_refresh_hypr() {
	assert dispatch(['horneroctl', 'config', 'refresh-hypr', '--dry-run']) in [0, 1]
	// Without --yes/--dry-run it refuses (exit 1); unknown flags exit 2.
	assert dispatch(['horneroctl', 'config', 'refresh-hypr']) == 1
	assert dispatch(['horneroctl', 'config', 'refresh-hypr', '--bogus']) == 2
	assert command_help('config refresh-hypr').contains('Examples:')
	assert command_help('config').contains('refresh-hypr')
}

fn test_dispatch_shell_ipc_dry_run() {
	code := dispatch(['horneroctl', 'shell', 'ipc', '--dry-run', '--', 'show'])
	assert code == 0
}

fn test_dispatch_shell_lifecycle() {
	// Hermetic: broken backends; dry-run previews must still pass and
	// never touch the process table.
	os.setenv('HORNERO_QUICKSHELL_BIN', '/nonexistent-quickshell-hornero-test', true)
	os.setenv('HORNERO_PGREP_BIN', '/nonexistent-pgrep-hornero-test', true)
	os.setenv('HORNERO_QUICKSHELL_CONFIG_DIR', '/nonexistent-conf-hornero-test', true)
	os.setenv('HORNERO_SHELL_LOG_FILE', '/nonexistent-log-hornero-test.log', true)
	assert dispatch(['horneroctl', 'shell', 'start', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'shell', 'stop', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'shell', 'restart', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'shell', 'logs', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'shell', 'logs', '--lines', '10', '--dry-run']) == 0
	// Mutations without --yes refuse (exit 1), never signal anything.
	assert dispatch(['horneroctl', 'shell', 'start']) == 1
	assert dispatch(['horneroctl', 'shell', 'stop']) == 1
	assert dispatch(['horneroctl', 'shell', 'restart']) == 1
	// Usage errors (exit 2).
	assert dispatch(['horneroctl', 'shell', 'bogus']) == 2
	assert dispatch(['horneroctl', 'shell', 'logs', '--lines']) == 2
	assert dispatch(['horneroctl', 'shell', 'logs', '--lines', 'zero']) == 2
	assert dispatch(['horneroctl', 'shell', 'status', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'shell', 'start', '--lines', '10']) == 2
	os.unsetenv('HORNERO_QUICKSHELL_BIN')
	os.unsetenv('HORNERO_PGREP_BIN')
	os.unsetenv('HORNERO_QUICKSHELL_CONFIG_DIR')
	os.unsetenv('HORNERO_SHELL_LOG_FILE')
}

fn test_dispatch_shell_help_has_examples() {
	assert command_help('shell').contains('Examples:')
}

fn test_dry_run_needs_no_backend() {
	// Hermetic: point both backends at nonexistent paths; dry-run must
	// still preview successfully on any machine (CI has no Quickshell helpers).
	os.setenv('HORNERO_QS_BIN', '/nonexistent-qs-hornero-test', true)
	assert dispatch(['horneroctl', 'shell', 'ipc', '--dry-run', '--', 'show']) == 0
	os.unsetenv('HORNERO_QS_BIN')
	p2_dispatch_setup()
	assert dispatch(['horneroctl', 'appearance', 'sync', '--dry-run']) == 0
	p2_dispatch_teardown()
}

fn test_dispatch_appearance_sync_needs_yes() {
	// Without --yes/--dry-run this must refuse (exit 1), never apply.
	code := dispatch(['horneroctl', 'appearance', 'sync'])
	assert code == 1
}

fn test_dispatch_appearance_qt_verbs_guard_and_help() {
	// Mutating Qt verbs refuse without --yes (exit 1) and keep their help.
	assert dispatch(['horneroctl', 'appearance', 'sync-qt']) == 1
	assert dispatch(['horneroctl', 'appearance', 'set-qt', 'qt6ct=off']) == 1
	assert dispatch(['horneroctl', 'appearance', 'set-qt', 'qt6ct=off', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'set-qt', 'qt4ct=off', '--dry-run']) == 1
	help := command_help('appearance')
	assert help.contains('sync-qt')
	assert help.contains('set-qt <toolkit>=<follow|force|off>')
	assert help.contains('Examples:')
}

fn test_dispatch_config_paths() {
	assert dispatch(['horneroctl', 'config', 'paths']) == 0
}

fn test_dispatch_completion() {
	assert dispatch(['horneroctl', 'completion', 'bash']) == 0
	assert !bash_completion().contains('scheme')
	assert bash_completion().contains('welcome')
	assert !zsh_completion().contains('scheme')
	assert zsh_completion().contains('welcome')
	assert !fish_completion().contains('scheme')
	assert fish_completion().contains('-a welcome')
	assert dispatch(['horneroctl', 'completion', 'powershell']) == 1
}

// Completions must name exactly the dispatchable top-level commands: a
// missing entry hides a real command, an extra one completes a phantom.
fn test_completions_match_known_commands() {
	bash_words := bash_completion().split('cmds="')[1].split('"')[0].split(' ')
	zsh_words := zsh_completion().split('cmds=(')[1].split(')')[0].split(' ')
	for cmd in known_commands {
		assert cmd in bash_words, 'bash completion misses ${cmd}'
		assert cmd in zsh_words, 'zsh completion misses ${cmd}'
		assert fish_completion().contains('-a ${cmd} '), 'fish completion misses ${cmd}'
	}
	assert bash_words.len == known_commands.len, 'bash completion has phantom commands'
	assert zsh_words.len == known_commands.len, 'zsh completion has phantom commands'
}

fn test_dispatch_unknown_command_json_envelope() {
	// Usage-class errors exit 2 (same as an unknown flag); JSON mode still
	// gets the structured envelope instead of plain stderr.
	assert dispatch(['horneroctl', '--json', 'frobnicate']) == 2
	assert dispatch(['horneroctl', 'version', 'extra']) == 2
	assert dispatch(['horneroctl', 'help', 'studio', 'mode']) == 0
	assert command_help('studio mode').len > 0
}

fn test_every_help_has_examples() {
	for cmd in ['version', 'doctor', 'update', 'shell', 'shell preset', 'shell lock-process',
		'appearance', 'appearance theme', 'appearance chromatic', 'appearance scheme',
		'appearance colors', 'appearance night-mode', 'config', 'config refresh-hypr', 'completion'] {
		h := command_help(cmd)
		assert h.contains('Examples:')
	}
	assert root_help().contains('Examples:')
}

fn test_dispatch_nested_help_exit_zero() {
	assert dispatch(['horneroctl', 'appearance', 'theme', '--help']) == 0
	assert dispatch(['horneroctl', 'appearance', 'scheme', '--help']) == 0
	assert dispatch(['horneroctl', 'appearance', 'colors', '--help']) == 0
	assert dispatch(['horneroctl', 'appearance', 'night-mode', '--help']) == 0
	assert dispatch(['horneroctl', 'shell', 'preset', '--help']) == 0
}

// Phase-2 dispatch fixtures reuse the /tmp tree the core tests build;
// each test sets the overrides it needs and unsets them afterwards.
fn p2_dispatch_setup() {
	os.mkdir_all('/tmp/hx-phase2-dtest/presets') or { assert false }
	os.write_file('/tmp/hx-phase2-dtest/presets/alpha.json', '{"_name":"Alpha"}') or {
		assert false
	}
	os.mkdir_all('/tmp/hx-phase2-dtest/config/hornero') or { assert false }
	os.write_file('/tmp/hx-phase2-dtest/config/hornero/shell.json', '{"bar":{"position":"left"}}') or {
		assert false
	}
	os.setenv('HORNERO_THEMES_DIR', os.join_path(os.dir(@FILE), '..', '..', 'testdata', 'signal-themes'),
		true)
	os.setenv('XDG_STATE_HOME', '/tmp/hx-phase2-dtest/state', true)
	os.setenv('HORNERO_PRESETS_DIR', '/tmp/hx-phase2-dtest/presets', true)
	os.setenv('HORNERO_PRESET_STATE_FILE', '/tmp/hx-phase2-dtest/preset-missing', true)
	os.setenv('XDG_CONFIG_HOME', '/tmp/hx-phase2-dtest/config', true)
}

fn p2_dispatch_teardown() {
	os.unsetenv('HORNERO_THEMES_DIR')
	os.unsetenv('HORNERO_PRESETS_DIR')
	os.unsetenv('HORNERO_PRESET_STATE_FILE')
	os.unsetenv('XDG_CONFIG_HOME')
	os.unsetenv('XDG_STATE_HOME')
}

fn test_dispatch_appearance_theme() {
	p2_dispatch_setup()
	assert dispatch(['horneroctl', 'appearance', 'theme', 'list']) == 0
	assert dispatch(['horneroctl', 'appearance', 'theme', 'list', '--full']) == 0
	assert dispatch(['horneroctl', 'appearance', 'theme', 'list', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'appearance', 'theme', 'show', 'hornero-signal-night']) == 0
	assert dispatch(['horneroctl', 'appearance', 'theme', 'show', 'missing']) == 1
	assert dispatch(['horneroctl', 'appearance', 'theme', 'show']) == 2
	assert dispatch(['horneroctl', 'appearance', 'theme', 'apply', 'hornero-signal-night', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'theme', 'apply', 'hornero-signal-night']) == 1
	assert dispatch(['horneroctl', 'appearance', 'theme', 'bogus']) == 2
	p2_dispatch_teardown()
}

fn test_dispatch_appearance_scheme_and_alias() {
	p2_dispatch_setup()
	assert dispatch(['horneroctl', 'appearance', 'scheme', 'status']) == 0
	assert dispatch(['horneroctl', 'appearance', 'scheme', 'current']) == 0
	assert dispatch(['horneroctl', 'appearance', 'scheme', 'set-mode', 'dark', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'appearance', 'scheme', 'status', '--yes']) == 2
	assert dispatch(['horneroctl', 'scheme', 'status']) == 2
	assert dispatch(['horneroctl', 'appearance', 'scheme', 'bogus']) == 2
	p2_dispatch_teardown()
}

fn test_dispatch_appearance_plus() {
	// Hermetic: nonexistent backends; dry-run previews must still exit 0
	// (CI has no optional helpers), real runs must fail cleanly, usage errors exit 2.
	os.setenv('HORNERO_NIGHT_MODE_BIN', '/nonexistent-night-hornero-test', true)
	os.setenv('XDG_STATE_HOME', '/nonexistent-state-hornero-test', true)
	assert dispatch(['horneroctl', 'appearance', 'colors', 'status']) == 1
	assert dispatch(['horneroctl', 'appearance', 'colors', 'status', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'colors', 'generate', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'colors', 'generate']) == 1
	assert dispatch(['horneroctl', 'appearance', 'colors', 'generate', '--m3', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'appearance', 'colors', 'm3', '--dry-run', '--', '--help']) == 2
	assert dispatch(['horneroctl', 'appearance', 'colors', 'bogus']) == 2
	assert dispatch(['horneroctl', 'appearance', 'accent', 'show']) == 2
	os.unsetenv('XDG_STATE_HOME')
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'status']) == 1
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'status', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'toggle']) == 1
	nm := parse_appearance_night_mode(['set', '--temperature', '3500', '--yes']) or { panic(err) }
	assert nm.leaf == 'set' && nm.temperature == 3500 && nm.yes
	if _ := parse_appearance_night_mode(['set', '--temperature', '900', '--yes']) {
		panic('temperature below range must be rejected')
	}
	if _ := parse_appearance_night_mode(['set', '--temperature', 'abc', '--yes']) {
		panic('non-numeric temperature must be rejected')
	}
	if _ := parse_appearance_night_mode(['status', '--temperature', '3500']) {
		panic('--temperature on a read-only verb must be rejected')
	}
	bare := parse_appearance_night_mode(['set', '--yes']) or { panic(err) }
	assert bare.leaf == 'set' && bare.temperature == 0
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'set', '--temperature', '3500',
		'--dry-run']) == 0
	sc := parse_appearance_night_mode(['schedule', 'set', '--from', '22:00', '--to', '07:00', '--yes']) or { panic(err) }
	assert sc.leaf == 'schedule' && sc.schedule == 'set' && sc.from_min == 1320 && sc.to_min == 420
	cl := parse_appearance_night_mode(['schedule', 'clear', '--yes']) or { panic(err) }
	assert cl.schedule == 'clear' && cl.from_min == -1
	if _ := parse_appearance_night_mode(['schedule', 'set', '--from', '25:00', '--to', '07:00']) {
		panic('invalid schedule time must be rejected')
	}
	if _ := parse_appearance_night_mode(['on', '--from', '22:00']) {
		panic('--from outside schedule must be rejected')
	}
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'schedule', 'set', '--from', '22:00',
		'--to', '07:00', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'appearance', 'night-mode', 'schedule', 'clear', '--dry-run']) == 0
	os.unsetenv('HORNERO_NIGHT_MODE_BIN')
}

fn test_dispatch_shell_preset() {
	p2_dispatch_setup()
	assert dispatch(['horneroctl', 'shell', 'preset', 'list']) == 0
	assert dispatch(['horneroctl', 'shell', 'preset', 'list', '--full']) == 0
	assert dispatch(['horneroctl', 'shell', 'preset', 'current']) == 0
	assert dispatch(['horneroctl', 'shell', 'preset', 'apply', 'alpha']) == 1
	assert dispatch(['horneroctl', 'shell', 'preset', 'apply']) == 2
	assert dispatch(['horneroctl', 'shell', 'preset', 'list', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'shell', 'preset', 'current', '--yes']) == 2
	assert dispatch(['horneroctl', 'shell', 'preset', 'bogus']) == 2
	assert dispatch(['horneroctl', 'shell', 'preset', 'list', '--bogus']) == 2
	p2_dispatch_teardown()
}

fn test_dispatch_config_show() {
	p2_dispatch_setup()
	assert dispatch(['horneroctl', 'config', 'show']) == 0
	assert dispatch(['horneroctl', 'config', 'show', 'bar.position']) == 0
	assert dispatch(['horneroctl', 'config', 'show', 'bar.nope']) == 1
	assert dispatch(['horneroctl', 'config', 'show', 'a', 'b']) == 2
	p2_dispatch_teardown()
}

fn test_dispatch_welcome_status_readonly() {
	assert dispatch(['horneroctl', 'welcome', 'status']) == 0
	assert dispatch(['horneroctl', 'welcome', 'status', '--bogus']) == 2
	assert dispatch(['horneroctl', 'welcome', 'status', 'extra']) == 2
	assert dispatch(['horneroctl', 'welcome']) == 2
	assert dispatch(['horneroctl', 'welcome', 'bogus']) == 2
}

fn test_dispatch_welcome_mutations_need_yes() {
	assert dispatch(['horneroctl', 'welcome', 'set-show-on-login', 'false']) == 1
	assert dispatch(['horneroctl', 'welcome', 'set-show-on-login', 'false', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'welcome', 'set-show-on-login']) == 2
	assert dispatch(['horneroctl', 'welcome', 'set-show-on-login', 'maybe', '--yes']) == 2
	assert dispatch(['horneroctl', 'welcome', 'mark-seen']) == 1
	assert dispatch(['horneroctl', 'welcome', 'mark-seen', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'welcome', 'reset']) == 1
	assert dispatch(['horneroctl', 'welcome', 'reset', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'welcome', 'open', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'welcome', 'open', 'BAD PAGE!']) == 1
	assert dispatch(['horneroctl', '--json', 'welcome', 'preview-tx', 'status']) == 0
	assert dispatch(['horneroctl', 'welcome', 'preview-tx', '--help']) == 0
	assert dispatch(['horneroctl', 'welcome', 'preview-tx', 'begin']) == 1
	assert dispatch(['horneroctl', 'welcome', 'preview-tx', 'begin', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'welcome', 'preview-tx', 'bogus']) == 2
	assert dispatch(['horneroctl', 'welcome', 'preview-tx', 'status', '--bogus']) == 2
}

fn test_dispatch_appearance_personality() {
	tmp := '/tmp/hx-personality-dispatch-test'
	os.rmdir_all(tmp) or {}
	os.mkdir_all('${tmp}/config/hornero') or { assert false }
	os.setenv('XDG_CONFIG_HOME', '${tmp}/config', true)
	os.setenv('XDG_DATA_HOME', '${tmp}/data', true)
	os.setenv('XDG_STATE_HOME', '${tmp}/state', true)
	os.setenv('XDG_CACHE_HOME', '${tmp}/cache', true)
	os.setenv('HORNERO_HYPRCTL_BIN', '/nonexistent-hyprctl-dispatch-test', true)
	os.setenv('HORNERO_PKILL_BIN', '/nonexistent-pkill-dispatch-test', true)
	os.setenv('HORNERO_GSETTINGS_BIN', '/nonexistent-gsettings-dispatch-test', true)
	os.setenv('HORNERO_GTK3_FILE', '${tmp}/config/gtk-3.0/settings.ini', true)
	os.setenv('HORNERO_GTK4_FILE', '${tmp}/config/gtk-4.0/settings.ini', true)
	defer {
		for k in ['XDG_CONFIG_HOME', 'XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME',
			'HORNERO_HYPRCTL_BIN', 'HORNERO_PKILL_BIN', 'HORNERO_GSETTINGS_BIN', 'HORNERO_GTK3_FILE',
			'HORNERO_GTK4_FILE'] {
			os.unsetenv(k)
		}
		os.rmdir_all(tmp) or {}
	}
	assert dispatch(['horneroctl', 'appearance', 'personality', '--help']) == 0
	assert command_help('appearance personality').contains('Examples:')
	assert command_help('appearance').contains('personality')
	assert dispatch(['horneroctl', '--json', 'appearance', 'personality', 'get']) == 0
	assert dispatch(['horneroctl', 'appearance', 'personality']) == 2
	assert dispatch(['horneroctl', 'appearance', 'personality', 'bogus']) == 2
	assert dispatch(['horneroctl', 'appearance', 'personality', 'set']) == 2
	assert dispatch(['horneroctl', 'appearance', 'personality', 'set', 'signal']) == 1
	assert dispatch(['horneroctl', 'appearance', 'personality', 'set', 'signal', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'appearance', 'personality', 'set', 'signal', '--yes']) == 0
	assert dispatch(['horneroctl', '--json', 'appearance', 'personality', 'set', 'cozy', '--shell-only',
		'--yes']) == 0
	assert dispatch(['horneroctl', 'appearance', 'personality', 'set', 'invalid', '--yes']) == 1

	assert dispatch(['horneroctl', 'appearance', 'fonts', '--help']) == 0
	assert command_help('appearance fonts').contains('Examples:')
	assert dispatch(['horneroctl', '--json', 'appearance', 'fonts', 'status']) == 0
	assert dispatch(['horneroctl', 'appearance', 'fonts', 'set']) == 2
	assert dispatch(['horneroctl', 'appearance', 'fonts', 'set', '--size', '11']) == 1
	assert dispatch(['horneroctl', 'appearance', 'fonts', 'set', '--sans', 'IBM Plex Sans', '--mono',
		'IBM Plex Mono', '--size', '11', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'appearance', 'fonts', 'set', '--sans', 'Inter', '--size',
		'10', '--yes']) == 0
}

// Control Center store contract (docs/PLUGIN_LIFECYCLE_JSON.md): a refused
// verb exits 1, a usage error exits 2, for every verb the GUI runs.
fn test_plugin_lifecycle_verbs_have_stable_exit_codes() {
	for args in [['plugin', 'catalog', 'install', 'hornero-x'],
		['plugin', 'catalog', 'update', 'hornero-x'], ['plugin', 'catalog', 'rollback', 'hornero-x'],
		['plugin', 'remove', 'hornero-x'], ['plugin', 'enable', 'hornero-x'],
		['plugin', 'disable', 'hornero-x']] {
		mut cmd := ['horneroctl', '--quiet']
		cmd << args
		assert dispatch(cmd) == 1, args.str()
		mut bogus_cmd := ['horneroctl', '--quiet']
		bogus_cmd << args
		bogus_cmd << '--bogus'
		assert dispatch(bogus_cmd) == 2, args.str()
	}
}

fn test_dispatch_doctor_flags_and_update_cli() {
	// Doctor flag parsing and gating
	d_all := parse_doctor_cmd(['--all']) or { panic(err) }
	assert d_all.all && !d_all.fix
	d_fix := parse_doctor_cmd(['--fix', '--dry-run']) or { panic(err) }
	assert d_fix.fix && d_fix.dry_run && !d_fix.yes
	if _ := parse_doctor_cmd(['--dry-run']) {
		assert false, '--dry-run without --fix must fail'
	}
	if _ := parse_doctor_cmd(['--all', '--fix']) {
		assert false, '--all and --fix together must fail'
	}
	assert dispatch(['horneroctl', '--quiet', 'doctor', '--dry-run']) == 2
	assert dispatch(['horneroctl', '--quiet', 'doctor', '--fix']) == 1
	assert dispatch(['horneroctl', '--json', 'doctor', '--fix', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'doctor', '--all']) in [0, 1]

	// Update flag parsing and dispatch
	u_opts := parse_update_cmd(['--check', '--no-aur', '--no-flatpak', '--no-snapshot']) or {
		panic(err)
	}
	assert u_opts.check && u_opts.no_aur && u_opts.no_flatpak && u_opts.no_snapshot
	if _ := parse_update_cmd(['--yes', '--dry-run']) {
		assert false, '--yes and --dry-run must conflict'
	}
	if _ := parse_update_cmd(['--yes', '--check']) {
		assert false, '--yes and --check must conflict'
	}
	assert dispatch(['horneroctl', 'update', '--help']) == 0
	assert dispatch(['horneroctl', '--quiet', 'update']) == 1
	assert dispatch(['horneroctl', '--quiet', 'update', '--bogus']) == 2
	assert dispatch(['horneroctl', '--json', 'update', '--dry-run']) == 0
}

fn test_dispatch_wallpaper_discover_and_download_flags() {
	// Discover option parsing
	d_opts := parse_wallpaper_cmd(['discover', 'andes', 'peaks', '--source', 'wallhaven', '--limit',
		'12', '--min-width', '1920', '--color', '#1E1E2E', '--dry-run']) or {
		panic(err)
	}
	assert d_opts.action == 'discover'
	assert d_opts.query == 'andes peaks'
	assert d_opts.source == 'wallhaven'
	assert d_opts.limit == 12
	assert d_opts.min_width == 1920
	assert d_opts.color == '1e1e2e'
	assert d_opts.dry_run

	d_eq := parse_wallpaper_cmd(['discover', 'forest', '--source=wikimedia', '--limit=5']) or {
		panic(err)
	}
	assert d_eq.source == 'wikimedia'
	assert d_eq.limit == 5

	for bad_disc in [
		['discover'],
		['discover', 'forest', '--source', 'unsplash'],
		['discover', 'forest', '--limit', '0'],
		['discover', 'forest', '--limit', '51'],
		['discover', 'forest', '--min-width', 'abc'],
		['discover', 'forest', '--color', 'xyz123'],
		['discover', 'forest', '--yes'],
		['discover', 'forest', '--name', 'foo'],
	] {
		if _ := parse_wallpaper_cmd(bad_disc) {
			assert false, 'expected discover parse error for ${bad_disc}'
		}
	}

	// Download option parsing
	dl_opts := parse_wallpaper_cmd(['download', 'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg',
		'--name', 'andes-peak', '--dest', '/tmp/hx-wp-dest', '--dry-run']) or { panic(err) }
	assert dl_opts.action == 'download'
	assert dl_opts.path == 'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg'
	assert dl_opts.name == 'andes-peak'
	assert dl_opts.dest == '/tmp/hx-wp-dest'
	assert dl_opts.dry_run

	for bad_dl in [
		['download'],
		['download', 'https://w.wallhaven.cc/a.jpg', 'extra'],
		['download', 'https://w.wallhaven.cc/a.jpg', '--source', 'wallhaven'],
		['download', 'https://w.wallhaven.cc/a.jpg', '--name'],
	] {
		if _ := parse_wallpaper_cmd(bad_dl) {
			assert false, 'expected download parse error for ${bad_dl}'
		}
	}

	// Help & Examples contract
	assert command_help('wallpaper discover').contains('Examples:')
	assert command_help('wallpaper download').contains('Examples:')
	assert dispatch(['horneroctl', 'wallpaper', 'discover', '--help']) == 0
	assert dispatch(['horneroctl', 'wallpaper', 'download', '--help']) == 0

	// Offline dispatch exit-code contract (zero network)
	os.setenv('HORNERO_CURL_BIN', '/nonexistent-curl-hornero-test', true)
	defer {
		os.unsetenv('HORNERO_CURL_BIN')
	}
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover']) == 2
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover', 'forest', '--source', 'bogus']) == 2
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'discover', 'forest', '--color', 'ff5500']) == 2
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'discover', 'forest', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'set', '', '--dry-run']) == 2
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'download']) == 2
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'download',
		'http://upload.wikimedia.org/a.jpg', '--yes']) == 1
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'download', 'https://evil.com/wall.jpg',
		'--yes']) == 1
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'download',
		'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg', '--name', '../escape', '--dry-run']) == 1
	assert dispatch(['horneroctl', '--quiet', 'wallpaper', 'download',
		'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg', '--dest', '/tmp/hx-wp-dest']) == 1
	assert dispatch(['horneroctl', '--json', 'wallpaper', 'download',
		'https://w.wallhaven.cc/full/8o/wallhaven-8o29wy.jpg', '--dest', '/tmp/hx-wp-dest', '--dry-run']) == 0
}

fn test_dispatch_compositor_detect_and_doctor_compositors() {
	assert command_help('compositor').contains('Examples:')
	assert command_help('compositor detect').contains('horneroctl compositor detect --json')
	assert command_help('doctor').contains('--compositors')
	leaf := parse_compositor_cmd(['detect']) or { panic(err) }
	assert leaf == 'detect'
	rleaf := parse_compositor_cmd(['rules', 'list']) or { panic(err) }
	assert rleaf == 'rules'
	if _ := parse_compositor_cmd(['bogus']) {
		assert false, 'unknown compositor leaf must fail'
	}
	assert command_help('compositor rules').contains('Examples:')
	assert command_help('compositor rules').contains('rules list')
	assert dispatch(['horneroctl', '--json', 'hardware', 'keyboard', 'keymap']) == 1
	dc := parse_doctor_cmd(['--compositors']) or { panic(err) }
	assert dc.compositors && !dc.all && !dc.fix
	if _ := parse_doctor_cmd(['--compositors', '--all']) {
		assert false, '--compositors with --all must fail'
	}
	assert dispatch(['horneroctl', '--json', 'compositor', 'detect']) == 0
	assert dispatch(['horneroctl', '--quiet', 'compositor', 'bogus']) == 2
	assert dispatch(['horneroctl', '--json', 'doctor', '--compositors']) in [0, 1]
}
