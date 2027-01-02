module hornero_core

import os

// Studio mode lifecycle tests. The power profile backend is a fake
// powerprofilesctl on a temp path; everything lives under /tmp.

const mode_test_root = '/tmp/hx-studio-mode-test'

fn mode_setup(tag string) string {
	root := '${mode_test_root}/${tag}'
	if os.exists(root) {
		os.rmdir_all(root) or {}
	}
	os.mkdir_all(root) or { assert false }
	profile_file := '${root}/profile.txt'
	os.write_file(profile_file, 'balanced\n') or { assert false }
	fake := '#!/bin/sh\nif [ "$1" = get ]; then cat "${profile_file}"; elif [ "$1" = set ]; then printf "%s\\n" "$2" > "${profile_file}"; fi\n'
	fake_path := '${root}/powerprofilesctl'
	os.write_file(fake_path, fake) or { assert false }
	os.chmod(fake_path, 0o755) or {}
	os.setenv('HORNERO_POWERPROFILESCTL_BIN', fake_path, true)
	os.setenv('HORNERO_STUDIO_MODE_FILE', '${root}/studio-mode.json', true)
	os.setenv('HORNERO_PIPEWIRE_CONF_DIR', '${root}/pipewire.conf.d', true)
	os.setenv('HORNERO_STUDIO_AUDIO_APPLIED_FILE', '${root}/studio-audio-applied.txt', true)
	return root
}

fn mode_teardown() {
	os.unsetenv('HORNERO_POWERPROFILESCTL_BIN')
	os.unsetenv('HORNERO_STUDIO_MODE_FILE')
	os.unsetenv('HORNERO_PIPEWIRE_CONF_DIR')
	os.unsetenv('HORNERO_STUDIO_AUDIO_APPLIED_FILE')
	os.unsetenv('HORNERO_PW_METADATA_BIN')
}

fn test_audio_mode_opt_in_and_restore() {
	mode_setup('audio')
	defer {
		mode_teardown()
	}
	// Defaults: Balanced, nothing recorded.
	show := studio_mode_show_result()
	assert show.ok
	assert show.data['audio_mode'] == 'balanced'
	// Opt-in modes refuse without --yes; unknown ids fail.
	assert !studio_audio_mode_set_result('low-latency', false).ok
	assert !studio_audio_mode_set_result('loud', true).ok
	// Opt-in with --yes records mode + previous for exact restore.
	set := studio_audio_mode_set_result('low-latency', true)
	assert set.ok
	assert set.data['audio_mode'] == 'low-latency'
	assert set.data['previous_audio_mode'] == 'balanced'
	// Same mode again is a no-op that keeps the restore target.
	assert studio_audio_mode_set_result('low-latency', true).data['previous_audio_mode'] == 'balanced'
	restored := studio_mode_restore_result()
	assert restored.ok
	assert restored.data['audio_mode'] == 'balanced'
	assert restored.data['previous_audio_mode'] == ''
	// Nothing left to restore is a successful no-op.
	assert studio_mode_restore_result().ok
}

fn test_performance_mode_records_and_restores_previous_profile() {
	root := mode_setup('perf')
	defer {
		mode_teardown()
	}
	// Requires explicit opt-in.
	assert !studio_performance_set_result(false, 0).ok
	on := studio_performance_set_result(true, 60)
	assert on.ok
	assert on.data['performance_active'] == 'true'
	assert on.data['performance_previous'] == 'balanced'
	assert os.read_file('${root}/profile.txt') or { '' }.trim_space() == 'performance'
	// Second enable refuses; restore returns the exact previous profile.
	assert !studio_performance_set_result(true, 0).ok
	off := studio_mode_restore_result()
	assert off.ok
	assert off.data['performance_active'] == 'false'
	assert os.read_file('${root}/profile.txt') or { '' }.trim_space() == 'balanced'
}

fn test_mode_state_fails_closed_on_corrupt_file() {
	root := mode_setup('corrupt')
	defer {
		mode_teardown()
	}
	os.write_file('${root}/studio-mode.json', '{"schemaVersion": 99}') or { assert false }
	assert !studio_mode_show_result().ok
	os.write_file('${root}/studio-mode.json', '{"schemaVersion": 1, "audioMode": "loud"}') or {
		assert false
	}
	assert !studio_audio_mode_set_result('balanced', true).ok
}

fn test_studio_mode_restore_reverts_pipewire_dropin_and_runtime() {
	root := mode_setup('restore-dropin')
	defer {
		mode_teardown()
	}
	pw_state := '${root}/pw-state.txt'
	os.write_file(pw_state, "update: id:0 key:'clock.rate' value:'48000' type:''\nupdate: id:0 key:'clock.quantum' value:'1024' type:''\nupdate: id:0 key:'clock.min-quantum' value:'32' type:''\nupdate: id:0 key:'clock.max-quantum' value:'2048' type:''\nupdate: id:0 key:'clock.force-quantum' value:'0' type:''\n") or {
		assert false
	}
	meta := '#!/bin/sh\nS="${pw_state}"\nif [ "\$#" -ge 5 ]; then\n  grep -v "key:\'\$4\'" "\$S" > "\$S.n"\n  printf "update: id:0 key:\'%s\' value:\'%s\' type:\'\'\\n" "\$4" "\$5" >> "\$S.n"\n  mv "\$S.n" "\$S"\nelse\n  echo \'Found "settings" metadata 34\'\n  cat "\$S"\nfi\n'
	os.write_file('${root}/pw-metadata', meta) or { assert false }
	os.chmod('${root}/pw-metadata', 0o755) or {}
	os.setenv('HORNERO_PW_METADATA_BIN', '${root}/pw-metadata', true)

	applied := studio_audio_apply_result(true, false)
	assert applied.ok, applied.message
	dropin := '${root}/pipewire.conf.d/${studio_lowlat_dropin_name}'
	assert os.is_file(dropin)
	assert read_pw_runtime().settings['clock.quantum'] == '128'

	// `studio mode restore` must remove the Hornero PipeWire drop-in and restore runtime quantum.
	restored := studio_mode_restore_result()
	assert restored.ok, restored.message
	assert !os.exists(dropin)
	assert read_pw_runtime().settings['clock.quantum'] == '1024'
	assert restored.data['audio_mode'] == 'balanced'
}

fn test_performance_mode_timeout_expiration_restores_profile() {
	root := mode_setup('timeout-expired')
	defer {
		mode_teardown()
	}
	on := studio_performance_set_result(true, 1)
	assert on.ok, on.message
	assert os.read_file('${root}/profile.txt') or { '' }.trim_space() == 'performance'

	// Rewrite timeout to an already-elapsed unix timestamp.
	expired_state := StudioModeState{
		audio_mode:           'balanced'
		performance_active:   true
		performance_previous: 'balanced'
		performance_started:  1000
		performance_timeout:  1060
		updated_unix:         1000
	}
	os.write_file('${root}/studio-mode.json', studio_encode_mode(expired_state)) or {
		assert false
	}

	show := studio_mode_show_result()
	assert show.ok, show.message
	assert show.data['performance_expired'] == 'true'
	assert show.data['performance_active'] == 'false'
	assert show.message.contains('expired')
	assert os.read_file('${root}/profile.txt') or { '' }.trim_space() == 'balanced'

	// Re-enabling Temporary Performance succeeds now that the prior session expired.
	re_on := studio_performance_set_result(true, 10)
	assert re_on.ok, re_on.message
	assert re_on.data['performance_active'] == 'true'
}
