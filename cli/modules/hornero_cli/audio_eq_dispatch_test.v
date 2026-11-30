module hornero_cli

import os
import time

fn test_audio_eq_help_parser_and_dispatch() {
	assert command_help('audio').contains('Examples:')
	assert command_help('audio eq').contains('Examples:')
	assert dispatch(['horneroctl', 'audio', '--help']) == 0
	assert dispatch(['horneroctl', 'audio', 'eq', '--help']) == 0
	assert dispatch(['horneroctl', 'audio']) == 2
	assert dispatch(['horneroctl', 'audio', 'bogus']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'bogus']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'status', '--yes']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'preset', 'unknown-preset']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'set-band', '10', '2.0']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'set-band', '1', 'abc']) == 2
	assert dispatch(['horneroctl', 'audio', 'eq', 'mono', 'maybe']) == 2

	// Negative gain and balance are parsed cleanly without colliding with flag handling.
	o_band := parse_audio_cmd(['eq', 'set-band', '3', '-4.5', '--dry-run']) or { panic(err) }
	assert o_band.band == 3 && o_band.gain_db == -4.5 && o_band.dry_run
	o_bal := parse_audio_cmd(['eq', 'balance', '-0.25', '--dry-run']) or { panic(err) }
	assert o_bal.balance == -0.25 && o_bal.dry_run

	root := os.join_path(os.temp_dir(), 'hornero-audio-dtest-${os.getpid()}-${time.now().unix_milli()}')
	os.mkdir_all(root) or { panic(err) }
	saved_xdg := os.getenv('XDG_CONFIG_HOME')
	saved_ee := os.getenv('HORNERO_EASYEFFECTS_BIN')
	saved_pro := os.getenv('HORNERO_STUDIO_PRO_AUDIO')
	os.setenv('XDG_CONFIG_HOME', '${root}/config', true)
	os.setenv('HORNERO_EASYEFFECTS_BIN', '/nonexistent-easyeffects', true)
	os.unsetenv('HORNERO_STUDIO_PRO_AUDIO')
	defer {
		if saved_xdg.len == 0 {
			os.unsetenv('XDG_CONFIG_HOME')
		} else {
			os.setenv('XDG_CONFIG_HOME', saved_xdg, true)
		}
		if saved_ee.len == 0 {
			os.unsetenv('HORNERO_EASYEFFECTS_BIN')
		} else {
			os.setenv('HORNERO_EASYEFFECTS_BIN', saved_ee, true)
		}
		if saved_pro.len == 0 {
			os.unsetenv('HORNERO_STUDIO_PRO_AUDIO')
		} else {
			os.setenv('HORNERO_STUDIO_PRO_AUDIO', saved_pro, true)
		}
		os.rmdir_all(root) or {}
	}
	assert dispatch(['horneroctl', 'audio', 'eq', 'status', '--json']) == 0
	assert dispatch(['horneroctl', 'audio', 'eq', 'preset', 'warm']) == 1
	assert dispatch(['horneroctl', 'audio', 'eq', 'preset', 'warm', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'audio', 'eq', 'preset', 'warm', '--yes']) == 0
}
