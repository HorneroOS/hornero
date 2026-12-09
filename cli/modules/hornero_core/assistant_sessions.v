module hornero_core

import db.sqlite
import net.http
import os
import time
import x.json2

// --- Sessions (hornero#189) -------------------------------------------
// Hermes owns the real conversations; the gateway scopes continuity
// and per-channel memory with the X-Hermes-Session-Key header
// (advertised in /v1/capabilities as session_key_header). Hornero
// keeps only a small local registry of named keys so the panel and
// CLI can offer "New chat / switch chat" without inventing fake
// server-side sessions: the registry maps names to keys, Hermes
// owns everything behind them.

pub fn assistant_sessions_file() string {
	env := os.getenv('HORNERO_ASSISTANT_SESSIONS_FILE')
	if env.len > 0 {
		return env
	}
	return os.join_path(assistant_dir(), 'assistant-sessions.json')
}

pub struct AssistantSession {
pub:
	id        string
	title     string
	created   string
	mode      string // ask | agent | chat ('' = agent, legacy rows)
	workspace string // workspace id at creation ('' = legacy, unbound)
}

// assistant_session_effective_mode normalises a stored mode. The empty
// string is the documented legacy default (rows and callers from
// before hornero#414 carry no mode and keep Agent behaviour). Any
// other unrecognised value — a typo, a hand-edited registry, a mode
// from a newer client — fails closed to Ask, the least-privileged
// mode: it never escalates an approval and never runs tools.
pub fn assistant_session_effective_mode(mode string) string {
	if mode in ['ask', 'agent', 'chat'] {
		return mode
	}
	return if mode.len == 0 { 'agent' } else { 'ask' }
}

// assistant_mode_escalates reports whether a mode may surface an
// approval to the human. Ask and Chat never escalate: horneroctl
// denies the pending approval server-side instead.
pub fn assistant_mode_escalates(mode string) bool {
	return assistant_session_effective_mode(mode) == 'agent'
}

// assistant_mode_allows_tools reports whether a mode may execute
// tools at all. Only agent does: ask is read-only and chat has no
// machine authority (javi-secure-harness.md, hornero#414).
pub fn assistant_mode_allows_tools(mode string) bool {
	return assistant_mode_escalates(mode)
}

// assistant_resolve_ask_mode resolves the effective mode of one ask:
// an explicit --mode wins, else the selected session's stored mode,
// else the legacy default (agent), so callers that pass no --mode
// keep byte-identical behaviour (hornero#414).
pub fn assistant_resolve_ask_mode(explicit_mode string, session_id string) string {
	if explicit_mode.len > 0 {
		return assistant_session_effective_mode(explicit_mode)
	}
	return assistant_session_effective_mode(assistant_session_mode(session_id))
}

// assistant_tool_execution_attempted returns (true, tool) when the
// run's events show a tool lifecycle event (started/completed/failed
// or non-thinking progress). Thinking previews are not tools.
pub fn assistant_tool_execution_attempted(events []AssistantEvent) (bool, string) {
	for event in events {
		kind, text := assistant_event_trace(event)
		if kind == 'tool' {
			return true, text
		}
	}
	return false, ''
}

pub struct AssistantSessions {
pub mut:
	current  string
	sessions []AssistantSession
}

pub fn assistant_sessions_load() AssistantSessions {
	mut out := AssistantSessions{}
	raw := os.read_file(assistant_sessions_file()) or { return out }
	for line in raw.split_into_lines() {
		parts := line.split('\t')
		if parts.len == 2 && parts[0] == 'current' {
			out.current = parts[1]
		} else if parts.len in [4, 5, 6] && parts[0] == 'session' {
			out.sessions << AssistantSession{
				id:        parts[1]
				title:     parts[2]
				created:   parts[3]
				mode:      if parts.len >= 5 { parts[4] } else { 'agent' }
				workspace: if parts.len == 6 { parts[5] } else { '' }
			}
		}
	}
	return out
}

fn assistant_sessions_save(s AssistantSessions) ! {
	mut lines := []string{}
	if s.current.len > 0 {
		lines << 'current\t${s.current}'
	}
	for sess in s.sessions {
		lines << 'session\t${sess.id}\t${sess.title}\t${sess.created}\t${assistant_session_effective_mode(sess.mode)}\t${sess.workspace}'
	}
	os.mkdir_all(assistant_dir())!
	os.write_file(assistant_sessions_file(), lines.join('\n') + '\n')!
	os.chmod(assistant_sessions_file(), 0o600) or {}
}

// assistant_session_mode resolves the mode of a session id ('' when
// unknown; callers fail closed via assistant_session_effective_mode).
pub fn assistant_session_mode(id string) string {
	if id.len == 0 {
		return ''
	}
	s := assistant_sessions_load()
	for sess in s.sessions {
		if sess.id == id {
			return assistant_session_effective_mode(sess.mode)
		}
	}
	return ''
}

// assistant_session_key is the legacy gateway continuity key for a
// session id ('' when no session is selected — the gateway default
// applies). Workspace-bound sessions use the scoped key below; legacy
// rows keep this key so their Hermes conversations are not orphaned.
pub fn assistant_session_key(id string) string {
	if id.len == 0 {
		return ''
	}
	return 'hornero:${id}'
}

// assistant_session_workspace resolves the workspace a session was
// created in ('' for legacy or unknown sessions).
pub fn assistant_session_workspace(id string) string {
	s := assistant_sessions_load()
	for sess in s.sessions {
		if sess.id == id {
			return sess.workspace
		}
	}
	return ''
}

// assistant_session_continuity_key scopes the Hermes continuity key
// to the session's workspace, so a conversation (and the per-key
// memory Hermes attaches to it) cannot silently follow the user into
// an unrelated workspace. Unknown or legacy sessions keep the legacy
// key.
pub fn assistant_session_continuity_key(id string) string {
	if id.len == 0 {
		return ''
	}
	ws := assistant_session_workspace(id)
	if ws.len > 0 {
		return 'hornero:ws-${ws}:${id}'
	}
	return assistant_session_key(id)
}

// assistant_current_session_key resolves the key for ask: explicit
// id wins, else the registry's current session, else ''.
pub fn assistant_current_session_key(explicit string) string {
	if explicit.len > 0 {
		return assistant_session_continuity_key(explicit)
	}
	return assistant_session_continuity_key(assistant_sessions_load().current)
}

pub fn assistant_sessions_list_report() CommandResult {
	s := assistant_sessions_load()
	if s.sessions.len == 0 {
		return ok_result('assistant sessions', 'No Hornero chat sessions yet. Create one: horneroctl assistant sessions new "My chat". Hermes still owns the conversations; this registry only names the continuity keys.', {
			'count':   '0'
			'current': ''
		})
	}
	mut lines := []string{}
	for sess in s.sessions {
		mark := if sess.id == s.current { '*' } else { ' ' }
		ws := if sess.workspace.len > 0 { ' @${sess.workspace}' } else { '' }
		lines << '${mark} ${sess.id} — ${sess.title} [${assistant_session_effective_mode(sess.mode)}]${ws} (since ${sess.created})'
	}
	return ok_result('assistant sessions', lines.join('\n'), {
		'count':   '${s.sessions.len}'
		'current': s.current
		'ids':     s.sessions.map(it.id).join(',')
	})
}

pub fn assistant_sessions_new_report_mode(title string, mode string) CommandResult {
	effective := assistant_session_effective_mode(mode)

	clean := title.replace('\t', ' ').replace('\n', ' ').trim_space()
	if clean.len == 0 {
		return fail_result('assistant sessions', 'Missing chat title. Example: horneroctl assistant sessions new "Trip planning"')
	}
	mut s := assistant_sessions_load()
	id := 's${time.now().unix()}${s.sessions.len + 1}'
	workspace := assistant_workspace_active().id
	s.sessions << AssistantSession{
		id:        id
		title:     clean
		created:   time.now().format_ss()
		mode:      effective
		workspace: workspace
	}
	s.current = id
	assistant_sessions_save(s) or { return fail_result('assistant sessions', err.msg()) }
	return ok_result('assistant sessions', 'Created and selected ${effective} chat "${clean}" (${id}) in workspace ${workspace}. Hermes keeps the conversation under its workspace-scoped continuity key; only the name, mode and workspace live here.', {
		'id':        id
		'title':     clean
		'current':   id
		'mode':      effective
		'workspace': workspace
	})
}

pub fn assistant_sessions_new_report(title string) CommandResult {
	return assistant_sessions_new_report_mode(title, 'agent')
}

pub fn assistant_sessions_use_report(id string) CommandResult {
	mut s := assistant_sessions_load()
	for sess in s.sessions {
		if sess.id == id {
			s.current = id
			assistant_sessions_save(s) or { return fail_result('assistant sessions', err.msg()) }
			active_ws := assistant_workspace_active().id
			note := if sess.workspace.len > 0 && sess.workspace != active_ws {
				' It belongs to workspace ${sess.workspace} (active: ${active_ws}); its history stays scoped to ${sess.workspace}.'
			} else {
				''
			}
			return ok_result('assistant sessions', 'Selected chat "${sess.title}" (${id}).${note}', {
				'id':        id
				'current':   id
				'workspace': sess.workspace
			})
		}
	}
	return fail_result('assistant sessions', 'Unknown chat id: ${id}. List them: horneroctl assistant sessions list')
}

// assistant_models_report implements `assistant model list`:
// capability-negotiated against GET /v1/models; fails honestly when
// the gateway does not answer.
pub fn assistant_models_report() CommandResult {
	settings := assistant_load_settings()
	resp := assistant_http(settings, .get, '/v1/models', '') or {
		return fail_result('assistant model', 'Cannot reach the Hermes gateway at ${settings.endpoint}: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		return fail_result('assistant model', 'Hermes did not list models (HTTP ${resp.status_code}). Check: horneroctl assistant status')
	}
	decoded := json2.decode[json2.Any](resp.body) or {
		return fail_result('assistant model', 'Hermes returned an unreadable model list.')
	}
	if decoded !is map[string]json2.Any {
		return fail_result('assistant model', 'Hermes returned an unexpected model list.')
	}
	root := decoded.as_map()
	mut ids := []string{}
	if 'data' in root && root['data'] is []json2.Any {
		for item in root['data'] as []json2.Any {
			if item is map[string]json2.Any {
				m := item as map[string]json2.Any
				if 'id' in m && m['id'] is string {
					ids << m['id'].str()
				}
			}
		}
	}
	if ids.len == 0 {
		return fail_result('assistant model', 'Hermes reported no models.')
	}
	return ok_result('assistant model', 'Available models: ${ids.join(', ')}', {
		'models': ids.join(',')
		'model':  ids[0]
	})
}

// assistant_usage_report implements `assistant usage`: read-only token
// aggregates from Hermes' own state database
// (session_model_usage). Only totals are read — never prompts, message
// bodies, or credentials — and the database is only ever SELECTed from.
// Stable JSON data contract (for hornero-ai-usage): sessions, apiCalls,
// inputTokens, outputTokens, cacheReadTokens, cacheWriteTokens,
// reasoningTokens, totalTokens (= input+output), models ("name:tokens"
// joined by ","). No quota/limit/remaining field exists or is invented.
pub fn assistant_usage_report() CommandResult {
	hermes_home := os.getenv('HERMES_HOME')
	base := if hermes_home.len > 0 {
		hermes_home
	} else {
		os.join_path(os.home_dir(), '.hermes')
	}
	return assistant_usage_report_at(os.join_path(base, 'state.db'))
}

pub fn assistant_usage_report_at(db_path string) CommandResult {
	if !os.exists(db_path) {
		return fail_result('assistant usage', 'No Hermes state database at ${db_path}. Is Hermes installed?')
	}
	mut db := sqlite.connect_full(db_path, [.readonly], '') or {
		return fail_result('assistant usage', 'Cannot open Hermes state database: ${err.msg()}')
	}
	defer {
		db.close()
	}
	totals := db.exec('SELECT COUNT(DISTINCT session_id), COALESCE(SUM(api_call_count),0), COALESCE(SUM(input_tokens),0), COALESCE(SUM(output_tokens),0), COALESCE(SUM(cache_read_tokens),0), COALESCE(SUM(cache_write_tokens),0), COALESCE(SUM(reasoning_tokens),0) FROM session_model_usage') or {
		return fail_result('assistant usage', 'Hermes state has no usage table yet (no recorded runs?).')
	}
	if totals.len == 0 {
		return fail_result('assistant usage', 'Hermes state has no usage rows yet.')
	}
	t := totals[0].vals
	model_rows := db.exec('SELECT model, COALESCE(SUM(input_tokens),0) + COALESCE(SUM(output_tokens),0) FROM session_model_usage GROUP BY model ORDER BY 2 DESC') or {
		return fail_result('assistant usage', 'Cannot read per-model usage from Hermes state.')
	}
	mut models := []string{}
	for row in model_rows {
		models << '${row.vals[0]}:${row.vals[1]}'
	}
	input_tokens := t[2].i64()
	output_tokens := t[3].i64()
	return ok_result('assistant usage', 'Hermes token usage (all recorded sessions): ${input_tokens} in / ${output_tokens} out across ${t[0]} session(s), ${t[1]} API call(s). Per-model detail lives in the Hermes dashboard.', {
		'sessions':         t[0]
		'apiCalls':         t[1]
		'inputTokens':      t[2]
		'outputTokens':     t[3]
		'cacheReadTokens':  t[4]
		'cacheWriteTokens': t[5]
		'reasoningTokens':  t[6]
		'totalTokens':      (input_tokens + output_tokens).str()
		'models':           models.join(',')
	})
}

// assistant_stream_events GETs a run's SSE events and invokes
// on_event for each event as it arrives (true streaming via the
// HTTP progress callback), instead of waiting for the whole body.
// The full response is still returned for status handling.
fn assistant_stream_events(settings AssistantSettings, run_id string, on_event fn (AssistantEvent)) !http.Response {
	mut req := http.Request{
		method:       .get
		url:          settings.endpoint.trim_right('/') + '/v1/runs/${run_id}/events'
		read_timeout: 600 * time.second
	}
	key := assistant_load_key()
	mut headers := {
		'Content-Type': 'application/json'
	}
	if key.len > 0 {
		headers['Authorization'] = 'Bearer ${key}'
	}
	req.header = http.new_custom_header_from_map(headers)!
	mut parser := SseStreamParser{}
	mut seen := 0
	mut count := 0
	req.on_progress_body = fn [mut parser, mut seen, mut count, on_event] (_req &http.Request, chunk []u8, _so_far u64, _expected u64, _status int) ! {
		seen += chunk.len
		assistant_check_size(seen, assistant_max_stream_bytes, 'event stream')!
		for ev in parser.feed(chunk.bytestr()) {
			count += 1
			assistant_check_size(count, assistant_max_stream_events, 'event stream')!
			on_event(ev)
		}
	}
	resp := req.do()!
	for ev in parser.finish() {
		count += 1
		assistant_check_size(count, assistant_max_stream_events, 'event stream')!
		on_event(ev)
	}
	return resp
}

// assistant_events_outcome applies the shared pending/text outcome
// rules for a collected event list (buffered or streamed).
fn assistant_events_outcome(command string, run_id string, events []AssistantEvent) CommandResult {
	return assistant_events_outcome_mode(command, run_id, events, 'agent')
}

// assistant_mode_tool_violation enforces a non-tool mode at the
// run-control layer: when ask/chat events show tool execution, the
// run is stopped, the attempt is audit-logged, and the outcome fails
// instead of presenting tool-produced text as a read-only answer.
// Returns (result, true) on violation. See the residual note on
// assistant_run_body: this cannot un-execute a tool Hermes already
// ran without an approval gate.
pub fn assistant_mode_tool_violation(command string, run_id string, events []AssistantEvent, mode string) (CommandResult, bool) {
	return assistant_mode_tool_violation_opts(command, run_id, events, mode, true)
}

// assistant_mode_tool_violation_opts is assistant_mode_tool_violation
// with enforcement optional: a read-only view (enforce=false) reports
// the violation but never stops the run.
pub fn assistant_mode_tool_violation_opts(command string, run_id string, events []AssistantEvent, mode string, enforce bool) (CommandResult, bool) {
	effective := assistant_session_effective_mode(mode)
	if assistant_mode_allows_tools(effective) {
		return CommandResult{}, false
	}
	attempted, tool := assistant_tool_execution_attempted(events)
	if !attempted {
		return CommandResult{}, false
	}
	if !enforce {
		return fail_result_data(command, 'Run ${run_id} (${effective} mode) shows tool execution: ${redact_secrets(tool)}. ${effective} mode never executes tools. This read-only view changed nothing; stop the run with: horneroctl assistant stop ${run_id}', {
			'runId':   run_id
			'mode':    effective
			'pending': 'tool-violation'
			'detail':  redact_secrets(tool)
		}), true
	}
	assistant_stop_report(run_id)
	assistant_log_append('mode-deny', run_id, tool, effective)
	return fail_result_data(command, 'Tool execution denied by ${effective} mode on run ${run_id}: ${redact_secrets(tool)}. ${effective} mode never executes tools; switch to an Agent session to act.', {
		'runId':   run_id
		'mode':    effective
		'pending': 'denied-by-mode'
		'detail':  redact_secrets(tool)
	}), true
}

// assistant_mode_handle_approvals handles every approval request of a
// non-escalating (Ask/Chat) run. With enforce, each request is denied
// at most once (assistant_mode_deny_once) and a deny that is neither
// accepted nor provably stale stops the run and fails. Without enforce
// (the read-only `events` view) nothing is sent: requests already
// denied report as denied, others as `needs-deny` with the command to
// deny them. Ask/Chat never surface an approval for the human.
fn assistant_mode_handle_approvals(command string, run_id string, events []AssistantEvent, mode string, enforce bool, mut tracker AssistantDenyTracker) CommandResult {
	reqs := assistant_approval_requests(events)
	if reqs.len == 0 {
		return fail_result(command, 'Run ${run_id} has no approval request.')
	}
	if !enforce {
		ledger := assistant_denials_load(run_id)
		open := reqs.filter(!(tracker.done[it.ref] or { false }) && it.ref !in ledger)
		if open.len > 0 {
			shown := assistant_redact_tokens(open[0].detail)
			return fail_result_data(command, 'Run ${run_id} is in ${mode} mode and has an approval request it will never grant: ${shown}. This read-only view changed nothing; deny it with: horneroctl assistant events ${run_id} --enforce (or: horneroctl assistant approve ${run_id} deny).', {
				'mode':    mode
				'runId':   run_id
				'pending': 'needs-deny'
				'detail':  shown
			})
		}
	} else {
		for req in reqs {
			if assistant_mode_deny_once(run_id, mode, req, mut tracker) == .failed {
				return assistant_deny_failed_result(command, run_id, mode, req.detail)
			}
		}
	}
	shown := assistant_redact_tokens(reqs[0].detail)
	return fail_result_data(command, 'Approval denied by ${mode} mode on run ${run_id}: ${shown}. Ask/Chat modes never escalate; switch to an Agent session to act.', {
		'mode':    mode
		'runId':   run_id
		'pending': 'denied-by-mode'
		'detail':  shown
	})
}

fn assistant_deny_failed_result(command string, run_id string, mode string, detail string) CommandResult {
	return fail_result_data(command, 'Could not deny the approval on run ${run_id} in ${mode} mode; a stop was requested. Check the run: horneroctl assistant stop ${run_id}. Nothing was approved.', {
		'runId':   run_id
		'mode':    mode
		'pending': 'deny-failed'
		'detail':  assistant_redact_tokens(detail)
	})
}

fn assistant_events_outcome_mode(command string, run_id string, events []AssistantEvent, mode string) CommandResult {
	mut tracker := &AssistantDenyTracker{}
	return assistant_events_outcome_mode_ex(command, run_id, events, mode, true, mut tracker)
}

// assistant_events_outcome_mode_ex applies the outcome rules. enforce
// selects whether Ask/Chat violations are acted on (deny/stop) or only
// reported; tracker carries the requests this command already denied.
fn assistant_events_outcome_mode_ex(command string, run_id string, events []AssistantEvent, mode string, enforce bool, mut tracker AssistantDenyTracker) CommandResult {
	mut pending := assistant_pending_request(events)
	settings := assistant_load_settings()
	mut control := AssistantPendingControl{}
	if pending.kind == 'approval' {
		if !assistant_mode_escalates(mode) {
			// Non-escalating modes ALWAYS deny (when enforcing),
			// independent of any status check: the status only decides
			// display, never whether authority is withheld.
			return assistant_mode_handle_approvals(command, run_id, events, mode, enforce, mut
				tracker)
		}
		control = assistant_fetch_pending_control(settings, run_id)
		if !assistant_approval_still_pending(settings, run_id, 0) {
			// Already decided (the log still holds the old request).
			pending = AssistantPending{
				kind: 'none'
			}
		}
	}
	text := assistant_collect_text(events)
	mut data := {
		'mode':    mode
		'runId':   run_id
		'events':  events.len.str()
		'pending': pending.kind
	}
	trace := assistant_trace_text(events)
	if trace.len > 0 {
		data['trace'] = trace
	}
	if pending.kind == 'approval' {
		// Display the request the gateway reports as pending (the one
		// the id binds); never the event text under that id.
		display, bound := assistant_approval_display(control, pending.detail)
		shown := assistant_redact_tokens(display)
		data['detail'] = shown
		data['detailBound'] = bound.str()
		if control.found {
			data['promptId'] = control.prompt_id
			data['generation'] = control.generation.str()
			data['request'] = assistant_request_ref(control)
		}
		data['choices'] = pending.choices.join(',')
		return fail_result_data(command, 'Hermes is waiting for approval on run ${run_id}: ${shown}. Decide with: horneroctl assistant approve ${run_id} approve (or deny). Nothing is auto-approved.', data)
	}
	if pending.kind == 'clarify' {
		shown := assistant_redact_tokens(pending.detail)
		data['detail'] = shown
		return fail_result_data(command, 'Hermes is asking on run ${run_id}: ${shown} Answer with: horneroctl assistant clarify ${run_id} "<answer>"', data)
	}
	violation, denied := assistant_mode_tool_violation_opts(command, run_id, events, mode, enforce)
	if denied {
		return violation
	}
	if text.len == 0 {
		return ok_result(command, 'Run ${run_id}: ${events.len} events, no text output yet.', data)
	}
	data['text'] = text
	return ok_result(command, text, data)
}

// assistant_events_stream_report streams run events live: each text
// delta is passed to emit() the moment it arrives. The returned
// result summarizes instead of repeating the streamed text.
pub fn assistant_events_stream_report(run_id string, emit fn (string)) CommandResult {
	return assistant_events_stream_report_traced(run_id, emit, fn (_ string, _ string) {})
}

pub fn assistant_events_stream_report_traced(run_id string, emit fn (string), on_trace fn (string, string)) CommandResult {
	return assistant_events_stream_report_traced_mode(run_id, emit, on_trace, assistant_run_mode(run_id))
}

pub fn assistant_events_stream_report_traced_mode(run_id string, emit fn (string), on_trace fn (string, string), mode string) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant events', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant events', 'Missing or invalid run id. Example: horneroctl assistant events run_abc123')
	}
	// The run's mode (enforced server side), shown on the approval card.
	on_trace('mode', mode)
	// The closure only emits live deltas; event collection for the
	// final outcome uses the assembled response body, so it does not
	// depend on closure capture semantics.
	// One tracker for the live stream and the final replay, so each
	// approval request is denied at most once (K2).
	mut tracker := &AssistantDenyTracker{}
	on_event := fn [emit, on_trace, settings, run_id, mode, mut tracker] (ev AssistantEvent) {
		delta := assistant_event_text(ev)
		if delta.len > 0 {
			emit(delta)
		}
		kind, text := assistant_event_trace(ev)
		if kind.len > 0 && text.len > 0 {
			on_trace(kind, text)
		}
		// Typed pending frames: the UI learns about a blocking
		// request the moment it arrives, even while the gateway keeps
		// the stream open waiting for the decision. Nothing here
		// answers a request in an escalating mode.
		pending := assistant_pending_request([ev])
		if pending.kind == 'approval' {
			tracker.approvals_seen++
		}
		if pending.kind == 'approval' && !assistant_mode_escalates(mode) {
			// Ask/Chat: always deny (once per request), no frame,
			// independent of status.
			req := assistant_event_approval(ev, tracker.approvals_seen) or { return }
			if assistant_mode_deny_once(run_id, mode, req, mut tracker) == .failed {
				on_trace('deny-failed', 'Could not deny the approval; the run was stopped.')
			}
			return
		}
		if pending.kind == 'clarify' {
			on_trace('clarify', assistant_redact_tokens(pending.detail))
		} else if pending.kind == 'approval'
			&& assistant_approval_still_pending(settings, run_id, 2) {
			ctl := assistant_fetch_pending_control(settings, run_id)
			if ctl.found {
				// The request id this card binds, sent before the text.
				on_trace('approval.control', assistant_request_ref(ctl))
			}
			// Only the text the id binds (or an explicit "not
			// described" notice) — never the event text under the id.
			shown, _ := assistant_approval_display(ctl, pending.detail)
			on_trace('approval', assistant_redact_tokens(shown))
		}
	}
	resp := assistant_stream_events(settings, run_id, on_event) or {
		return fail_result('assistant events', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		return fail_result('assistant events', 'Hermes returned no events for run ${run_id} (HTTP ${resp.status_code}). The run id may be wrong or expired.')
	}
	events := parse_sse_events(resp.body)
	outcome := assistant_events_outcome_mode_ex('assistant events', run_id, events, mode, true, mut
		tracker)
	if outcome.ok {
		text := assistant_collect_text(events)
		if text.len > 0 {
			had_delta := events.any(assistant_event_text(it).len > 0)
			if !had_delta {
				emit(text)
			}
			// Text already reached the user live; do not print twice.
			return ok_result('assistant events', '\nRun ${run_id}: ${events.len} events (streamed).', outcome.data)
		}
	}
	return outcome
}

// assistant_gateway_compat checks a /v1/capabilities body against the
// negotiated protocol contract: Hermes platform identity plus every
// feature flag this client calls. Returns (compatible, missing) where
// `missing` names each absent requirement (`platform:hermes-agent`
// when the responder is not a Hermes gateway at all).
pub fn assistant_gateway_compat(body string) (bool, []string) {
	mut missing := []string{}
	decoded := json2.decode[json2.Any](body) or { return false, ['valid JSON'] }
	if decoded !is map[string]json2.Any {
		return false, ['JSON object']
	}
	root := decoded as map[string]json2.Any
	if !('platform' in root && root['platform'] is string
		&& root['platform'].str() == 'hermes-agent') {
		missing << 'platform:hermes-agent'
	}
	features := if 'features' in root && root['features'] is map[string]json2.Any {
		root['features'] as map[string]json2.Any
	} else {
		map[string]json2.Any{}
	}
	for feature in assistant_required_gateway_features {
		if !(feature in features && features[feature] is bool
			&& features[feature].bool()) {
			missing << feature
		}
	}
	return missing.len == 0, missing
}

// Returns (reachable, compatible, detail).
fn assistant_gateway_state(settings AssistantSettings) (bool, bool, string) {
	resp := assistant_http(settings, .get, '/v1/capabilities', '') or {
		return false, false, 'unreachable: ${err.msg()}'
	}
	if resp.status_code != 200 {
		return false, false, 'HTTP ${resp.status_code}'
	}
	compatible, missing := assistant_gateway_compat(resp.body)
	if !compatible {
		return true, false, 'protocol incompatible: missing ${missing.join(', ')}'
	}
	return true, true, 'capabilities OK'
}

pub fn assistant_status_report() CommandResult {
	settings := assistant_load_settings()
	hermes := find_on_path('hermes')
	mut data := {
		'enabled':   settings.enabled.str()
		'endpoint':  settings.endpoint
		'hermes':    if hermes.len > 0 { hermes } else { 'not-found' }
		'keyFile':   assistant_key_file()
		'isolation': assistant_gateway_effective_isolation()
		'workspace': assistant_workspace_active().root
	}
	data['requirePresence'] = settings.require_presence.str()
	if settings.rejected_endpoint.len > 0 {
		data['endpointRejected'] = settings.rejected_endpoint
		data['endpointWarning'] = 'stored endpoint is not a loopback http URL; using ${assistant_default_endpoint} instead'
	}
	if !settings.enabled {
		return ok_result('assistant status', 'Assistant is disabled (default). Enable it explicitly: horneroctl assistant enable --yes', data)
	}
	reachable, compatible, detail := assistant_gateway_state(settings)
	data['gateway'] = if reachable { 'reachable' } else { 'unreachable' }
	data['gatewayDetail'] = detail
	data['protocol'] = if compatible { 'compatible' } else { 'incompatible' }
	data['studiedHermes'] = assistant_studied_hermes_commit
	if hermes.len == 0 {
		return fail_result('assistant status', 'Assistant is enabled but Hermes Agent is not installed. Install Hermes through a pinned, auditable package, then run: horneroctl assistant status')
	}
	if !reachable {
		return fail_result('assistant status', 'Assistant is enabled but the Hermes gateway is not answering at ${settings.endpoint} (${detail}). Start Hermes, then retry.')
	}
	if !compatible {
		return fail_result('assistant status', 'Assistant is enabled and the gateway answers at ${settings.endpoint}, but its protocol is not compatible (${detail}). This client negotiates ${assistant_supported_hermes} and was studied against Hermes ${assistant_studied_hermes_commit}; update Hermes or HorneroOS so the required capabilities are advertised.')
	}
	return ok_result('assistant status', 'Assistant enabled; Hermes gateway reachable and protocol-compatible (${assistant_supported_hermes}).', data)
}
