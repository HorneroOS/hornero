module hornero_core

import os
import time
import x.json2

fn audio_eq_test_root(suffix string) string {
	root := os.join_path(os.temp_dir(), 'hornero-audio-eq-${os.getpid()}-${time.now().unix_milli()}-${suffix}')
	os.mkdir_all(root) or { panic(err) }
	return root
}

fn audio_eq_test_setup(root string) map[string]string {
	keys := ['XDG_CONFIG_HOME', 'HORNERO_AUDIO_EQ_STATE_FILE', 'HORNERO_AUDIO_EQ_PIPEWIRE_CONF',
		'HORNERO_AUDIO_EQ_EASYEFFECTS_PRESET', 'HORNERO_PIPEWIRE_CONF_DIR', 'HORNERO_STUDIO_MODE_FILE',
		'HORNERO_STUDIO_AUDIO_APPLIED_FILE', 'HORNERO_STUDIO_PRO_AUDIO', 'HORNERO_EASYEFFECTS_BIN']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		os.unsetenv(k)
	}
	os.setenv('XDG_CONFIG_HOME', '${root}/config', true)
	os.setenv('HORNERO_EASYEFFECTS_BIN', '/nonexistent-easyeffects', true)
	return saved
}

fn audio_eq_test_restore(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

fn test_audio_eq_presets_clamping_preamp_balance_mono_and_reset() {
	root := audio_eq_test_root('roundtrip')
	saved := audio_eq_test_setup(root)
	defer {
		audio_eq_test_restore(saved)
		os.rmdir_all(root) or {}
	}

	// Initial status is disabled and flat.
	init := audio_eq_report(AudioEqOptions{ action: 'status' })
	assert init.ok, init.message
	assert init.data['enabled'] == 'false'
	assert init.data['preset'] == 'flat'
	assert init.data['studio_bypass'] == 'false'

	// All 6 presets exist and apply cleanly.
	for preset in audio_eq_preset_names {
		res := audio_eq_report(AudioEqOptions{
			action: 'preset'
			preset: preset
			yes:    true
		})
		assert res.ok, '${preset}: ${res.message}'
		assert res.data['preset'] == preset
		assert res.data['enabled'] == 'true'
	}

	// bass-boost has +6.0 dB peak -> automatic -6.00 dB preamp headroom!
	bb := audio_eq_report(AudioEqOptions{
		action: 'preset'
		preset: 'bass-boost'
		yes:    true
	})
	assert bb.ok
	assert bb.data['preamp_db'] == '-6.00'

	// Safety gain clamp [-12, +12] dB.
	high := audio_eq_report(AudioEqOptions{
		action:  'set-band'
		band:    0
		gain_db: 24.5
		yes:     true
	})
	assert high.ok, high.message
	assert high.data['preamp_db'] == '-12.00'
	bands := json2.decode[[]json2.Any](high.data['bands']) or { panic(err) }
	assert bands.len == 10
	assert bands[0].as_map()['gain_db']!.f64() == 12.0

	low := audio_eq_report(AudioEqOptions{
		action:  'set-band'
		band:    9
		gain_db: -30.0
		yes:     true
	})
	assert low.ok
	bands_low := json2.decode[[]json2.Any](low.data['bands']) or { panic(err) }
	assert bands_low[9].as_map()['gain_db']!.f64() == -12.0

	// Balance and mono downmix materialize in 99-hornero-eq.conf.
	bal := audio_eq_report(AudioEqOptions{
		action:  'balance'
		balance: -0.5
		yes:     true
	})
	assert bal.ok
	assert bal.data['balance'] == '-0.50'

	mono := audio_eq_report(AudioEqOptions{
		action: 'mono'
		mono:   true
		yes:    true
	})
	assert mono.ok
	assert mono.data['mono'] == 'true'
	conf_path := '${root}/config/pipewire/pipewire.conf.d/99-hornero-eq.conf'
	assert os.is_file(conf_path)
	conf := os.read_file(conf_path) or { panic(err) }
	assert conf.contains(audio_eq_marker)
	assert conf.contains('libpipewire-module-filter-chain')
	assert conf.contains('mix_L')
	assert conf.contains('mix_R')
	assert conf.contains('16000.0')

	// Disable removes managed drop-in, reset returns to flat.
	dis := audio_eq_report(AudioEqOptions{
		action: 'disable'
		yes:    true
	})
	assert dis.ok
	assert !os.exists(conf_path)

	rst := audio_eq_report(AudioEqOptions{
		action: 'reset'
		yes:    true
	})
	assert rst.ok
	assert rst.data['enabled'] == 'false'
	assert rst.data['preset'] == 'flat'
	assert rst.data['preamp_db'] == '0.00'
	assert rst.data['mono'] == 'false'
}

fn test_audio_eq_studio_pro_audio_bypass_guard() {
	root := audio_eq_test_root('studio-bypass')
	saved := audio_eq_test_setup(root)
	defer {
		audio_eq_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	// Simulate Studio low-latency mode recorded in studio-mode.json.
	mut sm := StudioModeState{
		audio_mode: 'low-latency'
	}
	write_studio_mode(mut sm) or { panic(err) }

	status := audio_eq_report(AudioEqOptions{ action: 'status' })
	assert status.ok
	assert status.data['studio_bypass'] == 'true'
	assert status.data['active'] == 'false'

	// Unforced preset/enable must refuse with studio_bypass: true.
	blocked := audio_eq_report(AudioEqOptions{
		action: 'preset'
		preset: 'warm'
		yes:    true
	})
	assert !blocked.ok
	assert blocked.data['studio_bypass'] == 'true'
	assert blocked.data['error'] == 'studio-bypass'
	assert !os.exists('${root}/config/pipewire/pipewire.conf.d/99-hornero-eq.conf')

	// --force overrides explicitly.
	forced := audio_eq_report(AudioEqOptions{
		action: 'preset'
		preset: 'warm'
		force:  true
		yes:    true
	})
	assert forced.ok, forced.message
	assert forced.data['studio_bypass'] == 'false'
	assert forced.data['forced'] == 'true'
	assert os.is_file('${root}/config/pipewire/pipewire.conf.d/99-hornero-eq.conf')

	// disable works even without --force.
	dis := audio_eq_report(AudioEqOptions{
		action: 'disable'
		yes:    true
	})
	assert dis.ok
}

fn test_audio_eq_refuses_to_overwrite_personal_dropin_and_supports_easyeffects() {
	root := audio_eq_test_root('personal-ee')
	saved := audio_eq_test_setup(root)
	defer {
		audio_eq_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	conf_dir := '${root}/config/pipewire/pipewire.conf.d'
	os.mkdir_all(conf_dir) or { panic(err) }
	personal := '# personal custom eq\n'
	os.write_file('${conf_dir}/99-hornero-eq.conf', personal) or { panic(err) }

	refused := audio_eq_report(AudioEqOptions{
		action: 'enable'
		yes:    true
	})
	assert !refused.ok
	assert refused.message.contains('personal PipeWire drop-in')
	assert (os.read_file('${conf_dir}/99-hornero-eq.conf') or { '' }) == personal

	// Remove personal drop-in, provide fake easyeffects binary -> writes EasyEffects preset too.
	os.rm('${conf_dir}/99-hornero-eq.conf') or {}
	ee_bin := '${root}/easyeffects'
	os.write_file(ee_bin, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(ee_bin, 0o755) or { panic(err) }
	os.setenv('HORNERO_EASYEFFECTS_BIN', ee_bin, true)

	ok := audio_eq_report(AudioEqOptions{
		action: 'preset'
		preset: 'vocal'
		yes:    true
	})
	assert ok.ok, ok.message
	assert ok.data['backend'] == 'pipewire-filter-chain+easyeffects'
	ee_preset := '${root}/config/easyeffects/output/hornero-eq.json'
	assert os.is_file(ee_preset)
	ee_raw := os.read_file(ee_preset) or { '' }
	assert ee_raw.contains('horneroctl audio eq')
	assert ee_raw.contains('"num-bands":10')

	// EasyEffects preset refuses to overwrite an unmanaged personal preset cleanly.
	os.write_file(ee_preset, '{"output":{"custom":true}}\n') or { panic(err) }
	ee_refused := audio_eq_report(AudioEqOptions{
		action: 'preset'
		preset: 'warm'
		yes:    true
	})
	assert !ee_refused.ok
	assert ee_refused.message.contains('personal EasyEffects preset')
	assert (os.read_file(ee_preset) or { '' }) == '{"output":{"custom":true}}\n'

	// If Studio pro-audio mode activates after PipeWire drop-in was written,
	// status reports studio_bypass=true, active=false, dropin_present=true and warns.
	mut sm := StudioModeState{
		audio_mode: 'low-latency'
	}
	write_studio_mode(mut sm) or { panic(err) }
	st_after := audio_eq_report(AudioEqOptions{ action: 'status' })
	assert st_after.ok
	assert st_after.data['studio_bypass'] == 'true'
	assert st_after.data['active'] == 'false'
	assert st_after.data['dropin_present'] == 'true'
	assert st_after.data['restart_required'] == 'true'
	assert st_after.message.contains('still on disk')
}
