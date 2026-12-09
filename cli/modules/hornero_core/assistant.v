module hornero_core

import crypto.rand
import net.http
import os
import time
import x.json2

// Hornero Assistant (Hermes slice 1): user-level, disabled by default.
// The assistant never runs as root, never auto-answers Hermes approvals,
// and slice 1 exposes read-only tools only. Design contract:
// HorneroOS/docs development/hermes-assistant-architecture.md.

pub const assistant_default_endpoint = 'http://127.0.0.1:8642'
pub const assistant_supported_hermes = 'gateway API /v1 (capabilities-negotiated)'

// Protocol support is negotiated, not version-matched: Hermes exposes
// no gateway semver, so `assistant status` requires the feature flags
// this client actually uses. Studied upstream: NousResearch/hermes-agent
// f14699a1379838862d3020b97785796aa555d36d
// (gateway/platforms/api_server.py, _handle_capabilities).
pub const assistant_studied_hermes_commit = 'f14699a1379838862d3020b97785796aa555d36d'
pub const assistant_required_gateway_features = [
	'run_submission',
	'run_events_sse',
	'run_stop',
	'run_approval_response',
	'approval_events',
]

pub struct AssistantSettings {
pub mut:
	enabled  bool
	endpoint string
	// Stored endpoint that failed validation (never persisted, never used).
	rejected_endpoint string
	// approvals.requirePresence: approve needs a presence proof
	// (assistant_presence.v). Missing or non-boolean = ON.
	require_presence bool = true
}

// Structural loopback validation for the gateway endpoint (hornero#169).
// String-prefix checks accept spellings whose parsed host is not loopback,
// so parse scheme/host/port explicitly: http only, host exactly 127.0.0.1,
// localhost or [::1], no userinfo, port 1-65535 when present, no path
// beyond an optional trailing slash.
pub fn assistant_endpoint_is_loopback(raw string) bool {
	trimmed := raw.trim_space()
	if !trimmed.starts_with('http://') {
		return false
	}
	rest := trimmed['http://'.len..]
	if rest.len == 0 || rest.contains_any(' \t\r\n') {
		return false
	}
	authority := rest.split('/')[0]
	if rest.len > authority.len && rest[authority.len..] != '/' {
		return false
	}
	if authority.contains('@') {
		return false
	}
	mut host := authority
	if authority.starts_with('[') {
		close := authority.index(']') or { return false }
		host = authority[1..close]
		tail := authority[close + 1..]
		if tail.len > 0 {
			if !tail.starts_with(':') {
				return false
			}
			return host == '::1' && assistant_valid_port(tail[1..])
		}
		return host == '::1'
	}
	if authority.contains(':') {
		parts := authority.split(':')
		if parts.len != 2 {
			return false
		}
		host = parts[0]
		if !assistant_valid_port(parts[1]) {
			return false
		}
	}
	return host == '127.0.0.1' || host == 'localhost'
}

fn assistant_valid_port(port string) bool {
	if port.len == 0 || port.len > 5 {
		return false
	}
	for ch in port {
		if ch < `0` || ch > `9` {
			return false
		}
	}
	n := port.int()
	return n >= 1 && n <= 65535
}

// assistant_run_id_valid is the one run-id shape accepted anywhere a
// run id reaches a URL path or an argv: 1-64 of [A-Za-z0-9._-], and
// never a dot-only segment.
pub fn assistant_run_id_valid(id string) bool {
	if id.len == 0 || id.len > 64 || id == '.' || id == '..' {
		return false
	}
	for c in id {
		if !(c.is_letter() || c.is_digit() || c in [`.`, `_`, `-`]) {
			return false
		}
	}
	return true
}

// assistant_cut cuts s to at most n bytes without splitting a UTF-8
// sequence.
pub fn assistant_cut(s string, n int) string {
	if s.len <= n {
		return s
	}
	mut end := n
	for end > 0 && (s[end] & 0xC0) == 0x80 {
		end--
	}
	return s[..end]
}

// assistant_redact_tokens masks secret-shaped tokens that the
// key=value redactor misses: provider key prefixes and the value
// after a secret-looking flag.
pub fn assistant_redact_tokens(s string) string {
	if s.len == 0 {
		return s
	}
	words := s.split(' ')
	mut out := []string{cap: words.len}
	mut mask_next := false
	for w in words {
		mut word := w
		if mask_next && word.len > 0 {
			word = '[redacted]'
			mask_next = false
		} else {
			lower := word.to_lower()
			if lower in ['--password', '--token', '--api-key', '--apikey', '--secret', '-p'] {
				mask_next = lower != '-p'
			}
			for prefix in ['sk-', 'ghp_', 'gho_', 'ghs_', 'ghu_', 'github_pat_', 'xoxb-', 'xoxp-',
				'akia', 'aiza'] {
				idx := lower.index(prefix) or { continue }
				if lower.len - idx >= prefix.len + 16 {
					word = word[..idx] + '[redacted]'
					break
				}
			}
		}
		out << word
	}
	return redact_secrets(out.join(' '))
}

pub struct AssistantEvent {
pub:
	kind string
	data string
}

fn assistant_dir() string {
	paths := resolve_paths()
	return os.join_path(paths.config_dir, 'hornero')
}

pub fn assistant_settings_file() string {
	return os.join_path(assistant_dir(), 'assistant.json')
}

pub fn assistant_key_file() string {
	return os.join_path(assistant_dir(), 'assistant.key')
}

pub fn assistant_load_settings() AssistantSettings {
	raw := os.read_file(assistant_settings_file()) or {
		return AssistantSettings{
			enabled:  false
			endpoint: assistant_default_endpoint
		}
	}
	decoded := json2.decode[json2.Any](raw) or {
		return AssistantSettings{
			enabled:  false
			endpoint: assistant_default_endpoint
		}
	}
	if decoded !is map[string]json2.Any {
		return AssistantSettings{
			enabled:  false
			endpoint: assistant_default_endpoint
		}
	}
	root := decoded.as_map()
	endpoint := if 'endpoint' in root && root['endpoint'] is string {
		root['endpoint'].str()
	} else {
		assistant_default_endpoint
	}
	valid := assistant_endpoint_is_loopback(endpoint)
	return AssistantSettings{
		enabled:           'enabled' in root && root['enabled'] is bool && root['enabled'].bool()
		endpoint:          if valid { endpoint.trim_right('/') } else { assistant_default_endpoint }
		rejected_endpoint: if valid { '' } else { endpoint }
		require_presence:  assistant_settings_require_presence(root)
	}
}

// assistant_settings_require_presence reads approvals.requirePresence;
// only an explicit boolean false turns the requirement off.
fn assistant_settings_require_presence(root map[string]json2.Any) bool {
	if 'approvals' !in root || root['approvals'] !is map[string]json2.Any {
		return true
	}
	approvals := root['approvals'].as_map()
	if 'requirePresence' in approvals && approvals['requirePresence'] is bool {
		return approvals['requirePresence'].bool()
	}
	return true
}

fn assistant_save_settings(settings AssistantSettings) ! {
	os.mkdir_all(assistant_dir())!
	// approvals.requirePresence is preserved across enable/disable.
	body := json2.encode({
		'enabled':   json2.Any(settings.enabled)
		'endpoint':  json2.Any(settings.endpoint)
		'approvals': json2.Any({
			'requirePresence': json2.Any(settings.require_presence)
		})
	}, escape_unicode: true)
	os.write_file(assistant_settings_file(), body + '\n')!
	os.chmod(assistant_settings_file(), 0o600) or {}
}

fn assistant_load_key() string {
	env := os.getenv('HORNERO_ASSISTANT_KEY')
	if env.len > 0 {
		return env
	}
	return os.read_file(assistant_key_file()) or { '' }.trim_space()
}

// New keys come from the OS CSPRNG (hornero#170): 32 random bytes,
// hex-encoded. Never derive a credential from time/pid/path again.
fn assistant_generate_key() !string {
	raw := rand.bytes(32)!
	return raw.hex()
}

struct AssistantEnsuredKey {
	value   string
	created bool
}

fn assistant_remove_generated_key(key string) ! {
	path := assistant_key_file()
	staged := assistant_setup_stage_matching_file(path, '${key}\n')!
	assistant_setup_remove_temp_file(staged)
}

fn assistant_ensure_key() !AssistantEnsuredKey {
	existing := os.read_file(assistant_key_file()) or { '' }.trim_space()
	if existing.len >= 16 {
		return AssistantEnsuredKey{
			value: existing
		}
	}
	key := assistant_generate_key()!
	os.mkdir_all(assistant_dir())!
	os.write_file(assistant_key_file(), key + '\n')!
	os.chmod(assistant_key_file(), 0o600) or {
		chmod_error := err.msg()
		assistant_remove_generated_key(key) or {
			return error('cannot restrict the local assistant key permissions: ${chmod_error}; cleanup failed: ${err.msg()}')
		}
		return error('cannot restrict the local assistant key permissions: ${chmod_error}')
	}
	return AssistantEnsuredKey{
		value:   key
		created: true
	}
}

// assistant_tool_argv is the exhaustive slice-1 read-only allowlist.
// Unknown tools and unsafe ids are rejected; nothing here mutates state.
pub fn assistant_tool_argv(tool string, arg string) ![]string {
	match tool {
		'system_info' {
			return ['horneroctl', 'system', 'info', '--json']
		}
		'appearance_status' {
			return ['horneroctl', 'appearance', 'status', '--json']
		}
		'theme_list' {
			return ['horneroctl', 'appearance', 'theme', 'list', '--json']
		}
		'theme_show' {
			if arg.len == 0 || arg.contains('/') || arg.contains('..') {
				return error('theme_show needs a plain theme id')
			}
			return ['horneroctl', 'appearance', 'theme', 'show', arg, '--json']
		}
		'gtk_list' {
			return ['horneroctl', 'appearance', 'gtk', 'list', '--json']
		}
		'gtk_current' {
			return ['horneroctl', 'appearance', 'gtk', 'current', '--json']
		}
		'package_updates' {
			return ['horneroctl', 'package', 'updates', '--json']
		}
		else {
			return error('tool not in the assistant read-only allowlist: ${tool}')
		}
	}
}

pub fn assistant_tools_report() CommandResult {
	mut names := []string{}
	for tool in ['system_info', 'appearance_status', 'theme_list', 'theme_show', 'gtk_list',
		'gtk_current', 'package_updates'] {
		argv := assistant_tool_argv(tool, 'example') or { continue }
		names << '${tool} -> ${argv.join(' ')}'
	}
	return ok_result('assistant tools', 'Read-only tools the assistant may call (slice 1). Mutations need a later, approval-gated slice.', {
		'tools': names.join('; ')
		'class': 'safe-read-only'
	})
}

pub const assistant_knowledge_max_chars = 8000

// assistant_knowledge_markdown renders the knowledge snapshot as a
// bounded Markdown document (hornero#191): the export format for
// agents that cannot execute commands. Bounded by construction —
// entries are appended whole until the cap, then a truncation note
// points back to the live command instead of a stale full copy.
pub fn assistant_knowledge_markdown(generated_by string, generated_at string, tools string) string {
	mut lines := []string{}
	lines << '# HorneroOS assistant knowledge'
	lines << ''
	lines << 'Generated by ${generated_by} at ${generated_at}. Regenerate instead of copying by hand; truth is `horneroctl assistant tools --json`.'
	lines << ''
	lines << 'Safety: read-only tools only (class: safe-read-only). Approvals are never auto-answered; approve/deny are explicit user actions. The assistant is disabled by default, never required, and never runs as root. Transport: loopback http://127.0.0.1:8642 with a local Bearer key (0600), never printed.'
	lines << ''
	lines << '## Read-only tools'
	lines << ''
	for entry in tools.split('; ') {
		parts := entry.split_nth(' -> ', 2)
		if parts.len == 2 {
			lines << '- `${parts[0]}` — `${parts[1]}`'
		} else if entry.trim_space().len > 0 {
			lines << '- `${entry.trim_space()}`'
		}
		if lines.join('\n').len > assistant_knowledge_max_chars - 160 {
			lines << '- … (truncated; run `horneroctl assistant tools --json` for the live list)'
			break
		}
	}
	md := lines.join('\n')
	if md.len > assistant_knowledge_max_chars {
		return md[..assistant_knowledge_max_chars]
	}
	return md
}

// assistant_knowledge_report renders the live read-only catalogue as a
// dated, provenance-stamped snapshot for agents that cannot execute
// commands. It is generated from the same allowlist as `tools`, so it
// cannot drift from what the assistant may actually call; it never
// embeds the gateway key or any local secret.
pub fn assistant_knowledge_report() CommandResult {
	report := assistant_tools_report()
	tools := report.data['tools'] or { '' }
	by := cli_version()
	at := time.now().format()
	return ok_result('assistant knowledge', assistant_knowledge_markdown(by, at, tools), {
		'generated_by': by
		'generated_at': at
		'tools':        tools
		'class':        'safe-read-only'
		'transport':    'loopback http://127.0.0.1:8642, local Bearer [REDACTED] (0600), never printed'
		'approvals':    'never auto-answered; approve/deny are explicit user actions'
		'default':      'assistant disabled by default, never required, never root'
	})
}

// SseStreamParser incrementally parses a Hermes SSE stream.
// feed() accepts arbitrary chunk boundaries (a line may be split
// across chunks) and returns the events completed by that chunk;
// finish() flushes a trailing event without a blank separator.
pub struct SseStreamParser {
mut:
	buffer     string
	kind       string = 'message'
	data_lines []string
}

pub fn (mut p SseStreamParser) feed(chunk string) []AssistantEvent {
	p.buffer += chunk
	mut events := []AssistantEvent{}
	for {
		idx := p.buffer.index('\n') or { break }
		line := p.buffer[..idx]
		p.buffer = p.buffer[idx + 1..]
		if ev := p.feed_line(line) {
			events << ev
		}
	}
	return events
}

pub fn (mut p SseStreamParser) finish() []AssistantEvent {
	mut events := []AssistantEvent{}
	if p.buffer.len > 0 {
		line := p.buffer
		p.buffer = ''
		if ev := p.feed_line(line) {
			events << ev
		}
	}
	if p.data_lines.len > 0 {
		events << AssistantEvent{
			kind: p.kind
			data: p.data_lines.join('\n')
		}
		p.data_lines = []string{}
		p.kind = 'message'
	}
	return events
}

fn (mut p SseStreamParser) feed_line(line string) ?AssistantEvent {
	trimmed := line.trim_space()
	if trimmed.len == 0 {
		if p.data_lines.len > 0 {
			ev := AssistantEvent{
				kind: p.kind
				data: p.data_lines.join('\n')
			}
			p.data_lines = []string{}
			p.kind = 'message'
			return ev
		}
		return none
	}
	if trimmed.starts_with('event:') {
		p.kind = trimmed[6..].trim_space()
	} else if trimmed.starts_with('data:') {
		p.data_lines << trimmed[5..].trim_space()
	}
	return none
}

// parse_sse_events parses a whole Hermes SSE body into typed events.
// Pure and fixture-tested; unknown fields are preserved as raw data.
pub fn parse_sse_events(body string) []AssistantEvent {
	mut parser := SseStreamParser{}
	mut events := parser.feed(body)
	events << parser.finish()
	return events
}

// assistant_event_text extracts the streamed text delta of a single
// event (delta/text/content fields); final-output fields are handled
// by assistant_collect_text / assistant_event_final.
pub fn assistant_event_text(event AssistantEvent) string {
	decoded := json2.decode[json2.Any](event.data) or { return '' }
	if decoded !is map[string]json2.Any {
		return ''
	}
	root := decoded.as_map()
	mut text := ''
	for key in ['delta', 'text', 'content'] {
		if key in root && root[key] is string {
			text += root[key].str()
		}
	}
	return text
}

pub fn assistant_event_final(event AssistantEvent) string {
	decoded := json2.decode[json2.Any](event.data) or { return '' }
	if decoded !is map[string]json2.Any {
		return ''
	}
	root := decoded.as_map()
	for key in ['output', 'result', 'final'] {
		if key in root && root[key] is string {
			return root[key].str()
		}
	}
	return ''
}

pub struct AssistantPending {
pub:
	kind    string // approval | clarify | none
	detail  string
	choices []string
}

// assistant_pending_request finds an approval.request or clarify event
// in a run's events. Hermes emits approval.request payloads with a
// redacted command and the choices the client may send back; nothing
// here answers them — the user decides via assistant approve/clarify.
pub fn assistant_pending_request(events []AssistantEvent) AssistantPending {
	for event in events {
		decoded := json2.decode[json2.Any](event.data) or { continue }
		if decoded !is map[string]json2.Any {
			continue
		}
		root := decoded.as_map()
		kind := if 'type' in root && root['type'] is string {
			root['type'].str()
		} else {
			event.kind
		}
		if kind == 'approval.request' || kind == 'approval' {
			detail := if 'command' in root && root['command'] is string {
				root['command'].str()
			} else if 'description' in root && root['description'] is string {
				root['description'].str()
			} else {
				'a tool action'
			}
			mut choices := []string{}
			if 'choices' in root && root['choices'] is []json2.Any {
				for c in root['choices'].as_array() {
					if c is string {
						choices << c.str()
					}
				}
			}
			return AssistantPending{
				kind:    'approval'
				detail:  detail
				choices: choices
			}
		}
		if kind == 'clarify.request' || kind == 'clarify' {
			question := if 'question' in root && root['question'] is string {
				root['question'].str()
			} else {
				'Hermes needs more information.'
			}
			return AssistantPending{
				kind:   'clarify'
				detail: question
			}
		}
	}
	return AssistantPending{
		kind: 'none'
	}
}

// assistant_status_approval_state reads a run-status body and says
// whether an approval is outstanding right now: 1 pending, 0 not
// pending (resolved), -1 unknown. The event log keeps every
// approval.request ever emitted, so an event alone cannot tell a live
// request from one already decided (e.g. when following a run after
// the user approved); the run status is the authority.
pub fn assistant_status_approval_state(status_body string) int {
	decoded := json2.decode[json2.Any](status_body) or { return -1 }
	if decoded !is map[string]json2.Any {
		return -1
	}
	root := decoded.as_map()
	if 'pending_controls' in root && root['pending_controls'] is []json2.Any {
		for control in root['pending_controls'].as_array() {
			if control is map[string]json2.Any {
				c := control.as_map()
				if 'kind' in c && c['kind'] is string && c['kind'].str() == 'approval' {
					return 1
				}
			}
		}
		return 0
	}
	if 'status' in root && root['status'] is string {
		return if root['status'].str() == 'waiting_for_approval' { 1 } else { 0 }
	}
	return -1
}

// assistant_approval_still_pending verifies an approval event against
// the run status. Unknown (unreachable/old gateway) keeps the
// event-based answer so a real request is never hidden; only a
// definite "not pending" status suppresses it. `retries` re-checks a
// definite no, because the status can lag the event by a moment on a
// run that has just blocked.
fn assistant_approval_still_pending(settings AssistantSettings, run_id string, retries int) bool {
	for attempt in 0 .. retries + 1 {
		resp := assistant_http(settings, .get, '/v1/runs/${run_id}', '') or { return true }
		if resp.status_code >= 400 {
			return true
		}
		state := assistant_status_approval_state(resp.body)
		if state != 0 {
			return true
		}
		if attempt < retries {
			time.sleep(150 * time.millisecond)
		}
	}
	return false
}

// assistant_events_report is the read-only `events` view: it reports a
// run's outcome and never denies or stops anything. Pass enforce (CLI
// --enforce) to apply the run's mode — deny Ask/Chat approvals, stop
// a run that ran tools — exactly like a live stream does.
pub fn assistant_events_report(run_id string) CommandResult {
	return assistant_events_report_opts(run_id, false)
}

pub fn assistant_events_report_opts(run_id string, enforce bool) CommandResult {
	settings := assistant_load_settings()
	if !settings.enabled {
		return fail_result('assistant events', 'Assistant is disabled. Enable it first: horneroctl assistant enable --yes')
	}
	if !assistant_run_id_valid(run_id) {
		return fail_result('assistant events', 'Missing or invalid run id. Example: horneroctl assistant events run_abc123')
	}
	resp := assistant_http(settings, .get, '/v1/runs/${run_id}/events', '') or {
		return fail_result('assistant events', 'Cannot reach the Hermes gateway: ${err.msg()}')
	}
	if resp.status_code >= 400 {
		return fail_result('assistant events', 'Hermes returned no events for run ${run_id} (HTTP ${resp.status_code}). The run id may be wrong or expired.')
	}
	events := parse_sse_events(resp.body)
	mut tracker := &AssistantDenyTracker{}
	result := assistant_events_outcome_mode_ex('assistant events', run_id, events, assistant_run_mode(run_id),
		enforce, mut tracker)
	assistant_log_append('events', run_id, if enforce { 'enforce' } else { 'read-only' }, if result.ok {
		'ok'
	} else {
		'not-completed'
	})
	return result
}

// assistant_event_trace classifies the non-answer activity of a run:
// the gateway maps provider reasoning previews to tool.progress events
// with tool_name "_thinking" (capability reasoning_streaming), tool
// lifecycle to tool.started/completed/failed, and mid-turn notes to
// assistant.commentary. This is the provider's emitted activity trace,
// never the model's raw chain-of-thought (providers do not expose it).
// Returns (kind, text) with kind thinking|tool|commentary, or ('','').
pub fn assistant_event_trace(event AssistantEvent) (string, string) {
	kind, text := assistant_event_trace_raw(event)
	return kind, if text.len > 0 { assistant_redact_tokens(text) } else { text }
}

fn assistant_event_trace_raw(event AssistantEvent) (string, string) {
	decoded := json2.decode[json2.Any](event.data) or { return '', '' }
	if decoded !is map[string]json2.Any {
		return '', ''
	}
	root := decoded.as_map()
	kind := if 'event' in root && root['event'] is string {
		root['event'].str()
	} else if 'type' in root && root['type'] is string {
		root['type'].str()
	} else {
		event.kind
	}
	field := fn (m map[string]json2.Any, k string) string {
		if k in m && m[k] is string {
			return m[k].str()
		}
		return ''
	}
	tool_name := if field(root, 'tool').len > 0 {
		field(root, 'tool')
	} else {
		field(root, 'tool_name')
	}
	match kind {
		'tool.progress' {
			delta := field(root, 'delta')
			if tool_name == '_thinking' {
				if delta.len > 0 {
					return 'thinking', delta
				}
				return '', ''
			}
			if tool_name.len > 0 && delta.len > 0 {
				return 'tool', '${tool_name}: ${delta}'
			}
			return '', ''
		}
		'tool.started' {
			if tool_name.len == 0 {
				return '', ''
			}
			preview := field(root, 'preview')
			if preview.len > 0 {
				short := if preview.len > 120 {
					assistant_cut(preview, 120) + '…'
				} else {
					preview
				}
				return 'tool', '▸ ${tool_name}: ${short}'
			}
			return 'tool', '▸ ${tool_name}'
		}
		'tool.completed' {
			if tool_name.len == 0 {
				return '', ''
			}
			failed := 'error' in root && root['error'] is bool && root['error'].bool()
			if failed {
				return 'tool', '✗ ${tool_name}'
			}
			return 'tool', '✓ ${tool_name}'
		}
		'tool.failed' {
			if tool_name.len > 0 {
				return 'tool', '✗ ${tool_name}'
			}
			return '', ''
		}
		'assistant.commentary' {
			text := field(root, 'text')
			if text.len > 0 {
				return 'commentary', text
			}
			return '', ''
		}
		else {
			return '', ''
		}
	}
}

// assistant_trace_text joins the trace lines of a run (capped), for
// buffered results that have no live channel.
pub fn assistant_trace_text(events []AssistantEvent) string {
	mut lines := []string{}
	for event in events {
		kind, text := assistant_event_trace(event)
		if kind.len > 0 && text.len > 0 {
			lines << text
		}
	}
	joined := lines.join('\n')
	if joined.len > 8192 {
		return assistant_cut(joined, 8192)
	}
	return joined
}

// assistant_collect_text extracts user-visible text from run events:
// token deltas first (delta/text fields), else the final output field.
pub fn assistant_collect_text(events []AssistantEvent) string {
	mut streamed := ''
	mut final := ''
	for event in events {
		streamed += assistant_event_text(event)
		f := assistant_event_final(event)
		if f.len > 0 {
			final = f
		}
	}
	return if streamed.len > 0 { streamed } else { final }
}

fn assistant_http(settings AssistantSettings, method http.Method, path string, body string) !http.Response {
	return assistant_http_ex(settings, method, path, body, {})
}

// Bounds for gateway work (hornero#172): a stuck or hostile local
// gateway must not hang the CLI or grow memory without limit.
pub const assistant_max_response_bytes = 8 * 1024 * 1024
pub const assistant_max_stream_bytes = 32 * 1024 * 1024
pub const assistant_max_stream_events = 8192

fn assistant_check_size(seen int, cap int, what string) ! {
	if seen > cap {
		return error('Hermes gateway ${what} exceeded the ${cap}-byte/event safety cap; refusing to keep buffering. Check the gateway, then retry.')
	}
}

fn assistant_http_ex(settings AssistantSettings, method http.Method, path string, body string, extra map[string]string) !http.Response {
	mut req := http.Request{
		method:       method
		url:          settings.endpoint.trim_right('/') + path
		data:         body
		read_timeout: 30 * time.second
	}
	key := assistant_load_key()
	mut headers := {
		'Content-Type': 'application/json'
	}
	if key.len > 0 {
		headers['Authorization'] = 'Bearer ${key}'
	}
	for k, v in extra {
		headers[k] = v
	}
	req.header = http.new_custom_header_from_map(headers)!
	mut seen := 0
	req.on_progress_body = fn [mut seen] (_req &http.Request, chunk []u8, _so_far u64, _expected u64, _status int) ! {
		seen += chunk.len
		assistant_check_size(seen, assistant_max_response_bytes, 'response')!
	}
	resp := req.do()!
	assistant_check_size(resp.body.len, assistant_max_response_bytes, 'response')!
	return resp
}
