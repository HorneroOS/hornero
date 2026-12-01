module hornero_core

import crypto.sha256
import db.sqlite
import net.http
import os
import time
import x.json2

// Provider quota probes for the normalized usage contract (schema
// v2, credential scope B). Each probe is isolated: it only ever
// fills quota windows, plan, billing and auth status on its own
// record, and every failure degrades to quota-unknown plus a plain
// `note` — local usage is never discarded and no figure is invented.
//
// What each probe is allowed to touch (nothing else):
// - Muse Code: runs Muse's own first-party `muse usage --json`
//   (no model turn, no credential read by Hornero).
// - Claude Code: reads the access token Muse itself stored
//   in `.credentials.json`, in memory only, and asks Anthropic's
//   OAuth usage endpoint about that account. The token is never
//   printed, logged, cached, refreshed, or sent anywhere else.
// - Cursor: reads the sign-in token from the Cursor editor's state
//   database, in memory only, and calls the same dashboard RPCs the
//   Cursor CLI calls (undocumented upstream; handled fail-closed).
//
// Cached payloads under the XDG cache contain provider usage JSON
// only — never tokens — in a user-private directory.

struct AgentUsageHttp {
	status int
	body   string
	failed bool
}

// agent_usage_http performs one bounded JSON request. Errors are
// reported generically so no transport detail can leak a header.
fn agent_usage_http(method http.Method, url string, body string, headers map[string]string) AgentUsageHttp {
	mut req := http.Request{
		method:       method
		url:          url
		data:         body
		read_timeout: 20 * time.second
	}
	req.header = http.new_custom_header_from_map(headers) or {
		return AgentUsageHttp{ failed: true }
	}
	resp := req.do() or { return AgentUsageHttp{ failed: true } }
	if resp.body.len > 8 * 1024 * 1024 {
		return AgentUsageHttp{ failed: true }
	}
	return AgentUsageHttp{
		status: resp.status_code
		body:   resp.body
	}
}

// Cache identity: every cached payload is bound to the source that
// produced it, so switching an account (another CLAUDE_CONFIG_DIR, a
// re-login, a different Cursor state DB) can never attach one
// account's quota to another's record. The fingerprint is stat-only
// (path + mtime + size of the sign-in store) — no credential content
// is read to compute it, and no secret enters a cache key.
fn agent_usage_stat_fp(path string) string {
	if !os.exists(path) {
		return '${path}:missing'
	}
	st := os.stat(path) or { return '${path}:unstatable' }
	return '${path}:${st.mtime}:${st.size}'
}

fn agent_usage_fp(parts []string) string {
	return sha256.hexhash(parts.join('|'))[..16]
}

fn agent_usage_claude_cache_name() string {
	cred := os.join_path(agent_usage_claude_dir(), '.credentials.json')
	return 'claude-usage-${agent_usage_fp([agent_usage_stat_fp(cred)])}'
}

fn agent_usage_muse_cache_name() string {
	return 'muse-usage-${agent_usage_fp([agent_usage_muse_sessions(), find_on_path('muse')])}'
}

fn agent_usage_cursor_cache_name(kind string) string {
	return 'cursor-${kind}-${agent_usage_fp([agent_usage_stat_fp(agent_usage_cursor_db())])}'
}

fn agent_usage_source_fingerprint() string {
	codex_env := os.getenv('CODEX_HOME')
	codex_home := if codex_env.len > 0 { codex_env } else { os.join_path(os.home_dir(), '.codex') }
	return agent_usage_fp([
		agent_usage_stat_fp(os.join_path(agent_usage_claude_dir(), '.credentials.json')),
		agent_usage_stat_fp(agent_usage_cursor_db()),
		agent_usage_stat_fp(os.join_path(codex_home, 'auth.json')),
		agent_usage_muse_sessions(),
	])
}

fn agent_usage_quota_cache_dir() string {
	return os.join_path(resolve_paths().cache_dir, 'hornero', 'agent-usage')
}

const agent_usage_quota_cache_schema_version = 2

struct ClaudeQuotaWindowProjection {
	utilization f64
	resets_at   string
}

struct ClaudeScopedLimitProjection {
	kind       string
	percent    f64
	resets_at  string
	model_name string
}

struct CursorPlanInfoProjection {
	plan_name               string
	included_usage_period   string
	included_usage_resets_s i64
}

struct CursorAggRowProjection {
	model_intent       string
	input_tokens       i64
	output_tokens      i64
	cache_read_tokens  i64
	cache_write_tokens i64
}

// agent_usage_quota_cache_is_v2 decodes raw cache JSON and returns
// (payload, fetchedAtUnix, valid) iff cacheVersion == 2.
fn agent_usage_quota_cache_is_v2(raw string) (string, i64, bool) {
	decoded := json2.decode[json2.Any](raw) or { return '', 0, false }
	if decoded !is map[string]json2.Any {
		return '', 0, false
	}
	root := agent_usage_map(decoded)
	cv := root['cacheVersion'] or { return '', 0, false }
	// json2 decodes JSON numbers as f64; a string "2" must not pass
	// (Any.i64() would happily parse it), so require a numeric type.
	if cv !is f64 && cv !is i64 && cv !is int {
		return '', 0, false
	}
	if cv is f64 && cv != i64(cv) {
		return '', 0, false
	}
	if agent_usage_i64(root, 'cacheVersion') != agent_usage_quota_cache_schema_version {
		return '', 0, false
	}
	return json_str(root, 'payload'), agent_usage_i64(root, 'fetchedAtUnix'), true
}

// agent_usage_quota_cache_sweep removes any .json entry under
// agent_usage_quota_cache_dir() that is not a valid schema-v2 cache
// envelope (symlinks, non-regular files, unreadable/oversized files,
// invalid JSON, or missing/mismatched cacheVersion).
fn agent_usage_quota_cache_sweep() {
	dir := agent_usage_quota_cache_dir()
	if os.is_link(dir) || !os.is_dir(dir) {
		return
	}
	entries := os.ls(dir) or { return }
	for entry in entries {
		if !entry.ends_with('.json') {
			continue
		}
		path := os.join_path(dir, entry)
		if os.is_link(path) || !os.is_file(path) {
			os.rm(path) or {}
			continue
		}
		if os.file_size(path) > 8 * 1024 * 1024 {
			os.rm(path) or {}
			continue
		}
		raw := os.read_file(path) or {
			os.rm(path) or {}
			continue
		}
		_, _, valid := agent_usage_quota_cache_is_v2(raw)
		if !valid {
			os.rm(path) or {}
		}
	}
}

// agent_usage_quota_cache_read returns (payload, fetchedAtUnix).
// Legacy unversioned or mismatched-version cache files are unlinked
// immediately so pre-projection raw payloads cannot linger on disk.
fn agent_usage_quota_cache_read(name string) (string, i64) {
	agent_usage_quota_cache_sweep()
	path := os.join_path(agent_usage_quota_cache_dir(), '${name}.json')
	if !os.exists(path) && !os.is_link(path) {
		return '', 0
	}
	if os.is_link(path) || !os.is_file(path) {
		os.rm(path) or {}
		return '', 0
	}
	raw := os.read_file(path) or {
		os.rm(path) or {}
		return '', 0
	}
	payload, fetched, valid := agent_usage_quota_cache_is_v2(raw)
	if !valid {
		os.rm(path) or {}
		return '', 0
	}
	return payload, fetched
}

fn agent_usage_quota_cache_write(name string, payload string) {
	dir := agent_usage_quota_cache_dir()
	os.mkdir_all(dir) or { return }
	os.chmod(dir, 0o700) or {}
	mut m := map[string]json2.Any{}
	m['cacheVersion'] = json2.Any(agent_usage_quota_cache_schema_version)
	m['fetchedAtUnix'] = json2.Any(time.now().unix())
	m['payload'] = payload
	path := os.join_path(dir, '${name}.json')
	os.write_file(path, json2.encode(m, escape_unicode: true)) or { return }
	os.chmod(path, 0o600) or {}
}

// --- whole-result cache: one collection for every UI surface ---

fn agent_usage_records_cache_name(id string) string {
	return 'records-${if id.len > 0 { id } else { 'all' }}-${agent_usage_source_fingerprint()}'
}

fn agent_usage_records_cache_store(id string, res CommandResult) {
	agent_usage_quota_cache_sweep()
	mut data := map[string]json2.Any{}
	for k, v in res.data {
		data[k] = v
	}
	mut m := map[string]json2.Any{}
	m['ok'] = json2.Any(res.ok)
	m['message'] = res.message
	m['data'] = json2.Any(data)
	agent_usage_quota_cache_write(agent_usage_records_cache_name(id),
		json2.encode(m, escape_unicode: true))
}

fn agent_usage_records_cache_hit(id string) ?CommandResult {
	agent_usage_quota_cache_sweep()
	payload, fetched := agent_usage_quota_cache_read(agent_usage_records_cache_name(id))
	if payload.len == 0 || time.now().unix() - fetched >= agent_usage_records_cache_ttl_sec {
		return none
	}
	decoded := json2.decode[json2.Any](payload) or { return none }
	root := agent_usage_map(decoded)
	data_any := agent_usage_child(root, 'data')
	if json_str(data_any, 'schemaVersion') != agent_usage_schema_version.str() {
		return none
	}
	mut data := map[string]string{}
	for k, v in data_any {
		data[k] = v.str()
	}
	ok_any := root['ok'] or { json2.Any(false) }
	return CommandResult{
		command: 'agent usage'
		ok:      ok_any is bool && ok_any as bool
		message: json_str(root, 'message')
		data:    data
	}
}

// agent_usage_parse_iso converts a provider RFC3339 timestamp to
// unix seconds; unparseable or empty values stay unknown (0).
fn agent_usage_parse_iso(s string) i64 {
	if s.len == 0 {
		return 0
	}
	t := time.parse_rfc3339(s) or { return 0 }
	return t.unix()
}

fn agent_usage_f64(m map[string]json2.Any, key string) f64 {
	if key in m {
		return m[key].f64()
	}
	return 0
}

// agent_usage_ms reads an epoch that may arrive as milliseconds or
// seconds, as a number or a string (Connect JSON writes i64 as str).
fn agent_usage_ms(m map[string]json2.Any, key string) i64 {
	mut v := agent_usage_i64(m, key)
	if v == 0 {
		v = json_str(m, key).i64()
	}
	if v > 100_000_000_000 {
		return v / 1000
	}
	return v
}

// --- Muse Code quota: first-party `muse usage --json` ---

pub fn agent_usage_project_muse_quota(raw string) !string {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid Muse usage JSON') }
	root := agent_usage_map(decoded)
	allowance := agent_usage_child(root, 'allowance')
	if allowance.len == 0 {
		return error('no Muse allowance to project')
	}
	mut allow_out := map[string]json2.Any{}
	tier := json_str(allowance, 'tier')
	if tier.len > 0 {
		allow_out['tier'] = tier
	}
	as_of := agent_usage_ms(allowance, 'asOfMs')
	if as_of > 0 {
		allow_out['asOfMs'] = json2.Any(as_of)
	}
	mut win_count := 0
	for wkey in ['window', 'weekly'] {
		w := agent_usage_child(allowance, wkey)
		if 'usedPercent' in w {
			mut wm := map[string]json2.Any{}
			wm['usedPercent'] = json2.Any(agent_usage_f64(w, 'usedPercent'))
			resets := agent_usage_ms(w, 'resetsAtMs')
			if resets > 0 {
				wm['resetsAtMs'] = json2.Any(resets)
			}
			allow_out[wkey] = json2.Any(wm)
			win_count++
		}
	}
	if win_count == 0 {
		return error('no Muse quota windows to project')
	}
	mut out := map[string]json2.Any{}
	out['allowance'] = json2.Any(allow_out)
	return json2.encode(out, escape_unicode: true)
}

// agent_usage_apply_muse_quota maps one `muse usage --json` payload
// onto its record. Fixture-friendly: no process is spawned here.
pub fn agent_usage_apply_muse_quota(mut r AgentUsageRecord, raw string) bool {
	decoded := json2.decode[json2.Any](raw) or { return false }
	root := agent_usage_map(decoded)
	allowance := agent_usage_child(root, 'allowance')
	if allowance.len == 0 {
		reason := json_str(root, 'reason')
		r.note = if reason.len > 0 {
			'Muse quota unavailable (${reason}); local activity shown.'
		} else {
			'Muse quota unavailable; local activity shown.'
		}
		return false
	}
	mut wins := []AgentUsageWindow{}
	window := agent_usage_child(allowance, 'window')
	if 'usedPercent' in window {
		wins << AgentUsageWindow{
			id:             'window'
			label:          'Window'
			used_percent:   agent_usage_f64(window, 'usedPercent')
			window_minutes: -1
			resets_at_unix: agent_usage_ms(window, 'resetsAtMs')
		}
	}
	weekly := agent_usage_child(allowance, 'weekly')
	if 'usedPercent' in weekly {
		wins << AgentUsageWindow{
			id:             'weekly'
			label:          'Weekly'
			used_percent:   agent_usage_f64(weekly, 'usedPercent')
			window_minutes: 10080
			resets_at_unix: agent_usage_ms(weekly, 'resetsAtMs')
		}
	}
	if wins.len == 0 {
		return false
	}
	r.windows = wins
	agent_usage_sync_legacy(mut r)
	tier := json_str(allowance, 'tier')
	if tier.len > 0 {
		r.plan = tier
		r.billing = 'subscription'
	}
	r.auth_status = 'signed-in'
	// A signed-in account with reported quota is a usable record even
	// before this machine has any local sessions.
	r.status = 'ok'
	as_of := agent_usage_ms(allowance, 'asOfMs')
	r.quota_at_unix = if as_of > 0 { as_of } else { time.now().unix() }
	return true
}

pub fn collect_muse_usage_full(force bool) AgentUsageRecord {
	agent_usage_quota_cache_sweep()
	mut r := collect_muse_usage_at(agent_usage_muse_sessions())
	bin := find_on_path('muse')
	if bin.len == 0 {
		if r.note.len == 0 {
			r.note = 'Quota unknown: the Muse executable was not found.'
		}
		return r
	}
	if !force {
		cached, fetched := agent_usage_quota_cache_read(agent_usage_muse_cache_name())
		if cached.len > 0 && time.now().unix() - fetched < agent_usage_quota_cache_ttl_sec {
			if agent_usage_apply_muse_quota(mut r, cached) {
				r.quota_at_unix = fetched
				return r
			}
		}
	}
	rep := run_exec(ExecSpec{
		prog:        bin
		args:        ['usage', '--json']
		timeout_sec: 20
	})
	if rep.ok && rep.output.len > 0 && agent_usage_apply_muse_quota(mut r, rep.output) {
		// Cache only projected quota fields for payloads that mapped to windows.
		if projected := agent_usage_project_muse_quota(rep.output) {
			agent_usage_quota_cache_write(agent_usage_muse_cache_name(), projected)
		}
		return r
	}
	cached, fetched := agent_usage_quota_cache_read(agent_usage_muse_cache_name())
	if cached.len > 0 && time.now().unix() - fetched < agent_usage_quota_stale_max_sec {
		if agent_usage_apply_muse_quota(mut r, cached) {
			r.quota_at_unix = fetched
			r.note = 'Showing the last known Muse quota; a fresh check failed.'
			return r
		}
	}
	if r.note.len == 0 {
		r.note = 'Muse quota could not be checked right now; local activity shown.'
	}
	return r
}

// --- Claude Code quota: Anthropic OAuth usage endpoint (scope B) ---

// agent_usage_claude_plan_label leads with the subscription the
// credentials name and qualifies it with the rate-limit multiplier,
// so Max 5x reads as itself and a Team seat is never passed as Max.
fn agent_usage_claude_plan_label(subscription string, tier string) string {
	mut plan := subscription
	if plan.len > 0 {
		plan = plan[0].ascii_str().to_upper() + plan[1..]
	}
	idx := tier.to_lower().index('max_') or { return plan }
	rest := tier.to_lower()[(idx + 4)..]
	mut mult := ''
	for ch in rest {
		if ch.is_digit() || ch == `x` {
			mult += ch.ascii_str()
		} else {
			break
		}
	}
	if mult.len < 2 || !mult.ends_with('x') {
		return plan
	}
	return '${if plan.len > 0 { plan } else { 'Max' }} ${mult}'
}

pub fn agent_usage_project_claude_quota(raw string) !string {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid Claude usage JSON') }
	root := agent_usage_map(decoded)
	mut out := map[string]json2.Any{}
	mut count := 0
	for key in ['five_hour', 'seven_day'] {
		bucket := agent_usage_child(root, key)
		if 'utilization' in bucket {
			win := ClaudeQuotaWindowProjection{
				utilization: agent_usage_f64(bucket, 'utilization')
				resets_at:   json_str(bucket, 'resets_at')
			}
			mut bm := map[string]json2.Any{}
			bm['utilization'] = json2.Any(win.utilization)
			if win.resets_at.len > 0 {
				bm['resets_at'] = win.resets_at
			}
			out[key] = json2.Any(bm)
			count++
		}
	}
	if limits_any := root['limits'] {
		if limits_any is []json2.Any {
			mut proj_limits := []ClaudeScopedLimitProjection{}
			for any_entry in limits_any {
				entry := agent_usage_map(any_entry)
				scope := agent_usage_child(entry, 'scope')
				model := agent_usage_child(scope, 'model')
				name := json_str(model, 'display_name')
				if name.len == 0 || 'percent' !in entry {
					continue
				}
				proj_limits << ClaudeScopedLimitProjection{
					kind:       json_str(entry, 'kind')
					percent:    agent_usage_f64(entry, 'percent')
					resets_at:  json_str(entry, 'resets_at')
					model_name: name
				}
			}
			if proj_limits.len > 0 {
				mut arr := []json2.Any{cap: proj_limits.len}
				for pl in proj_limits {
					mut em := map[string]json2.Any{}
					if pl.kind.len > 0 {
						em['kind'] = pl.kind
					}
					em['percent'] = json2.Any(pl.percent)
					if pl.resets_at.len > 0 {
						em['resets_at'] = pl.resets_at
					}
					mut mm := map[string]json2.Any{}
					mm['display_name'] = pl.model_name
					mut sm := map[string]json2.Any{}
					sm['model'] = json2.Any(mm)
					em['scope'] = json2.Any(sm)
					arr << json2.Any(em)
				}
				out['limits'] = json2.Any(arr)
				count += proj_limits.len
			}
		}
	}
	if count == 0 {
		return error('no Claude quota windows to project')
	}
	return json2.encode(out, escape_unicode: true)
}

// agent_usage_apply_claude_quota maps one OAuth usage payload. The
// endpoint reports percentages (0.6 means 0.6% used), matching what
// Claude Code's own /usage renders.
pub fn agent_usage_apply_claude_quota(mut r AgentUsageRecord, raw string) bool {
	decoded := json2.decode[json2.Any](raw) or { return false }
	root := agent_usage_map(decoded)
	mut wins := []AgentUsageWindow{}
	for spec in [['five_hour', 'session', '5-hour', '300'], ['seven_day', 'weekly', 'Weekly', '10080']] {
		bucket := agent_usage_child(root, spec[0])
		if 'utilization' in bucket {
			wins << AgentUsageWindow{
				id:             spec[1]
				label:          spec[2]
				used_percent:   agent_usage_f64(bucket, 'utilization')
				window_minutes: spec[3].i64()
				resets_at_unix: agent_usage_parse_iso(json_str(bucket, 'resets_at'))
			}
		}
	}
	// Model-scoped allowances only appear in the `limits` array.
	if 'limits' in root {
		if root['limits'] is []json2.Any {
			for any_entry in root['limits'] as []json2.Any {
				entry := agent_usage_map(any_entry)
				scope := agent_usage_child(entry, 'scope')
				model := agent_usage_child(scope, 'model')
				name := json_str(model, 'display_name')
				if name.len == 0 || 'percent' !in entry {
					continue
				}
				kind := json_str(entry, 'kind').to_lower()
				weekly := kind.contains('week') || kind.contains('day')
				wins << AgentUsageWindow{
					id:             'scoped-${name.to_lower()}'
					label:          if weekly { '${name} weekly' } else { name }
					used_percent:   agent_usage_f64(entry, 'percent')
					window_minutes: if weekly { i64(10080) } else { i64(-1) }
					resets_at_unix: agent_usage_parse_iso(json_str(entry, 'resets_at'))
				}
			}
		}
	}
	if wins.len == 0 {
		return false
	}
	r.windows = wins
	agent_usage_sync_legacy(mut r)
	r.auth_status = 'signed-in'
	r.status = 'ok'
	r.quota_at_unix = time.now().unix()
	return true
}

pub fn collect_claude_usage_full(force bool) AgentUsageRecord {
	agent_usage_quota_cache_sweep()
	dir := agent_usage_claude_dir()
	mut r := collect_claude_usage_at(dir)
	raw_cred := os.read_file(os.join_path(dir, '.credentials.json')) or {
		r.note = 'Quota unknown: no stored Claude Code sign-in. Local activity shown.'
		return r
	}
	decoded := json2.decode[json2.Any](raw_cred) or {
		r.note = 'Quota unknown: the stored Claude Code sign-in is unreadable.'
		return r
	}
	oauth := agent_usage_child(agent_usage_map(decoded), 'claudeAiOauth')
	token := json_str(oauth, 'accessToken')
	if token.len == 0 {
		r.auth_status = 'authorization-needed'
		r.note = 'Sign in with `claude auth login` to see subscription quota.'
		return r
	}
	// The stored sign-in names the plan even when its token lapsed;
	// keep it visible beside the authorization-needed state.
	stored_plan := agent_usage_claude_plan_label(json_str(oauth, 'subscriptionType'),
		json_str(oauth, 'rateLimitTier'))
	if stored_plan.len > 0 {
		r.plan = stored_plan
		r.billing = 'subscription'
	}
	expires_ms := agent_usage_i64(oauth, 'expiresAt')
	if expires_ms > 0 && expires_ms < time.now().unix() * 1000 {
		r.auth_status = 'authorization-needed'
		r.note = 'Claude Code sign-in expired; run `claude auth login`. Local activity shown.'
		return r
	}
	plan := stored_plan
	if plan.len > 0 {
		r.plan = plan
		r.billing = 'subscription'
		r.auth_status = 'signed-in'
	}
	if !force {
		cached, fetched := agent_usage_quota_cache_read(agent_usage_claude_cache_name())
		if cached.len > 0 && time.now().unix() - fetched < agent_usage_quota_cache_ttl_sec {
			if agent_usage_apply_claude_quota(mut r, cached) {
				r.quota_at_unix = fetched
				return r
			}
		}
	}
	resp := agent_usage_http(.get, 'https://api.anthropic.com/api/oauth/usage', '', {
		'Authorization':  'Bearer ${token}'
		'anthropic-beta': 'oauth-2025-04-20'
	})
	if !resp.failed && resp.status == 200 && agent_usage_apply_claude_quota(mut r, resp.body) {
		if projected := agent_usage_project_claude_quota(resp.body) {
			agent_usage_quota_cache_write(agent_usage_claude_cache_name(), projected)
		}
		return r
	}
	if resp.status == 401 || resp.status == 403 {
		r.auth_status = 'authorization-needed'
		r.note = 'Anthropic refused the stored sign-in; run `claude auth login`.'
		return r
	}
	cached, fetched := agent_usage_quota_cache_read(agent_usage_claude_cache_name())
	if cached.len > 0 && time.now().unix() - fetched < agent_usage_quota_stale_max_sec {
		if agent_usage_apply_claude_quota(mut r, cached) {
			r.quota_at_unix = fetched
			r.note = 'Showing the last known Claude quota; Anthropic did not answer just now.'
			return r
		}
	}
	r.note = if resp.status == 429 {
		'Anthropic rate-limited the quota check; try again shortly.'
	} else {
		'Claude quota could not be checked right now; local activity shown.'
	}
	return r
}

// --- Cursor: dashboard RPCs with the stored editor sign-in (B) ---

// agent_usage_cursor_state reads one non-secret-or-token value from
// the Cursor editor state DB. Only the access token and membership
// keys are ever queried; the token never leaves process memory.
fn agent_usage_cursor_state(db_path string, key string) string {
	mut db := sqlite.connect_full(db_path, [.readonly], '') or { return '' }
	defer {
		db.close()
	}
	safe_key := key.replace("'", "''")
	rows := db.exec("SELECT value FROM ItemTable WHERE key='${safe_key}'") or { return '' }
	if rows.len == 0 || rows[0].vals.len == 0 {
		return ''
	}
	return rows[0].vals[0]
}

fn agent_usage_cursor_call(token string, method string, body string) AgentUsageHttp {
	return agent_usage_http(.post, 'https://api2.cursor.sh/aiserver.v1.DashboardService/${method}',
		body, {
			'Content-Type':             'application/json'
			'Connect-Protocol-Version': '1'
			'Authorization':            'Bearer ${token}'
			'x-cursor-client-type':     'cli'
		})
}

pub fn agent_usage_project_cursor_period(raw string) !string {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid Cursor period JSON') }
	period := agent_usage_map(decoded)
	plan_usage := agent_usage_child(period, 'planUsage')
	if plan_usage.len == 0 {
		return error('no Cursor planUsage to project')
	}
	mut pu := map[string]json2.Any{}
	for k in ['totalPercentUsed', 'autoPercentUsed', 'apiPercentUsed'] {
		if k in plan_usage {
			pu[k] = json2.Any(agent_usage_f64(plan_usage, k))
		}
	}
	if pu.len == 0 {
		return error('no Cursor planUsage meters to project')
	}
	spend := agent_usage_child(period, 'spendLimitUsage')
	mut sp := map[string]json2.Any{}
	limit_cents := agent_usage_f64(spend, 'individualLimit')
	if limit_cents > 0 && ('individualUsed' in spend || 'individualRemaining' in spend) {
		sp['individualLimit'] = json2.Any(limit_cents)
		if 'individualUsed' in spend {
			sp['individualUsed'] = json2.Any(agent_usage_f64(spend, 'individualUsed'))
		}
		if 'individualRemaining' in spend {
			sp['individualRemaining'] = json2.Any(agent_usage_f64(spend, 'individualRemaining'))
		}
	}
	mut out := map[string]json2.Any{}
	start_s := agent_usage_ms(period, 'billingCycleStart')
	if start_s > 0 {
		out['billingCycleStart'] = json2.Any(start_s)
	}
	end_s := agent_usage_ms(period, 'billingCycleEnd')
	if end_s > 0 {
		out['billingCycleEnd'] = json2.Any(end_s)
	}
	out['planUsage'] = json2.Any(pu)
	if sp.len > 0 {
		out['spendLimitUsage'] = json2.Any(sp)
	}
	return json2.encode(out, escape_unicode: true)
}

pub fn agent_usage_project_cursor_plan(raw string) !string {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid Cursor plan JSON') }
	root := agent_usage_map(decoded)
	plan_info := agent_usage_child(root, 'planInfo')
	proj := CursorPlanInfoProjection{
		plan_name:               json_str(plan_info, 'planName')
		included_usage_period:   json_str(plan_info, 'includedUsagePeriod')
		included_usage_resets_s: agent_usage_ms(plan_info, 'includedUsageResetsAt')
	}
	mut pi := map[string]json2.Any{}
	if proj.plan_name.len > 0 {
		pi['planName'] = proj.plan_name
	}
	if proj.included_usage_period.len > 0 {
		pi['includedUsagePeriod'] = proj.included_usage_period
	}
	if proj.included_usage_resets_s > 0 {
		pi['includedUsageResetsAt'] = json2.Any(proj.included_usage_resets_s)
	}
	if pi.len == 0 {
		return error('no Cursor planInfo fields to project')
	}
	mut out := map[string]json2.Any{}
	out['planInfo'] = json2.Any(pi)
	return json2.encode(out, escape_unicode: true)
}

pub fn agent_usage_project_cursor_events(raw string) !string {
	decoded := json2.decode[json2.Any](raw) or { return error('invalid Cursor events JSON') }
	root := agent_usage_map(decoded)
	aggs_any := root['aggregations'] or { return error('no Cursor aggregations to project') }
	if aggs_any !is []json2.Any {
		return error('no Cursor aggregations to project')
	}
	mut rows := []CursorAggRowProjection{}
	mut has_any := false
	for any_row in aggs_any as []json2.Any {
		row := agent_usage_map(any_row)
		proj := CursorAggRowProjection{
			model_intent:       json_str(row, 'modelIntent')
			input_tokens:       agent_usage_i64(row, 'inputTokens')
			output_tokens:      agent_usage_i64(row, 'outputTokens')
			cache_read_tokens:  agent_usage_i64(row, 'cacheReadTokens')
			cache_write_tokens: agent_usage_i64(row, 'cacheWriteTokens')
		}
		if proj.model_intent.len == 0 && proj.input_tokens == 0 && proj.output_tokens == 0
			&& proj.cache_read_tokens == 0 && proj.cache_write_tokens == 0 {
			continue
		}
		if proj.model_intent.len > 0 || proj.input_tokens > 0 || proj.output_tokens > 0 {
			has_any = true
		}
		rows << proj
	}
	if rows.len == 0 || !has_any {
		return error('no Cursor event aggregations to project')
	}
	mut arr := []json2.Any{cap: rows.len}
	for row in rows {
		mut rm := map[string]json2.Any{}
		if row.model_intent.len > 0 {
			rm['modelIntent'] = row.model_intent
		}
		rm['inputTokens'] = json2.Any(row.input_tokens)
		rm['outputTokens'] = json2.Any(row.output_tokens)
		rm['cacheReadTokens'] = json2.Any(row.cache_read_tokens)
		rm['cacheWriteTokens'] = json2.Any(row.cache_write_tokens)
		arr << json2.Any(rm)
	}
	mut out := map[string]json2.Any{}
	out['aggregations'] = json2.Any(arr)
	return json2.encode(out, escape_unicode: true)
}

// agent_usage_apply_cursor_usage maps GetCurrentPeriodUsage (+ the
// planInfo object from GetPlanInfo). Cursor reports whole-percent
// meters itself; spend figures are never divided into an allowance.
pub fn agent_usage_apply_cursor_usage(mut r AgentUsageRecord, period_raw string, plan_raw string) bool {
	decoded := json2.decode[json2.Any](period_raw) or { return false }
	period := agent_usage_map(decoded)
	plan_usage := agent_usage_child(period, 'planUsage')
	if plan_usage.len == 0 {
		return false
	}
	mut plan_info := map[string]json2.Any{}
	if plan_raw.len > 0 {
		pd := json2.decode[json2.Any](plan_raw) or { json2.Any('') }
		plan_info = agent_usage_child(agent_usage_map(pd), 'planInfo')
	}
	billing_end := agent_usage_ms(period, 'billingCycleEnd')
	period_kind := json_str(plan_info, 'includedUsagePeriod').to_upper()
	weekly := period_kind == '2' || period_kind.contains('WEEKLY')
	mut window_name := 'Monthly'
	mut resets := billing_end
	mut minutes := i64(-1)
	if weekly {
		window_name = 'Weekly'
		minutes = 10080
		wr := agent_usage_ms(plan_info, 'includedUsageResetsAt')
		if wr > 0 {
			resets = wr
		}
	}
	mut wins := []AgentUsageWindow{}
	for spec in [['totalPercentUsed', 'included', 'Included total'],
		['autoPercentUsed', 'auto', 'Auto models'], ['apiPercentUsed', 'named', 'Named models']] {
		if spec[0] in plan_usage {
			wins << AgentUsageWindow{
				id:             spec[1]
				label:          '${spec[2]} · ${window_name}'
				used_percent:   agent_usage_f64(plan_usage, spec[0])
				window_minutes: minutes
				resets_at_unix: resets
			}
		}
	}
	spend := agent_usage_child(period, 'spendLimitUsage')
	limit_cents := agent_usage_f64(spend, 'individualLimit')
	if limit_cents > 0 && ('individualUsed' in spend || 'individualRemaining' in spend) {
		mut used_cents := agent_usage_f64(spend, 'individualUsed')
		if 'individualUsed' !in spend {
			used_cents = limit_cents - agent_usage_f64(spend, 'individualRemaining')
		}
		if used_cents >= 0 {
			wins << AgentUsageWindow{
				id:             'on-demand'
				label:          'On-demand · Monthly'
				used_percent:   used_cents / limit_cents * 100.0
				window_minutes: -1
				resets_at_unix: billing_end
			}
		}
	}
	if wins.len == 0 {
		return false
	}
	r.windows = wins
	agent_usage_sync_legacy(mut r)
	plan_name := json_str(plan_info, 'planName')
	if plan_name.len > 0 {
		r.plan = plan_name
	}
	r.billing = 'subscription'
	r.auth_status = 'signed-in'
	r.status = 'ok'
	r.measured_at_unix = time.now().unix()
	r.quota_at_unix = time.now().unix()
	return true
}

// agent_usage_apply_cursor_events sums one GetAggregatedUsageEvents
// reply (account-global token use for the asked range).
pub fn agent_usage_apply_cursor_events(mut r AgentUsageRecord, raw string) bool {
	decoded := json2.decode[json2.Any](raw) or { return false }
	root := agent_usage_map(decoded)
	if 'aggregations' !in root || root['aggregations'] !is []json2.Any {
		return false
	}
	mut by_model := map[string]i64{}
	for any_row in root['aggregations'] as []json2.Any {
		row := agent_usage_map(any_row)
		inp := agent_usage_i64(row, 'inputTokens')
		out := agent_usage_i64(row, 'outputTokens')
		r.input_tokens += inp
		r.output_tokens += out
		r.cache_read_tokens += agent_usage_i64(row, 'cacheReadTokens')
		r.cache_write_tokens += agent_usage_i64(row, 'cacheWriteTokens')
		model := json_str(row, 'modelIntent')
		if model.len > 0 {
			by_model[model] += inp + out
		}
	}
	if by_model.len == 0 && r.input_tokens == 0 && r.output_tokens == 0 {
		return false
	}
	r.has_tokens = true
	mut names := by_model.keys()
	names.sort()
	mut parts := []string{cap: names.len}
	for n in names {
		parts << '${n}:${by_model[n]}'
	}
	r.models = parts.join(',')
	return true
}

// agent_usage_cursor_activity attaches billing-cycle token activity,
// live when the dashboard answers and from the events cache when it
// does not — so quota-cache hits keep their activity instead of
// degrading to "no token activity reported" minutes later.
fn agent_usage_cursor_activity(mut r AgentUsageRecord, token string, period_raw string) {
	period := agent_usage_map(json2.decode[json2.Any](period_raw) or { json2.Any('') })
	start_ms := agent_usage_ms(period, 'billingCycleStart') * 1000
	end_ms := time.now().unix() * 1000
	if start_ms <= 0 || start_ms >= end_ms {
		return
	}
	events := agent_usage_cursor_call(token, 'GetAggregatedUsageEvents',
		'{"startDate":"${start_ms}","endDate":"${end_ms}"}')
	if !events.failed && events.status == 200 {
		if agent_usage_apply_cursor_events(mut r, events.body) {
			if projected := agent_usage_project_cursor_events(events.body) {
				agent_usage_quota_cache_write(agent_usage_cursor_cache_name('events'),
					projected)
			}
		}
		return
	}
	cached, fetched := agent_usage_quota_cache_read(agent_usage_cursor_cache_name('events'))
	if cached.len > 0 && time.now().unix() - fetched < agent_usage_quota_stale_max_sec {
		agent_usage_apply_cursor_events(mut r, cached)
	}
}

pub fn collect_cursor_usage(force bool) AgentUsageRecord {
	agent_usage_quota_cache_sweep()
	mut r := agent_usage_base_ex('cursor', 'cursor', 'Cursor', 'cursor-dashboard-rpc',
		'account')
	db_path := agent_usage_cursor_db()
	if !os.exists(db_path) && !os.is_dir(os.join_path(os.home_dir(), '.cursor')) {
		r.errors << 'Cursor is not installed or has never run on this machine.'
		return r
	}
	token := agent_usage_cursor_state(db_path, 'cursorAuth/accessToken')
	if token.len == 0 {
		r.auth_status = 'authorization-needed'
		r.errors << 'Sign in to the Cursor editor, or run `cursor-agent login`, to see Cursor usage.'
		return r
	}
	membership := agent_usage_cursor_state(db_path, 'cursorAuth/stripeMembershipType')
	if membership.len > 0 {
		r.plan = membership
		r.billing = 'subscription'
		r.auth_status = 'signed-in'
	}
	if !force {
		period, fetched := agent_usage_quota_cache_read(agent_usage_cursor_cache_name('period'))
		if period.len > 0 && time.now().unix() - fetched < agent_usage_quota_cache_ttl_sec {
			plan, _ := agent_usage_quota_cache_read(agent_usage_cursor_cache_name('plan'))
			if agent_usage_apply_cursor_usage(mut r, period, plan) {
				r.quota_at_unix = fetched
				r.measured_at_unix = fetched
				agent_usage_cursor_activity(mut r, token, period)
				return r
			}
		}
	}
	period_resp := agent_usage_cursor_call(token, 'GetCurrentPeriodUsage', '{}')
	if period_resp.status == 401 || period_resp.status == 403 {
		r.auth_status = 'authorization-needed'
		r.errors << 'Cursor refused the stored sign-in; sign in again in the editor.'
		return r
	}
	if period_resp.failed || period_resp.status != 200 {
		period, fetched := agent_usage_quota_cache_read(agent_usage_cursor_cache_name('period'))
		if period.len > 0 && time.now().unix() - fetched < agent_usage_quota_stale_max_sec {
			plan, _ := agent_usage_quota_cache_read(agent_usage_cursor_cache_name('plan'))
			if agent_usage_apply_cursor_usage(mut r, period, plan) {
				r.quota_at_unix = fetched
				r.measured_at_unix = fetched
				agent_usage_cursor_activity(mut r, token, period)
				r.note = 'Showing the last known Cursor usage; the dashboard did not answer just now.'
				return r
			}
		}
		r.status = 'error'
		r.errors << if period_resp.status == 429 {
			'Cursor rate-limited the usage check; try again shortly.'
		} else {
			"Cursor's dashboard could not be reached right now."
		}
		return r
	}
	plan_resp := agent_usage_cursor_call(token, 'GetPlanInfo', '{}')
	plan_raw := if !plan_resp.failed && plan_resp.status == 200 { plan_resp.body } else { '' }
	if !agent_usage_apply_cursor_usage(mut r, period_resp.body, plan_raw) {
		r.status = 'error'
		r.errors << "Cursor's dashboard sent usage in a form Hornero does not read yet."
		return r
	}
	// Cache only projected quota fields for payloads that mapped successfully.
	if projected_period := agent_usage_project_cursor_period(period_resp.body) {
		agent_usage_quota_cache_write(agent_usage_cursor_cache_name('period'), projected_period)
	}
	if plan_raw.len > 0 {
		if projected_plan := agent_usage_project_cursor_plan(plan_raw) {
			agent_usage_quota_cache_write(agent_usage_cursor_cache_name('plan'), projected_plan)
		}
	}
	agent_usage_cursor_activity(mut r, token, period_resp.body)
	return r
}
