module hornero_cli

import os

// Batch-2 dispatch fixtures reuse the core /tmp tree; each test sets the
// overrides it needs and unsets them afterwards.
fn b2_dispatch_setup() {
	os.mkdir_all('/tmp/hx-batch2-dtest/bin') or { assert false }
	os.write_file('/tmp/hx-batch2-dtest/bin/horneroctl config default-apps', '#!/bin/sh\nif [ "\$1" = "--list" ]; then printf "web-browser: firefox.desktop\\n"; exit 0; fi\nexit 1\n') or { assert false }
	os.write_file('/tmp/hx-batch2-dtest/bin/materialize.sh', '#!/bin/sh\necho "materialized \$*"\nexit 0\n') or { assert false }
	os.write_file('/tmp/hx-batch2-dtest/bin/handlr', '#!/bin/sh\necho "hx-test-fake-12345.desktop"\nexit 0\n') or { assert false }
	os.write_file('/tmp/hx-batch2-dtest/bin/qs', '#!/bin/sh\ncase "\$*" in *bogus*) echo "error: unknown Control Center pane";; *) echo "opened";; esac\n') or { assert false }
	for name in ['horneroctl config default-apps', 'materialize.sh', 'handlr', 'qs'] {
		os.chmod('/tmp/hx-batch2-dtest/bin/${name}', 0o755) or { assert false }
	}
	os.setenv('HORNERO_DEFAULT_APPS_BIN', '/tmp/hx-batch2-dtest/bin/horneroctl config default-apps', true)
	os.setenv('HORNERO_MATERIALIZE_BIN', '/tmp/hx-batch2-dtest/bin/materialize.sh', true)
	os.setenv('HORNERO_HANDLR_BIN', '/tmp/hx-batch2-dtest/bin/handlr', true)
	os.setenv('HORNERO_QS_BIN', '/tmp/hx-batch2-dtest/bin/qs', true)
}

fn b2_dispatch_teardown() {
	os.unsetenv('HORNERO_DEFAULT_APPS_BIN')
	os.unsetenv('HORNERO_MATERIALIZE_BIN')
	os.unsetenv('HORNERO_HANDLR_BIN')
	os.unsetenv('HORNERO_QS_BIN')
}

fn test_dispatch_config_default_apps() {
	b2_dispatch_setup()
	assert dispatch(['horneroctl', 'config', 'default-apps', 'list']) == 0
	assert dispatch(['horneroctl', 'config', 'default-apps', 'list', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'default-apps']) == 2
	assert dispatch(['horneroctl', 'config', 'default-apps', 'list', '--bogus']) == 2
	assert dispatch(['horneroctl', 'config', 'default-apps', 'list', 'extra']) == 2
	// set writes via xdg-mime: refuses without --yes, previews clean.
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'text/plain', 'nvim.desktop']) == 1
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'text/plain', 'nvim.desktop',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'text/plain']) == 2
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'not-a-mime', 'nvim.desktop',
		'--dry-run']) == 1
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'terminal', 'ghostty', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'terminal', 'witty', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--json', 'config', 'default-apps', 'set', 'terminal', 'alacritty',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'default-apps', 'bogus']) == 2
	assert dispatch(['horneroctl', 'config', 'default-apps', '--help']) == 0
	b2_dispatch_teardown()
}

fn test_dispatch_config_default_apps_live() {
	b2_dispatch_setup()
	os.write_file('/tmp/hx-batch2-dtest/bin/xdg-mime', '#!/bin/sh\necho "xdg-mime \$*"\nexit 0\n') or {
		assert false
	}
	os.chmod('/tmp/hx-batch2-dtest/bin/xdg-mime', 0o755) or { assert false }
	os.setenv('HORNERO_XDG_MIME_BIN', '/tmp/hx-batch2-dtest/bin/xdg-mime', true)
	// The exact call horneroctl config default-apps --set delegates to.
	assert dispatch(['horneroctl', 'config', 'default-apps', 'set', 'text/plain', 'nvim.desktop',
		'--yes']) == 0
	os.unsetenv('HORNERO_XDG_MIME_BIN')
	b2_dispatch_teardown()
}

fn test_config_default_apps_help_carries_delegation_probe() {
	// horneroctl config default-apps delegates only when `config default-apps --help`
	// contains these lines; pin them so the probes can never break.
	assert command_help('config default-apps').contains('Usage: horneroctl config default-apps')
	assert command_help('config default-apps').contains('set <mime> <app>')
	assert command_help('config default-apps').contains('set terminal <witty|kitty|alacritty|ghostty>')
	assert command_help('config default-apps').contains('xdg-mime')
	assert !command_help('config default-apps').contains('HORNERO_DEFAULT_APPS_BIN')
}

fn test_dispatch_config_materialize() {
	b2_dispatch_setup()
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest', '/tmp/hx-batch2-dtest/dest',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest=/tmp/hx-batch2-dtest/dest',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest', '/tmp/hx-batch2-dtest/dest',
		'--yes']) == 0
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest', '/tmp/hx-batch2-dtest/dest']) == 1
	assert dispatch(['horneroctl', 'config', 'materialize']) == 2
	assert dispatch(['horneroctl', 'config', 'materialize', '--dry-run']) == 2
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest']) == 2
	assert dispatch(['horneroctl', 'config', 'materialize', '--bogus']) == 2
	assert dispatch(['horneroctl', 'config', 'materialize', '--help']) == 0
	b2_dispatch_teardown()
}

fn test_dispatch_config_gui() {
	b2_dispatch_setup()
	assert dispatch(['horneroctl', 'config', 'gui']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'appearance']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--pane=launcher']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'appearance', '--dry-run']) == 0
	// The Shell registry owns route validation; horneroctl does not keep a second pane list.
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'bogus']) == 1
	assert dispatch(['horneroctl', 'config', 'gui', '--bogus']) == 2
	assert dispatch(['horneroctl', 'config', 'gui', 'extra']) == 2
	assert dispatch(['horneroctl', 'config', 'gui', '--help']) == 0
	b2_dispatch_teardown()
}

fn test_settings_gui_uses_shell_registry_to_reject_unknown_panes() {
	b2_dispatch_setup()
	qs := '/tmp/hx-batch2-dtest/bin/qs'
	os.write_file(qs, '#!/bin/sh\ncase "$*" in *bogus*) echo "error: unknown Control Center pane";; *) echo "opened";; esac\n') or {
		assert false
	}
	os.chmod(qs, 0o755) or { assert false }
	os.setenv('HORNERO_QS_BIN', qs, true)
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'appearance']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'bogus']) == 1
	os.unsetenv('HORNERO_QS_BIN')
	b2_dispatch_teardown()
}

fn test_batch2_dry_run_needs_no_backend() {
	// Hermetic: nonexistent backends; dry-run previews must still pass.
	os.setenv('HORNERO_DEFAULT_APPS_BIN', '/nonexistent-default-apps-hornero-test', true)
	assert dispatch(['horneroctl', 'config', 'default-apps', 'list', '--dry-run']) == 0
	os.unsetenv('HORNERO_DEFAULT_APPS_BIN')
	assert dispatch(['horneroctl', 'config', 'gui', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'config', 'gui', '--pane', 'appearance', '--dry-run']) == 0
	os.setenv('HORNERO_MATERIALIZE_BIN', '/nonexistent-materialize-hornero-test', true)
	assert dispatch(['horneroctl', 'config', 'materialize', '--dest', '/tmp/hx-batch2-dtest/dest',
		'--dry-run']) == 0
	os.unsetenv('HORNERO_MATERIALIZE_BIN')
}

fn test_batch2_help_has_examples() {
	for cmd in ['config default-apps', 'config materialize', 'config gui'] {
		h := command_help(cmd)
		assert h.contains('Examples:')
	}
}

fn test_batch2_json_and_quiet_modes() {
	b2_dispatch_setup()
	assert dispatch(['horneroctl', '--json', 'config', 'default-apps', 'list']) == 0
	assert dispatch(['horneroctl', '--quiet', 'config', 'default-apps', 'list']) == 0
	assert dispatch(['horneroctl', '--json', 'config', 'gui']) == 0
	assert dispatch(['horneroctl', '--json', 'config', 'materialize', '--dest',
		'/tmp/hx-batch2-dtest/dest', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'config', 'gui', '--pane', 'appearance']) == 0
	b2_dispatch_teardown()
}
