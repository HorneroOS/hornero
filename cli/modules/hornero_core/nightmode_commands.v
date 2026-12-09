module hornero_core

import os
import time

// night_mode_run implements the night-mode verbs natively. Mutating
// verbs need --yes; --dry-run previews the backend lines and the state
// write without executing anything.
pub fn night_mode_run(cmd NightModeCmd) CommandResult {
	match cmd.verb {
		'status-icon' {
			active, _ := night_probe_live(cmd.dry_run)
			icon := if active { '󰖔' } else { '󰖙' }
			return ok_result('appearance night-mode status-icon', icon, {
				'active': '${active}'
			})
		}
		'status-text' {
			active, backend := night_probe_live(cmd.dry_run)
			text := if active {
				'Night Mode Active\nBackend: ${backend}\nClick to toggle\n'
			} else {
				'Day Mode\nClick to enable night mode\n'
			}
			return ok_result('appearance night-mode status-text', text, {
				'active': '${active}'
			})
		}
		'backends' {
			available := night_backends_available()
			active, backend := night_probe_live(cmd.dry_run)
			mut msg := 'Available backends: ${available.join(' ')}'
			if active {
				msg += '\nCurrently active: ${backend}'
			}
			return ok_result('appearance night-mode backends', msg, {
				'available': available.join(',')
				'active':    '${active}'
			})
		}
		'status' {
			// An explicit override short-circuits to that backend
			// (opaque passthrough, fails when broken); unset means
			// fully native.
			override := os.getenv('HORNERO_NIGHT_MODE_BIN')
			if override.len > 0 && !cmd.dry_run {
				rep := strict_exec(override, ['status'], false)
				if rep.ok {
					return ok_result('appearance night-mode status', rep.output, {
						'command_line': rep.command_line
					})
				}
				return fail_result('appearance night-mode status', 'backend failed (exit ${rep.exit_code}):\n${rep.output}')
			}
			active, backend := night_probe_live(cmd.dry_run)
			st := read_night_mode_state()
			now := time.now()
			ov_active, ov_mode, ov_until := night_effective_override(st, now.unix_milli())
			mut sunrise_str := ''
			mut sunset_str := ''
			mut solar_phase := 'none'
			mut polar_state := 'none'
			mut target_temp := if active { st.night_temp } else { st.day_temp }
			mut sched_str := ''
			if st.schedule_mode == 'solar' && st.has_coords {
				win := night_solar_window_for(now, st.lat, st.lon)
				polar_state = win.polar_state
				t_temp, s_phase := night_solar_target_temp(now.hour * 60 + now.minute, win,
					st.day_temp, st.night_temp)
				target_temp = t_temp
				solar_phase = s_phase
				if win.polar_state == 'normal' {
					sunrise_str = night_format_hhmm(win.sunrise_min)
					sunset_str = night_format_hhmm(win.sunset_min)
					sched_str = '${sunset_str}-${sunrise_str}'
				}
			} else if st.schedule_mode == 'fixed' {
				sched_str = '${st.fixed_from}-${st.fixed_to}'
				on_m, ok_on := night_parse_hhmm(st.fixed_from)
				off_m, ok_off := night_parse_hhmm(st.fixed_to)
				if ok_on && ok_off {
					in_win := night_schedule_active_at(on_m, off_m, now.hour * 60 + now.minute)
					target_temp = if in_win { st.night_temp } else { st.day_temp }
				}
			}
			enforced := if st.schedule_mode != 'manual' && !cmd.dry_run {
				night_schedule_timers_active()
			} else {
				false
			}
			state := if cmd.dry_run { '(preview)' } else { read_night_state_file() }
			mut msg := if active {
				'Night mode is ACTIVE (backend: ${backend})'
			} else {
				'Night mode is INACTIVE (day mode)'
			}
			if !cmd.dry_run {
				msg += '\nState file: ${if state.len > 0 { state } else { 'not found' }}'
			}
			return ok_result('appearance night-mode status', msg, {
				'active':            '${active}'
				'backend':           backend
				'temperature':       '${st.night_temp}'
				'targetTemperature': '${target_temp}'
				'dayTemperature':    '${st.day_temp}'
				'nightTemperature':  '${st.night_temp}'
				'schedule':          sched_str
				'scheduleMode':      st.schedule_mode
				'scheduleEnforced':  '${enforced}'
				'hasCoords':         '${st.has_coords}'
				'lat':               if st.has_coords { '${st.lat:.4f}' } else { '' }
				'lon':               if st.has_coords { '${st.lon:.4f}' } else { '' }
				'sunrise':           sunrise_str
				'sunset':            sunset_str
				'solarPhase':        solar_phase
				'polarState':        polar_state
				'overrideActive':    '${ov_active}'
				'overrideMode':      ov_mode
				'overrideUntilMs':   '${ov_until}'
				'stateFile':         resolve_night_json_state_file()
			})
		}
		'toggle', 'auto', 'on', 'enable', 'off', 'disable', 'set', 'schedule', 'override', 'sync' {}
		else {
			return fail_result('appearance night-mode', 'unknown action: ${cmd.verb}.\nRun: horneroctl appearance night-mode --help')
		}
	}
	if cmd.verb == 'schedule' && cmd.schedule in ['', 'status'] {
		st := read_night_mode_state()
		if st.schedule_mode == 'manual' {
			return ok_result('appearance night-mode schedule', 'No night light schedule is set.', {
				'schedule':         ''
				'scheduleMode':     'manual'
				'scheduleEnforced': 'false'
			})
		}
		enforced := night_schedule_timers_active()
		if st.schedule_mode == 'solar' {
			now := time.now()
			win := if st.has_coords {
				night_solar_window_for(now, st.lat, st.lon)
			} else {
				SolarWindow{
					sunrise_min: -1
					sunset_min:  -1
					polar_state: 'none'
				}
			}
			sunrise_str := if win.polar_state == 'normal' {
				night_format_hhmm(win.sunrise_min)
			} else {
				''
			}
			sunset_str := if win.polar_state == 'normal' {
				night_format_hhmm(win.sunset_min)
			} else {
				''
			}
			sched := if sunrise_str.len > 0 && sunset_str.len > 0 {
				'${sunset_str}-${sunrise_str}'
			} else {
				''
			}
			return ok_result('appearance night-mode schedule', 'Solar schedule active (${st.lat:.4f}, ${st.lon:.4f}; sunrise ${sunrise_str}, sunset ${sunset_str}; enforced by user timers: ${enforced}).', {
				'schedule':         sched
				'scheduleMode':     'solar'
				'scheduleEnforced': '${enforced}'
				'hasCoords':        '${st.has_coords}'
				'sunrise':          sunrise_str
				'sunset':           sunset_str
				'polarState':       win.polar_state
			})
		}
		return ok_result('appearance night-mode schedule', 'Schedule: night light on at ${st.fixed_from}, off at ${st.fixed_to} (enforced by user timers: ${enforced}).', {
			'schedule':         '${st.fixed_from}-${st.fixed_to}'
			'scheduleMode':     'fixed'
			'scheduleEnforced': '${enforced}'
		})
	}
	if cmd.verb == 'override' && cmd.override_action in ['', 'status'] {
		st := read_night_mode_state()
		ov_active, ov_mode, ov_until := night_effective_override(st, time.now().unix_milli())
		msg := if ov_active {
			'Manual override active (${ov_mode}) until ${ov_until}.'
		} else {
			'No manual night-light override active.'
		}
		return ok_result('appearance night-mode override', msg, {
			'overrideActive':  '${ov_active}'
			'overrideMode':    ov_mode
			'overrideUntilMs': '${ov_until}'
		})
	}
	if !cmd.yes && !cmd.dry_run {
		return fail_result('appearance night-mode ${cmd.verb}', 'refusing to change night mode without --yes (preview with --dry-run).\nExample: horneroctl appearance night-mode ${cmd.verb} --dry-run')
	}
	if cmd.verb == 'schedule' {
		return night_schedule_run(cmd)
	}
	if cmd.verb == 'override' {
		return night_override_run(cmd)
	}
	if cmd.verb == 'sync' {
		return night_sync_run(cmd)
	}
	mut st := read_night_mode_state()
	now := time.now()
	now_ms := now.unix_milli()
	active, _ := night_probe_live(cmd.dry_run)
	mut lines := []string{}
	if cmd.verb == 'set' {
		if cmd.temperature <= 0 && cmd.day_temp <= 0 && cmd.night_temp <= 0 {
			return fail_result('appearance night-mode set', 'set needs a temperature.\nExample: horneroctl appearance night-mode set --temperature 3500 --yes')
		}
		new_night := if cmd.night_temp > 0 {
			night_clamp_temperature(cmd.night_temp)
		} else if cmd.temperature > 0 {
			night_clamp_temperature(cmd.temperature)
		} else {
			st.night_temp
		}
		new_day := if cmd.day_temp > 0 {
			night_clamp_temperature(cmd.day_temp)
		} else {
			st.day_temp
		}
		if (cmd.day_temp > 0 || cmd.night_temp > 0 || st.schedule_mode == 'solar')
			&& new_night >= new_day {
			return fail_result('appearance night-mode set', 'night temperature (${new_night}K) must be lower than day temperature (${new_day}K).')
		}
		if cmd.dry_run {
			return ok_result('appearance night-mode set', 'would store night=${new_night}K day=${new_day}K${if active {
				' and reapply now'
			} else {
				' for the next enable'
			}}', {
				'temperature':      '${new_night}'
				'nightTemperature': '${new_night}'
				'dayTemperature':   '${new_day}'
				'dry_run':          'true'
			})
		}
		st.night_temp = new_night
		st.day_temp = new_day
		write_night_mode_state(st) or {
			return fail_result('appearance night-mode set', 'cannot persist temperature: ${err.msg()}')
		}
		ov_active, _, _ := night_effective_override(st, now_ms)
		if st.schedule_mode == 'solar' && st.has_coords && !ov_active {
			ok_solar, backend_s, target_t, _ := night_apply_solar_now(st, now, false, mut lines)
			if ok_solar {
				return ok_result('appearance night-mode set', 'Temperatures set (day=${new_day}K, night=${new_night}K); solar daemon updated (${backend_s}).', {
					'temperature':       '${new_night}'
					'nightTemperature':  '${new_night}'
					'dayTemperature':    '${new_day}'
					'targetTemperature': '${target_t}'
					'backend':           backend_s
				})
			}
		}
		if active {
			return night_enable_native_with_state(cmd.dry_run, mut lines, new_night, mut st)
		}
		return ok_result('appearance night-mode set', 'Temperature set to ${new_night}K; it applies on the next enable.', {
			'temperature':      '${new_night}'
			'nightTemperature': '${new_night}'
			'dayTemperature':   '${new_day}'
			'active':           'false'
		})
	}

	if cmd.scheduled {
		ov_active, ov_mode, ov_until := night_effective_override(st, now_ms)
		if ov_active {
			return ok_result('appearance night-mode ${cmd.verb}', 'Manual override (${ov_mode}) active until ${ov_until}; skipping scheduled ${cmd.verb}.', {
				'active':          '${active}'
				'overrideActive':  'true'
				'overrideMode':    ov_mode
				'overrideUntilMs': '${ov_until}'
			})
		}
		st.override_mode = 'none'
		st.override_until_ms = 0
	}

	want_on := if cmd.verb in ['on', 'enable'] {
		true
	} else if cmd.verb in ['off', 'disable'] {
		false
	} else {
		!active
	}

	if !cmd.scheduled {
		if st.schedule_mode in ['fixed', 'solar'] {
			nat_active, _, _, _ := night_natural_active_now(st, now)
			if want_on != nat_active {
				st.override_mode = if want_on { 'force_on' } else { 'force_off' }
				st.override_until_ms = night_next_boundary_ms(now, st)
			} else {
				st.override_mode = 'none'
				st.override_until_ms = 0
			}
		} else {
			st.override_mode = 'none'
			st.override_until_ms = 0
		}
	}

	if want_on {
		temp := if cmd.temperature > 0 {
			night_clamp_temperature(cmd.temperature)
		} else {
			st.night_temp
		}
		if active && !cmd.dry_run && cmd.temperature <= 0 {
			st.active = true
			write_night_mode_state(st) or {}
			return ok_result('appearance night-mode on', 'Night mode is already active.', {
				'active':          'true'
				'temperature':     '${temp}'
				'overrideMode':    st.override_mode
				'overrideUntilMs': '${st.override_until_ms}'
			})
		}
		return night_enable_native_with_state(cmd.dry_run, mut lines, temp, mut st)
	}

	if !active && !cmd.dry_run {
		st.active = false
		write_night_mode_state(st) or {}
		return ok_result('appearance night-mode off', 'Night mode is already inactive.', {
			'active':          'false'
			'overrideMode':    st.override_mode
			'overrideUntilMs': '${st.override_until_ms}'
		})
	}
	return night_disable_native_with_state(cmd.dry_run, mut lines, mut st)
}

fn night_override_run(cmd NightModeCmd) CommandResult {
	if cmd.override_action != 'resume' {
		return fail_result('appearance night-mode override', 'unknown override action: ${cmd.override_action}.\nExample: horneroctl appearance night-mode override resume --yes')
	}
	mut st := read_night_mode_state()
	if cmd.dry_run {
		return ok_result('appearance night-mode override', 'would clear override (${st.override_mode}) and re-apply ${st.schedule_mode} schedule now.', {
			'dry_run':      'true'
			'scheduleMode': st.schedule_mode
		})
	}
	st.override_mode = 'none'
	st.override_until_ms = 0
	write_night_mode_state(st) or {
		return fail_result('appearance night-mode override', 'cannot persist override clear: ${err.msg()}')
	}
	return night_apply_schedule_evaluation(mut st, time.now(), 'appearance night-mode override')
}

fn night_sync_run(cmd NightModeCmd) CommandResult {
	mut st := read_night_mode_state()
	now := time.now()
	now_ms := now.unix_milli()
	ov_active, ov_mode, ov_until := night_effective_override(st, now_ms)
	if cmd.dry_run {
		if cmd.scheduled && ov_active {
			return ok_result('appearance night-mode sync', 'would skip scheduled sync while override (${ov_mode}) is active until ${ov_until}.', {
				'dry_run':         'true'
				'overrideActive':  'true'
				'overrideMode':    ov_mode
				'overrideUntilMs': '${ov_until}'
			})
		}
		return ok_result('appearance night-mode sync', 'would evaluate ${st.schedule_mode} schedule and sync night light.', {
			'dry_run':      'true'
			'scheduleMode': st.schedule_mode
		})
	}
	if cmd.scheduled && ov_active {
		active, _ := night_probe_live(false)
		return ok_result('appearance night-mode sync', 'Manual override (${ov_mode}) active until ${ov_until}; skipping scheduled sync.', {
			'active':          '${active}'
			'overrideActive':  'true'
			'overrideMode':    ov_mode
			'overrideUntilMs': '${ov_until}'
		})
	}
	st.override_mode = 'none'
	st.override_until_ms = 0
	write_night_mode_state(st) or {
		return fail_result('appearance night-mode sync', 'cannot update state: ${err.msg()}')
	}
	return night_apply_schedule_evaluation(mut st, now, 'appearance night-mode sync')
}

fn night_apply_schedule_evaluation(mut st NightModeState, now time.Time, cmd_name string) CommandResult {
	mut lines := []string{}
	if st.schedule_mode == 'solar' && st.has_coords {
		ok_s, backend_s, target_t, phase := night_apply_solar_now(st, now, false, mut lines)
		warm := night_solar_phase_is_warm(phase)
		st.active = warm
		write_night_mode_state(st) or {
			return fail_result(cmd_name, 'cannot persist solar sync state: ${err.msg()}')
		}
		return CommandResult{
			command: cmd_name
			ok:      ok_s || night_backends_available().len == 0
			message: 'Solar schedule synced (${phase}, ${target_t}K, backend: ${backend_s}).'
			data:    {
				'active':            '${warm}'
				'backend':           backend_s
				'targetTemperature': '${target_t}'
				'solarPhase':        phase
				'scheduleMode':      'solar'
				'overrideActive':    'false'
				'overrideMode':      'none'
				'overrideUntilMs':   '0'
			}
		}
	}
	if st.schedule_mode == 'fixed' {
		on_m, ok_on := night_parse_hhmm(st.fixed_from)
		off_m, ok_off := night_parse_hhmm(st.fixed_to)
		if !ok_on || !ok_off {
			return fail_result(cmd_name, 'stored fixed schedule is invalid.')
		}
		in_win := night_schedule_active_at(on_m, off_m, now.hour * 60 + now.minute)
		if in_win {
			return night_enable_native_with_state(false, mut lines, st.night_temp, mut st)
		}
		return night_disable_native_with_state(false, mut lines, mut st)
	}
	return ok_result(cmd_name, 'Manual mode active; no schedule to apply.', {
		'scheduleMode':   'manual'
		'overrideActive': 'false'
		'overrideMode':   'none'
	})
}

// night_schedule_run implements schedule set/solar/clear.
fn night_schedule_run(cmd NightModeCmd) CommandResult {
	if cmd.schedule == 'clear' {
		if cmd.dry_run {
			return ok_result('appearance night-mode schedule', 'would disable the hornero-nightlight timers, remove their units, and delete the stored schedule. Current on/off state is left as-is.', {
				'dry_run': 'true'
			})
		}
		night_remove_all_timers(false)
		clear_night_schedule()
		mut st := read_night_mode_state()
		st.schedule_mode = 'manual'
		st.override_mode = 'none'
		st.override_until_ms = 0
		write_night_mode_state(st) or {
			return fail_result('appearance night-mode schedule', 'cannot persist cleared schedule: ${err.msg()}')
		}
		return ok_result('appearance night-mode schedule', 'Schedule cleared; timers disabled and units removed. Current night light state is unchanged.', {
			'schedule':     ''
			'scheduleMode': 'manual'
		})
	}
	if cmd.schedule == 'solar' {
		mut st := read_night_mode_state()
		lat := if cmd.has_coords { cmd.lat } else { st.lat }
		lon := if cmd.has_coords { cmd.lon } else { st.lon }
		has_coords := cmd.has_coords || st.has_coords
		if !has_coords {
			return fail_result('appearance night-mode schedule', 'solar schedule requires --lat and --lon (zero network/IP lookup).\nExample: horneroctl appearance night-mode schedule solar --lat -34.6037 --lon -58.3816 --yes')
		}
		day_temp := if cmd.day_temp > 0 {
			night_clamp_temperature(cmd.day_temp)
		} else {
			st.day_temp
		}
		night_temp := if cmd.night_temp > 0 {
			night_clamp_temperature(cmd.night_temp)
		} else {
			st.night_temp
		}
		if night_temp >= day_temp {
			return fail_result('appearance night-mode schedule', 'night temperature (${night_temp}K) must be lower than day temperature (${day_temp}K).')
		}
		now := time.now()
		win := night_solar_window_for(now, lat, lon)
		target_t, phase := night_solar_target_temp(now.hour * 60 + now.minute, win, day_temp,
			night_temp)
		sunrise_str := if win.polar_state == 'normal' {
			night_format_hhmm(win.sunrise_min)
		} else {
			''
		}
		sunset_str := if win.polar_state == 'normal' {
			night_format_hhmm(win.sunset_min)
		} else {
			''
		}
		sched_str := if sunrise_str.len > 0 && sunset_str.len > 0 {
			'${sunset_str}-${sunrise_str}'
		} else {
			''
		}
		if cmd.dry_run {
			mut preview_lines := []string{}
			preview_st := NightModeState{
				schedule_mode: 'solar'
				has_coords:    true
				lat:           lat
				lon:           lon
				day_temp:      day_temp
				night_temp:    night_temp
			}
			_, backend_p, _, _ := night_apply_solar_now(preview_st, now, true, mut preview_lines)
			return ok_result('appearance night-mode schedule', 'would enable solar schedule (${lat:.4f}, ${lon:.4f}; sunrise=${sunrise_str}, sunset=${sunset_str}, phase=${phase}, target=${target_t}K) via ${backend_p}:\n' +
				preview_lines.join('\n'), {
				'schedule':          sched_str
				'scheduleMode':      'solar'
				'hasCoords':         'true'
				'lat':               '${lat:.4f}'
				'lon':               '${lon:.4f}'
				'sunrise':           sunrise_str
				'sunset':            sunset_str
				'solarPhase':        phase
				'polarState':        win.polar_state
				'dayTemperature':    '${day_temp}'
				'nightTemperature':  '${night_temp}'
				'targetTemperature': '${target_t}'
				'dry_run':           'true'
			})
		}
		st.schedule_mode = 'solar'
		st.has_coords = true
		st.lat = lat
		st.lon = lon
		st.day_temp = day_temp
		st.night_temp = night_temp
		st.override_mode = 'none'
		st.override_until_ms = 0
		st.active = night_solar_phase_is_warm(phase)
		night_remove_all_timers(false)
		clear_night_schedule()
		mut enforced := false
		if find_on_path('systemctl').len > 0 {
			self := os.executable()
			mut write_err := ''
			os.mkdir_all(os.dir(night_schedule_unit_file('solar', true))) or {
				write_err = err.msg()
			}
			os.write_file(night_schedule_unit_file('solar', false), night_schedule_service_content(self,
				'solar')) or { write_err = err.msg() }
			os.write_file(night_schedule_unit_file('solar', true), night_schedule_timer_content('',
				'solar')) or { write_err = err.msg() }
			if write_err.len == 0 {
				run_exec(ExecSpec{
					prog:        'systemctl'
					args:        ['--user', 'daemon-reload']
					timeout_sec: 30
				})
				en := run_exec(ExecSpec{
					prog:        'systemctl'
					args:        ['--user', 'enable', '--now', night_schedule_unit_name('solar',
						true)]
					timeout_sec: 30
				})
				enforced = en.ok
			}
		}
		write_night_mode_state(st) or {
			return fail_result('appearance night-mode schedule', 'cannot persist solar schedule: ${err.msg()}')
		}
		mut lines := []string{}
		daemon_ok, backend_s, _, _ := night_apply_solar_now(st, now, false, mut lines)
		ok_final := enforced || daemon_ok
		msg := if enforced {
			'Solar schedule set (${lat:.4f}, ${lon:.4f}; sunrise ${sunrise_str}, sunset ${sunset_str}, phase ${phase}, ${target_t}K), enforced by user timer.'
		} else if daemon_ok {
			'Solar schedule set (${lat:.4f}, ${lon:.4f}) and ${backend_s} started (systemd user timer unavailable).'
		} else {
			'Solar schedule stored (${lat:.4f}, ${lon:.4f}) but NOT enforced: systemd user timers and solar daemons unavailable here.'
		}
		return CommandResult{
			command: 'appearance night-mode schedule'
			ok:      ok_final
			message: msg
			data:    {
				'schedule':          sched_str
				'scheduleMode':      'solar'
				'scheduleEnforced':  '${enforced}'
				'hasCoords':         'true'
				'lat':               '${lat:.4f}'
				'lon':               '${lon:.4f}'
				'sunrise':           sunrise_str
				'sunset':            sunset_str
				'solarPhase':        phase
				'polarState':        win.polar_state
				'dayTemperature':    '${day_temp}'
				'nightTemperature':  '${night_temp}'
				'targetTemperature': '${target_t}'
				'backend':           backend_s
			}
		}
	}
	if cmd.schedule != 'set' {
		return fail_result('appearance night-mode schedule', 'unknown schedule action: ${cmd.schedule}.\nExample: horneroctl appearance night-mode schedule set --from 22:00 --to 07:00 --yes')
	}
	if cmd.from_min < 0 || cmd.to_min < 0 {
		return fail_result('appearance night-mode schedule', 'schedule set needs --from and --to.\nExample: horneroctl appearance night-mode schedule set --from 22:00 --to 07:00 --yes')
	}
	if cmd.from_min == cmd.to_min {
		return fail_result('appearance night-mode schedule', 'schedule window is empty (--from equals --to). Pick two different times.')
	}
	from := night_format_hhmm(cmd.from_min)
	to := night_format_hhmm(cmd.to_min)
	if cmd.dry_run {
		return ok_result('appearance night-mode schedule', 'would store ${from}-${to}, write the hornero-nightlight user timers, and apply the current window now.', {
			'schedule':     '${from}-${to}'
			'scheduleMode': 'fixed'
			'dry_run':      'true'
		})
	}
	mut st := read_night_mode_state()
	st.schedule_mode = 'fixed'
	st.fixed_from = from
	st.fixed_to = to
	st.override_mode = 'none'
	st.override_until_ms = 0
	write_night_mode_state(st) or {
		return fail_result('appearance night-mode schedule', 'cannot persist schedule: ${err.msg()}')
	}
	night_remove_all_timers(false)
	mut enforced := false
	if find_on_path('systemctl').len > 0 {
		self := os.executable()
		mut write_err := ''
		for verb, hhmm in {
			'on':  from
			'off': to
		} {
			os.mkdir_all(os.dir(night_schedule_unit_file(verb, true))) or {
				write_err = err.msg()
			}
			os.write_file(night_schedule_unit_file(verb, false), night_schedule_service_content(self,
				verb)) or { write_err = err.msg() }
			os.write_file(night_schedule_unit_file(verb, true), night_schedule_timer_content(hhmm,
				verb)) or { write_err = err.msg() }
		}
		if write_err.len == 0 {
			run_exec(ExecSpec{
				prog:        'systemctl'
				args:        ['--user', 'daemon-reload']
				timeout_sec: 30
			})
			en := run_exec(ExecSpec{
				prog:        'systemctl'
				args:        ['--user', 'enable', '--now', night_schedule_unit_name('on', true),
					night_schedule_unit_name('off', true)]
				timeout_sec: 30
			})
			enforced = en.ok
		}
	}
	now := time.now()
	in_window := night_schedule_active_at(cmd.from_min, cmd.to_min, now.hour * 60 + now.minute)
	active, _ := night_probe_live(false)
	mut applied := 'already matches the window'
	if in_window && !active {
		mut lines := []string{}
		rep := night_enable_native_with_state(false, mut lines, st.night_temp, mut st)
		applied = if rep.ok {
			'turned on now (inside the window)'
		} else {
			'wanted on now but: ${rep.message}'
		}
	} else if !in_window && active {
		mut lines := []string{}
		rep := night_disable_native_with_state(false, mut lines, mut st)
		applied = if rep.ok {
			'turned off now (outside the window)'
		} else {
			'wanted off now but: ${rep.message}'
		}
	}
	msg := if enforced {
		'Schedule set: on at ${from}, off at ${to}, enforced by user timers; ${applied}.'
	} else {
		'Schedule stored (${from}-${to}) but NOT enforced: systemd user timers unavailable here, so nothing will fire at the boundaries. ${applied}.'
	}
	return CommandResult{
		command: 'appearance night-mode schedule'
		ok:      enforced
		message: msg
		data:    {
			'schedule':         '${from}-${to}'
			'scheduleMode':     'fixed'
			'scheduleEnforced': '${enforced}'
		}
	}
}

fn night_enable_backend_only(dry_run bool, mut lines []string, temp int) CommandResult {
	available := night_backends_available()
	if available.len == 0 && !dry_run {
		return fail_result('appearance night-mode on', 'No supported night mode backends found (want redshift, gammastep, wlsunset, or xrandr).')
	}
	backend := if available.len > 0 { available[0] } else { 'redshift' }
	night_pkill_best_effort('redshift', false, dry_run, mut lines)
	night_pkill_best_effort('gammastep', false, dry_run, mut lines)
	night_pkill_best_effort('wlsunset', false, dry_run, mut lines)
	kelvin := night_clamp_temperature(temp)
	if backend == 'xrandr' {
		xr := backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr')
		gamma := night_xrandr_gamma(kelvin)
		brightness := if kelvin >= night_max_temperature { '1.0' } else { '0.9' }
		if dry_run {
			lines << strict_command_line(if xr.len > 0 { xr } else { 'xrandr' }, [
				'--output',
				'<display>',
				'--gamma',
				gamma,
				'--brightness',
				brightness,
			])
		} else if xr.len > 0 {
			list := strict_exec(xr, [], false).output
			for display in parse_xrandr_displays(list) {
				strict_exec(xr, ['--output', display, '--gamma', gamma, '--brightness', brightness], false)
				lines << 'xrandr ${display} gamma ${gamma} brightness ${brightness}'
			}
		}
	} else {
		bin_name := if backend == 'wlsunset' {
			'wlsunset'
		} else if backend == 'gammastep' {
			'gammastep'
		} else {
			'redshift'
		}
		bin_env := if backend == 'wlsunset' {
			'HORNERO_WLSUNSET_BIN'
		} else if backend == 'gammastep' {
			'HORNERO_GAMMASSTEP_BIN'
		} else {
			'HORNERO_REDSHIFT_BIN'
		}
		bin := backend_or_empty(bin_env, bin_name)
		rep := spawn_detached(if bin.len > 0 { bin } else { bin_name }, night_backend_temp_args(backend,
			kelvin), dry_run)
		lines << rep.command_line
	}
	return ok_result('appearance night-mode on', '${backend} enabled at ${kelvin}K', {
		'backend':     backend
		'temperature': '${kelvin}'
	})
}

fn night_disable_backend_only(dry_run bool, mut lines []string) CommandResult {
	night_pkill_best_effort('redshift', false, dry_run, mut lines)
	rs := backend_or_empty('HORNERO_REDSHIFT_BIN', 'redshift')
	if rs.len > 0 || dry_run {
		rep := strict_exec(if rs.len > 0 { rs } else { 'redshift' }, ['-x'], dry_run)
		lines << rep.command_line
	}
	night_pkill_best_effort('gammastep', false, dry_run, mut lines)
	gs := backend_or_empty('HORNERO_GAMMASSTEP_BIN', 'gammastep')
	if gs.len > 0 || dry_run {
		rep := strict_exec(if gs.len > 0 { gs } else { 'gammastep' }, ['-x'], dry_run)
		lines << rep.command_line
	}
	night_pkill_best_effort('wlsunset', false, dry_run, mut lines)
	xr := backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr')
	if xr.len > 0 || dry_run {
		if dry_run {
			lines << strict_command_line(if xr.len > 0 { xr } else { 'xrandr' }, [
				'--output',
				'<display>',
				'--gamma',
				'1:1:1',
				'--brightness',
				'1.0',
			])
		} else {
			list := strict_exec(xr, [], false).output
			for display in parse_xrandr_displays(list) {
				strict_exec(xr, ['--output', display, '--gamma', '1:1:1', '--brightness', '1.0'],
					false)
				lines << 'xrandr ${display} gamma reset'
			}
		}
	}
	return ok_result('appearance night-mode off', 'Night mode disabled on all backends', {})
}

// night_enable_native force-enables via the first available backend
// at the given Kelvin temperature.
fn night_enable_native(dry_run bool, mut lines []string, temp int) CommandResult {
	mut st := read_night_mode_state()
	return night_enable_native_with_state(dry_run, mut lines, temp, mut st)
}

fn night_enable_native_with_state(dry_run bool, mut lines []string, temp int, mut st NightModeState) CommandResult {
	kelvin := night_clamp_temperature(temp)
	res := night_enable_backend_only(dry_run, mut lines, kelvin)
	if !res.ok {
		return res
	}
	backend := res.data['backend']
	night_notify_best_effort('Night Mode', '${backend} enabled at ${kelvin}K', 'weather-clear-night-symbolic',
		dry_run, mut lines)
	lines << 'write enabled to ${resolve_night_state_file()}'
	if dry_run {
		return ok_result('appearance night-mode on', 'would run:\n' + lines.join('\n'), {
			'command_line':    lines.join('\n')
			'dry_run':         'true'
			'backend':         backend
			'temperature':     '${kelvin}'
			'overrideMode':    st.override_mode
			'overrideUntilMs': '${st.override_until_ms}'
		})
	}
	st.active = true
	st.night_temp = kelvin
	write_night_mode_state(st) or {
		return fail_result('appearance night-mode on', 'backend started but state persist failed: ${err.msg()}')
	}
	return ok_result('appearance night-mode on', '${backend} enabled (night mode - ${kelvin}K)', {
		'active':          'true'
		'backend':         backend
		'temperature':     '${kelvin}'
		'overrideMode':    st.override_mode
		'overrideUntilMs': '${st.override_until_ms}'
	})
}

// night_disable_native force-disables every backend.
fn night_disable_native(dry_run bool, mut lines []string) CommandResult {
	mut st := read_night_mode_state()
	return night_disable_native_with_state(dry_run, mut lines, mut st)
}

fn night_disable_native_with_state(dry_run bool, mut lines []string, mut st NightModeState) CommandResult {
	_ = night_disable_backend_only(dry_run, mut lines)
	night_notify_best_effort('Day Mode', 'Night mode force disabled', 'weather-clear-symbolic',
		dry_run, mut lines)
	lines << 'write disabled to ${resolve_night_state_file()}'
	if dry_run {
		return ok_result('appearance night-mode off', 'would run:\n' + lines.join('\n'), {
			'command_line':    lines.join('\n')
			'dry_run':         'true'
			'overrideMode':    st.override_mode
			'overrideUntilMs': '${st.override_until_ms}'
		})
	}
	st.active = false
	write_night_mode_state(st) or {
		return fail_result('appearance night-mode off', 'backends reset but state persist failed: ${err.msg()}')
	}
	return ok_result('appearance night-mode off', 'Night mode disabled on all backends', {
		'active':          'false'
		'overrideMode':    st.override_mode
		'overrideUntilMs': '${st.override_until_ms}'
	})
}
