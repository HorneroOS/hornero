module hornero_core

import math
import os
import time
import x.json2

// User-space PipeWire DSP 10-band parametric equalizer (and EasyEffects
// preset when EasyEffects is available), guarded against unintended
// coloration during Hornero Studio pro-audio / low-latency sessions.

pub const audio_eq_schema_version = 1
pub const audio_eq_frequencies = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
pub const audio_eq_gain_min = -12.0
pub const audio_eq_gain_max = 12.0
pub const audio_eq_pipewire_dropin_name = '99-hornero-eq.conf'
pub const audio_eq_marker = '# Managed by horneroctl audio eq'

pub const audio_eq_preset_names = ['flat', 'warm', 'vocal', 'bass-boost', 'studio-monitor', 'late-night']

pub struct AudioEqOptions {
pub:
	action  string // status | enable | disable | preset | set-band | balance | mono | reset
	preset  string
	band    int = -1
	gain_db f64
	balance f64
	mono    bool
	force   bool
	dry_run bool
	yes     bool
}

pub struct AudioEqState {
pub mut:
	schema_version int = audio_eq_schema_version
	enabled        bool
	preset         string = 'flat'
	bands          []f64  = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0]
	preamp_db      f64
	balance        f64
	mono           bool
	forced         bool
	updated_unix   i64
}

pub fn audio_eq_preset_bands(name string) ?[]f64 {
	return match name {
		'flat' { [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0] }
		'warm' { [3.0, 2.5, 1.5, 0.5, 0.0, -0.5, -1.0, -1.5, -2.0, -2.0] }
		'vocal' { [-2.0, -1.5, -0.5, 1.0, 3.0, 4.0, 3.5, 2.0, 0.5, -0.5] }
		'bass-boost' { [6.0, 5.0, 3.5, 1.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0] }
		'studio-monitor' { [0.0, 0.0, -0.5, 0.0, 0.0, 0.5, 0.5, 0.5, 0.0, 0.0] }
		'late-night' { [-3.0, -2.0, -1.0, 1.0, 2.5, 3.0, 2.5, 1.0, -1.5, -3.0] }
		else { none }
	}
}

pub fn audio_eq_state_file() string {
	override := os.getenv('HORNERO_AUDIO_EQ_STATE_FILE')
	if override.len > 0 {
		return override
	}
	return os.join_path(resolve_paths().config_dir, 'hornero', 'audio-eq.json')
}

pub fn audio_eq_pipewire_conf_path() string {
	override := os.getenv('HORNERO_AUDIO_EQ_PIPEWIRE_CONF')
	if override.len > 0 {
		return override
	}
	return os.join_path(studio_pipewire_dropin_dir(), audio_eq_pipewire_dropin_name)
}

pub fn audio_eq_easyeffects_preset_path() string {
	override := os.getenv('HORNERO_AUDIO_EQ_EASYEFFECTS_PRESET')
	if override.len > 0 {
		return override
	}
	return os.join_path(resolve_paths().config_dir, 'easyeffects', 'output', 'hornero-eq.json')
}

pub fn resolve_easyeffects_bin() string {
	return leaf_bin('HORNERO_EASYEFFECTS_BIN', 'easyeffects')
}

pub fn clamp_eq_gain(db f64) (f64, bool) {
	if db < audio_eq_gain_min {
		return audio_eq_gain_min, true
	}
	if db > audio_eq_gain_max {
		return audio_eq_gain_max, true
	}
	return db, false
}

pub fn clamp_eq_balance(val f64) (f64, bool) {
	if val < -1.0 {
		return -1.0, true
	}
	if val > 1.0 {
		return 1.0, true
	}
	return val, false
}

pub fn compute_eq_preamp_db(bands []f64) f64 {
	mut max_boost := 0.0
	for g in bands {
		if g > max_boost {
			max_boost = g
		}
	}
	if max_boost <= 0.0 {
		return 0.0
	}
	return -max_boost
}

fn audio_eq_detect_studio_pro_audio() (bool, string) {
	if os.getenv('HORNERO_STUDIO_PRO_AUDIO') == '1' {
		return true, 'Studio pro-audio mode active (HORNERO_STUDIO_PRO_AUDIO)'
	}
	if st, present := load_studio_mode() {
		if present && st.audio_mode in studio_audio_opt_in_ids {
			return true, 'Studio audio mode "${st.audio_mode}" is active'
		}
	}
	dropin := studio_pipewire_dropin_path()
	if os.is_file(dropin) && !os.is_link(dropin) {
		content := os.read_file(dropin) or { '' }
		if content.contains(studio_lowlat_marker) {
			return true, 'Studio low-latency PipeWire profile is active (${dropin})'
		}
	}
	applied := studio_audio_applied_file()
	if os.is_file(applied) && !os.is_link(applied) {
		return true, 'Studio audio profile is applied (${applied})'
	}
	return false, ''
}

fn load_audio_eq_state() !(AudioEqState, bool) {
	path := audio_eq_state_file()
	if os.is_link(path) {
		return error('refusing to follow symlinked EQ state file: ${path}')
	}
	if !os.is_file(path) {
		return AudioEqState{}, false
	}
	raw := os.read_file(path) or { return error('cannot read EQ state ${path}: ${err.msg()}') }
	st := json2.decode[AudioEqState](raw) or {
		return error('invalid EQ state JSON at ${path}: ${err.msg()}')
	}
	if st.schema_version != audio_eq_schema_version {
		return error('unsupported EQ state schemaVersion ${st.schema_version}')
	}
	if st.bands.len != 10 {
		return error('invalid EQ state: expected 10 bands, got ${st.bands.len}')
	}
	mut clamped_bands := []f64{cap: 10}
	for g in st.bands {
		clamped, _ := clamp_eq_gain(g)
		clamped_bands << clamped
	}
	bal, _ := clamp_eq_balance(st.balance)
	return AudioEqState{
		schema_version: st.schema_version
		enabled:        st.enabled
		preset:         st.preset
		bands:          clamped_bands
		preamp_db:      compute_eq_preamp_db(clamped_bands)
		balance:        bal
		mono:           st.mono
		forced:         st.forced
		updated_unix:   st.updated_unix
	}, true
}

fn write_audio_eq_state(mut st AudioEqState) !string {
	st.schema_version = audio_eq_schema_version
	st.preamp_db = compute_eq_preamp_db(st.bands)
	st.updated_unix = time.now().unix()
	path := audio_eq_state_file()
	if os.is_link(path) {
		return error('refusing to write symlinked EQ state file: ${path}')
	}
	dir := os.dir(path)
	os.mkdir_all(dir) or { return error('cannot create ${dir}: ${err.msg()}') }
	tmp := '${path}.tmp-${os.getpid()}-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(st, escape_unicode: true) + '\n') or {
		return error('cannot write ${tmp}: ${err.msg()}')
	}
	os.rename(tmp, path) or {
		os.rm(tmp) or {}
		return error('cannot save ${path}: ${err.msg()}')
	}
	return path
}

fn audio_eq_channel_gains(balance f64, preamp_db f64) (f64, f64) {
	preamp_lin := math.pow(10.0, preamp_db / 20.0)
	left_scale := if balance > 0.0 { 1.0 - balance } else { 1.0 }
	right_scale := if balance < 0.0 { 1.0 + balance } else { 1.0 }
	return preamp_lin * left_scale, preamp_lin * right_scale
}

pub fn render_audio_eq_pipewire_conf(st AudioEqState) string {
	left_gain, right_gain := audio_eq_channel_gains(st.balance, st.preamp_db)
	mut lines := [
		audio_eq_marker,
		'# 10-band parametric EQ (32Hz-16kHz) with automatic preamp headroom compensation.',
		'# Remove safely via: horneroctl audio eq disable --yes',
		'context.modules = [',
		'    { name = libpipewire-module-filter-chain',
		'      args = {',
		'          node.description = "HorneroOS 10-Band EQ"',
		'          media.name       = "HorneroOS 10-Band EQ"',
		'          filter.graph = {',
		'              nodes = [',
	]
	for ch in ['L', 'R'] {
		for idx, freq in audio_eq_frequencies {
			gain := st.bands[idx]
			lines << '                  {'
			lines << '                      type    = builtin'
			lines << '                      name    = "eq_${ch}_${idx}"'
			lines << '                      label   = bq_peaking'
			lines << '                      control = { "Freq" = ${freq}.0 "Q" = 1.41 "Gain" = ${gain:.2f} }'
			lines << '                  }'
		}
	}
	if st.mono {
		half_l := left_gain * 0.5
		half_r := right_gain * 0.5
		lines << '                  {'
		lines << '                      type    = builtin'
		lines << '                      name    = "mix_L"'
		lines << '                      label   = mixer'
		lines << '                      control = { "Gain 1" = ${half_l:.4f} "Gain 2" = ${half_r:.4f} }'
		lines << '                  }'
		lines << '                  {'
		lines << '                      type    = builtin'
		lines << '                      name    = "mix_R"'
		lines << '                      label   = mixer'
		lines << '                      control = { "Gain 1" = ${half_l:.4f} "Gain 2" = ${half_r:.4f} }'
		lines << '                  }'
	} else {
		lines << '                  {'
		lines << '                      type    = builtin'
		lines << '                      name    = "gain_L"'
		lines << '                      label   = mixer'
		lines << '                      control = { "Gain 1" = ${left_gain:.4f} }'
		lines << '                  }'
		lines << '                  {'
		lines << '                      type    = builtin'
		lines << '                      name    = "gain_R"'
		lines << '                      label   = mixer'
		lines << '                      control = { "Gain 1" = ${right_gain:.4f} }'
		lines << '                  }'
	}
	lines << '              ]'
	lines << '              links = ['
	for ch in ['L', 'R'] {
		for idx in 0 .. 9 {
			lines << '                  { output = "eq_${ch}_${idx}:Out" input = "eq_${ch}_${idx + 1}:In" }'
		}
		if st.mono {
			in_port := if ch == 'L' { 'In 1' } else { 'In 2' }
			lines << '                  { output = "eq_${ch}_9:Out" input = "mix_L:${in_port}" }'
			lines << '                  { output = "eq_${ch}_9:Out" input = "mix_R:${in_port}" }'
		} else {
			lines << '                  { output = "eq_${ch}_9:Out" input = "gain_${ch}:In 1" }'
		}
	}
	lines << '              ]'
	if st.mono {
		lines << '              inputs  = [ "eq_L_0:In" "eq_R_0:In" ]'
		lines << '              outputs = [ "mix_L:Out" "mix_R:Out" ]'
	} else {
		lines << '              inputs  = [ "eq_L_0:In" "eq_R_0:In" ]'
		lines << '              outputs = [ "gain_L:Out" "gain_R:Out" ]'
	}
	lines << '          }'
	lines << '          capture.props = {'
	lines << '              node.name      = "effect_input.hornero_eq"'
	lines << '              media.class    = Audio/Sink'
	lines << '              audio.channels = 2'
	lines << '              audio.position = [ FL FR ]'
	lines << '          }'
	lines << '          playback.props = {'
	lines << '              node.name      = "effect_output.hornero_eq"'
	lines << '              node.passive   = true'
	lines << '              audio.channels = 2'
	lines << '              audio.position = [ FL FR ]'
	lines << '          }'
	lines << '      }'
	lines << '    }'
	lines << ']'
	return lines.join('\n') + '\n'
}

pub fn render_audio_eq_easyeffects_json(st AudioEqState) string {
	mut bands_map := map[string]json2.Any{}
	for idx, freq in audio_eq_frequencies {
		bands_map['band${idx}'] = json2.Any({
			'frequency': json2.Any(f64(freq))
			'gain':      json2.Any(st.bands[idx])
			'mode':      json2.Any('RLC (BT)')
			'mute':      json2.Any(false)
			'q':         json2.Any(1.41)
			'slope':     json2.Any('x1')
			'solo':      json2.Any(false)
			'type':      json2.Any('Bell')
			'width':     json2.Any(4.0)
		})
	}
	doc := {
		'managedBy': json2.Any('horneroctl audio eq')
		'output':    json2.Any({
			'blocklist':     json2.Any([]json2.Any{})
			'plugins_order': json2.Any([json2.Any('equalizer#0')])
			'equalizer#0':   json2.Any({
				'balance':        json2.Any(st.balance)
				'bypass':         json2.Any(!st.enabled)
				'input-gain':     json2.Any(st.preamp_db)
				'left':           json2.Any(bands_map)
				'mode':           json2.Any('IIR')
				'num-bands':      json2.Any(10)
				'output-gain':    json2.Any(0.0)
				'right':          json2.Any(bands_map)
				'split-channels': json2.Any(false)
			})
			'mono':          json2.Any(st.mono)
		})
	}
	return json2.encode(doc, escape_unicode: true) + '\n'
}

struct AudioEqFileSnapshot {
	path    string
	existed bool
	content string
}

fn snapshot_eq_file(path string) !AudioEqFileSnapshot {
	if os.is_link(path) {
		return error('refusing to follow symlinked EQ file: ${path}')
	}
	if os.is_file(path) {
		raw := os.read_file(path) or { return error('cannot read ${path}: ${err.msg()}') }
		return AudioEqFileSnapshot{
			path:    path
			existed: true
			content: raw
		}
	}
	return AudioEqFileSnapshot{
		path: path
	}
}

fn restore_eq_file(snap AudioEqFileSnapshot) {
	if snap.existed {
		os.mkdir_all(os.dir(snap.path)) or { return }
		tmp := '${snap.path}.rollback-${os.getpid()}-${time.now().unix_milli()}'
		os.write_file(tmp, snap.content) or { return }
		os.rename(tmp, snap.path) or { os.rm(tmp) or {} }
	} else if os.is_file(snap.path) {
		os.rm(snap.path) or {}
	}
}

fn atomic_write_eq_file(path string, content string) ! {
	dir := os.dir(path)
	os.mkdir_all(dir) or { return error('cannot create ${dir}: ${err.msg()}') }
	tmp := '${path}.tmp-${os.getpid()}-${time.now().unix_milli()}'
	os.write_file(tmp, content) or { return error('cannot write ${tmp}: ${err.msg()}') }
	os.rename(tmp, path) or {
		os.rm(tmp) or {}
		return error('cannot save ${path}: ${err.msg()}')
	}
}

fn commit_audio_eq_changes(mut st AudioEqState) !(string, string) {
	conf_path := audio_eq_pipewire_conf_path()
	ee_path := audio_eq_easyeffects_preset_path()
	has_easyeffects := resolve_easyeffects_bin().len > 0

	conf_snap := snapshot_eq_file(conf_path)!
	if conf_snap.existed && !conf_snap.content.contains(audio_eq_marker) {
		return error('personal PipeWire drop-in exists at ${conf_path} without Hornero marker; refusing to overwrite')
	}
	ee_snap := snapshot_eq_file(ee_path)!
	if st.enabled && has_easyeffects && ee_snap.existed
		&& !ee_snap.content.contains('horneroctl audio eq') {
		return error('personal EasyEffects preset exists at ${ee_path} without Hornero marker; refusing to overwrite')
	}

	if st.enabled {
		atomic_write_eq_file(conf_path, render_audio_eq_pipewire_conf(st))!
		if has_easyeffects {
			atomic_write_eq_file(ee_path, render_audio_eq_easyeffects_json(st)) or {
				restore_eq_file(conf_snap)
				return error(err.msg())
			}
		}
		write_audio_eq_state(mut st) or {
			restore_eq_file(conf_snap)
			if has_easyeffects {
				restore_eq_file(ee_snap)
			}
			return error(err.msg())
		}
		return if has_easyeffects {
			'pipewire-filter-chain+easyeffects'
		} else {
			'pipewire-filter-chain'
		}, conf_path
	}

	if conf_snap.existed {
		os.rm(conf_path) or { return error('cannot remove ${conf_path}: ${err.msg()}') }
	}
	if ee_snap.existed && ee_snap.content.contains('horneroctl audio eq') {
		os.rm(ee_path) or {
			restore_eq_file(conf_snap)
			return error('cannot remove ${ee_path}: ${err.msg()}')
		}
	}
	write_audio_eq_state(mut st) or {
		restore_eq_file(conf_snap)
		restore_eq_file(ee_snap)
		return error(err.msg())
	}
	return if has_easyeffects { 'easyeffects' } else { 'pipewire-filter-chain' }, conf_path
}

fn audio_eq_result_data(st AudioEqState, studio_active bool, studio_reason string, backend string, conf_path string) map[string]string {
	mut bands_json := []json2.Any{}
	for idx, freq in audio_eq_frequencies {
		bands_json << json2.Any({
			'index':   json2.Any(idx)
			'freq_hz': json2.Any(freq)
			'gain_db': json2.Any(st.bands[idx])
		})
	}
	dropin_present := os.is_file(conf_path) && !os.is_link(conf_path)
	bypassed := studio_active && !st.forced
	active := st.enabled && dropin_present && !bypassed
	return {
		'enabled':          st.enabled.str()
		'active':           active.str()
		'dropin_present':   dropin_present.str()
		'restart_required': (st.enabled || dropin_present).str()
		'preset':           st.preset
		'preamp_db':        '${st.preamp_db:.2f}'
		'balance':          '${st.balance:.2f}'
		'mono':             st.mono.str()
		'forced':           st.forced.str()
		'studio_bypass':    bypassed.str()
		'studio_reason':    studio_reason
		'backend':          backend
		'pipewire_conf':    conf_path
		'state_file':       audio_eq_state_file()
		'bands':            json2.encode(bands_json, escape_unicode: true)
	}
}

pub fn audio_eq_report(opts AudioEqOptions) CommandResult {
	mut st, _ := load_audio_eq_state() or { return fail_result('audio eq', err.msg()) }
	studio_active, studio_reason := audio_eq_detect_studio_pro_audio()
	has_ee := resolve_easyeffects_bin().len > 0
	backend_name := if has_ee {
		'pipewire-filter-chain+easyeffects'
	} else {
		'pipewire-filter-chain'
	}
	conf_path := audio_eq_pipewire_conf_path()

	if opts.action == 'status' {
		bypassed := studio_active && !st.forced
		dropin_present := os.is_file(conf_path) && !os.is_link(conf_path)
		mut summary := if st.enabled {
			'Audio EQ: enabled (preset: ${st.preset}, preamp: ${st.preamp_db:.2f} dB, balance: ${st.balance:.2f}, mono: ${st.mono})'
		} else {
			'Audio EQ: disabled (preset: ${st.preset}, preamp: ${st.preamp_db:.2f} dB, balance: ${st.balance:.2f}, mono: ${st.mono})'
		}
		if bypassed {
			summary += '\nStudio pro-audio bypass guard active: ${studio_reason} (pass --force --yes to override)'
			if dropin_present {
				summary += '\nWarning: ${conf_path} is still on disk and PipeWire will load it at next start until disabled via `horneroctl audio eq disable --yes`.'
			}
		}
		return ok_result('audio eq status', summary, audio_eq_result_data(st, studio_active,
			studio_reason, backend_name, conf_path))
	}

	if !opts.dry_run && !opts.yes {
		return fail_result('audio eq ${opts.action}', 'refusing to mutate EQ configuration without --yes (preview with --dry-run).\nExample: horneroctl audio eq ${opts.action} --dry-run')
	}

	// Studio pro-audio bypass guard: block unintended coloration unless --force is given
	// (disable and reset are always safe).
	if opts.action !in ['disable', 'reset'] && studio_active && !opts.force {
		mut data := audio_eq_result_data(st, true, studio_reason, backend_name, conf_path)
		data['error'] = 'studio-bypass'
		return CommandResult{
			command: 'audio eq ${opts.action}'
			ok:      false
			message: 'Studio pro-audio bypass guard: ${studio_reason}. Refusing EQ coloration unless --force is explicitly passed.\nExample: horneroctl audio eq ${opts.action} --force --yes'
			data:    data
		}
	}

	mut clamped_note := ''
	match opts.action {
		'enable' {
			st.enabled = true
			st.forced = opts.force
		}
		'disable' {
			st.enabled = false
			st.forced = false
		}
		'preset' {
			preset_bands := audio_eq_preset_bands(opts.preset) or {
				return fail_result('audio eq preset', 'unknown EQ preset "${opts.preset}". Valid presets: ${audio_eq_preset_names.join(', ')}')
			}
			st.preset = opts.preset
			st.bands = preset_bands.clone()
			st.enabled = true
			if opts.force {
				st.forced = true
			}
		}
		'set-band' {
			if opts.band < 0 || opts.band >= 10 {
				return fail_result('audio eq set-band', 'band index must be 0..9 (32Hz..16kHz), got ${opts.band}')
			}
			clamped, was_clamped := clamp_eq_gain(opts.gain_db)
			st.bands[opts.band] = clamped
			st.preset = 'custom'
			st.enabled = true
			if opts.force {
				st.forced = true
			}
			if was_clamped {
				clamped_note = ' (clamped to safety range [${audio_eq_gain_min:.0f}, +${audio_eq_gain_max:.0f}] dB)'
			}
		}
		'balance' {
			clamped, was_clamped := clamp_eq_balance(opts.balance)
			st.balance = clamped
			st.enabled = true
			if opts.force {
				st.forced = true
			}
			if was_clamped {
				clamped_note = ' (clamped to [-1.0, +1.0])'
			}
		}
		'mono' {
			st.mono = opts.mono
			st.enabled = true
			if opts.force {
				st.forced = true
			}
		}
		'reset' {
			st = AudioEqState{}
		}
		else {
			return fail_result('audio eq', 'unknown audio eq action: ${opts.action}')
		}
	}

	st.preamp_db = compute_eq_preamp_db(st.bands)
	if opts.dry_run {
		mut data := audio_eq_result_data(st, studio_active, studio_reason, backend_name,
			conf_path)
		data['dry_run'] = 'true'
		return ok_result('audio eq ${opts.action}', 'would update Audio EQ (${opts.action})${clamped_note} at ${conf_path} (preamp: ${st.preamp_db:.2f} dB)',
			data)
	}

	used_backend, written_conf := commit_audio_eq_changes(mut st) or {
		return fail_result('audio eq ${opts.action}', err.msg())
	}
	data := audio_eq_result_data(st, studio_active, studio_reason, used_backend, written_conf)
	return ok_result('audio eq ${opts.action}', 'Audio EQ ${opts.action} saved${clamped_note} (preset: ${st.preset}, enabled: ${st.enabled}, preamp: ${st.preamp_db:.2f} dB, backend: ${used_backend}). PipeWire loads ${written_conf} when the user PipeWire daemon starts or restarts (`systemctl --user restart pipewire`).',
		data)
}
