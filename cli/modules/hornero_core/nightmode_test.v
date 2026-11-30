module hornero_core

import math
import os
import time

fn with_night_xdg(tmp string, body fn ()) {
	keys := ['XDG_CACHE_HOME', 'XDG_STATE_HOME', 'XDG_CONFIG_HOME', 'HORNERO_REDSHIFT_BIN',
		'HORNERO_GAMMASSTEP_BIN', 'HORNERO_WLSUNSET_BIN', 'HORNERO_XRANDR_BIN', 'HORNERO_PKILL_BIN',
		'HORNERO_NOTIFY_BIN', 'HORNERO_NIGHT_MODE_STATE_FILE', 'HORNERO_NIGHT_MODE_JSON_FILE']
	mut saved := map[string]string{}
	for key in keys {
		saved[key] = os.getenv(key)
	}
	os.mkdir_all(tmp) or {}
	os.setenv('XDG_CACHE_HOME', os.join_path(tmp, 'cache'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(tmp, 'state'), true)
	os.setenv('XDG_CONFIG_HOME', os.join_path(tmp, 'config'), true)
	os.setenv('HORNERO_NIGHT_MODE_STATE_FILE', '', true)
	os.setenv('HORNERO_NIGHT_MODE_JSON_FILE', '', true)
	os.setenv('HORNERO_REDSHIFT_BIN', '', true)
	os.setenv('HORNERO_GAMMASSTEP_BIN', '', true)
	os.setenv('HORNERO_WLSUNSET_BIN', '', true)
	os.setenv('HORNERO_XRANDR_BIN', '', true)
	os.setenv('HORNERO_PKILL_BIN', '', true)
	os.setenv('HORNERO_NOTIFY_BIN', '', true)
	body()
	for key, value in saved {
		if value.len == 0 {
			os.unsetenv(key)
		} else {
			os.setenv(key, value, true)
		}
	}
}

fn test_classify_night_procs_vectors() {
	active, backend := classify_night_procs(['redshift -O 4000K'], '', '')
	assert active == true
	assert backend == 'redshift (manual)'
	active2, backend2 := classify_night_procs(['gammastep -O 4000K'], '', '')
	assert active2 == true
	assert backend2 == 'gammastep (manual)'
	active3, backend3 := classify_night_procs(['wlsunset -T 4000'], '', '')
	assert active3 == true
	assert backend3 == 'wlsunset'
	// Daemon modes consult the state file.
	active4, _ := classify_night_procs(['redshift -l 10:20'], 'enabled', '')
	assert active4 == true
	active5, _ := classify_night_procs(['redshift -l 10:20'], 'disabled', '')
	assert active5 == false
	// Gamma heuristic: blue channel above 1.2.
	active6, backend6 := classify_night_procs([], '', '1.0:1.0:1.35')
	assert active6 == true
	assert backend6 == 'xrandr'
	active7, _ := classify_night_procs([], '', '1.0:1.0:1.0')
	assert active7 == false
	// State fallback.
	active8, _ := classify_night_procs([], 'enabled', '')
	assert active8 == true
	active9, backend9 := classify_night_procs([], '', '')
	assert active9 == false
	assert backend9 == 'none'
}

fn test_parse_xrandr_vectors() {
	out := 'Screen 0: minimum 8 x 8\nHDMI-1 connected primary 1920x1080+0+0\n   Gamma: 1.0:0.9:0.7\nDP-1 disconnected\n'
	assert parse_xrandr_gamma(out) == '1.0:0.9:0.7'
	assert parse_xrandr_displays(out) == ['HDMI-1']
	assert parse_xrandr_gamma('nope') == ''
}

fn test_night_status_icon_vectors() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-status-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	with_night_xdg(tmp, fn () {
		rep := night_mode_run(NightModeCmd{
			verb:    'status-icon'
			dry_run: true
		})
		assert rep.ok
		assert rep.message == '󰖙'
		rep2 := night_mode_run(NightModeCmd{
			verb:    'status-text'
			dry_run: true
		})
		assert rep2.ok
		assert rep2.message.contains('Day Mode')
		rep3 := night_mode_run(NightModeCmd{
			verb:    'backends'
			dry_run: true
		})
		assert rep3.ok
		assert rep3.message.contains('Available backends:')
		rep4 := night_mode_run(NightModeCmd{
			verb:    'bogus'
			dry_run: true
		})
		assert !rep4.ok
	})
}

fn test_night_toggle_needs_yes() {
	rep := night_mode_run(NightModeCmd{
		verb: 'toggle'
	})
	assert !rep.ok
	assert rep.message.contains('--yes')
}

fn test_night_toggle_dry_run_proves_no_execution() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-test')
	os.rmdir_all(tmp) or {}
	old_path := os.getenv('PATH')
	os.setenv('PATH', tmp, true)
	with_night_xdg(tmp, fn [tmp] () {
		rep := night_mode_run(NightModeCmd{
			verb:    'toggle'
			dry_run: true
		})
		assert rep.ok, rep.message
		assert rep.data['dry_run'] == 'true'
		assert !os.is_file(resolve_night_state_file())
	})
	os.setenv('PATH', old_path, true)
	os.rmdir_all(tmp) or {}
}

fn test_night_temperature_clamp_and_defaults() {
	assert night_clamp_temperature(0) == night_default_temperature
	assert night_clamp_temperature(4000) == 4000
	assert night_clamp_temperature(500) == night_min_temperature
	assert night_clamp_temperature(9000) == night_max_temperature
}

fn test_night_temperature_backend_args() {
	assert night_backend_temp_args('redshift', 3500) == ['-O', '3500K']
	assert night_backend_temp_args('gammastep', 3500) == ['-O', '3500K']
	assert night_backend_temp_args('wlsunset', 3500) == ['-T', '3500']
	assert night_backend_temp_args('xrandr', 3500).len == 0
}

fn test_night_xrandr_gamma_vectors() {
	assert night_xrandr_gamma(6500) == '1:1:1'
	assert night_xrandr_gamma(4000) == '1:0.85:0.6'
	assert night_xrandr_gamma(1000) == '1:0.65:0.35'
	warm := night_xrandr_gamma(2500)
	assert warm.starts_with('1:0.')
}

fn test_night_temperature_persists_next_to_state() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-temp')
	os.rmdir_all(tmp) or {}
	with_night_xdg(tmp, fn [tmp] () {
		assert read_night_temperature() == night_default_temperature
		write_night_temperature(3200) or { panic(err) }
		assert read_night_temperature() == 3200
		assert resolve_night_temperature_file().ends_with('night_mode_temperature')
	})
	os.rmdir_all(tmp) or {}
}

fn test_night_parse_hhmm_vectors() {
	mut mins, mut ok := night_parse_hhmm('22:00')
	assert ok && mins == 1320
	mins, ok = night_parse_hhmm('7:05')
	assert ok && mins == 425
	mins, ok = night_parse_hhmm('00:00')
	assert ok && mins == 0
	_, ok = night_parse_hhmm('24:00')
	assert !ok
	_, ok = night_parse_hhmm('12:60')
	assert !ok
	_, ok = night_parse_hhmm('noon')
	assert !ok
	_, ok = night_parse_hhmm('1200')
	assert !ok
	assert night_format_hhmm(1320) == '22:00'
	assert night_format_hhmm(425) == '07:05'
	assert night_format_hhmm(0) == '00:00'
}

fn test_night_schedule_active_at_windows() {
	// Same-day window 08:00-17:00.
	assert night_schedule_active_at(480, 1020, 600)
	assert !night_schedule_active_at(480, 1020, 479)
	assert !night_schedule_active_at(480, 1020, 1020)
	// Overnight window 22:00-07:00 wraps midnight.
	assert night_schedule_active_at(1320, 420, 1380)
	assert night_schedule_active_at(1320, 420, 60)
	assert !night_schedule_active_at(1320, 420, 720)
	assert !night_schedule_active_at(1320, 420, 420)
	// Empty window never active.
	assert !night_schedule_active_at(600, 600, 600)
}

fn test_night_schedule_file_roundtrip() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-sched')
	os.rmdir_all(tmp) or {}
	with_night_xdg(tmp, fn [tmp] () {
		on, off, present := read_night_schedule()
		assert !present && on == -1 && off == -1
		write_night_schedule(1320, 420) or { panic(err) }
		on2, off2, present2 := read_night_schedule()
		assert present2 && on2 == 1320 && off2 == 420
		assert resolve_night_schedule_file().ends_with('night_mode_schedule')
		clear_night_schedule()
		_, _, present3 := read_night_schedule()
		assert !present3
	})
	os.rmdir_all(tmp) or {}
}

fn test_night_schedule_unit_contents() {
	svc := night_schedule_service_content('/home/user/.local/bin/horneroctl', 'on')
	assert svc.contains('Type=oneshot')
	assert svc.contains('ExecStart=/home/user/.local/bin/horneroctl appearance night-mode on --yes')
	timer := night_schedule_timer_content('22:00', 'on')
	assert timer.contains('OnCalendar=*-*-* 22:00:00')
	assert timer.contains('Persistent=true')
	assert timer.contains('Unit=hornero-nightlight-on.service')
	assert timer.contains('WantedBy=timers.target')
	assert night_schedule_unit_name('off', true) == 'hornero-nightlight-off.timer'
	assert night_schedule_unit_name('on', false) == 'hornero-nightlight-on.service'
}

fn test_night_set_stores_temperature_when_inactive() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-set')
	os.rmdir_all(tmp) or {}
	old_path := os.getenv('PATH')
	os.setenv('PATH', tmp, true)
	with_night_xdg(tmp, fn [tmp] () {
		rep := night_mode_run(NightModeCmd{
			verb:        'set'
			temperature: 3000
			yes:         true
		})
		assert rep.ok, rep.message
		assert read_night_temperature() == 3000
		assert rep.data['temperature'] == '3000'
	})
	os.setenv('PATH', old_path, true)
	os.rmdir_all(tmp) or {}
}

fn test_night_no_backends_fails() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-noback')
	os.rmdir_all(tmp) or {}
	old_path := os.getenv('PATH')
	os.setenv('PATH', tmp, true)
	with_night_xdg(tmp, fn [tmp] () {
		mut lines := []string{}
		rep := night_enable_native(false, mut lines, 4000)
		assert !rep.ok
		assert rep.message.contains('No supported night mode backends')
	})
	os.setenv('PATH', old_path, true)
	os.rmdir_all(tmp) or {}
}

fn test_night_noaa_solar_vectors() {
	// Buenos Aires (-34.6037, -58.3816, UTC-3 = -10800s)
	// Winter solstice June 21: ~08:00 sunrise (480m), ~17:50 sunset (1070m)
	w_jun := night_solar_window(2025, 6, 21, -34.6037, -58.3816, -10800)
	assert w_jun.polar_state == 'normal'
	assert math.abs(w_jun.sunrise_min - 480) <= 3, 'BA June sunrise=${w_jun.sunrise_min}'
	assert math.abs(w_jun.sunset_min - 1070) <= 3, 'BA June sunset=${w_jun.sunset_min}'

	// Summer solstice Dec 21: ~05:37 sunrise (337m), ~20:06 sunset (1206m)
	w_dec := night_solar_window(2025, 12, 21, -34.6037, -58.3816, -10800)
	assert w_dec.polar_state == 'normal'
	assert math.abs(w_dec.sunrise_min - 337) <= 3, 'BA Dec sunrise=${w_dec.sunrise_min}'
	assert math.abs(w_dec.sunset_min - 1206) <= 3, 'BA Dec sunset=${w_dec.sunset_min}'

	// Equator (0.0, 0.0, UTC+0) March 20 equinox: ~06:04 sunrise (364m), ~18:11 sunset (1091m)
	w_eq := night_solar_window(2025, 3, 20, 0.0, 0.0, 0)
	assert w_eq.polar_state == 'normal'
	assert math.abs(w_eq.sunrise_min - 364) <= 5, 'Eq sunrise=${w_eq.sunrise_min}'
	assert math.abs(w_eq.sunset_min - 1091) <= 5, 'Eq sunset=${w_eq.sunset_min}'

	// Arctic Svalbard (78.22, 15.65, UTC+1 = 3600s)
	w_arc_jun := night_solar_window(2025, 6, 21, 78.22, 15.65, 3600)
	assert w_arc_jun.polar_state == 'midnight_sun'
	assert w_arc_jun.sunrise_min == -1 && w_arc_jun.sunset_min == -1

	w_arc_dec := night_solar_window(2025, 12, 21, 78.22, 15.65, 3600)
	assert w_arc_dec.polar_state == 'polar_night'
	assert w_arc_dec.sunrise_min == -1 && w_arc_dec.sunset_min == -1
}

fn test_night_solar_cosine_twilight_ramp() {
	win := SolarWindow{
		sunrise_min: 420  // 07:00
		sunset_min:  1140 // 19:00
		polar_state: 'normal'
	}
	t_day, p_day := night_solar_target_temp(720, win, 6500, 3500)
	assert t_day == 6500 && p_day == 'day'

	t_night, p_night := night_solar_target_temp(60, win, 6500, 3500)
	assert t_night == 3500 && p_night == 'night'

	// Dusk window: [1110, 1155), midpoint ~1132-1133 should be around 5000K
	t_dusk, p_dusk := night_solar_target_temp(1132, win, 6500, 3500)
	assert p_dusk == 'twilight_dusk'
	assert t_dusk > 3500 && t_dusk < 6500

	// Dawn window: [405, 450), midpoint ~427-428 should be around 5000K
	t_dawn, p_dawn := night_solar_target_temp(427, win, 6500, 3500)
	assert p_dawn == 'twilight_dawn'
	assert t_dawn > 3500 && t_dawn < 6500

	// Polar extremes
	t_pn, p_pn := night_solar_target_temp(720, SolarWindow{
		sunrise_min: -1
		sunset_min:  -1
		polar_state: 'polar_night'
	}, 6500, 3500)
	assert t_pn == 3500 && p_pn == 'polar_night'

	t_ms, p_ms := night_solar_target_temp(720, SolarWindow{
		sunrise_min: -1
		sunset_min:  -1
		polar_state: 'midnight_sun'
	}, 6500, 3500)
	assert t_ms == 6500 && p_ms == 'midnight_sun'
}

fn test_night_json_state_roundtrip_and_legacy_migration() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-json-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	with_night_xdg(tmp, fn () {
		// Hydrate from legacy files when night_mode.json does not exist yet.
		write_night_state_file('enabled') or { panic(err) }
		write_night_temperature(3300) or { panic(err) }
		write_night_schedule(1320, 420) or { panic(err) }
		hyd := read_night_mode_state()
		assert hyd.active
		assert hyd.night_temp == 3300
		assert hyd.schedule_mode == 'fixed'
		assert hyd.fixed_from == '22:00' && hyd.fixed_to == '07:00'

		// Write JSON state and verify dual-write + roundtrip.
		st := NightModeState{
			active:            true
			schedule_mode:     'solar'
			day_temp:          6200
			night_temp:        3400
			has_coords:        true
			lat:               -34.6037
			lon:               -58.3816
			override_mode:     'force_on'
			override_until_ms: time.now().unix_milli() + 600_000
		}
		write_night_mode_state(st) or { panic(err) }
		assert os.is_file(resolve_night_json_state_file())
		assert read_night_state_file() == 'enabled'
		assert read_night_temperature() == 3400
		got := read_night_mode_state()
		assert got.schedule_mode == 'solar'
		assert got.day_temp == 6200 && got.night_temp == 3400
		assert got.has_coords && math.abs(got.lat + 34.6037) < 0.001
		assert got.override_mode == 'force_on'
	})
}

fn test_classify_night_procs_solar_wlsunset() {
	a1, b1 := classify_night_procs(['wlsunset -l -34.6037 -L -58.3816 -t 3500 -T 6500'], 'enabled',
		'')
	assert a1 && b1 == 'wlsunset (solar)'
	a2, b2 := classify_night_procs(['wlsunset -l -34.6037 -L -58.3816 -t 3500 -T 6500'], 'disabled',
		'')
	assert !a2 && b2 == 'wlsunset (solar)'
	a3, b3 := classify_night_procs(['wlsunset -T 4000'], '', '')
	assert a3 && b3 == 'wlsunset'
}

fn test_night_solar_schedule_and_override_semantics() {
	tmp := os.join_path(os.temp_dir(), 'hornero-night-solar-${os.getpid()}-${time.now().unix_milli()}')
	defer { os.rmdir_all(tmp) or {} }
	old_path := os.getenv('PATH')
	os.setenv('PATH', tmp, true)
	defer { os.setenv('PATH', old_path, true) }
	with_night_xdg(tmp, fn [tmp] () {
		// Reject solar without coords (zero network / zero IP lookup).
		no_coords := night_mode_run(NightModeCmd{
			verb:     'schedule'
			schedule: 'solar'
			yes:      true
		})
		assert !no_coords.ok
		assert no_coords.message.contains('--lat')

		// Reject nightTemp >= dayTemp cleanly.
		bad_temps := night_mode_run(NightModeCmd{
			verb:       'schedule'
			schedule:   'solar'
			has_coords: true
			lat:        -34.6037
			lon:        -58.3816
			day_temp:   3500
			night_temp: 4000
			yes:        true
		})
		assert !bad_temps.ok

		// Fake wlsunset binary capturing invocation args.
		bin_dir := os.join_path(tmp, 'bin')
		os.mkdir_all(bin_dir) or { panic(err) }
		wls_log := os.join_path(tmp, 'wlsunset.log')
		wls_bin := os.join_path(bin_dir, 'wlsunset')
		os.write_file(wls_bin, '#!/bin/sh\necho "\$*" >> "${wls_log}"\nexit 0\n') or { panic(err) }
		os.chmod(wls_bin, 0o755) or { panic(err) }
		os.setenv('HORNERO_WLSUNSET_BIN', wls_bin, true)

		// Dry-run proves no execution and no state file written.
		dry := night_mode_run(NightModeCmd{
			verb:       'schedule'
			schedule:   'solar'
			has_coords: true
			lat:        -34.6037
			lon:        -58.3816
			day_temp:   6500
			night_temp: 3500
			dry_run:    true
		})
		assert dry.ok, dry.message
		assert dry.data['scheduleMode'] == 'solar'
		assert !os.is_file(resolve_night_json_state_file())
		assert !os.is_file(wls_log)

		// Real solar apply starts wlsunset -l -L -t -T and writes night_mode.json.
		res := night_mode_run(NightModeCmd{
			verb:       'schedule'
			schedule:   'solar'
			has_coords: true
			lat:        -34.6037
			lon:        -58.3816
			day_temp:   6500
			night_temp: 3500
			yes:        true
		})
		assert res.ok, res.message
		assert res.data['scheduleMode'] == 'solar'
		assert res.data['backend'] == 'wlsunset (solar)'
		assert os.is_file(resolve_night_json_state_file())
		mut wls_args := ''
		for _ in 0 .. 50 {
			wls_args = os.read_file(wls_log) or { '' }
			if wls_args.len > 0 {
				break
			}
			time.sleep(10 * time.millisecond)
		}
		assert wls_args.contains('-l -34.6037 -L -58.3816 -t 3500 -T 6500'), 'got ${wls_args}'

		// Status exposes all Contract 1 string keys.
		st_res := night_mode_run(NightModeCmd{
			verb: 'status'
		})
		assert st_res.ok
		for key in ['active', 'backend', 'temperature', 'targetTemperature', 'dayTemperature',
			'nightTemperature', 'schedule', 'scheduleMode', 'scheduleEnforced', 'hasCoords', 'lat',
			'lon', 'sunrise', 'sunset', 'solarPhase', 'polarState', 'overrideActive', 'overrideMode',
			'overrideUntilMs', 'stateFile'] {
			assert key in st_res.data, 'missing Contract 1 key ${key}'
		}

		// Simulate active override and verify sync --scheduled honors it.
		mut st := read_night_mode_state()
		st.override_mode = 'force_off'
		st.override_until_ms = time.now().unix_milli() + 3_600_000
		write_night_mode_state(st) or { panic(err) }

		sync_skip := night_mode_run(NightModeCmd{
			verb:      'sync'
			scheduled: true
			yes:       true
		})
		assert sync_skip.ok
		assert sync_skip.data['overrideActive'] == 'true'
		assert sync_skip.data['overrideMode'] == 'force_off'

		// override resume --yes clears override and re-evaluates solar schedule.
		resumed := night_mode_run(NightModeCmd{
			verb:            'override'
			override_action: 'resume'
			yes:             true
		})
		assert resumed.ok, resumed.message
		assert resumed.data['overrideActive'] == 'false'
		assert resumed.data['overrideMode'] == 'none'
		assert read_night_mode_state().override_mode == 'none'
	})
}
