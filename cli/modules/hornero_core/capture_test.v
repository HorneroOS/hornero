module hornero_core

import os

fn capture_test_save_env(keys []string) map[string]string {
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
	}
	return saved
}

fn capture_test_restore_env(saved map[string]string) {
	for k, v in saved {
		if v.len == 0 {
			os.unsetenv(k)
		} else {
			os.setenv(k, v, true)
		}
	}
}

const capture_test_keys = ['HORNERO_SSS_BIN', 'HORNERO_GPU_SCREEN_RECORDER_BIN',
	'HORNERO_RECORDER_MATCH', 'HORNERO_COPYQ_BIN', 'HORNERO_CLIPHIST_BIN', 'HORNERO_WL_PASTE_BIN',
	'HORNERO_NOTIFY_BIN', 'HORNERO_NOTIFY_TEST_LOG', 'XDG_SESSION_TYPE', 'XDG_PICTURES_DIR',
	'XDG_VIDEOS_DIR', 'CAELESTIA_RECORDINGS_DIR', 'XDG_STATE_HOME', 'HORNERO_CAPTURE_TIMEOUT_SEC',
	'NIRI_SOCKET', 'HORNERO_NIRI_BIN', 'HORNERO_NIRI_TEST_ARGS', 'HORNERO_PGREP_BIN',
	'HORNEROS_TEST_CAPTURE', 'PATH']

fn capture_test_break_backends() {
	os.setenv('HORNERO_SSS_BIN', '/nonexistent-sss-hornero-test', true)
	os.setenv('HORNERO_GPU_SCREEN_RECORDER_BIN', '/nonexistent-gsr-hornero-test', true)
	os.setenv('HORNERO_PGREP_BIN', '/nonexistent-pgrep-hornero-test', true)
	os.setenv('HORNERO_RECORDER_MATCH', 'hornero-test-no-such-recorder', true)
	os.setenv('HORNERO_COPYQ_BIN', '/nonexistent-copyq-hornero-test', true)
	os.setenv('HORNERO_CLIPHIST_BIN', '/nonexistent-cliphist-hornero-test', true)
	os.setenv('HORNERO_WL_PASTE_BIN', '/nonexistent-wl-paste-hornero-test', true)
	os.setenv('HORNERO_NOTIFY_BIN', '/nonexistent-notify-hornero-test', true)
}

fn capture_test_isolate_paths() {
	// The Niri branch is opt-in per test; never inherit a live desktop's socket.
	os.unsetenv('NIRI_SOCKET')
	// Never emit desktop notifications onto the host session during tests.
	os.setenv('HORNERO_NOTIFY_BIN', '/nonexistent-notify-hornero-test', true)
	base := '/tmp/hx-capture-test'
	os.mkdir_all(base + '/pictures') or { assert false }
	os.mkdir_all(base + '/videos') or { assert false }
	os.mkdir_all(base + '/recs') or { assert false }
	os.mkdir_all(base + '/state') or { assert false }
	os.setenv('XDG_PICTURES_DIR', base + '/pictures', true)
	os.setenv('XDG_VIDEOS_DIR', base + '/videos', true)
	os.setenv('CAELESTIA_RECORDINGS_DIR', '', true)
	os.setenv('XDG_STATE_HOME', base + '/state', true)
	os.setenv('XDG_SESSION_TYPE', 'x11', true)
}

fn test_screenshot_needs_yes() {
	r := screenshot_report(ScreenshotOptions{})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_capture_status_reports_missing_backends_and_dirs() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := capture_status_report()
	assert r.ok
	assert r.data['screenshot_backend_name'] == 'sss'
	assert r.data['screenshot_backend_present'] == 'false'
	assert r.data['recorder_backend_present'] == 'false'
	assert r.data['recorder_running'] == 'false'
	assert r.data['recorder_paused'] == 'false'
	assert r.data['pictures_dir'] == '/tmp/hx-capture-test/pictures'
	assert r.data['recordings_dir'] == '/tmp/hx-capture-test/videos/Recordings'
	assert r.message.contains('not recording')
	capture_test_restore_env(saved)
}

fn test_capture_status_reflects_recorder_state_files() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	state := '/tmp/hx-capture-test/state/hornero/recorder'
	os.mkdir_all(state) or { assert false }
	os.write_file(state + '/current_file', '/tmp/hx-capture-test/videos/Recordings/recording_x.mp4\n') or {
		assert false
	}
	os.write_file(state + '/paused', '') or { assert false }
	r := capture_status_report()
	assert r.ok
	assert r.data['recorder_paused'] == 'true'
	assert r.data['recorder_current_file'] == '/tmp/hx-capture-test/videos/Recordings/recording_x.mp4'
	os.rm(state + '/current_file') or {}
	os.rm(state + '/paused') or {}
	capture_test_restore_env(saved)
}

fn test_screenshot_dry_run_needs_no_backend() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := screenshot_report(ScreenshotOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	assert r.message.contains('--screen')
	assert r.message.contains('--output')
	assert r.data['output'].ends_with('.png')
	capture_test_restore_env(saved)
}

fn test_screenshot_region_dry_run() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := screenshot_report(ScreenshotOptions{
		region:  true
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	capture_test_restore_env(saved)
}

fn capture_test_write_fake_sss(name string, body string) string {
	base := '/tmp/hx-capture-test/bin'
	os.mkdir_all(base) or { assert false }
	path := base + '/' + name
	os.write_file(path, body) or { assert false }
	os.execute('chmod +x ' + path)
	return path
}

fn test_screenshot_hang_times_out() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	// Fake backend that hangs: the timeout must turn it into a loud
	// failure instead of blocking the CLI (regression: sss hung until
	// the caller gave up, exit 124 with no message).
	fake := capture_test_write_fake_sss('sss-hang', r'#!/bin/sh
sleep 60
')
	os.setenv('HORNERO_SSS_BIN', fake, true)
	os.setenv('HORNERO_CAPTURE_TIMEOUT_SEC', '2', true)
	r := screenshot_report(ScreenshotOptions{
		output: '/tmp/hx-capture-test/pictures/hang.png'
		yes:    true
	})
	assert !r.ok
	assert r.message.contains('timed out')
	capture_test_restore_env(saved)
}

fn test_screenshot_silent_exit_zero_fails() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	// Fake backend that exits 0 without writing the output file: the
	// file-existence check must fail loudly (regression: sss exited 0
	// with no file and the CLI reported success).
	fake := capture_test_write_fake_sss('sss-silent', r'#!/bin/sh
exit 0
')
	os.setenv('HORNERO_SSS_BIN', fake, true)
	r := screenshot_report(ScreenshotOptions{
		output: '/tmp/hx-capture-test/pictures/silent.png'
		yes:    true
	})
	assert !r.ok
	assert r.message.contains('produced no output file')
	capture_test_restore_env(saved)
}

fn test_screenshot_success_writes_file() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	// Fake backend honoring `--output <file>`: a real file must keep
	// the success path intact after the existence check.
	fake := capture_test_write_fake_sss('sss-ok', r'#!/bin/sh
out=""
prev=""
for a in "$@"; do
	if [ "$prev" = "--output" ]; then out="$a"; fi
	prev="$a"
done
if [ -n "$out" ]; then mkdir -p "$(dirname "$out")"; : > "$out"; fi
exit 0
')
	os.setenv('HORNERO_SSS_BIN', fake, true)
	r := screenshot_report(ScreenshotOptions{
		output: '/tmp/hx-capture-test/pictures/ok.png'
		yes:    true
	})
	assert r.ok
	assert r.message.contains('saved screenshot')
	assert os.is_file('/tmp/hx-capture-test/pictures/ok.png')
	capture_test_restore_env(saved)
}

fn test_screenshot_missing_backend_fails() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := screenshot_report(ScreenshotOptions{
		yes: true
	})
	assert !r.ok
	assert r.message.contains('HORNERO_SSS_BIN')
	capture_test_restore_env(saved)
}

fn capture_test_write_fake_niri(name string) string {
	base := '/tmp/hx-capture-test/bin'
	os.mkdir_all(base) or { assert false }
	path := base + '/' + name
	os.write_file(path, r'#!/bin/sh
printf "%s\n" "$@" > "$HORNERO_NIRI_TEST_ARGS"
exit 0
') or { assert false }
	os.execute('chmod +x ' + path)
	return path
}

fn test_screenshot_niri_uses_native_screen_capture_action() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	args_file := '/tmp/hx-capture-test/niri-args'
	fake := capture_test_write_fake_niri('niri-ok')
	os.setenv('NIRI_SOCKET', '/tmp/niri-test.sock', true)
	os.setenv('HORNERO_NIRI_BIN', fake, true)
	os.setenv('HORNERO_NIRI_TEST_ARGS', args_file, true)
	r := screenshot_report(ScreenshotOptions{ yes: true })
	assert r.ok
	assert r.data['compositor'] == 'niri'
	assert r.data['native'] == 'true'
	got := os.read_file(args_file) or { '' }
	assert got == 'msg\naction\nscreenshot-screen\n'
	capture_test_restore_env(saved)
}

fn test_screenshot_niri_uses_native_region_picker() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	args_file := '/tmp/hx-capture-test/niri-region-args'
	fake := capture_test_write_fake_niri('niri-region')
	os.setenv('NIRI_SOCKET', '/tmp/niri-test.sock', true)
	os.setenv('HORNERO_NIRI_BIN', fake, true)
	os.setenv('HORNERO_NIRI_TEST_ARGS', args_file, true)
	r := screenshot_report(ScreenshotOptions{ region: true, yes: true })
	assert r.ok
	got := os.read_file(args_file) or { '' }
	assert got == 'msg\naction\nscreenshot\n'
	capture_test_restore_env(saved)
}

fn test_screenshot_niri_rejects_custom_output_instead_of_ignoring_it() {
	saved := capture_test_save_env(capture_test_keys)
	os.setenv('NIRI_SOCKET', '/tmp/niri-test.sock', true)
	r := screenshot_report(ScreenshotOptions{
		output: '/tmp/custom.png'
		yes:    true
	})
	assert !r.ok
	assert r.message.contains('--output is not supported')
	capture_test_restore_env(saved)
}

fn test_record_start_needs_yes() {
	r := record_start_report(RecordStartOptions{})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_record_start_dry_run_needs_no_backend() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := record_start_report(RecordStartOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	assert r.message.contains('-w eDP-1')
	assert r.message.contains('-f 30')
	assert r.message.contains('-o ')
	assert r.data['file'].ends_with('.mp4')
	capture_test_restore_env(saved)
}

fn test_record_start_dry_run_flags() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := record_start_report(RecordStartOptions{
		region:  true
		sound:   true
		fps:     60
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('-w region')
	assert r.message.contains('-f 60')
	assert r.message.contains('-a default_output')
	capture_test_restore_env(saved)
}

fn test_record_start_missing_backend_fails() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := record_start_report(RecordStartOptions{
		yes: true
	})
	assert !r.ok
	assert r.message.contains('HORNERO_GPU_SCREEN_RECORDER_BIN')
	capture_test_restore_env(saved)
}

fn test_record_stop_needs_yes() {
	r := record_stop_report(RecordStopOptions{})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_record_stop_dry_run() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := record_stop_report(RecordStopOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would run:')
	assert r.message.contains('pkill')
	capture_test_restore_env(saved)
}

fn test_record_pause_needs_yes() {
	r := record_pause_report(RecordPauseOptions{})
	assert !r.ok
	assert r.message.contains('--yes')
}

fn test_record_pause_dry_run() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := record_pause_report(RecordPauseOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.contains('would pause:')
	assert r.message.contains('-STOP')
	capture_test_restore_env(saved)
}

fn test_recorder_pgrep_pattern_is_self_match_free() {
	saved := capture_test_save_env(['HORNERO_RECORDER_MATCH'])
	os.setenv('HORNERO_RECORDER_MATCH', 'hornero-test-no-such-recorder', true)
	pat := recorder_pgrep_pattern()
	assert pat == '[h]ornero-test-no-such-recorder'
	// The pgrep invocation carries the pattern on its own command line; the
	// bracket form must not match itself (regression: a bare pattern always
	// matched and faked a live recording).
	r := os.execute("pgrep -f '${pat}'")
	assert r.exit_code != 0
	capture_test_restore_env(saved)
}

fn test_recorder_running_passes_pattern_as_a_literal_argv_item() {
	root := os.join_path(os.temp_dir(), 'hornero-capture-pgrep-${os.getpid()}')
	bin_dir := os.join_path(root, 'bin')
	capture := os.join_path(root, 'argv.txt')
	os.mkdir_all(bin_dir) or { assert false }
	pgrep := os.join_path(bin_dir, 'pgrep')
	os.write_file(pgrep, '#!/bin/sh\nprintf \'%s\\n\' "\$@" > "\$HORNEROS_TEST_CAPTURE"\nexit 1\n') or {
		assert false
	}
	os.chmod(pgrep, 0o755) or { assert false }
	saved := capture_test_save_env(['PATH', 'HORNERO_PGREP_BIN', 'HORNERO_RECORDER_MATCH',
		'HORNEROS_TEST_CAPTURE'])
	defer {
		capture_test_restore_env(saved)
		os.rmdir_all(root) or {}
	}
	os.setenv('PATH', bin_dir, true)
	os.setenv('HORNERO_PGREP_BIN', pgrep, true)
	os.setenv('HORNERO_RECORDER_MATCH', 'hornero-test-no-such-recorder', true)
	os.setenv('HORNEROS_TEST_CAPTURE', capture, true)
	assert !recorder_running()
	assert (os.read_file(capture) or { '' }) == '-f\n[h]ornero-test-no-such-recorder\n'
}

fn test_recorder_pgrep_pattern_matches_live_target() {
	saved := capture_test_save_env(['HORNERO_RECORDER_MATCH'])
	os.unsetenv('HORNERO_RECORDER_MATCH')
	pat := recorder_pgrep_pattern()
	assert pat == '[g]pu-screen-recorder'
	// Fake one recorder command line via argv[0]. Keep its Process handle so
	// cleanup can only signal this test-owned process, never a real recording.
	mut fake := os.new_process('bash')
	fake.set_args(['-c', 'exec -a gpu-screen-recorder sleep 30'])
	fake.run()
	mut found := false
	for _ in 0 .. 50 {
		r := os.execute("pgrep -f '${pat}'")
		if r.exit_code == 0 {
			for pid in r.output.split_into_lines() {
				if pid.trim_space() == '${fake.pid}' {
					found = true
					break
				}
			}
		}
		if found {
			break
		}
		os.execute('sleep 0.1')
	}
	fake.signal_kill()
	fake.wait()
	fake.close()
	assert found
	r := os.execute("pgrep -f '${pat}'")
	assert r.exit_code != 0 || !r.output.split_into_lines().any(it.trim_space() == '${fake.pid}')
	capture_test_restore_env(saved)
}

fn test_clipboard_unknown_backend() {
	r := clipboard_report(ClipboardOptions{
		backend: 'bogus'
	})
	assert !r.ok
	assert r.message.contains('unknown backend')
}

fn test_clipboard_dry_run_needs_no_backend() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	for backend in ['copyq', 'cliphist', 'minimal'] {
		if backend == 'cliphist' {
			os.setenv('XDG_SESSION_TYPE', 'wayland', true)
		}
		r := clipboard_report(ClipboardOptions{
			backend: backend
			dry_run: true
		})
		assert r.ok
		assert r.message.contains('would run:')
		assert r.data['backend'] == backend
		os.setenv('XDG_SESSION_TYPE', 'x11', true)
	}
	capture_test_restore_env(saved)
}

fn test_clipboard_cliphist_wayland_only() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := clipboard_report(ClipboardOptions{
		backend: 'cliphist'
		dry_run: true
	})
	assert !r.ok
	assert r.message.contains('Wayland-only')
	capture_test_restore_env(saved)
}

fn test_clipboard_minimal_no_backend() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := clipboard_report(ClipboardOptions{
		backend: 'minimal'
	})
	assert r.ok
	assert r.message.contains('(no data)')
	capture_test_restore_env(saved)
}

fn test_clipboard_copyq_missing_fails() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	r := clipboard_report(ClipboardOptions{
		backend: 'copyq'
	})
	assert !r.ok
	assert r.message.contains('HORNERO_COPYQ_BIN')
	capture_test_restore_env(saved)
}

fn test_capture_notify_honors_hornero_notify_bin() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_isolate_paths()
	log_file := '/tmp/hx-capture-test/notify-capture.log'
	os.rm(log_file) or {}
	fake_notify := capture_test_write_fake_sss('notify-log', '#!/bin/sh\nprintf "%s\\n" "\$@" > "\$HORNERO_NOTIFY_TEST_LOG"\nexit 0\n')
	os.setenv('HORNERO_NOTIFY_BIN', fake_notify, true)
	os.setenv('HORNERO_NOTIFY_TEST_LOG', log_file, true)
	capture_notify('dialog-error', 'Recording failed', 'isolated test notification')
	got := os.read_file(log_file) or { '' }
	assert got.contains('-i\ndialog-error\n')
	assert got.contains('-a\nhorneroctl capture recorder\n')
	assert got.contains('Recording failed\nisolated test notification\n')
	os.rm(log_file) or {}
	capture_test_restore_env(saved)
}

fn test_record_start_surfaces_stderr_detail_and_notifies_override() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	notify_log := '/tmp/hx-capture-test/notify-gsr-err.log'
	os.rm(notify_log) or {}
	os.rm('/tmp/hx-capture-test/state/hornero/recorder/recorder.log') or {}
	fake_notify := capture_test_write_fake_sss('notify-gsr-err', '#!/bin/sh\nprintf "%s\\n" "\$@" > "\$HORNERO_NOTIFY_TEST_LOG"\nexit 0\n')
	fake_gsr := capture_test_write_fake_sss('gsr-fail', '#!/bin/sh\nif [ "\$1" = "--list-monitors" ]; then echo "HDMI-A-1|1920x1080"; exit 0; fi\necho "gsr info: starting" >&2\necho "gsr error: nvenc init failed" >&2\nexit 1\n')
	os.setenv('HORNERO_NOTIFY_BIN', fake_notify, true)
	os.setenv('HORNERO_NOTIFY_TEST_LOG', notify_log, true)
	os.setenv('HORNERO_GPU_SCREEN_RECORDER_BIN', fake_gsr, true)
	r := record_start_report(RecordStartOptions{
		yes: true
	})
	assert !r.ok
	assert r.message.contains('gsr error: nvenc init failed')
	assert r.message.contains('recorder.log')
	notified := os.read_file(notify_log) or { '' }
	assert notified.contains('Recording failed')
	assert notified.contains('gsr error: nvenc init failed')
	os.rm(notify_log) or {}
	capture_test_restore_env(saved)
}

fn test_recorder_failure_detail_truncates_on_utf8_rune_boundary() {
	log_file := '/tmp/hx-capture-test/utf8-detail.log'
	os.mkdir_all('/tmp/hx-capture-test') or { assert false }
	defer {
		os.rm(log_file) or {}
	}
	// 7 + 149 + 4 = 160 runes, 161 bytes (multi-byte 'é' crosses byte 157).
	line_160 := 'error: ' + 'a'.repeat(149) + 'éxyz'
	os.write_file(log_file, line_160 + '\n') or { assert false }
	assert recorder_failure_detail(log_file) == line_160

	// 161 runes: truncates cleanly at 157 runes (not splitting a multi-byte rune).
	line_161 := 'error: ' + 'a'.repeat(149) + 'éxyzw'
	os.write_file(log_file, line_161 + '\n') or { assert false }
	got := recorder_failure_detail(log_file)
	assert got == 'error: ' + 'a'.repeat(149) + 'é...'
	assert got.runes().len == 160
}

fn test_record_start_clears_stale_log_and_handles_unwritable_log() {
	saved := capture_test_save_env(capture_test_keys)
	capture_test_break_backends()
	capture_test_isolate_paths()
	state_dir := '/tmp/hx-capture-test/state/hornero/recorder'
	log_file := state_dir + '/recorder.log'
	os.mkdir_all(state_dir) or { assert false }
	defer {
		os.chmod(log_file, 0o644) or {}
		os.rm(log_file) or {}
	}
	os.write_file(log_file, 'error: stale failure from earlier run\n') or { assert false }
	os.chmod(log_file, 0o444) or { assert false }
	fake_gsr := capture_test_write_fake_sss('gsr-silent-fail', '#!/bin/sh\nif [ "\$1" = "--list-monitors" ]; then echo "HDMI-A-1|1920x1080"; exit 0; fi\nexit 1\n')
	os.setenv('HORNERO_GPU_SCREEN_RECORDER_BIN', fake_gsr, true)
	r := record_start_report(RecordStartOptions{
		yes: true
	})
	assert !r.ok
	assert !r.message.contains('stale failure from earlier run')
	assert r.message.contains('no process after launch')
	capture_test_restore_env(saved)
}
