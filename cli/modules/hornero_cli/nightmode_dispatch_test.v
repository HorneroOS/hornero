module hornero_cli

import os
import time

fn night_dispatch_setup(tmp string) map[string]string {
	keys := ['XDG_CACHE_HOME', 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'HORNERO_NIGHT_MODE_BIN',
		'HORNERO_NIGHT_MODE_STATE_FILE', 'HORNERO_NIGHT_MODE_JSON_FILE', 'HORNERO_WLSUNSET_BIN',
		'HORNERO_REDSHIFT_BIN', 'HORNERO_GAMMASSTEP_BIN', 'HORNERO_XRANDR_BIN']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.mkdir_all(tmp) or {}
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	return saved
}

fn night_dispatch_teardown(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_nightmode_solar_parser_and_errors() {
	opts := parse_appearance_night_mode(['schedule', 'solar', '--lat', '-34.6037', '--lon', '-58.3816',
		'--day-temp', '6500', '--night-temp', '3500', '--dry-run']) or { panic(err) }
	assert opts.leaf == 'schedule'
	assert opts.schedule == 'solar'
	assert opts.has_coords
	assert opts.day_temp == 6500 && opts.night_temp == 3500
	assert opts.dry_run

	ov := parse_appearance_night_mode(['override', 'resume', '--yes']) or { panic(err) }
	assert ov.leaf == 'override' && ov.override_action == 'resume' && ov.yes

	sy := parse_appearance_night_mode(['sync', '--scheduled', '--yes']) or { panic(err) }
	assert sy.leaf == 'sync' && sy.scheduled && sy.yes

	for bad in [
		['schedule', 'solar', '--lat', '-34.6'],
		['schedule', 'solar', '--lat', '95.0', '--lon', '0.0'],
		['schedule', 'solar', '--lat', '0.0', '--lon', '181.0'],
		['schedule', 'solar', '--lat', '0.0', '--lon', '0.0', '--day-temp', '3500', '--night-temp',
			'4500'],
		['status', '--lat', '0.0', '--lon', '0.0'],
		['override', 'status', '--yes'],
		['sync', '--temperature', '3500'],
	] {
		if _ := parse_appearance_night_mode(bad) {
			assert false, 'expected parse error for ${bad}'
		}
	}
}

fn test_nightmode_dispatch_solar_override_sync_and_help() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-disp-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	saved := night_dispatch_setup(tmp)
	defer { night_dispatch_teardown(saved) }

	h := command_help('appearance night-mode')
	assert h.contains('Examples:')
	assert h.contains('schedule solar')
	assert h.contains('override resume')
	assert h.contains('sync')
	assert dispatch(['horneroctl', 'appearance', 'night-mode', '--help']) == 0

	assert dispatch(['horneroctl', '--json', 'appearance', 'night-mode', 'status']) == 0
	assert dispatch(['horneroctl', '--json', 'appearance', 'night-mode', 'override', 'status']) == 0
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'schedule', 'solar',
		'--lat', '-34.6037', '--lon', '-58.3816', '--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'schedule', 'solar',
		'--lat', '-34.6037', '--lon', '-58.3816']) == 1
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'override', 'resume']) == 1
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'override', 'resume',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'sync', '--scheduled',
		'--dry-run']) == 0
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'sync', '--scheduled']) == 1
	assert dispatch(['horneroctl', '--quiet', 'appearance', 'night-mode', 'schedule', 'solar',
		'--lat', '999']) == 2
}
