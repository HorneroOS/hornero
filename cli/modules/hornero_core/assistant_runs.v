module hornero_core

import crypto.rand
import encoding.base64
import net.http
import os
import x.json2

pub fn assistant_enable_report(dry_run bool, yes bool) CommandResult {
	if dry_run {
		return ok_result('assistant enable', 'Dry run: would write ${assistant_settings_file()} (enabled=true, endpoint=${assistant_default_endpoint}), generate a local Bearer key at ${assistant_key_file()} (0600), and change nothing else.', {
			'dryRun': 'true'
		})
	}
	if !yes {
		return fail_result('assistant enable', 'Enabling the assistant needs explicit consent. Preview with --dry-run, then run: horneroctl assistant enable --yes')
	}
	hermes := find_on_path('hermes')
	if hermes.len == 0 {
		return fail_result('assistant enable', 'Hermes Agent was not found on PATH. Install Hermes first through a pinned, auditable package (never a remote install script), then retry.')
	}
	mut settings := assistant_load_settings()
	already := settings.enabled
	settings.enabled = true
	// Keep persisted enablement false when key creation fails.
	key := assistant_ensure_key() or {
		return fail_result('assistant enable', 'Cannot write the local assistant key: ${err.msg()}')
	}
	assistant_save_settings(settings) or {
		settings_error := err.msg()
		if key.created {
			assistant_remove_generated_key(key.value) or {
				return fail_result('assistant enable', 'Cannot write assistant settings: ${settings_error}. Could not remove the newly generated local key: ${err.msg()}')
			}
		}
		return fail_result('assistant enable', 'Cannot write assistant settings: ${settings_error}')
	}
	msg := if already {
		'Assistant was already enabled; settings reaffirmed. Start Hermes so its gateway listens on ${settings.endpoint}.'
	} else {
		'Assistant enabled. Start Hermes so its gateway listens on ${settings.endpoint}, then check: horneroctl assistant status'
	}
	return ok_result('assistant enable', msg, {
		'enabled':  'true'
		'endpoint': settings.endpoint
		'hermes':   hermes
	})
}

pub fn assistant_disable_report(dry_run bool, yes bool) CommandResult {
	if dry_run {
		return ok_result('assistant disable', 'Dry run: would set enabled=false in ${assistant_settings_file()}. The key file and Hermes itself are left untouched.', {
			'dryRun': 'true'
		})
	}
	if !yes {
		return fail_result('assistant disable', 'Disabling needs --yes (it changes assistant state). Preview with --dry-run first if unsure.')
	}
	mut settings := assistant_load_settings()
	was := settings.enabled
	settings.enabled = false
	assistant_save_settings(settings) or {
		return fail_result('assistant disable', 'Cannot write assistant settings: ${err.msg()}')
	}
	msg := if was {
		'Assistant disabled. The desktop works exactly as before; no Hermes process is started by Hornero.'
	} else {
		'Assistant was already disabled; nothing changed.'
	}
	return ok_result('assistant disable', msg, {
		'enabled': 'false'
	})
}

// -- Attachments (shell#241) -------------------------------------------
// Attachments are validated here, in the credential-holding CLI, never
// in QML: an allowlist of kinds, hard size caps, and an explicit
// secret-path refusal list. Images travel as input_image data URLs,
// text is inlined with delimiters and a cap, audio is referenced by
// local path so Hermes' own transcription tools can read it (the
// gateway's /v1/runs input has no audio part).
pub const assistant_attach_max_image_bytes = 10_000_000
pub const assistant_attach_max_audio_bytes = 25_000_000
pub const assistant_attach_max_text_bytes = 262_144
pub const assistant_attach_text_inline_cap = 32_768
pub const assistant_attach_max_count = 8

pub fn assistant_attachment_blocked(base string) bool {
	lower := base.to_lower()
	if lower == '.env' || lower.starts_with('.env.') || lower == 'assistant.key'
		|| lower == 'hermes-provider.env' || lower.contains('credential')
		|| lower.starts_with('id_rsa') || lower.starts_with('id_ed25519')
		|| lower.ends_with('.key') || lower.ends_with('.pem') || lower.ends_with('.kdbx')
		|| lower.ends_with('.p12') {
		return true
	}
	return false
}

pub fn assistant_attachment_kind(path string) string {
	ext := os.file_ext(path).trim_left('.').to_lower()
	return match ext {
		'png', 'jpg', 'jpeg', 'webp', 'gif' { 'image' }
		'wav', 'mp3', 'ogg', 'm4a', 'flac', 'opus' { 'audio' }
		'txt', 'md', 'log', 'json', 'yaml', 'yml', 'toml', 'ini', 'cfg', 'conf', 'v', 'py', 'js',
		'ts', 'sh', 'csv', 'xml', 'html', 'css', 'diff', 'patch', '' {
			'text'
		}
		else { 'unsupported' }
	}
}

fn assistant_image_mime(ext string) string {
	return match ext.trim_left('.').to_lower() {
		'png' { 'image/png' }
		'webp' { 'image/webp' }
		'gif' { 'image/gif' }
		else { 'image/jpeg' }
	}
}

// assistant_build_input assembles the /v1/runs `input` value: a plain
// string without attachments, or OpenAI-style content parts with them.
fn assistant_build_input(prompt string, attach []string) !(json2.Any, []string) {
	if attach.len == 0 {
		return json2.Any(prompt), []string{}
	}
	if attach.len > assistant_attach_max_count {
		return error('too many attachments: ${attach.len} (max ${assistant_attach_max_count})')
	}
	mut parts := []json2.Any{}
	parts << json2.Any({
		'type': json2.Any('text')
		'text': json2.Any(prompt)
	})
	mut names := []string{}
	for path in attach {
		base := os.base(path)
		if assistant_attachment_blocked(base) {
			return error('refusing to attach ${base}: it looks like a secret or credential file. Rename a redacted copy if you really need to share it.')
		}
		if !os.is_file(path) {
			return error('attachment not found or not a regular file: ${path}')
		}
		kind := assistant_attachment_kind(path)
		size := os.file_size(path)
		match kind {
			'image' {
				if size > assistant_attach_max_image_bytes {
					return error('image too large: ${base} (${size} bytes, max ${assistant_attach_max_image_bytes})')
				}
				raw := os.read_bytes(path) or { return error('cannot read attachment ${path}: ${err.msg()}') }
				parts << json2.Any({
					'type':      json2.Any('input_image')
					'image_url': json2.Any('data:${assistant_image_mime(os.file_ext(path))};base64,${base64.encode(raw)}')
				})
			}
			'audio' {
				if size > assistant_attach_max_audio_bytes {
					return error('audio too large: ${base} (${size} bytes, max ${assistant_attach_max_audio_bytes})')
				}
				abs := os.abs_path(path)
				parts << json2.Any({
					'type': json2.Any('text')
					'text': json2.Any("[Audio attachment stored locally at ${abs}. Transcribe it with your transcription tooling and treat the transcription as the user's message.]")
				})
			}
			'text' {
				if size > assistant_attach_max_text_bytes {
					return error('text attachment too large: ${base} (${size} bytes, max ${assistant_attach_max_text_bytes})')
				}
				content := os.read_file(path) or { return error('cannot read attachment ${path}: ${err.msg()}') }
				truncated := if content.len > assistant_attach_text_inline_cap {
					content[..assistant_attach_text_inline_cap] + '\n[... truncated by horneroctl at ${assistant_attach_text_inline_cap} bytes ...]'
				} else {
					content
				}
				parts << json2.Any({
					'type': json2.Any('text')
					'text': json2.Any('\n\n--- Attached file: ${base} ---\n${truncated}\n--- End of ${base} ---')
				})
			}
			else {
				return error('unsupported attachment type: ${base}. Supported: images (png/jpg/webp/gif), audio (wav/mp3/ogg/m4a/flac/opus), and text-like files.')
			}
		}
		names << base
	}
	mut messages := []json2.Any{}
	messages << json2.Any({
		'role':    json2.Any('user')
		'content': json2.Any(parts)
	})
	return json2.Any(messages), names
}

// assistant_run_create POSTs /v1/runs with the selected session's
// continuity header when one is active (hornero#189).
// One logical submission = one Idempotency-Key (hornero#173), drawn
// from the OS CSPRNG. Retries of the same submission reuse the key the
// caller generated once; a new ask generates a fresh key.
fn assistant_new_idempotency_key() string {
	raw := rand.bytes(16) or { return '' }
	return 'hornero-' + raw.hex()
}

fn assistant_run_headers(session_key string, idempotency_key string) map[string]string {
	mut headers := map[string]string{}
	if session_key.len > 0 {
		headers['X-Hermes-Session-Key'] = session_key
	}
	if idempotency_key.len > 0 {
		headers['Idempotency-Key'] = idempotency_key
	}
	return headers
}

// assistant_run_body builds the POST /v1/runs body. With no explicit
// --mode it is exactly {"input":...}, byte-identical to the pre-#414
// wire shape for existing callers (e.g. shell InlineAsk). With an
// explicit mode it also carries `hornero_mode`, the session-mode
// plumbing at the gateway boundary.
//
// Residual (hornero#414): the Hermes gateway contract at the studied
// commit (assistant_studied_hermes_commit, POST /v1/runs in
// api_server_runs.py) accepts only input/model/session/history/
// instructions and per-request model options; enabled toolsets come
// from gateway config, so there is NO per-run field that suppresses
// tool execution gateway-side and `hornero_mode` is not honoured
// upstream today. Enforcement therefore lives at the horneroctl
// run-control layer below: Ask/Chat auto-deny approvals, and a run
// that nevertheless shows tool execution is stopped and failed.
// That stops further work and never presents the answer as success,
// but a tool Hermes already executed without an approval gate cannot
// be un-executed client-side; true gateway-side suppression needs a
// Hermes per-run toolset/mode field (or a `run_mode` capability in
// /v1/capabilities) that horneroctl can then require and send.
pub fn assistant_run_body(input json2.Any, explicit_mode string) string {
	if explicit_mode.len == 0 {
		return json2.encode({
			'input': input
		}, escape_unicode: true)
	}
	return json2.encode({
		'input':        input
		'hornero_mode': json2.Any(assistant_session_effective_mode(explicit_mode))
	}, escape_unicode: true)
}

fn assistant_run_create(settings AssistantSettings, body string, session_id string) !http.Response {
	key := assistant_current_session_key(session_id)
	headers := assistant_run_headers(key, assistant_new_idempotency_key())
	if headers.len > 0 {
		return assistant_http_ex(settings, .post, '/v1/runs', body, headers)
	}
	return assistant_http(settings, .post, '/v1/runs', body)
}

// assistant_record_run_mode_or_stop records a new run's mode. If that
// fails the run is stopped and a failure is returned: continuing would
// leave a run whose mode later reads as 'ask', so a follow/restore
// would auto-deny an Agent run's approvals (or an approve would be
// refused) without the user ever learning why.
fn assistant_record_run_mode_or_stop(command string, run_id string, mode string) ?CommandResult {
	assistant_run_mode_record(run_id, mode) or {
		stopped := assistant_stop_report(run_id)
		assistant_log_append('run-mode', run_id, err.msg(), if stopped.ok {
			'record-failed-stopped'
		} else {
			'record-failed-stop-failed'
		})
		return fail_result_data(command, 'Run ${run_id} was stopped: its ${mode} mode could not be recorded (${err.msg()}). Nothing else ran on its behalf; fix the assistant config directory and retry.', {
			'runId':   run_id
			'mode':    mode
			'pending': 'mode-record-failed'
		})
	}
	return none
}

pub fn assistant_ask_report(prompt string) CommandResult {
	return assistant_ask_report_attached(prompt, [])
}

pub fn assistant_ask_report_attached(prompt string, attach []string) CommandResult {
	return assistant_ask_report_attached_session(prompt, attach, '')
}

pub fn assistant_ask_report_attached_session(prompt string, attach []string, session_id string) CommandResult {
	return assistant_ask_report_attached_session_mode(prompt, attach, session_id, '')
}

pub fn assistant_ask_report_attached_session_mode(prompt string, attach []string, session_id string, explicit_mode string) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant ask', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if prompt.trim_space().len == 0 {
		return fail_result('assistant ask', 'Missing prompt. Example: horneroctl assistant ask "what updates are available?"')
	}
	input, _ := assistant_build_input(prompt, attach) or {
		return fail_result('assistant ask', err.msg())
	}
	body := assistant_run_body(input, explicit_mode)
	resp := assistant_run_create(settings, body, session_id) or {
		return fail_result('assistant ask', 'Cannot reach the Hermes gateway at ${settings.endpoint}: ${err.msg()}. Start Hermes, then retry.')
	}
	if resp.status_code >= 400 {
		return fail_result('assistant ask', 'Hermes rejected the run (HTTP ${resp.status_code}). Check: horneroctl assistant status')
	}
	decoded := json2.decode[json2.Any](resp.body) or {
		return fail_result('assistant ask', 'Hermes returned an unreadable run response.')
	}
	if decoded !is map[string]json2.Any {
		return fail_result('assistant ask', 'Hermes returned an unexpected run response.')
	}
	root := decoded.as_map()
	run_id := if 'run_id' in root && root['run_id'] is string {
		root['run_id'].str()
	} else if 'id' in root && root['id'] is string {
		root['id'].str()
	} else {
		''
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant ask', 'Hermes did not return a usable run id.')
	}
	if failed := assistant_record_run_mode_or_stop('assistant ask', run_id, assistant_resolve_ask_mode(explicit_mode,
		session_id))
	{
		return failed
	}
	events_resp := assistant_http(settings, .get, '/v1/runs/${run_id}/events', '') or {
		return fail_result('assistant ask', 'Run ${run_id} started but its events could not be read: ${err.msg()}. Cancel with: horneroctl assistant stop ${run_id}')
	}
	events := parse_sse_events(events_resp.body)
	ask_mode := assistant_resolve_ask_mode(explicit_mode, session_id)
	mut pending := assistant_pending_request(events)
	mut control := AssistantPendingControl{}
	if pending.kind == 'approval' {
		if !assistant_mode_escalates(ask_mode) {
			// Ask/Chat always deny (once per request), independent of
			// any status check.
			mut tracker := &AssistantDenyTracker{}
			return assistant_mode_handle_approvals('assistant ask', run_id, events, ask_mode,
				true, mut tracker)
		}
		control = assistant_fetch_pending_control(settings, run_id)
		if !assistant_approval_still_pending(settings, run_id, 1) {
			pending = AssistantPending{
				kind: 'none'
			}
		}
	}
	if pending.kind == 'approval' {
		display, bound := assistant_approval_display(control, pending.detail)
		shown := assistant_redact_tokens(display)
		assistant_log_append('ask', run_id, 'pending approval: ${shown}', 'pending')
		mut d := {
			'runId':       run_id
			'mode':        ask_mode
			'pending':     'approval'
			'detail':      shown
			'detailBound': bound.str()
			'choices':     pending.choices.join(',')
		}
		if control.found {
			d['promptId'] = control.prompt_id
			d['generation'] = control.generation.str()
			d['request'] = assistant_request_ref(control)
		}
		return fail_result_data('assistant ask', 'Hermes is waiting for approval on run ${run_id}: ${shown}. Decide with: horneroctl assistant approve ${run_id} approve (or deny). Nothing is auto-approved.', d)
	}
	if pending.kind == 'clarify' {
		assistant_log_append('ask', run_id, 'pending clarify: ${pending.detail}', 'pending')
		return fail_result_data('assistant ask', 'Hermes is asking on run ${run_id}: ${redact_secrets(pending.detail)} Answer with: horneroctl assistant clarify ${run_id} "<answer>"', {
			'runId':   run_id
			'pending': 'clarify'
			'detail':  redact_secrets(pending.detail)
		})
	}
	violation, denied := assistant_mode_tool_violation('assistant ask', run_id, events, assistant_resolve_ask_mode(explicit_mode, session_id))
	if denied {
		return violation
	}
	text := assistant_collect_text(events)
	if text.len == 0 {
		assistant_log_append('ask', run_id, 'finished without text', 'ok')
		return ok_result('assistant ask', 'Run ${run_id} finished without text output. Event count: ${events.len}.', {
			'runId':  run_id
			'events': events.len.str()
		})
	}
	assistant_log_append('ask', run_id, 'finished', 'ok')
	return ok_result('assistant ask', text, {
		'runId':  run_id
		'events': events.len.str()
	})
}

// assistant_ask_stream_report starts a run like assistant ask, then
// streams its events live through emit() as deltas arrive.
pub fn assistant_ask_stream_report(prompt string, emit fn (string)) CommandResult {
	return assistant_ask_stream_report_attached(prompt, [], emit)
}

pub fn assistant_ask_stream_report_attached(prompt string, attach []string, emit fn (string)) CommandResult {
	return assistant_ask_stream_report_attached_session(prompt, attach, '', emit)
}

pub fn assistant_ask_stream_report_attached_session(prompt string, attach []string, session_id string, emit fn (string)) CommandResult {
	return assistant_ask_stream_report_traced(prompt, attach, session_id, emit, fn (_ string, _ string) {})
}

pub fn assistant_ask_stream_report_traced(prompt string, attach []string, session_id string, emit fn (string), on_trace fn (string, string)) CommandResult {
	return assistant_ask_stream_report_traced_mode(prompt, attach, session_id, '', emit, on_trace)
}

pub fn assistant_ask_stream_report_traced_mode(prompt string, attach []string, session_id string, explicit_mode string, emit fn (string), on_trace fn (string, string)) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant ask', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if prompt.trim_space().len == 0 {
		return fail_result('assistant ask', 'Missing prompt. Example: horneroctl assistant ask "what updates are available?"')
	}
	input, _ := assistant_build_input(prompt, attach) or {
		return fail_result('assistant ask', err.msg())
	}
	body := assistant_run_body(input, explicit_mode)
	resp := assistant_run_create(settings, body, session_id) or {
		return fail_result('assistant ask', 'Cannot reach the Hermes gateway at ${settings.endpoint}: ${err.msg()}. Start Hermes, then retry.')
	}
	if resp.status_code >= 400 {
		return fail_result('assistant ask', 'Hermes rejected the run (HTTP ${resp.status_code}). Check: horneroctl assistant status')
	}
	decoded := json2.decode[json2.Any](resp.body) or {
		return fail_result('assistant ask', 'Hermes returned an unreadable run response.')
	}
	if decoded !is map[string]json2.Any {
		return fail_result('assistant ask', 'Hermes returned an unexpected run response.')
	}
	root := decoded.as_map()
	run_id := if 'run_id' in root && root['run_id'] is string {
		root['run_id'].str()
	} else if 'id' in root && root['id'] is string {
		root['id'].str()
	} else {
		''
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant ask', 'Hermes did not return a usable run id.')
	}
	if failed := assistant_record_run_mode_or_stop('assistant ask', run_id, assistant_resolve_ask_mode(explicit_mode,
		session_id))
	{
		return failed
	}
	// Typed `run` frame first: the UI needs the run id immediately so
	// Stop works server-side during streaming (not only after the
	// final line), and so approvals can be bound to the run.
	on_trace('run', run_id)
	result := assistant_events_stream_report_traced_mode(run_id, emit, on_trace, assistant_resolve_ask_mode(explicit_mode,
		session_id))
	mut data := result.data.clone()
	data['runId'] = run_id
	if !result.ok {
		// Keep the run id on failures too: the run exists server-side
		// and the UI must be able to stop/inspect it.
		return fail_result_data(result.command, result.message, data)
	}
	return ok_result('assistant ask', result.message, data)
}

pub fn assistant_stop_report(run_id string) CommandResult {
	settings := assistant_load_settings()
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant stop', 'Missing or invalid run id. Example: horneroctl assistant stop run_abc123')
	}
	resp := assistant_http(settings, .post, '/v1/runs/${run_id}/stop', '{}') or {
		return fail_result('assistant stop', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		assistant_log_append('stop', run_id, '', 'rejected')
		return fail_result('assistant stop', 'Hermes could not stop run ${run_id} (HTTP ${resp.status_code}). It may already be finished.')
	}
	assistant_log_append('stop', run_id, '', 'requested')
	return ok_result('assistant stop', 'Stop requested for run ${run_id}.', {
		'runId': run_id
	})
}

// assistant_approval_choice maps the CLI words approve|deny to the
// Hermes gateway wire vocabulary. Upstream (pinned commit
// f14699a1379838862d3020b97785796aa555d36d, api_server_runs.py
// _handle_run_approval) reads only `choice`, allowing
// once|session|always|deny. `approve` deliberately maps to `once`
// (single action) — never to session/always widening.
pub fn assistant_approval_choice(decision string) string {
	return if decision == 'approve' { 'once' } else { 'deny' }
}

// assistant_pending_control extracts the pending approval control
// (prompt_id + execution_generation) from a run-status body. The
// gateway's authority path requires exactly these fields alongside
// the choice (api_server_authority_runs.respond_run).
pub struct AssistantPendingControl {
pub:
	found      bool
	prompt_id  string
	generation i64
	detail     string
}

// assistant_pending_control_full reads the pending approval control
// of a run-status body: its request id, execution generation and the
// request text the gateway itself reports (`command`/`description`).
// The UI displays THIS, so what the user reads is what the id binds.
pub fn assistant_pending_control_full(status_body string) AssistantPendingControl {
	decoded := json2.decode[json2.Any](status_body) or { return AssistantPendingControl{} }
	if decoded !is map[string]json2.Any {
		return AssistantPendingControl{}
	}
	root := decoded.as_map()
	if 'pending_controls' !in root || root['pending_controls'] !is []json2.Any {
		return AssistantPendingControl{}
	}
	for control in root['pending_controls'].as_array() {
		if control !is map[string]json2.Any {
			continue
		}
		c := control.as_map()
		if 'kind' in c && c['kind'] is string && c['kind'].str() == 'approval' {
			prompt_id := if 'prompt_id' in c && c['prompt_id'] is string {
				c['prompt_id'].str()
			} else {
				''
			}
			mut gen := i64(0)
			if 'execution_generation' in c {
				gv := c['execution_generation']
				gen = match gv {
					i64 { gv }
					int { i64(gv) }
					f64 { i64(gv) }
					else { i64(0) }
				}
			}
			mut detail := ''
			for key in ['command', 'description'] {
				if key in c && c[key] is string && c[key].str().len > 0 {
					detail = c[key].str()
					break
				}
			}
			return AssistantPendingControl{
				found:      prompt_id.len > 0
				prompt_id:  prompt_id
				generation: gen
				detail:     detail
			}
		}
	}
	return AssistantPendingControl{}
}

pub fn assistant_pending_control(status_body string) (string, i64) {
	c := assistant_pending_control_full(status_body)
	return c.prompt_id, c.generation
}

// assistant_pending_approval_control returns the approval the gateway
// reports as pending for a run (for an interactive confirmation that
// must show, and bind to, exactly that request).
pub fn assistant_pending_approval_control(run_id string) AssistantPendingControl {
	if !assistant_run_id_valid(run_id) {
		return AssistantPendingControl{}
	}
	return assistant_fetch_pending_control(assistant_load_settings(), run_id)
}

fn assistant_fetch_pending_control(settings AssistantSettings, run_id string) AssistantPendingControl {
	resp := assistant_http(settings, .get, '/v1/runs/${run_id}', '') or {
		return AssistantPendingControl{}
	}
	if resp.status_code >= 400 {
		return AssistantPendingControl{}
	}
	return assistant_pending_control_full(resp.body)
}

// assistant_request_ref is the display/CLI form of a control:
// prompt_id@generation.
pub fn assistant_request_ref(c AssistantPendingControl) string {
	return '${c.prompt_id}@${c.generation}'
}

// assistant_unbound_approval_text is shown when the gateway reports a
// pending control (the id a decision binds to) without its request
// text. The event text cannot be shown in its place: it may describe
// an earlier or different request than the one the id would decide.
pub const assistant_unbound_approval_text = 'an action the gateway did not describe (deny unless you expected it)'

// assistant_approval_display returns the text to show for a pending
// approval and whether that text is the one the decision binds to.
// With a pending control, only the control's own text is bound to its
// request id; the event text is never paired with that id. Without
// any control (gateways that do not advertise pending_controls) no id
// is sent with the decision, so the event text is shown as before.
pub fn assistant_approval_display(ctl AssistantPendingControl, event_detail string) (string, bool) {
	if !ctl.found {
		return event_detail, true
	}
	if ctl.detail.len > 0 {
		return ctl.detail, true
	}
	return assistant_unbound_approval_text, false
}

// assistant_request_ref_valid accepts prompt_id or prompt_id@digits.
pub fn assistant_request_ref_valid(ref string) bool {
	parts := ref.split('@')
	if parts.len > 2 || !assistant_run_id_valid(parts[0]) {
		return false
	}
	if parts.len == 2 && (parts[1].len == 0 || parts[1].len > 12 || !parts[1].bytes().all(it.is_digit())) {
		return false
	}
	return true
}

// request_ref (optional) is the request the caller DISPLAYED
// (prompt_id[@generation]). When given, the decision is refused unless
// exactly that request is still the pending one, so a click on card #1
// can never approve request #2.
pub fn assistant_approve_report(run_id string, decision string, request_ref string) CommandResult {
	return assistant_approve_report_presence(run_id, decision, request_ref, AssistantApprovalPresence{})
}

// assistant_approve_report_presence is approve with a user-presence
// proof (assistant_presence.v). A deny never needs one; an approve does
// when approvals.requirePresence is on (the default).
pub fn assistant_approve_report_presence(run_id string, decision string, request_ref string, presence AssistantApprovalPresence) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant approve', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant approve', 'Missing or invalid run id. Example: horneroctl assistant approve run_abc123 approve')
	}
	if decision !in ['approve', 'deny'] {
		return fail_result('assistant approve', 'Decision must be approve or deny. Example: horneroctl assistant approve ${run_id} deny')
	}
	// Only an Agent run may be approved; Ask/Chat/unknown runs can be
	// denied but never approved, whatever UI or script asks.
	if decision == 'approve' && assistant_run_mode(run_id) != 'agent' {
		assistant_log_append('approve', run_id, 'not an agent run', 'refused')
		return fail_result('assistant approve', 'Run ${run_id} is not an Agent run; it cannot be approved (Ask/Chat runs only allow deny).')
	}
	if request_ref.len > 0 && !assistant_request_ref_valid(request_ref) {
		return fail_result('assistant approve', 'Invalid --request value. Expected prompt-id or prompt-id@generation.')
	}
	presence_needed := decision == 'approve' && settings.require_presence
	if presence_needed && presence.token.len == 0 && !presence.tty_confirmed {
		assistant_log_append('approve', run_id, 'no presence proof', 'refused')
		return fail_result_data('assistant approve', 'Approving run ${run_id} needs proof that you are present: approve from the Hornero approval card, or run this command in an interactive terminal and confirm. Nothing was decided. (assistant.json approvals.requirePresence)', {
			'runId':   run_id
			'pending': 'presence-required'
		})
	}
	if presence_needed && presence.token.len > 0 {
		reason := assistant_presence_check(run_id, request_ref, presence.token)
		if reason.len > 0 {
			assistant_log_append('approve', run_id, 'presence: ${reason}', 'refused')
			return fail_result_data('assistant approve', 'Presence check failed for run ${run_id}: ${reason}. Nothing was decided.', {
				'runId':   run_id
				'pending': 'presence-invalid'
			})
		}
	}
	choice := assistant_approval_choice(decision)
	// Authority-path gateways require the exact pending-control
	// fields; read them from run status first. Fall back to the
	// plain choice body when no pending control is advertised.
	mut body := ''
	status_resp := assistant_http(settings, .get, '/v1/runs/${run_id}', '') or {
		return fail_result('assistant approve', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if status_resp.status_code < 400 {
		ctl := assistant_pending_control_full(status_resp.body)
		prompt_id := ctl.prompt_id
		gen := ctl.generation
		if request_ref.len > 0 {
			parts := request_ref.split('@')
			if !ctl.found || ctl.prompt_id != parts[0] || (parts.len == 2 && parts[1].i64() != ctl.generation) {
				assistant_log_append('approve', run_id, 'request changed', 'refused')
				return fail_result_data('assistant approve', 'The pending request on run ${run_id} is not the one that was shown (it changed or was already answered). Nothing was decided; review the current request.', {
					'runId':   run_id
					'pending': 'changed'
				})
			}
		}
		if prompt_id.len > 0 {
			body = json2.encode({
				'request_id':           json2.Any(prompt_id)
				'execution_generation': json2.Any(gen)
				'choice':               json2.Any(choice)
			}, escape_unicode: true)
		}
	}
	if body.len == 0 && request_ref.len > 0 {
		return fail_result('assistant approve', 'Cannot confirm which request is pending on run ${run_id}; nothing was decided.')
	}
	// Single use: the nonce is consumed only once the request it binds
	// is confirmed pending, and before the decision is sent.
	if presence_needed && presence.token.len > 0
		&& !assistant_presence_consume(run_id, request_ref) {
		assistant_log_append('approve', run_id, 'presence token already used', 'refused')
		return fail_result_data('assistant approve', 'The presence token for run ${run_id} was already used. Nothing was decided.', {
			'runId':   run_id
			'pending': 'presence-invalid'
		})
	}
	if body.len == 0 {
		body = json2.encode({
			'choice': json2.Any(choice)
		}, escape_unicode: true)
	}
	resp := assistant_http(settings, .post, '/v1/runs/${run_id}/approval', body) or {
		return fail_result('assistant approve', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		assistant_log_append('approve', run_id, 'choice ${choice}', 'rejected')
		return fail_result('assistant approve', 'Hermes did not accept the ${decision} for run ${run_id} (HTTP ${resp.status_code}). The run may already be finished.')
	}
	assistant_log_append('approve', run_id, 'choice ${choice}', if !presence_needed {
		'recorded'
	} else if presence.token.len > 0 {
		'recorded presence=token'
	} else {
		'recorded presence=tty'
	})
	return ok_result('assistant approve', 'Decision recorded for run ${run_id}: ${decision}.', {
		'runId':    run_id
		'decision': decision
	})
}

pub fn assistant_clarify_report(run_id string, answer string) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant clarify', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant clarify', 'Missing or invalid run id. Example: horneroctl assistant clarify run_abc123 "use the dark theme"')
	}
	if answer.trim_space().len == 0 {
		return fail_result('assistant clarify', 'Missing answer text. Example: horneroctl assistant clarify ${run_id} "use the dark theme"')
	}
	body := json2.encode({
		'answer': json2.Any(answer)
	}, escape_unicode: true)
	resp := assistant_http(settings, .post, '/v1/runs/${run_id}/clarify', body) or {
		return fail_result('assistant clarify', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		assistant_log_append('clarify', run_id, '', 'rejected')
		return fail_result('assistant clarify', 'Hermes did not accept the clarification for run ${run_id} (HTTP ${resp.status_code}).')
	}
	assistant_log_append('clarify', run_id, '', 'sent')
	return ok_result('assistant clarify', 'Clarification sent for run ${run_id}.', {
		'runId': run_id
	})
}

// assistant_key_file_mode returns the key file's permission bits
// (e.g. "0600"), or "" when the file is missing or unreadable. The
// key itself is never read here beyond existence.
fn assistant_key_file_mode() string {
	path := assistant_key_file()
	st := os.stat(path) or { return '' }
	perm := int(st.mode) & 0o777
	mut digits := ''
	mut rest := perm
	if rest == 0 {
		digits = '0'
	}
	for rest > 0 {
		digits = (rest % 8).str() + digits
		rest /= 8
	}
	for digits.len < 4 {
		digits = '0' + digits
	}
	return digits
}

// assistant_health_report implements `assistant health`: the
// operator diagnosis the architecture doc promises (hornero#174) —
// binary presence and version, enablement, endpoint loopback
// shape, gateway reachability, protocol negotiation, and the key
// file's permissions (never its contents). Read-only; safe to run
// whether or not the assistant is enabled.
pub fn assistant_health_report() CommandResult {
	settings := assistant_load_settings()
	hermes := find_on_path('hermes')
	mut lines := []string{}
	mut data := map[string]string{}
	data['enabled'] = settings.enabled.str()
	lines << 'enabled: ${settings.enabled}'
	loopback := assistant_endpoint_is_loopback(settings.endpoint)
	data['endpoint'] = settings.endpoint
	data['endpointLoopback'] = loopback.str()
	lines << 'endpoint: ${settings.endpoint} (loopback: ${loopback})'
	data['studiedHermes'] = assistant_studied_hermes_commit
	if hermes.len > 0 {
		data['hermes'] = hermes
		ver := run_exec(ExecSpec{
			prog:        hermes
			args:        ['--version']
			timeout_sec: 10
		})
		version_line := ver.output.split_into_lines().first()
		data['hermesVersion'] = version_line
		lines << 'hermes: ${hermes} — ${version_line}'
	} else {
		data['hermes'] = 'not-found'
		lines << 'hermes: not installed (install Hermes through a pinned, auditable package; this CLI never downloads it)'
	}
	key_mode := assistant_key_file_mode()
	data['keyFile'] = assistant_key_file()
	data['keyFileMode'] = key_mode
	lines << if key_mode.len > 0 {
		'key file: present, permissions ${key_mode} (contents never printed)'
	} else {
		'key file: missing (created with 0600 on assistant enable)'
	}
	reachable, compatible, detail := assistant_gateway_state(settings)
	data['gateway'] = if reachable { 'reachable' } else { 'unreachable' }
	data['gatewayDetail'] = detail
	data['protocol'] = if compatible { 'compatible' } else { 'incompatible' }
	data['state'] = assistant_gateway_classify(settings.enabled, hermes.len > 0, reachable,
		compatible)
	lines << 'state: ${data['state']}'
	lines << 'gateway: ${data['gateway']} — ${detail}'
	lines << 'protocol: ${data['protocol']} (negotiates ${assistant_supported_hermes})'
	healthy := settings.enabled && hermes.len > 0 && loopback && reachable && compatible
		&& (key_mode == '0600' || key_mode == '')
	data['healthy'] = healthy.str()
	msg := lines.join('\n')
	return CommandResult{
		command: 'assistant health'
		ok:      healthy
		message: msg
		data:    data
	}
}
