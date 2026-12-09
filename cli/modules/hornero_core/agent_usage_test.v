module hornero_core

import db.sqlite
import os
import x.json2

fn agent_usage_tmp(label string) string {
	dir := os.join_path(os.temp_dir(), 'hornero-agent-usage-${label}-${os.getpid()}')
	os.rmdir_all(dir) or {}
	os.mkdir_all(dir) or { panic(err) }
	return dir
}

fn test_collect_hermes_usage_fixture() {
	dir := agent_usage_tmp('hermes')
	defer {
		os.rmdir_all(dir) or {}
	}
	db_path := os.join_path(dir, 'state.db')
	mut db := sqlite.connect(db_path) or { panic(err) }
	db.exec('CREATE TABLE session_model_usage (session_id TEXT, model TEXT, billing_provider TEXT, billing_base_url TEXT, billing_mode TEXT, task TEXT, api_call_count INTEGER, input_tokens INTEGER, output_tokens INTEGER, cache_read_tokens INTEGER, cache_write_tokens INTEGER, reasoning_tokens INTEGER, PRIMARY KEY (session_id, model, billing_provider, billing_base_url, billing_mode, task))') or {
		panic(err)
	}
	db.exec("INSERT INTO session_model_usage VALUES ('s1','gpt-5','','','','',2,100,10,3,1,4)") or {
		panic(err)
	}
	db.close()
	r := collect_hermes_usage_at(db_path)
	assert r.status == 'ok'
	assert r.provider == 'javi-hermes'
	assert r.account == 'unknown'
	assert r.input_tokens == 100
	assert r.output_tokens == 10
	assert r.sessions == 1
	assert r.api_calls == 2
	assert r.models == 'gpt-5:110'
	// Hermes state carries no official quota: never invented.
	assert !r.has_quota
	assert agent_usage_encode([r]).contains('"quota":"unknown"')
	missing := collect_hermes_usage_at(os.join_path(dir, 'nope.db'))
	assert missing.status == 'unavailable'
	assert !missing.has_tokens
}

fn test_collect_codex_usage_fixture() {
	dir := agent_usage_tmp('codex')
	defer {
		os.rmdir_all(dir) or {}
	}
	day := os.join_path(dir, '2026', '11', '13')
	os.mkdir_all(day) or { panic(err) }
	rollout := '{"timestamp":"2026-11-13T01:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":999,"output_tokens":999},"last_token_usage":{"input_tokens":40,"cached_input_tokens":5,"cache_write_input_tokens":1,"output_tokens":4,"reasoning_output_tokens":2}},"rate_limits":{"primary":{"used_percent":12.5,"window_minutes":300,"resets_at":1799999999},"credits":{"has_credits":true,"balance":"3.50"}}}}
{"timestamp":"2026-11-13T02:00:00Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":1999,"output_tokens":1999},"last_token_usage":{"input_tokens":10,"cached_input_tokens":0,"cache_write_input_tokens":0,"output_tokens":1,"reasoning_output_tokens":0}},"rate_limits":{"primary":{"used_percent":20.0,"window_minutes":300,"resets_at":1800000000},"credits":{"has_credits":true,"balance":"3.00"}}}}
{"timestamp":"2026-11-13T02:00:01Z","type":"response_item","payload":{"type":"message","content":"fixture-secret-should-never-appear"}}
'
	os.write_file(os.join_path(day, 'rollout-a.jsonl'), rollout) or { panic(err) }
	r := collect_codex_usage_at(dir)
	assert r.status == 'ok'
	// last_token_usage sums (40+10), never cumulative totals.
	assert r.input_tokens == 50
	assert r.output_tokens == 5
	assert r.cache_read_tokens == 5
	assert r.reasoning_tokens == 2
	assert r.sessions == 1
	assert r.api_calls == 2
	// Official quota only because Codex recorded it; latest wins.
	assert r.has_quota
	assert r.quota_resets_at_unix == 1800000000
	assert r.quota_window_minutes == 300
	assert r.balance == '3.00'
	assert r.recent_days == '2026-11-13:55'
	assert r.period_start == '2026-11-13T01:00:00Z'
	assert r.period_end == '2026-11-13T02:00:00Z'
	encoded := agent_usage_encode([r])
	assert !encoded.contains('fixture-secret-should-never-appear')
	assert !encoded.contains('cost')
	missing := collect_codex_usage_at(os.join_path(dir, 'nope'))
	assert missing.status == 'unavailable'
	assert !missing.has_tokens
	assert missing.errors.len > 0
}

fn test_daily_encode_caps_at_ninety_days() {
	mut daily := map[string]i64{}
	for i in 0 .. 100 {
		daily['2026-01-${(i % 28) + 1:02d}-${i:03d}'] = i64(i)
	}
	// 100 distinct keys sort lexicographically; only the last 90 stay.
	encoded := agent_usage_daily_encode(daily)
	assert encoded.split(',').len == 90
	assert agent_usage_daily_encode(map[string]i64{}) == ''
}

fn test_collect_claude_usage_fixture() {
	dir := agent_usage_tmp('claude')
	defer {
		os.rmdir_all(dir) or {}
	}
	cache := '{"firstSessionDate":"2026-09-01T00:00:00Z","lastComputedDate":"2026-11-10","totalSessions":7,"dailyModelTokens":[{"date":"2026-11-09","tokensByModel":{"model-a":100,"model-b":6}},{"date":"2026-11-10","tokensByModel":{"model-a":20}}],"modelUsage":{"model-a":{"inputTokens":100,"outputTokens":20,"cacheReadInputTokens":9,"cacheCreationInputTokens":2,"costUSD":0},"model-b":{"inputTokens":5,"outputTokens":1,"cacheReadInputTokens":0,"cacheCreationInputTokens":0,"costUSD":0}}}'
	os.write_file(os.join_path(dir, 'stats-cache.json'), cache) or { panic(err) }
	r := collect_claude_usage_at(dir)
	assert r.status == 'ok'
	assert r.input_tokens == 105
	assert r.output_tokens == 21
	assert r.cache_read_tokens == 9
	assert r.cache_write_tokens == 2
	assert r.sessions == 7
	assert r.models == 'model-a:120,model-b:6'
	assert r.recent_days == '2026-11-09:106,2026-11-10:20'
	assert !r.has_quota
	assert !agent_usage_encode([r]).contains('costUSD')
	bad_dir := agent_usage_tmp('claude-bad')
	defer {
		os.rmdir_all(bad_dir) or {}
	}
	os.write_file(os.join_path(bad_dir, 'stats-cache.json'), 'not json') or { panic(err) }
	bad := collect_claude_usage_at(bad_dir)
	assert bad.status == 'error'
	assert !bad.has_tokens
}

fn test_collect_muse_usage_fixture() {
	dir := agent_usage_tmp('muse')
	defer {
		os.rmdir_all(dir) or {}
	}
	sess := os.join_path(dir, '2026', '11', '13', 'abc')
	os.mkdir_all(sess) or { panic(err) }
	line := '{"record_type":"event","payload_type":"runtime.session","recorded_at":1794462645250044,"payload":{"event":{"record":{"usage_id":"u1","owner":{"session_id":"s1"},"quantity":{"cached_tokens":3,"input_tokens":30,"output_tokens":6,"reasoning_tokens":1,"reported":true}}}}}'
	line2 := '{"record_type":"event","payload_type":"runtime.session","recorded_at":1794462645250045,"payload":{"event":{"record":{"usage_id":"u2","owner":{"session_id":"s1"},"quantity":{"cached_tokens":0,"input_tokens":10,"output_tokens":2,"reasoning_tokens":0,"reported":true}}}}}'
	// u1 duplicated (copied into a subagent log) must count once.
	os.write_file(os.join_path(sess, 'session.jsonl'), line + '\n' + line2 + '\n' + line +
		'\n') or { panic(err) }
	r := collect_muse_usage_at(dir)
	assert r.status == 'ok'
	assert r.input_tokens == 40
	assert r.output_tokens == 8
	assert r.cache_read_tokens == 3
	assert r.sessions == 1
	assert r.api_calls == 2
	// recorded_at (µs) buckets deduped usage by UTC day.
	assert r.recent_days == '2026-11-12:48'
	// Muse quota needs its key endpoint + credential: never probed here.
	assert !r.has_quota
	missing := collect_muse_usage_at(os.join_path(dir, 'nope'))
	assert missing.status == 'unavailable'
}

fn test_collect_opencode_usage_fixture() {
	dir := agent_usage_tmp('opencode')
	defer {
		os.rmdir_all(dir) or {}
	}
	db_path := os.join_path(dir, 'opencode.db')
	mut db := sqlite.connect(db_path) or { panic(err) }
	db.exec('CREATE TABLE session (id TEXT, cost REAL, tokens_input INTEGER, tokens_output INTEGER, tokens_reasoning INTEGER, tokens_cache_read INTEGER, tokens_cache_write INTEGER, time_created INTEGER)') or {
		panic(err)
	}
	db.exec("INSERT INTO session VALUES ('a', 9.99, 100, 10, 1, 4, 2, 1794462645000)") or { panic(err) }
	db.exec("INSERT INTO session VALUES ('b', 9.99, 50, 5, 0, 0, 0, 1794549045000)") or { panic(err) }
	db.close()
	r := collect_opencode_usage_at(db_path)
	assert r.status == 'ok'
	assert r.sessions == 2
	assert r.input_tokens == 150
	assert r.output_tokens == 15
	assert r.reasoning_tokens == 1
	assert r.cache_read_tokens == 4
	assert r.recent_days == '2026-11-12:110,2026-11-13:55'
	assert !agent_usage_encode([r]).contains('9.99')
	missing := collect_opencode_usage_at(os.join_path(dir, 'nope.db'))
	assert missing.status == 'unavailable'
	assert !missing.has_tokens
}

fn test_veasel_and_unknown_usage_ids_never_fall_through_to_opencode() {
	veasel := agent_usage_collect_opts('veasel', true)
	assert veasel.len == 1
	assert veasel[0].provider == 'veasel'
	assert veasel[0].status == 'unavailable'
	assert veasel[0].source == 'not-collected'
	assert !veasel[0].has_tokens
	assert veasel[0].sessions == -1
	assert veasel[0].errors.join(' ').contains('Hornero does not yet collect normalized Veasel usage')
	assert !agent_usage_render(veasel).ok

	unknown := agent_usage_collect_opts('not-an-agent', true)
	assert unknown.len == 1
	assert unknown[0].provider == 'not-an-agent'
	assert unknown[0].source == 'unsupported-provider'
	assert unknown[0].status == 'unavailable'
	assert !unknown[0].has_tokens
}

fn test_agent_usage_render_never_zeros_on_error() {
	mut err_rec := agent_usage_base('codex', 'codex-rollout-jsonl')
	err_rec.status = 'error'
	err_rec.errors << 'fixture failure'
	res := agent_usage_render([err_rec])
	assert !res.ok
	assert res.command == 'agent usage'
	assert res.data['schemaVersion'] == '2'
	assert res.data['usage.codex.inputTokens'] == 'unknown'
	assert res.data['usage.codex.quota'] == 'unknown'
	assert res.data['usage.codex.errors'] == 'fixture failure'
	assert !res.data['records'].contains('"inputTokens":0')
	mut ok_rec := agent_usage_base('muse', 'muse-session-jsonl')
	ok_rec.status = 'ok'
	ok_rec.has_tokens = true
	ok_rec.input_tokens = 3
	ok_rec.output_tokens = 1
	ok_rec.sessions = 1
	mixed := agent_usage_render([err_rec, ok_rec])
	assert mixed.ok
	assert mixed.data['providers'] == 'codex,muse'
	assert mixed.data['usage.muse.totalTokens'] == '4'
	assert 'records' in mixed.payload
	assert (mixed.payload['records'] or { json2.Any('') }) is []json2.Any
	assert (mixed.payload['count'] or { json2.Any(0) }).int() == 2
}

fn test_apply_muse_quota_fixture() {
	mut r := agent_usage_base_ex('muse', 'muse', 'Muse Code', 'muse-session-jsonl', 'local')
	r.status = 'ok'
	raw := '{"allowance":{"asOfMs":1795373575582,"source":"mint","tier":"Fixture Max","weekly":{"resetsAtMs":1795392000000,"usedPercent":42},"window":{"resetsAtMs":1795391373000,"usedPercent":7}},"hint":null,"reason":null,"schemaVersion":1}'
	assert agent_usage_apply_muse_quota(mut r, raw)
	assert r.has_quota
	assert r.windows.len == 2
	assert r.windows[0].used_percent == 7.0
	assert r.windows[1].used_percent == 42.0
	assert r.windows[1].window_minutes == 10080
	assert r.quota_used_percent == 7.0 // v1 legacy mirror = first window
	assert r.plan == 'Fixture Max'
	assert r.billing == 'subscription'
	enc := agent_usage_encode([r])
	assert enc.contains('"quotaWindows"')
	assert enc.contains('"schemaVersion":2')
	// No allowance: quota stays unknown, never zero-filled windows.
	mut r2 := agent_usage_base_ex('muse', 'muse', 'Muse Code', 'muse-session-jsonl', 'local')
	assert !agent_usage_apply_muse_quota(mut r2, '{"allowance":null,"reason":"signed-out"}')
	assert !r2.has_quota
	assert agent_usage_encode([r2]).contains('"quota":"unknown"')
	assert !agent_usage_encode([r2]).contains('quotaWindows')
}

fn test_apply_claude_quota_fixture() {
	mut r := agent_usage_base_ex('claude-code', 'claude-code', 'Claude Code', 'claude-stats-cache', 'local')
	r.status = 'ok'
	raw := '{"five_hour":{"utilization":12.5,"resets_at":"2026-11-22T19:00:00+00:00"},"seven_day":{"utilization":88,"resets_at":"2026-11-29T19:00:00+00:00"},"limits":[{"kind":"weekly_scoped","percent":3,"resets_at":"2026-11-29T19:00:00+00:00","scope":{"model":{"display_name":"Fable"}}}]}'
	assert agent_usage_apply_claude_quota(mut r, raw)
	assert r.windows.len == 3
	assert r.windows[0].label == '5-hour'
	assert r.windows[0].window_minutes == 300
	// Utilization is already a percentage: 12.5 stays 12.5, never 1250.
	assert r.windows[0].used_percent == 12.5
	assert r.windows[2].label == 'Fable weekly'
	assert agent_usage_claude_plan_label('max', 'default_claude_max_5x') == 'Max 5x'
	assert agent_usage_claude_plan_label('team', 'default_claude_max_5x') == 'Team 5x'
	assert agent_usage_claude_plan_label('pro', '') == 'Pro'
	mut empty := agent_usage_base_ex('claude-code', 'claude-code', 'Claude Code', 'x', 'local')
	assert !agent_usage_apply_claude_quota(mut empty, '{"five_hour":null}')
	assert !empty.has_quota
}

fn test_apply_cursor_usage_fixture() {
	mut r := agent_usage_base_ex('cursor', 'cursor', 'Cursor', 'cursor-dashboard-rpc', 'account')
	period := '{"billingCycleStart":"1793400000000","billingCycleEnd":"1795994928000","planUsage":{"totalPercentUsed":25,"autoPercentUsed":10,"apiPercentUsed":40},"spendLimitUsage":{"individualLimit":20000,"individualRemaining":15000}}'
	plan := '{"planInfo":{"planName":"Pro+","includedUsagePeriod":"INCLUDED_USAGE_PERIOD_MONTHLY"}}'
	assert agent_usage_apply_cursor_usage(mut r, period, plan)
	assert r.status == 'ok'
	assert r.plan == 'Pro+'
	assert r.scope == 'account'
	assert r.windows.len == 4
	assert r.windows[0].used_percent == 25.0
	assert r.windows[3].id == 'on-demand'
	assert r.windows[3].used_percent == 25.0 // (20000-15000)/20000
	assert agent_usage_apply_cursor_events(mut r, '{"aggregations":[{"modelIntent":"gpt-5","inputTokens":"100","outputTokens":"20","cacheReadTokens":"5","cacheWriteTokens":"1"}]}')
	assert r.has_tokens
	assert r.input_tokens == 100
	assert r.models == 'gpt-5:120'
	mut bad := agent_usage_base_ex('cursor', 'cursor', 'Cursor', 'cursor-dashboard-rpc', 'account')
	assert !agent_usage_apply_cursor_usage(mut bad, '{"nope":true}', '')
	assert !bad.has_quota
}

fn test_quota_projection_strips_pii_preserves_absence_and_evicts_legacy_cache() {
	dir := agent_usage_tmp('quota-proj')
	saved_cache := os.getenv('XDG_CACHE_HOME')
	os.setenv('XDG_CACHE_HOME', dir, true)
	defer {
		if saved_cache.len == 0 {
			os.unsetenv('XDG_CACHE_HOME')
		} else {
			os.setenv('XDG_CACHE_HOME', saved_cache, true)
		}
		os.rmdir_all(dir) or {}
	}

	decoys := ['user@example.com', 'usr_123', 'Alice', 'SecretOrg', 'tok_secret', 'hello prompt',
		'secret transcript', '/home/user/private', '99.99', 'costUSD']

	// 1. Claude quota projection
	raw_claude := '{"email":"user@example.com","userId":"usr_123","userName":"Alice","organizationName":"SecretOrg","accessToken":"tok_secret","prompt":"hello prompt","transcript":"secret transcript","repoPath":"/home/user/private","costUSD":99.99,"five_hour":{"utilization":12.5,"resets_at":"2026-11-22T19:00:00+00:00","extra":"usr_123"},"seven_day":{"utilization":88,"resets_at":"2026-11-29T19:00:00+00:00"},"limits":[{"kind":"weekly_scoped","percent":3,"resets_at":"2026-11-29T19:00:00+00:00","scope":{"model":{"display_name":"Fable","org":"SecretOrg"}}}]}'
	proj_claude := agent_usage_project_claude_quota(raw_claude) or { panic(err) }
	for d in decoys {
		assert !proj_claude.contains(d), 'claude projection leaked ${d}'
	}
	mut rc_raw := agent_usage_base_ex('claude-code', 'claude-code', 'Claude Code', 'claude-stats-cache',
		'local')
	mut rc_proj := agent_usage_base_ex('claude-code', 'claude-code', 'Claude Code', 'claude-stats-cache',
		'local')
	assert agent_usage_apply_claude_quota(mut rc_raw, raw_claude)
	assert agent_usage_apply_claude_quota(mut rc_proj, proj_claude)
	assert rc_proj.windows == rc_raw.windows

	// 2. Cursor period projection (preserves absent optional keys!)
	raw_cursor_period := '{"email":"user@example.com","userId":"usr_123","billingCycleStart":"1793400000000","billingCycleEnd":"1795994928000","planUsage":{"totalPercentUsed":25,"organizationName":"SecretOrg"},"spendLimitUsage":{"individualLimit":20000,"individualRemaining":15000,"costUSD":99.99}}'
	proj_cursor_period := agent_usage_project_cursor_period(raw_cursor_period) or { panic(err) }
	for d in decoys {
		assert !proj_cursor_period.contains(d), 'cursor period projection leaked ${d}'
	}
	assert !proj_cursor_period.contains('autoPercentUsed')
	assert !proj_cursor_period.contains('apiPercentUsed')
	assert !proj_cursor_period.contains('individualUsed')

	raw_cursor_plan := '{"userName":"Alice","accessToken":"tok_secret","planInfo":{"planName":"Pro+","includedUsagePeriod":"INCLUDED_USAGE_PERIOD_MONTHLY","email":"user@example.com"}}'
	proj_cursor_plan := agent_usage_project_cursor_plan(raw_cursor_plan) or { panic(err) }
	for d in decoys {
		assert !proj_cursor_plan.contains(d), 'cursor plan projection leaked ${d}'
	}

	mut cur_raw := agent_usage_base_ex('cursor', 'cursor', 'Cursor', 'cursor-dashboard-rpc',
		'account')
	mut cur_proj := agent_usage_base_ex('cursor', 'cursor', 'Cursor', 'cursor-dashboard-rpc',
		'account')
	assert agent_usage_apply_cursor_usage(mut cur_raw, raw_cursor_period, raw_cursor_plan)
	assert agent_usage_apply_cursor_usage(mut cur_proj, proj_cursor_period, proj_cursor_plan)
	assert cur_proj.plan == cur_raw.plan
	assert cur_proj.windows == cur_raw.windows

	// 3. Cursor events projection
	raw_cursor_events := '{"prompt":"hello prompt","transcript":"secret transcript","repoPath":"/home/user/private","aggregations":[{"modelIntent":"gpt-5","inputTokens":"100","outputTokens":"20","cacheReadTokens":"5","cacheWriteTokens":"1","costUSD":99.99,"userId":"usr_123"}]}'
	proj_cursor_events := agent_usage_project_cursor_events(raw_cursor_events) or { panic(err) }
	for d in decoys {
		assert !proj_cursor_events.contains(d), 'cursor events projection leaked ${d}'
	}
	assert agent_usage_apply_cursor_events(mut cur_raw, raw_cursor_events)
	assert agent_usage_apply_cursor_events(mut cur_proj, proj_cursor_events)
	assert cur_proj.input_tokens == cur_raw.input_tokens
	assert cur_proj.output_tokens == cur_raw.output_tokens
	assert cur_proj.cache_read_tokens == cur_raw.cache_read_tokens
	assert cur_proj.cache_write_tokens == cur_raw.cache_write_tokens
	assert cur_proj.models == cur_raw.models

	// 4. Muse quota projection
	raw_muse := '{"email":"user@example.com","accessToken":"tok_secret","allowance":{"asOfMs":1795373575582,"tier":"Fixture Max","email":"user@example.com","window":{"resetsAtMs":1795391373000,"usedPercent":7}}}'
	proj_muse := agent_usage_project_muse_quota(raw_muse) or { panic(err) }
	for d in decoys {
		assert !proj_muse.contains(d), 'muse projection leaked ${d}'
	}
	assert !proj_muse.contains('weekly')
	mut rm_raw := agent_usage_base_ex('muse', 'muse', 'Muse Code', 'muse-session-jsonl', 'local')
	mut rm_proj := agent_usage_base_ex('muse', 'muse', 'Muse Code', 'muse-session-jsonl',
		'local')
	assert agent_usage_apply_muse_quota(mut rm_raw, raw_muse)
	assert agent_usage_apply_muse_quota(mut rm_proj, proj_muse)
	assert rm_proj.plan == rm_raw.plan
	assert rm_proj.windows == rm_raw.windows

	// 5. Cache envelope v2, 0700/0600 perms, and stale v1 eviction.
	agent_usage_quota_cache_write('claude-proj-test', proj_claude)
	cache_dir := agent_usage_quota_cache_dir()
	cache_file := os.join_path(cache_dir, 'claude-proj-test.json')
	assert (os.stat(cache_dir) or { panic(err) }).mode & 0o777 == 0o700
	assert (os.stat(cache_file) or { panic(err) }).mode & 0o777 == 0o600
	cache_raw := os.read_file(cache_file) or { panic(err) }
	for d in decoys {
		assert !cache_raw.contains(d), 'cache file leaked ${d}'
	}
	env_any := json2.decode[json2.Any](cache_raw) or { panic(err) }
	env_map := agent_usage_map(env_any)
	assert agent_usage_i64(env_map, 'cacheVersion') == 2
	assert agent_usage_i64(env_map, 'fetchedAtUnix') > 0
	got_payload, got_fetched := agent_usage_quota_cache_read('claude-proj-test')
	assert got_fetched > 0
	assert got_payload == proj_claude

	// Stale unversioned cache file must be rejected AND unlinked on read.
	stale_file := os.join_path(cache_dir, 'stale-legacy.json')
	os.write_file(stale_file, '{"fetchedAtUnix":9999999999,"payload":"{\\"email\\":\\"user@example.com\\"}"}') or {
		panic(err)
	}
	stale_payload, stale_fetched := agent_usage_quota_cache_read('stale-legacy')
	assert stale_payload == ''
	assert stale_fetched == 0
	assert !os.exists(stale_file)
}

fn test_collect_evicts_stale_non_v2_cache_directory_wide() {
	dir := agent_usage_tmp('quota-sweep')
	env_keys := ['HOME', 'XDG_CACHE_HOME', 'XDG_DATA_HOME', 'XDG_CONFIG_HOME', 'XDG_STATE_HOME',
		'HERMES_HOME', 'CODEX_HOME', 'CLAUDE_CONFIG_DIR', 'MUSE_DATA_DIR', 'OPENCODE_DB',
		'CURSOR_STATE_DB', 'HORNERO_AGENT_USAGE_OFFLINE', 'PATH']
	mut saved := map[string]string{}
	for k in env_keys {
		saved[k] = os.getenv(k)
	}
	os.mkdir_all(os.join_path(dir, 'home')) or { panic(err) }
	os.mkdir_all(os.join_path(dir, 'empty-bin')) or { panic(err) }
	os.setenv('HOME', os.join_path(dir, 'home'), true)
	os.setenv('XDG_CACHE_HOME', os.join_path(dir, 'cache'), true)
	os.setenv('XDG_DATA_HOME', os.join_path(dir, 'data'), true)
	os.setenv('XDG_CONFIG_HOME', os.join_path(dir, 'config'), true)
	os.setenv('XDG_STATE_HOME', os.join_path(dir, 'state'), true)
	os.setenv('HERMES_HOME', os.join_path(dir, 'hermes'), true)
	os.setenv('CODEX_HOME', os.join_path(dir, 'codex'), true)
	os.setenv('CLAUDE_CONFIG_DIR', os.join_path(dir, 'claude'), true)
	os.setenv('MUSE_DATA_DIR', os.join_path(dir, 'muse'), true)
	os.setenv('OPENCODE_DB', os.join_path(dir, 'opencode.db'), true)
	os.setenv('CURSOR_STATE_DB', os.join_path(dir, 'cursor.vscdb'), true)
	os.setenv('PATH', os.join_path(dir, 'empty-bin'), true)
	os.unsetenv('HORNERO_AGENT_USAGE_OFFLINE')
	defer {
		for k in env_keys {
			if saved[k].len == 0 {
				os.unsetenv(k)
			} else {
				os.setenv(k, saved[k], true)
			}
		}
		os.rmdir_all(dir) or {}
	}

	// Seed a valid v2 cache file and several mismatched / unversioned / corrupt / symlink entries
	// with NO credentials, DB, or `muse` binary present.
	agent_usage_quota_cache_write('valid-v2-entry', '{"five_hour":{"utilization":12.5}}')
	cache_dir := agent_usage_quota_cache_dir()
	valid_file := os.join_path(cache_dir, 'valid-v2-entry.json')
	stale_unversioned := os.join_path(cache_dir, 'claude-usage-deadbeef.json')
	stale_v1 := os.join_path(cache_dir, 'cursor-period-11223344.json')
	stale_bad_type := os.join_path(cache_dir, 'muse-usage-badtype.json')
	stale_corrupt := os.join_path(cache_dir, 'corrupt-entry.json')
	stale_unreadable := os.join_path(cache_dir, 'unreadable-entry.json')
	outside_target := os.join_path(dir, 'outside-keep.txt')
	stale_symlink := os.join_path(cache_dir, 'symlink-entry.json')

	os.write_file(stale_unversioned, '{"fetchedAtUnix":9999999999,"payload":"{\\"email\\":\\"leak@example.com\\",\\"prompt\\":\\"secret-prompt\\"}"}') or {
		panic(err)
	}
	os.write_file(stale_v1, '{"cacheVersion":1,"fetchedAtUnix":9999999999,"payload":"{\\"email\\":\\"leak@example.com\\"}"}') or {
		panic(err)
	}
	os.write_file(stale_bad_type, '{"cacheVersion":"2","fetchedAtUnix":9999999999,"payload":"{}"}') or {
		panic(err)
	}
	os.write_file(stale_corrupt, '{not-json') or { panic(err) }
	os.write_file(stale_unreadable, '{"cacheVersion":2,"fetchedAtUnix":9999999999,"payload":"{}"}') or {
		panic(err)
	}
	os.chmod(stale_unreadable, 0o000) or { panic(err) }
	os.write_file(outside_target, 'keep-me') or { panic(err) }
	os.symlink(outside_target, stale_symlink) or { panic(err) }

	// 1. Single-provider collection with absent credentials must sweep directory-wide.
	claude_recs := agent_usage_collect_opts('claude-code', false)
	assert claude_recs.len == 1
	assert !os.exists(stale_unversioned)
	assert !os.exists(stale_v1)
	assert !os.exists(stale_bad_type)
	assert !os.exists(stale_corrupt)
	assert !os.exists(stale_unreadable)
	assert !os.exists(stale_symlink) && !os.is_link(stale_symlink)
	assert os.exists(outside_target)
	assert os.exists(valid_file)

	// 2. Full multi-provider collection with absent credentials/DB must sweep mismatched files.
	os.write_file(stale_unversioned, '{"fetchedAtUnix":9999999999,"payload":"{\\"email\\":\\"leak@example.com\\",\\"prompt\\":\\"secret-prompt\\"}"}') or {
		panic(err)
	}
	all_recs := agent_usage_collect_opts('', false)
	assert all_recs.len > 0
	assert !os.exists(stale_unversioned)
	assert os.exists(valid_file)
	encoded := agent_usage_encode(all_recs)
	assert !encoded.contains('leak@example.com')
	assert !encoded.contains('secret-prompt')

	// 3. CLI result path (including records-cache-hit path) must also sweep mismatched stale files.
	_ = agent_usage_result_opts('', false)
	stale_on_hit := os.join_path(cache_dir, 'claude-usage-feedface.json')
	os.write_file(stale_on_hit, '{"fetchedAtUnix":9999999999,"payload":"{\\"email\\":\\"leak@example.com\\"}"}') or {
		panic(err)
	}
	_ = agent_usage_result_opts('', false)
	assert !os.exists(stale_on_hit)
	assert os.exists(valid_file)
}
