module hornero_core

import os

// Welcome state contract tests. Everything lives under /tmp with
// HORNERO_WELCOME_STATE_FILE / HORNERO_WELCOME_PREVIEW_TX_FILE overrides
// (no HOME mutation, no network). Each test unsets what it sets.

const wx_root = '/tmp/hx-welcome-test'

fn wx_set_state(tag string) string {
	if os.exists('${wx_root}/${tag}') {
		os.rmdir_all('${wx_root}/${tag}') or {}
	}
	os.mkdir_all('${wx_root}/${tag}') or { assert false }
	path := '${wx_root}/${tag}/state.json'
	os.setenv('HORNERO_WELCOME_STATE_FILE', path, true)
	os.setenv('HORNERO_WELCOME_PREVIEW_TX_FILE', '${wx_root}/${tag}/welcome-preview-tx.json',
		true)
	return path
}

fn wx_unset_state() {
	os.unsetenv('HORNERO_WELCOME_STATE_FILE')
	os.unsetenv('HORNERO_WELCOME_PREVIEW_TX_FILE')
}

fn test_welcome_missing_state_means_show() {
	wx_set_state('missing')
	defer {
		wx_unset_state()
	}
	st := welcome_read()
	assert st.show_on_login == true
	assert st.source == 'defaults'
	assert st.schema_version == welcome_schema_version
	assert st.content_revision == welcome_content_revision
	assert st.first_run_completed == false
	assert st.last_visited_scene == 'arrival'
	assert st.personality == 'cozy'
	rep := welcome_status_report()
	assert rep.ok == true
	assert rep.data['show_on_login'] == 'true'
	assert rep.data['schema_version'] == '2'
}

fn test_welcome_set_false_persists() {
	wx_set_state('setfalse')
	defer {
		wx_unset_state()
	}
	rep := welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: false
		yes:     true
	})
	assert rep.ok == true
	st := welcome_read()
	assert st.show_on_login == false
	assert st.source == 'file'
	raw := os.read_file(resolve_welcome_state_file()) or { '' }
	assert raw.contains('"showOnLogin": false')
	assert raw.contains('"schemaVersion": 2')
}

fn test_welcome_close_keeps_preference() {
	// Closing the window is not a mutation: the file only changes via
	// explicit set/mark/reset. Re-reading proves stability.
	wx_set_state('stable')
	defer {
		wx_unset_state()
	}
	assert welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: false
		yes:     true
	}).ok == true
	first := welcome_read()
	second := welcome_read()
	assert first.show_on_login == false
	assert second.show_on_login == false
}

fn test_welcome_set_needs_yes() {
	wx_set_state('needsyes')
	defer {
		wx_unset_state()
	}
	rep := welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: false
		yes:     false
	})
	assert rep.ok == false
	assert !os.exists(resolve_welcome_state_file())
}

fn test_welcome_dry_run_writes_nothing() {
	wx_set_state('dryrun')
	defer {
		wx_unset_state()
	}
	rep := welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: true
		yes:     false
	})
	assert rep.ok == true
	assert !os.exists(resolve_welcome_state_file())
}

fn test_welcome_set_is_idempotent() {
	wx_set_state('idem')
	defer {
		wx_unset_state()
	}
	assert welcome_set_show_report(WelcomeSetOptions{
		value:   true
		dry_run: false
		yes:     true
	}).ok == true
	// Setting the current value is a no-op success.
	rep := welcome_set_show_report(WelcomeSetOptions{
		value:   true
		dry_run: false
		yes:     true
	})
	assert rep.ok == true
	assert rep.data['unchanged'] == 'true'
}

fn test_welcome_mark_seen_never_flips_opt_out() {
	wx_set_state('seen')
	defer {
		wx_unset_state()
	}
	assert welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: false
		yes:     true
	}).ok == true
	rep := welcome_mark_seen_report(WelcomeSeenOptions{
		revision: ''
		dry_run:  false
		yes:      true
	})
	assert rep.ok == true
	st := welcome_read()
	assert st.show_on_login == false
	assert st.last_seen_content_revision == welcome_content_revision
	assert st.first_opened_at.len > 0
	assert st.last_opened_at.len > 0
}

fn test_welcome_reset_restores_defaults() {
	wx_set_state('reset')
	defer {
		wx_unset_state()
	}
	assert welcome_set_show_report(WelcomeSetOptions{
		value:   false
		dry_run: false
		yes:     true
	}).ok == true
	rep := welcome_reset_report(false, true)
	assert rep.ok == true
	st := welcome_read()
	assert st.show_on_login == true
	assert st.source == 'file'
	assert st.schema_version == 2
}

fn test_welcome_malformed_recovers() {
	path := wx_set_state('malformed')
	defer {
		wx_unset_state()
	}
	os.write_file(path, '{not json') or { assert false }
	st := welcome_read()
	assert st.show_on_login == true
	assert st.source == 'defaults'
	// Wrong schema version also recovers.
	os.write_file(path, '{"schemaVersion": 99, "showOnLogin": false}') or { assert false }
	st2 := welcome_read()
	assert st2.show_on_login == true
	// Wrong field type also recovers.
	os.write_file(path, '{"schemaVersion": 1, "showOnLogin": "maybe"}') or { assert false }
	st3 := welcome_read()
	assert st3.show_on_login == true
	// Wrong field type in v2 also recovers.
	os.write_file(path, '{"schemaVersion": 2, "showOnLogin": "maybe"}') or { assert false }
	st4 := welcome_read()
	assert st4.show_on_login == true
}

fn test_welcome_v1_backwards_compatibility() {
	opt_out := welcome_parse('{"schemaVersion":1,"showOnLogin":false,"contentRevision":"p1","lastSeenContentRevision":""}')
	assert opt_out.source == 'file'
	assert opt_out.schema_version == 2
	assert opt_out.show_on_login == false
	assert opt_out.first_run_completed == true
	assert opt_out.content_revision == 'p1'

	seen := welcome_parse('{"schemaVersion":1,"showOnLogin":true,"lastSeenContentRevision":"p1","firstOpenedAt":"2026-10-01T00:00:00Z"}')
	assert seen.source == 'file'
	assert seen.show_on_login == true
	assert seen.first_run_completed == true
	assert seen.first_run_completed_at == '2026-10-01T00:00:00Z'
	assert seen.content_revision == 'p1'

	fresh := welcome_parse('{"schemaVersion":1,"showOnLogin":true}')
	assert fresh.source == 'file'
	assert fresh.show_on_login == true
	assert fresh.first_run_completed == false
	assert fresh.content_revision == 'p1'
}

fn test_welcome_v2_schema_and_unknown_keys() {
	raw := '{"schemaVersion":2,"showOnLogin":false,"firstRunCompleted":true,"firstRunCompletedAt":"2026-12-01T12:00:00Z","lastSeenReleaseVersion":"2.0.0","lastVisitedScene":"personalize","personality":"kawaii","unknownFutureKey":{"nested":1}}'
	st := welcome_parse(raw)
	assert st.source == 'file'
	assert st.schema_version == 2
	assert st.show_on_login == false
	assert st.first_run_completed == true
	assert st.first_run_completed_at == '2026-12-01T12:00:00Z'
	assert st.last_seen_release_version == '2.0.0'
	assert st.last_visited_scene == 'personalize'
	assert st.personality == 'kawaii'

	// Unknown scene / personality fall back cleanly without discarding opt-out.
	bad_vals := welcome_parse('{"schemaVersion":2,"showOnLogin":false,"lastVisitedScene":"bogus","personality":"bogus"}')
	assert bad_vals.show_on_login == false
	assert bad_vals.last_visited_scene == 'arrival'
	assert bad_vals.personality == 'cozy'
}

fn test_welcome_encode_is_deterministic() {
	wx_set_state('encode')
	defer {
		wx_unset_state()
	}
	st := WelcomeState{
		...welcome_defaults()
		first_run_completed:       true
		first_run_completed_at:    '2026-12-02T00:00:00Z'
		last_seen_release_version: '2.0.0'
		last_visited_scene:        'ready'
		personality:               'signal'
	}
	a := welcome_encode(st)
	b := welcome_encode(st)
	assert a == b
	assert a.contains('"schemaVersion": 2')
	assert a.contains('"showOnLogin": true')
	assert a.contains('"firstRunCompleted": true')
	assert a.contains('"firstRunCompletedAt": "2026-12-02T00:00:00Z"')
	assert a.contains('"lastSeenReleaseVersion": "2.0.0"')
	assert a.contains('"lastVisitedScene": "ready"')
	assert a.contains('"personality": "signal"')
	assert !a.contains('source')
	// Round-trip: encode then parse preserves every field.
	parsed := welcome_parse(a)
	assert parsed.schema_version == 2
	assert parsed.show_on_login == true
	assert parsed.content_revision == welcome_content_revision
	assert parsed.first_run_completed == true
	assert parsed.first_run_completed_at == '2026-12-02T00:00:00Z'
	assert parsed.last_seen_release_version == '2.0.0'
	assert parsed.last_visited_scene == 'ready'
	assert parsed.personality == 'signal'
}

fn test_welcome_parse_cli_bool() {
	assert welcome_parse_cli_bool('true') or { false } == true
	assert welcome_parse_cli_bool('FALSE') or { false } == false
	assert welcome_parse_cli_bool('1') or { false } == true
	assert welcome_parse_cli_bool('0') or { false } == false
	// 'maybe' must not parse as a boolean.
	if b := welcome_parse_cli_bool('maybe') {
		_ = b
		assert false
	}
}

fn test_welcome_open_defaults_to_start_page() {
	// `horneroctl welcome open` documents [page] as optional, but the
	// shell IPC entry requires its argument: an omitted page must be
	// sent as `start`, or the .desktop launcher dies with
	// "Too few arguments".
	r := welcome_open_report(WelcomeOpenOptions{
		dry_run: true
	})
	assert r.ok
	assert r.message.ends_with('qs ipc call welcome open start')
	with_page := welcome_open_report(WelcomeOpenOptions{
		page:    'shortcuts'
		dry_run: true
	})
	assert with_page.ok
	assert with_page.message.ends_with('qs ipc call welcome open shortcuts')
}

fn test_welcome_preview_tx_lifecycle_and_v1_compat() {
	wx_set_state('previewtx')
	defer {
		wx_unset_state()
	}
	// Missing file reads as inactive.
	st0 := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action: 'status'
	})
	assert st0.ok
	assert st0.data['active'] == 'false'

	// Mutations require --yes.
	no_yes := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:   'begin'
		theme_id: 'hornero-signal-night'
	})
	assert !no_yes.ok

	// Dry-run writes nothing.
	dry := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:   'begin'
		theme_id: 'hornero-signal-night'
		dry_run:  true
	})
	assert dry.ok
	assert !os.exists(resolve_welcome_preview_tx_file())

	// Begin + update + revert round-trip.
	beg := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:          'begin'
		theme_id:        'hornero-signal-night'
		theme_mode:      'dark'
		layout_preset:   'cockpit'
		personality:     'cozy'
		experience_mode: 'everyday'
		tx_id:           'tx-100'
		yes:             true
	})
	assert beg.ok, beg.message
	assert beg.data['active'] == 'true'
	assert beg.data['dirty'] == 'false'

	upd := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:          'update'
		personality:     'arcade'
		experience_mode: 'gaming'
		yes:             true
	})
	assert upd.ok, upd.message
	assert upd.data['dirty'] == 'true'
	assert upd.data['staged_personality'] == 'arcade'
	assert upd.data['staged_experience'] == 'gaming'
	assert upd.data['baseline_personality'] == 'cozy'

	rev := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action: 'revert'
		yes:    true
	})
	assert rev.ok
	assert rev.data['active'] == 'false'
	assert rev.data['reverted_personality'] == 'cozy'

	// Tolerate pre-2.0.0 payload omitting personality & experienceMode.
	pre200 := '{"schemaVersion":1,"active":true,"dirty":true,"txId":"tx-1","startedAt":"2026-11-28T00:00:00Z","baseline":{"themeId":"hornero-signal-night","themeMode":"dark","wallpaperPath":"/w/n.png","layoutPreset":"cockpit","chromaticActive":false},"staged":{"themeId":"hornero-signal-day","themeMode":"light","wallpaperPath":"/w/n.png","layoutPreset":"cockpit","chromaticActive":false}}'
	wr := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:  'write'
		payload: pre200
		yes:     true
	})
	assert wr.ok, wr.message
	assert wr.data['active'] == 'true'
	assert wr.data['dirty'] == 'true'
	assert wr.data['needs_recovery'] == 'true'
	assert wr.data['baseline_personality'] == ''
	assert wr.data['staged_theme'] == 'hornero-signal-day'

	// Reject invalid personality in strict write.
	bad_wr := welcome_preview_tx_report(WelcomePreviewTxOptions{
		action:  'write'
		payload: '{"schemaVersion":1,"active":true,"baseline":{"themeId":"a","personality":"bogus"}}'
		yes:     true
	})
	assert !bad_wr.ok
}
