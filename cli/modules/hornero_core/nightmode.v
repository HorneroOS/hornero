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
