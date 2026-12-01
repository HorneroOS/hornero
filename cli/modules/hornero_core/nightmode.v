module hornero_core

import math
import os
import time
import x.json2

// Native night-mode control. Ports horneroctl appearance night-mode: backend detection
// (redshift/gammastep/wlsunset/xrandr stay external tools with
// HORNERO_*_BIN overrides), hybrid state detection (process table plus
// a state file for daemon ambiguity), manual/fixed/solar scheduling with
// pure-V NOAA solar ephemeris math, overrideUntilMs semantics, and
// toggle/enable/disable/set/schedule/override/sync/status/backends verbs.

pub const night_default_temperature = 4000
pub const night_default_day_temperature = 6500
pub const night_min_temperature = 1000
pub const night_max_temperature = 6500

// night_clamp_temperature resolves an unset (0) or out-of-range
// request into the supported Kelvin window.
pub fn night_clamp_temperature(k int) int {
	if k <= 0 {
		return night_default_temperature
	}
	if k < night_min_temperature {
		return night_min_temperature
	}
	if k > night_max_temperature {
		return night_max_temperature
	}
	return k
}

// night_backend_temp_args is the per-backend one-shot temperature
// argument. xrandr takes none here; it uses night_xrandr_gamma.
pub fn night_backend_temp_args(backend string, temp int) []string {
	return match backend {
		'redshift', 'gammastep' { ['-O', '${temp}K'] }
		'wlsunset' { ['-T', '${temp}'] }
		else { []string{} }
	}
}

fn night_gamma_component(v f64) string {
	if v >= 0.995 {
		return '1'
	}
	return '${v:.2f}'.trim_right('0').trim_right('.')
}

// night_xrandr_gamma maps Kelvin to an xrandr gamma triple by
// piecewise-linear interpolation between the 6500K neutral point,
// the long-standing 4000K Hornero setting, and a deep-warm 1000K.
pub fn night_xrandr_gamma(temp int) string {
	k := night_clamp_temperature(temp)
	anchors := [[6500.0, 1.0, 1.0], [4000.0, 0.85, 0.6], [1000.0, 0.65, 0.35]]
	mut g := 1.0
	mut b := 1.0
	for i in 0 .. anchors.len - 1 {
		hi := anchors[i]
		lo := anchors[i + 1]
		if k <= hi[0] && k >= lo[0] {
			frac := (f64(k) - lo[0]) / (hi[0] - lo[0])
			g = lo[1] + frac * (hi[1] - lo[1])
			b = lo[2] + frac * (hi[2] - lo[2])
			break
		}
	}
	return '1:${night_gamma_component(g)}:${night_gamma_component(b)}'
}

// resolve_night_temperature_file sits next to the state file and
// stores the chosen Kelvin temperature (plain integer).
pub fn resolve_night_temperature_file() string {
	state := resolve_night_state_file()
	return os.join_path(os.dir(state), 'night_mode_temperature')
}

pub fn read_night_temperature() int {
	raw := (os.read_file(resolve_night_temperature_file()) or { '' }).trim_space()
	if raw.len == 0 {
		return night_default_temperature
	}
	return night_clamp_temperature(raw.int())
}

pub fn write_night_temperature(temp int) ! {
	path := resolve_night_temperature_file()
	os.mkdir_all(os.dir(path)) or {
		return error('cannot create ${os.dir(path)}: ${err.msg()}')
	}
	os.write_file(path, '${night_clamp_temperature(temp)}\n') or {
		return error('cannot write ${path}: ${err.msg()}')
	}
}

// -- Schedule (shell#225 remainder) -----------------------------------------
// The schedule is enforced by two systemd user timers horneroctl
// writes (on at --from, off at --to, Persistent=true so a boundary
// missed while logged out is caught up). No daemon, no root; where
// systemd user sessions are unavailable the schedule is stored and
// reported as not enforced instead of pretending otherwise.

pub fn night_parse_hhmm(s string) (int, bool) {
	parts := s.split(':')
	if parts.len != 2 {
		return -1, false
	}
	h := parts[0]
	m := parts[1]
	if h.len == 0 || h.len > 2 || m.len != 2 {
		return -1, false
	}
	for c in h + m {
		if c < `0` || c > `9` {
			return -1, false
		}
	}
	hours := h.int()
	mins := m.int()
	if hours > 23 || mins > 59 {
		return -1, false
	}
	return hours * 60 + mins, true
}

pub fn night_format_hhmm(minutes int) string {
	h := (minutes / 60) % 24
	m := minutes % 60
	return '${h:02d}:${m:02d}'
}

// night_schedule_active_at reports whether now falls in the
// [on, off) window; off <= on wraps past midnight, on == off is an
// empty (never active) window.
pub fn night_schedule_active_at(on_min int, off_min int, now_min int) bool {
	if on_min == off_min {
		return false
	}
	if on_min < off_min {
		return now_min >= on_min && now_min < off_min
	}
	return now_min >= on_min || now_min < off_min
}

pub fn resolve_night_schedule_file() string {
	return os.join_path(os.dir(resolve_night_state_file()), 'night_mode_schedule')
}

// read_night_schedule returns (on, off, present) in minutes.
pub fn read_night_schedule() (int, int, bool) {
	raw := (os.read_file(resolve_night_schedule_file()) or { '' }).trim_space()
	if raw.len == 0 {
		return -1, -1, false
	}
	parts := raw.split(' ')
	if parts.len != 2 {
		return -1, -1, false
	}
	on, ok_on := night_parse_hhmm(parts[0])
	off, ok_off := night_parse_hhmm(parts[1])
	if !ok_on || !ok_off {
		return -1, -1, false
	}
	return on, off, true
}

pub fn write_night_schedule(on_min int, off_min int) ! {
	path := resolve_night_schedule_file()
	os.mkdir_all(os.dir(path)) or {
		return error('cannot create ${os.dir(path)}: ${err.msg()}')
	}
	os.write_file(path, '${night_format_hhmm(on_min)} ${night_format_hhmm(off_min)}\n') or {
		return error('cannot write ${path}: ${err.msg()}')
	}
}

pub fn clear_night_schedule() {
	os.rm(resolve_night_schedule_file()) or {}
}

pub fn night_schedule_unit_name(verb string, timer bool) string {
	return 'hornero-nightlight-${verb}.${if timer { 'timer' } else { 'service' }}'
}

fn night_schedule_unit_file(verb string, timer bool) string {
	paths := resolve_paths()
	return os.join_path(paths.config_dir, 'systemd', 'user', night_schedule_unit_name(verb,
		timer))
}

pub fn night_schedule_service_content(self_path string, verb string) string {
	if verb == 'solar' {
		return '[Unit]\nDescription=Hornero Night Light solar circadian sync\n\n[Service]\nType=oneshot\nExecStart=${self_path} appearance night-mode sync --yes --scheduled\n'
	}
	label := if verb == 'on' { 'on' } else { 'off' }
	return '[Unit]\nDescription=Hornero Night Light ${label} (scheduled)\n\n[Service]\nType=oneshot\nExecStart=${self_path} appearance night-mode ${verb} --yes --scheduled\n'
}

pub fn night_schedule_timer_content(hhmm string, verb string) string {
	if verb == 'solar' {
		return '[Unit]\nDescription=Hornero Night Light solar circadian timer\n\n[Timer]\nOnCalendar=*:0/15\nPersistent=true\nUnit=${night_schedule_unit_name(verb, false)}\n\n[Install]\nWantedBy=timers.target\n'
	}
	label := if verb == 'on' { 'on' } else { 'off' }
	return '[Unit]\nDescription=Hornero Night Light ${label} timer\n\n[Timer]\nOnCalendar=*-*-* ${hhmm}:00\nPersistent=true\nUnit=${night_schedule_unit_name(verb, false)}\n\n[Install]\nWantedBy=timers.target\n'
}

fn night_schedule_timers_active() bool {
	if find_on_path('systemctl').len == 0 {
		return false
	}
	st := read_night_mode_state()
	unit := if st.schedule_mode == 'solar' {
		night_schedule_unit_name('solar', true)
	} else {
		night_schedule_unit_name('on', true)
	}
	rep := run_exec(ExecSpec{
		prog:        'systemctl'
		args:        ['--user', 'is-active', unit]
		timeout_sec: 10
	})
	return rep.output.trim_space() == 'active'
}

fn night_remove_all_timers(dry_run bool) {
	if dry_run {
		return
	}
	has_ctl := find_on_path('systemctl').len > 0
	if has_ctl {
		run_exec(ExecSpec{
			prog:        'systemctl'
			args:        ['--user', 'disable', '--now', night_schedule_unit_name('on', true),
				night_schedule_unit_name('off', true), night_schedule_unit_name('solar', true)]
			timeout_sec: 30
		})
	}
	for verb in ['on', 'off', 'solar'] {
		os.rm(night_schedule_unit_file(verb, true)) or {}
		os.rm(night_schedule_unit_file(verb, false)) or {}
	}
	if has_ctl {
		run_exec(ExecSpec{
			prog:        'systemctl'
			args:        ['--user', 'daemon-reload']
			timeout_sec: 30
		})
	}
}

// resolve_night_state_file is the canonical legacy cache state location.
// Override with HORNERO_NIGHT_MODE_STATE_FILE.
pub fn resolve_night_state_file() string {
	env := os.getenv('HORNERO_NIGHT_MODE_STATE_FILE')
	if env.len > 0 {
		return env
	}
	mut base := os.getenv('XDG_CACHE_HOME')
	if base.len == 0 {
		base = os.join_path(os.home_dir(), '.cache')
	}
	return os.join_path(base, 'hornero', 'night_mode_state')
}

// resolve_night_json_state_file is the canonical JSON state file under XDG state.
// Override with HORNERO_NIGHT_MODE_JSON_FILE.
pub fn resolve_night_json_state_file() string {
	env := os.getenv('HORNERO_NIGHT_MODE_JSON_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(resolve_paths().state_dir, 'hornero', 'night_mode.json')
}

pub struct NightModeState {
pub mut:
	schema_version    int = 1
	active            bool
	schedule_mode     string = 'manual' // 'manual' | 'fixed' | 'solar'
	day_temp          int    = night_default_day_temperature
	night_temp        int    = night_default_temperature
	fixed_from        string = '22:00'
	fixed_to          string = '07:00'
	has_coords        bool
	lat               f64
	lon               f64
	override_mode     string = 'none' // 'none' | 'force_on' | 'force_off'
	override_until_ms i64
}

pub fn night_mode_state_to_json(st NightModeState) string {
	mut m := map[string]json2.Any{}
	m['schemaVersion'] = json2.Any(st.schema_version)
	m['active'] = json2.Any(st.active)
	m['scheduleMode'] = json2.Any(st.schedule_mode)
	m['dayTemp'] = json2.Any(st.day_temp)
	m['nightTemp'] = json2.Any(st.night_temp)
	m['fixedFrom'] = json2.Any(st.fixed_from)
	m['fixedTo'] = json2.Any(st.fixed_to)
	m['hasCoords'] = json2.Any(st.has_coords)
	m['lat'] = json2.Any(st.lat)
	m['lon'] = json2.Any(st.lon)
	m['overrideMode'] = json2.Any(st.override_mode)
	m['overrideUntilMs'] = json2.Any(st.override_until_ms)
	return json2.encode(m, prettify: true) + '\n'
}

pub fn parse_night_mode_state_json(raw string) !NightModeState {
	decoded := json2.decode[json2.Any](raw) or {
		return error('invalid night_mode.json: ${err}')
	}
	m := decoded.as_map()
	if m.len == 0 {
		return error('night_mode.json must be a JSON object')
	}
	mut st := NightModeState{}
	sv := m['schemaVersion'] or { json2.Any(1) }.int()
	st.schema_version = if sv > 0 { sv } else { 1 }
	st.active = m['active'] or { json2.Any(false) }.bool()
	sm := m['scheduleMode'] or { json2.Any('manual') }.str()
	st.schedule_mode = if sm in ['manual', 'fixed', 'solar'] { sm } else { 'manual' }
	dt := m['dayTemp'] or { json2.Any(night_default_day_temperature) }.int()
	st.day_temp = if dt > 0 { night_clamp_temperature(dt) } else { night_default_day_temperature }
	nt := m['nightTemp'] or { json2.Any(night_default_temperature) }.int()
	st.night_temp = if nt > 0 { night_clamp_temperature(nt) } else { night_default_temperature }
	ff := m['fixedFrom'] or { json2.Any('22:00') }.str()
	_, ok_ff := night_parse_hhmm(ff)
	if ok_ff {
		st.fixed_from = ff
	}
	ft := m['fixedTo'] or { json2.Any('07:00') }.str()
	_, ok_ft := night_parse_hhmm(ft)
	if ok_ft {
		st.fixed_to = ft
	}
	st.has_coords = m['hasCoords'] or { json2.Any(false) }.bool()
	st.lat = math.clamp(m['lat'] or { json2.Any(0.0) }.f64(), -90.0, 90.0)
	st.lon = math.clamp(m['lon'] or { json2.Any(0.0) }.f64(), -180.0, 180.0)
	om := m['overrideMode'] or { json2.Any('none') }.str()
	st.override_mode = if om in ['none', 'force_on', 'force_off'] { om } else { 'none' }
	st.override_until_ms = m['overrideUntilMs'] or { json2.Any(i64(0)) }.i64()
	return st
}

pub fn read_night_mode_state() NightModeState {
	path := resolve_night_json_state_file()
	if os.is_file(path) {
		raw := os.read_file(path) or { '' }
		if raw.trim_space().len > 0 {
			if parsed := parse_night_mode_state_json(raw) {
				return parsed
			}
		}
	}
	mut st := NightModeState{}
	legacy_state := read_night_state_file()
	if legacy_state == 'enabled' {
		st.active = true
	}
	legacy_temp_raw := (os.read_file(resolve_night_temperature_file()) or { '' }).trim_space()
	if legacy_temp_raw.len > 0 {
		st.night_temp = night_clamp_temperature(legacy_temp_raw.int())
	}
	on, off, present := read_night_schedule()
	if present {
		st.schedule_mode = 'fixed'
		st.fixed_from = night_format_hhmm(on)
		st.fixed_to = night_format_hhmm(off)
	}
	return st
}

pub fn write_night_mode_state(st NightModeState) ! {
	mut norm := st
	if norm.schema_version <= 0 {
		norm.schema_version = 1
	}
	if norm.schedule_mode !in ['manual', 'fixed', 'solar'] {
		norm.schedule_mode = 'manual'
	}
	norm.day_temp = night_clamp_temperature(norm.day_temp)
	norm.night_temp = night_clamp_temperature(norm.night_temp)
	if norm.override_mode !in ['none', 'force_on', 'force_off'] {
		norm.override_mode = 'none'
	}
	if norm.override_mode == 'none' {
		norm.override_until_ms = 0
	}
	write_atomic_synced(resolve_night_json_state_file(), night_mode_state_to_json(norm))!
	write_night_state_file(if norm.active { 'enabled' } else { 'disabled' })!
	write_night_temperature(norm.night_temp)!
	if norm.schedule_mode == 'fixed' {
		on, ok_on := night_parse_hhmm(norm.fixed_from)
		off, ok_off := night_parse_hhmm(norm.fixed_to)
		if ok_on && ok_off {
			write_night_schedule(on, off)!
		}
	} else if norm.schedule_mode == 'manual' {
		clear_night_schedule()
	}
}

// -- Pure-V NOAA Solar Ephemeris Math (zero network, zero geolocation) ------

pub struct SolarWindow {
pub:
	sunrise_min  int    // local minutes [0..1439], -1 if polar_night or midnight_sun
	sunset_min   int    // local minutes [0..1439], -1 if polar_night or midnight_sun
	polar_state  string // 'normal' | 'polar_night' | 'midnight_sun'
	solar_noon_m f64    // local minutes
}

fn night_is_leap_year(year int) bool {
	return (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
}

fn night_day_of_year(year int, month int, day int) int {
	mdays := [31, if night_is_leap_year(year) { 29 } else { 28 }, 31, 30, 31, 30, 31, 31, 30, 31,
		30, 31]
	mut total := 0
	m := int(math.clamp(f64(month), 1.0, 12.0))
	for i in 0 .. m - 1 {
		total += mdays[i]
	}
	return total + int(math.clamp(f64(day), 1.0, 31.0))
}

fn night_wrap_minutes(m f64) int {
	rounded := int(math.round(m))
	return ((rounded % 1440) + 1440) % 1440
}

// night_solar_window computes sunrise/sunset in local minutes [0..1439] using
// the NOAA general solar position equations with polar clamping.
pub fn night_solar_window(year int, month int, day int, lat f64, lon f64, tz_offset_sec int) SolarWindow {
	clamped_lat := math.clamp(lat, -89.9, 89.9)
	clamped_lon := math.clamp(lon, -180.0, 180.0)
	n := night_day_of_year(year, month, day)
	days_in_year := if night_is_leap_year(year) { 366.0 } else { 365.0 }
	gamma := (2.0 * math.pi / days_in_year) * f64(n - 1)
	eqtime := 229.18 * (0.000075 + 0.001868 * math.cos(gamma) - 0.032077 * math.sin(gamma) - 0.014615 * math.cos(2.0 * gamma) - 0.040849 * math.sin(2.0 * gamma))
	decl := 0.006918 - 0.399912 * math.cos(gamma) + 0.070257 * math.sin(gamma) - 0.006758 * math.cos(2.0 * gamma) + 0.000907 * math.sin(2.0 * gamma) - 0.002697 * math.cos(3.0 * gamma) + 0.00148 * math.sin(3.0 * gamma)
	phi := math.radians(clamped_lat)
	zenith := math.radians(90.833)
	cos_omega := math.cos(zenith) / (math.cos(phi) * math.cos(decl)) - math.tan(phi) * math.tan(decl)
	tz_min := f64(tz_offset_sec) / 60.0
	solar_noon := 720.0 - 4.0 * clamped_lon - eqtime + tz_min
	if cos_omega > 1.0 {
		return SolarWindow{
			sunrise_min:  -1
			sunset_min:   -1
			polar_state:  'polar_night'
			solar_noon_m: solar_noon
		}
	}
	if cos_omega < -1.0 {
		return SolarWindow{
			sunrise_min:  -1
			sunset_min:   -1
			polar_state:  'midnight_sun'
			solar_noon_m: solar_noon
		}
	}
	omega_deg := math.degrees(math.acos(cos_omega))
	sunrise_raw := solar_noon - 4.0 * omega_deg
	sunset_raw := solar_noon + 4.0 * omega_deg
	return SolarWindow{
		sunrise_min:  night_wrap_minutes(sunrise_raw)
		sunset_min:   night_wrap_minutes(sunset_raw)
		polar_state:  'normal'
		solar_noon_m: solar_noon
	}
}

pub fn night_solar_window_for(t time.Time, lat f64, lon f64) SolarWindow {
	return night_solar_window(t.year, t.month, t.day, lat, lon, time.offset())
}

fn night_mod_dist(a int, b int) int {
	return ((a - b) % 1440 + 1440) % 1440
}

// night_solar_target_temp evaluates the smooth cosine twilight ramp and returns
// (target_kelvin, solar_phase).
pub fn night_solar_target_temp(now_min int, win SolarWindow, day_temp int, night_temp int) (int, string) {
	d_temp := night_clamp_temperature(day_temp)
	n_temp := night_clamp_temperature(night_temp)
	if win.polar_state == 'polar_night' {
		return n_temp, 'polar_night'
	}
	if win.polar_state == 'midnight_sun' {
		return d_temp, 'midnight_sun'
	}
	m := ((now_min % 1440) + 1440) % 1440
	day_len := night_mod_dist(win.sunset_min, win.sunrise_min)
	night_len := 1440 - day_len
	in_day_pad := if day_len < 60 { day_len / 2 } else { 30 }
	in_night_pad := if night_len < 30 { night_len / 2 } else { 15 }

	dusk_start := ((win.sunset_min - in_day_pad) % 1440 + 1440) % 1440
	dusk_span := in_day_pad + in_night_pad
	if dusk_span > 0 {
		dusk_off := night_mod_dist(m, dusk_start)
		if dusk_off < dusk_span {
			frac := f64(dusk_off) / f64(dusk_span)
			smooth := 0.5 * (1.0 - math.cos(math.pi * frac))
			val := int(math.round(f64(d_temp) + smooth * f64(n_temp - d_temp)))
			return night_clamp_temperature(val), 'twilight_dusk'
		}
	}

	dawn_start := ((win.sunrise_min - in_night_pad) % 1440 + 1440) % 1440
	dawn_span := in_night_pad + in_day_pad
	if dawn_span > 0 {
		dawn_off := night_mod_dist(m, dawn_start)
		if dawn_off < dawn_span {
			frac := f64(dawn_off) / f64(dawn_span)
			smooth := 0.5 * (1.0 - math.cos(math.pi * frac))
			val := int(math.round(f64(n_temp) + smooth * f64(d_temp - n_temp)))
			return night_clamp_temperature(val), 'twilight_dawn'
		}
	}

	day_start := (win.sunrise_min + in_day_pad) % 1440
	day_span := day_len - 2 * in_day_pad
	if day_span > 0 && night_mod_dist(m, day_start) < day_span {
		return d_temp, 'day'
	}
	return n_temp, 'night'
}

pub fn night_solar_phase_is_warm(phase string) bool {
	return phase in ['twilight_dusk', 'night', 'twilight_dawn', 'polar_night']
}

// night_next_boundary_ms computes the epoch millisecond timestamp of the next
// schedule transition strictly after `now`.
pub fn night_next_boundary_ms(now time.Time, st NightModeState) i64 {
	now_ms := now.unix_milli()
	now_min := now.hour * 60 + now.minute
	today_midnight_ms := now_ms - i64(now_min) * 60_000 - i64(now.second) * 1000 - i64(now.nanosecond / 1_000_000)
	mut best_delta := -1
	if st.schedule_mode == 'fixed' {
		on_min, ok_on := night_parse_hhmm(st.fixed_from)
		off_min, ok_off := night_parse_hhmm(st.fixed_to)
		if ok_on && ok_off {
			for b in [on_min, off_min] {
				delta := if b > now_min { b - now_min } else { b + 1440 - now_min }
				if best_delta < 0 || delta < best_delta {
					best_delta = delta
				}
			}
		}
	} else if st.schedule_mode == 'solar' && st.has_coords {
		win_today := night_solar_window_for(now, st.lat, st.lon)
		tomorrow := now.add(24 * time.hour)
		win_tmrw := night_solar_window_for(tomorrow, st.lat, st.lon)
		mut cands := []int{}
		if win_today.polar_state == 'normal' {
			if win_today.sunrise_min > now_min {
				cands << win_today.sunrise_min - now_min
			}
			if win_today.sunset_min > now_min {
				cands << win_today.sunset_min - now_min
			}
		}
		if win_tmrw.polar_state == 'normal' {
			cands << win_tmrw.sunrise_min + 1440 - now_min
			cands << win_tmrw.sunset_min + 1440 - now_min
		}
		for delta in cands {
			if delta > 0 && (best_delta < 0 || delta < best_delta) {
				best_delta = delta
			}
		}
	}
	if best_delta <= 0 {
		return now_ms + 43_200_000 // +12h fallback
	}
	return today_midnight_ms + i64(now_min + best_delta) * 60_000
}

fn night_effective_override(st NightModeState, now_ms i64) (bool, string, i64) {
	if st.override_mode in ['force_on', 'force_off'] && st.override_until_ms > now_ms {
		return true, st.override_mode, st.override_until_ms
	}
	return false, 'none', i64(0)
}

// read_night_state_file returns the state content from its canonical path.
pub fn read_night_state_file() string {
	canon := resolve_night_state_file()
	return (os.read_file(canon) or { '' }).trim_space()
}

// write_night_state_file persists enabled/disabled to the canonical file.
pub fn write_night_state_file(state string) ! {
	path := resolve_night_state_file()
	os.mkdir_all(os.dir(path)) or { return error('cannot create ${os.dir(path)}: ${err.msg()}') }
	os.write_file(path, state + '\n') or { return error('cannot write ${path}: ${err.msg()}') }
}

// classify_night_procs is the pure hybrid detector: given process command
// lines, the state-file content, and an optional xrandr gamma triple,
// decide (active, backend label). Mirrors is_night_mode_active plus
// get_active_backend priority.
pub fn classify_night_procs(cmdlines []string, state string, gamma string) (bool, string) {
	has := fn [cmdlines] (a string, b string) bool {
		for c in cmdlines {
			if c.contains(a) && c.contains(b) {
				return true
			}
		}
		return false
	}
	any_proc := fn [cmdlines] (name string) bool {
		for c in cmdlines {
			if c.contains(name) {
				return true
			}
		}
		return false
	}
	if has('redshift', '-O') {
		return true, 'redshift (manual)'
	}
	if has('gammastep', '-O') {
		return true, 'gammastep (manual)'
	}
	if has('wlsunset', '-l') {
		if state == 'enabled' {
			return true, 'wlsunset (solar)'
		}
		return false, 'wlsunset (solar)'
	}
	if has('wlsunset', '-T') {
		return true, 'wlsunset'
	}
	if has('redshift', '-l') || has('gammastep', '-l') {
		if state == 'enabled' {
			if has('redshift', '-l') {
				return true, 'redshift (daemon)'
			}
			return true, 'gammastep (daemon)'
		}
		return false, 'none'
	}
	if gamma.len > 0 {
		parts := gamma.split(':')
		if parts.len == 3 {
			blue := parts[2].f64()
			if blue > 1.2 {
				return true, 'xrandr'
			}
		}
	}
	if state == 'enabled' {
		if any_proc('redshift') {
			return true, 'redshift (daemon)'
		}
		if any_proc('gammastep') {
			return true, 'gammastep (daemon)'
		}
		if any_proc('wlsunset') {
			return true, 'wlsunset'
		}
		return true, 'none'
	}
	return false, 'none'
}

// collect_proc_cmdlines scans /proc for process command lines
// (NUL-separated cmdline joined with spaces). Empty when unavailable.
pub fn collect_proc_cmdlines() []string {
	mut out := []string{}
	entries := os.ls('/proc') or { return out }
	for e in entries {
		if e.len == 0 || e[0] < `0` || e[0] > `9` {
			continue
		}
		raw := os.read_file('/proc/' + e + '/cmdline') or { continue }
		if raw.len == 0 {
			continue
		}
		out << raw.replace('\x00', ' ').trim_space()
	}
	return out
}

// parse_xrandr_gamma extracts the first `Gamma: r:g:b` triple from
// `xrandr --verbose` output.
pub fn parse_xrandr_gamma(out string) string {
	for line in out.split_into_lines() {
		t := line.trim_space()
		if t.starts_with('Gamma:') {
			return t.all_after('Gamma:').trim_space()
		}
	}
	return ''
}

// parse_xrandr_displays lists connected display names from `xrandr`.
pub fn parse_xrandr_displays(out string) []string {
	mut displays := []string{}
	for line in out.split_into_lines() {
		if line.contains(' connected') {
			fields := line.split(' ')
			if fields.len > 0 && fields[0].len > 0 {
				displays << fields[0]
			}
		}
	}
	return displays
}

// night_backends_available lists installed backends in preference order.
pub fn night_backends_available() []string {
	mut out := []string{}
	if backend_or_empty('HORNERO_REDSHIFT_BIN', 'redshift').len > 0 {
		out << 'redshift'
	}
	if backend_or_empty('HORNERO_GAMMASSTEP_BIN', 'gammastep').len > 0 {
		out << 'gammastep'
	}
	if backend_or_empty('HORNERO_WLSUNSET_BIN', 'wlsunset').len > 0 {
		out << 'wlsunset'
	}
	if backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr').len > 0 {
		out << 'xrandr'
	}
	return out
}

// night_probe_live detects live state: process table, xrandr gamma
// (when xrandr exists), state file. Pure enough to describe; the gamma
// probe executes xrandr only on real runs.
pub fn night_probe_live(dry_run bool) (bool, string) {
	cmdlines := if dry_run { []string{} } else { collect_proc_cmdlines() }
	mut state := read_night_state_file()
	if state.len == 0 {
		st := read_night_mode_state()
		if st.active {
			state = 'enabled'
		}
	}
	if !dry_run {
		st := read_night_mode_state()
		now := time.now()
		ov_active, _, _ := night_effective_override(st, now.unix_milli())
		if st.schedule_mode == 'solar' && st.has_coords && !ov_active {
			for c in cmdlines {
				if (c.contains('wlsunset') && c.contains('-l'))
					|| (c.contains('gammastep') && c.contains('-l')) {
					win := night_solar_window_for(now, st.lat, st.lon)
					_, phase := night_solar_target_temp(now.hour * 60 + now.minute, win,
						st.day_temp, st.night_temp)
					state = if night_solar_phase_is_warm(phase) { 'enabled' } else { 'disabled' }
					break
				}
			}
		}
	}
	mut gamma := ''
	if !dry_run {
		xr := backend_or_empty('HORNERO_XRANDR_BIN', 'xrandr')
		if xr.len > 0 {
			rep := strict_exec(xr, ['--verbose'], false)
			if rep.ok {
				gamma = parse_xrandr_gamma(rep.output)
			}
		}
	}
	return classify_night_procs(cmdlines, state, gamma)
}

// spawn_detached starts a backend one-shot (`redshift -O 4000K &` style)
// with output discarded, like the bash `&` launches.
fn spawn_detached(prog string, args []string, dry_run bool) ExecReport {
	line := strict_command_line(prog, args) + ' >/dev/null 2>&1 &'
	if dry_run {
		return ExecReport{
			command_line: line
			ok:           true
			output:       '(dry-run: not executed)'
			exit_code:    0
			was_dry_run:  true
		}
	}
	r := os.execute(line)
	return ExecReport{
		command_line: line
		ok:           r.exit_code == 0
		output:       r.output.trim_space()
		exit_code:    r.exit_code
		was_dry_run:  false
	}
}

// night_pkill_best_effort kills backend processes; failures ignored.
fn night_pkill_best_effort(pattern string, exact bool, dry_run bool, mut lines []string) {
	pk := resolve_pkill_bin()
	mut args := []string{}
	if exact {
		args << '-x'
	}
	args << pattern
	lines << strict_command_line(if pk.len > 0 { pk } else { 'pkill' }, args)
	if dry_run || pk.len == 0 {
		return
	}
	strict_exec(pk, args, false)
}

// night_notify_best_effort sends a desktop notice when possible.
fn night_notify_best_effort(title string, body string, icon string, dry_run bool, mut lines []string) {
	nb := resolve_notify_bin()
	args := [title, body, '-t', '3000', '-i', icon]
	lines << strict_command_line(if nb.len > 0 { nb } else { 'notify-send' }, args)
	if dry_run || nb.len == 0 {
		return
	}
	strict_exec(nb, args, false)
}

pub struct NightModeCmd {
pub:
	verb            string // toggle | on | off | set | schedule | override | sync | status | status-icon | status-text | backends
	dry_run         bool
	yes             bool
	temperature     int    // 0 = stored/default temperature
	day_temp        int    // 0 = unset
	night_temp      int    // 0 = unset
	schedule        string // schedule sub-action: '' | status | set | solar | clear
	from_min        int = -1 // schedule window start (minutes), -1 unset
	to_min          int = -1 // schedule window end (minutes), -1 unset
	has_coords      bool
	lat             f64
	lon             f64
	scheduled       bool
	override_action string // '' | status | resume
}

fn night_natural_active_now(st NightModeState, now time.Time) (bool, int, string, string) {
	now_min := now.hour * 60 + now.minute
	if st.schedule_mode == 'fixed' {
		on_min, ok_on := night_parse_hhmm(st.fixed_from)
		off_min, ok_off := night_parse_hhmm(st.fixed_to)
		if ok_on && ok_off {
			in_win := night_schedule_active_at(on_min, off_min, now_min)
			t := if in_win { st.night_temp } else { st.day_temp }
			return in_win, t, 'none', 'none'
		}
	}
	if st.schedule_mode == 'solar' && st.has_coords {
		win := night_solar_window_for(now, st.lat, st.lon)
		target, phase := night_solar_target_temp(now_min, win, st.day_temp, st.night_temp)
		return night_solar_phase_is_warm(phase), target, phase, win.polar_state
	}
	return st.active, if st.active { st.night_temp } else { st.day_temp }, 'none', 'none'
}

fn night_solar_daemon_args(backend string, lat f64, lon f64, day_temp int, night_temp int) []string {
	lat_s := '${lat:.4f}'
	lon_s := '${lon:.4f}'
	if backend == 'wlsunset' {
		return ['-l', lat_s, '-L', lon_s, '-t', '${night_temp}', '-T', '${day_temp}']
	}
	if backend == 'gammastep' {
		return ['-l', '${lat_s}:${lon_s}', '-t', '${day_temp}:${night_temp}']
	}
	return []string{}
}

fn night_apply_solar_now(st NightModeState, now time.Time, dry_run bool, mut lines []string) (bool, string, int, string) {
	win := night_solar_window_for(now, st.lat, st.lon)
	target_temp, phase := night_solar_target_temp(now.hour * 60 + now.minute, win, st.day_temp,
		st.night_temp)
	avail := night_backends_available()
	if 'wlsunset' in avail || (avail.len == 0 && dry_run) {
		bin := backend_or_empty('HORNERO_WLSUNSET_BIN', 'wlsunset')
		exe := if bin.len > 0 { bin } else { 'wlsunset' }
		night_pkill_best_effort('redshift', false, dry_run, mut lines)
		night_pkill_best_effort('gammastep', false, dry_run, mut lines)
		night_pkill_best_effort('wlsunset', false, dry_run, mut lines)
		args := night_solar_daemon_args('wlsunset', st.lat, st.lon, st.day_temp, st.night_temp)
		rep := spawn_detached(exe, args, dry_run)
		lines << rep.command_line
		return rep.ok || dry_run, 'wlsunset (solar)', target_temp, phase
	}
	if 'gammastep' in avail {
		bin := backend_or_empty('HORNERO_GAMMASSTEP_BIN', 'gammastep')
		exe := if bin.len > 0 { bin } else { 'gammastep' }
		night_pkill_best_effort('redshift', false, dry_run, mut lines)
		night_pkill_best_effort('gammastep', false, dry_run, mut lines)
		night_pkill_best_effort('wlsunset', false, dry_run, mut lines)
		args := night_solar_daemon_args('gammastep', st.lat, st.lon, st.day_temp, st.night_temp)
		rep := spawn_detached(exe, args, dry_run)
		lines << rep.command_line
		return rep.ok, 'gammastep (solar)', target_temp, phase
	}
	if avail.len > 0 {
		if night_solar_phase_is_warm(phase) {
			rep := night_enable_backend_only(dry_run, mut lines, target_temp)
			return rep.ok, rep.data['backend'], target_temp, phase
		}
		rep := night_disable_backend_only(dry_run, mut lines)
		return rep.ok, 'none', target_temp, phase
	}
	return false, 'none', target_temp, phase
}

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
