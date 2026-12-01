module hornero_core

import crypto.ed25519
import crypto.sha256
import encoding.base64
import os
import time
import x.json2

#flag linux -D_GNU_SOURCE
#include <errno.h>
#include <sys/stat.h>

fn C.renameat2(oldfd int, oldpath &char, newfd int, newpath &char, flags u32) int
fn C.lstat(path &char, metadata voidptr) int

pub struct CommunityPluginOptions {
pub:
	value             string
	dry_run           bool
	yes               bool
	expected_revision string
	offline           bool
}

const plugin_receipt_schema_version = 2
const plugin_system_source_prefix = 'system-bundle://'
const plugin_bundled_catalog_max_bytes = 16 * 1024 * 1024

struct CommunityPluginReceipt {
pub mut:
	schema_version int
	id             string
	name           string
	version        string
	source         string
	revision       string
	installed_at   string
	// Enabled is the runtime lifecycle flag (M2). Receipts written before
	// this field existed decode as disabled: installed plugins never run
	// until the user explicitly enables them.
	enabled bool
	// TrustedHash records the payload SHA-256 the user explicitly
	// trusted via `plugin trust` (shell#251 local trust model).
	// Receipts written before this field decode as untrusted.
	// Official-catalogue receipts do not need it: their provenance is
	// the reviewed HorneroOS/plugins repo plus the catalogue hash.
	trusted_hash         string
	catalog_sha256       string
	catalog_capabilities json2.Any
	// v2 receipt fields (backward-compatible with schema_version 1):
	user_decision                 string
	authorized_sha256             string
	install_scope                 string
	authorized_capabilities       json2.Any
	decision_source               string
	decision_at                   string
	previous_catalog_sha256       string
	previous_catalog_capabilities json2.Any
	previous_payload_sha256       string
	previous_trusted_hash         string
	previous_revision             string
	previous_version              string
}

struct CommunityPluginListEntry {
	id                    string
	name                  string
	version               string
	installed             bool
	enabled               bool
	trust                 string
	source                string
	revision              string
	catalog_sha256        string
	capabilities          json2.Any
	capabilities_verified bool
	rollback_available    bool
	// Who vouches for this payload, in words: the official catalogue,
	// a verified author key, a local trust record, or nobody ('').
	signer string
	// Multi-root discovery & composition lifecycle fields (additive):
	scope            string
	path             string
	provenance       string
	authorized       bool
	user_decision    string
	update_available bool
	reauth_required  bool
}

fn community_plugin_receipt_valid(record CommunityPluginReceipt, id string) bool {
	return record.schema_version in [1, 2] && record.id == id && community_plugin_valid_id(record.id)
}

fn community_plugin_effective_scope(record CommunityPluginReceipt) string {
	if record.install_scope in ['system', 'user'] {
		return record.install_scope
	}
	if record.source.starts_with(plugin_system_source_prefix) {
		return 'system'
	}
	return 'user'
}

fn community_plugin_effective_decision(record CommunityPluginReceipt) string {
	if record.user_decision in ['unset', 'enabled', 'disabled', 'removed'] {
		return record.user_decision
	}
	if record.schema_version == 1 {
		return if record.enabled { 'enabled' } else { 'disabled' }
	}
	return 'unset'
}

fn community_plugin_effective_authorized_sha256(record CommunityPluginReceipt) string {
	if record.authorized_sha256.len > 0 {
		return record.authorized_sha256
	}
	if record.schema_version == 1 {
		if record.trusted_hash.len > 0 {
			return record.trusted_hash
		}
		if record.source == plugin_catalog_source && record.enabled && record.catalog_sha256.len > 0 {
			return record.catalog_sha256
		}
	}
	return ''
}

fn community_plugin_write_receipt(receipt_path string, record CommunityPluginReceipt) ! {
	os.mkdir_all(os.dir(receipt_path))!
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(record, escape_unicode: true) + '\n')!
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rm(tmp) or {}
		return err
	}
}

fn community_plugin_cap_list(caps json2.Any, key string) []string {
	if caps !is map[string]json2.Any {
		return []
	}
	m := caps.as_map()
	val := m[key] or { return [] }
	if val !is []json2.Any {
		return []
	}
	mut out := []string{}
	for item in val.as_array() {
		if item is string {
			s := item.str()
			if s !in out {
				out << s
			}
		}
	}
	return out
}

fn community_plugin_has_privileged_capabilities(caps json2.Any) bool {
	if caps !is map[string]json2.Any {
		return false
	}
	for key in ['processCommands', 'networkHosts', 'actions', 'providers'] {
		if community_plugin_cap_list(caps, key).len > 0 {
			return true
		}
	}
	return false
}

fn community_plugin_normalize_caps(caps json2.Any) json2.Any {
	is_map := caps is map[string]json2.Any
	if is_map {
		return caps
	}
	return json2.Any(map[string]json2.Any{})
}

fn community_plugin_capabilities_escalated(baseline json2.Any, current json2.Any) bool {
	if current !is map[string]json2.Any {
		return false
	}
	if baseline !is map[string]json2.Any {
		return community_plugin_has_privileged_capabilities(current)
	}
	for key in ['processCommands', 'networkHosts', 'actions', 'providers'] {
		allowed := community_plugin_cap_list(baseline, key)
		for item in community_plugin_cap_list(current, key) {
			if item !in allowed {
				return true
			}
		}
	}
	return false
}

fn community_plugin_declared_capabilities(record CommunityPluginReceipt, plugin_dir string) json2.Any {
	if record.source == plugin_catalog_source {
		if record.catalog_capabilities is map[string]json2.Any
			&& record.catalog_sha256.len > 0
			&& community_plugin_payload_hash(plugin_dir) == record.catalog_sha256 {
			return record.catalog_capabilities
		}
		manifest := community_plugin_manifest(plugin_dir) or {
			return json2.Any(map[string]json2.Any{})
		}
		if 'capabilities' in manifest && manifest['capabilities'] is map[string]json2.Any {
			return manifest['capabilities']
		}
		return json2.Any(map[string]json2.Any{})
	}
	manifest := community_plugin_manifest(plugin_dir) or {
		return json2.Any(map[string]json2.Any{})
	}
	if 'capabilities' in manifest && manifest['capabilities'] is map[string]json2.Any {
		return manifest['capabilities']
	}
	return json2.Any(map[string]json2.Any{})
}

// Manifest schema this horneroctl installs and enables. A validator that
// does not declare support for it (via `--info`) is a different Shell
// generation and must not judge packages for this one.
const plugin_validator_schema = 3

// community_plugin_validator_candidates lists the validators that could
// judge a package, best first: the one shipped in the running Shell's own
// tree (always the version of the PluginKit actually being run), then the
// packaged one, then PATH. HORNERO_PLUGIN_VALIDATOR is handled separately
// because an explicit override is never second-guessed.
pub fn community_plugin_validator_candidates() []string {
	mut found := []string{}
	tree := os.join_path(resolve_quickshell_config_dir(), 'scripts', 'validate_plugin.py')
	for candidate in [tree, '/usr/lib/hornero/hornero-shell-plugin-validate',
		find_on_path('hornero-shell-plugin-validate')] {
		if candidate.len > 0 && os.is_file(candidate) && candidate !in found {
			found << candidate
		}
	}
	return found
}

fn community_plugin_validator_spec(validator string, args []string, timeout_sec int) ExecSpec {
	if validator.ends_with('.py') && !os.is_executable(validator) {
		mut full_args := [validator]
		full_args << args
		return ExecSpec{
			prog:        'python3'
			args:        full_args
			timeout_sec: timeout_sec
		}
	}
	return ExecSpec{
		prog:        validator
		args:        args
		timeout_sec: timeout_sec
	}
}

// community_plugin_validator_supports asks a validator which manifest
// schemas it accepts. Validators that predate `--info` fail the probe and
// are treated as an older generation.
fn community_plugin_validator_supports(validator string) bool {
	report := run_exec(community_plugin_validator_spec(validator, ['--info'], 5))
	if !report.ok {
		return false
	}
	info := json2.decode[map[string]json2.Any](report.output.trim_space()) or { return false }
	versions := info['schemaVersions'] or { return false }
	if versions is []json2.Any {
		for version in versions {
			if version.int() == plugin_validator_schema {
				return true
			}
		}
	}
	return false
}

pub fn resolve_community_plugin_validator() string {
	override := os.getenv('HORNERO_PLUGIN_VALIDATOR')
	if override.len > 0 { return override }
	candidates := community_plugin_validator_candidates()
	for candidate in candidates {
		if community_plugin_validator_supports(candidate) { return candidate }
	}
	// No candidate matches this generation: hand back the first one so the
	// caller can name it in the mismatch error.
	return if candidates.len > 0 { candidates[0] } else { '' }
}

fn community_plugin_roots() (string, string) {
	paths := resolve_paths()
	return os.join_path(paths.data_dir, 'hornero', 'plugins'), os.join_path(paths.state_dir,
		'hornero', 'plugins', 'receipts')
}

fn community_plugin_valid_id(id string) bool {
	first := id.len > 0 && ((id[0] >= `a` && id[0] <= `z`) || (id[0] >= `0` && id[0] <= `9`))
	if id.len == 0 || id.len > 48 || !first || id[id.len - 1] == `-` {
		return false
	}
	for c in id.bytes() {
		if !(c >= `a` && c <= `z`) && !(c >= `0` && c <= `9`) && c != `-` { return false }
	}
	return true
}

fn community_plugin_valid_revision(revision string) bool {
	if revision.len != 40 && revision.len != 64 {
		return false
	}
	for c in revision.bytes() {
		if !(c >= `0` && c <= `9`) && !(c >= `a` && c <= `f`) && !(c >= `A` && c <= `F`) {
			return false
		}
	}
	return true
}

fn community_plugin_safe_source(source string) bool {
	if !source.starts_with('https://') || source.contains('@') || source.contains('?')
		|| source.contains('#') || source.contains('\\') || source.contains('..') {
		return false
	}
	for c in source.bytes() {
		if !(c.is_alnum() || c in [`:`, `/`, `.`, `-`, `_`, `+`]) { return false }
	}
	return source.count('/') >= 3
}

fn community_plugin_string(value json2.Any) ?string {
	match value {
		string { return value }
		else { return none }
	}
}

fn community_plugin_manifest(path string) !map[string]json2.Any {
	raw := os.read_file(os.join_path(path, 'manifest.json')) or {
		return error('plugin manifest.json is missing or unreadable')
	}
	return json2.decode[map[string]json2.Any](raw) or {
		return error('plugin manifest.json is not valid JSON: ${err.msg()}')
	}
}

fn community_plugin_run_validator(path string) !string {
	validator := resolve_community_plugin_validator()
	if validator.len == 0 || !os.is_file(validator) {
		return error('Hornero Shell plugin validator is not installed. Install a compatible hornero-shell package first, or point HORNERO_PLUGIN_VALIDATOR at scripts/validate_plugin.py of the running Shell.')
	}
	if os.getenv('HORNERO_PLUGIN_VALIDATOR').len == 0 && !community_plugin_validator_supports(validator) {
		return error('plugin validator ${validator} is older than this horneroctl (it does not accept manifest schemaVersion ${plugin_validator_schema}). Update the hornero-shell package, or set HORNERO_PLUGIN_VALIDATOR to scripts/validate_plugin.py from the Shell you are running.')
	}
	report := run_exec(community_plugin_validator_spec(validator, [path], 20))
	if !report.ok { return error('plugin validation failed: ${report.output}') }
	return report.output
}

pub fn community_plugin_validate_report(opts CommunityPluginOptions) CommandResult {
	if opts.value.len == 0 {
		return fail_result('plugin validate', 'missing package directory.\nExample: horneroctl plugin validate ./my-plugin')
	}
	path := os.abs_path(opts.value)
	if !os.is_dir(path) {
		return fail_result('plugin validate', 'package directory not found: ${path}')
	}
	result := community_plugin_run_validator(path) or {
		return fail_result('plugin validate', err.msg())
	}
	return ok_result('plugin validate', if result.len > 0 {
		result
	} else {
		'plugin package is valid'
	}, {
		'path': path
	})
}

pub fn community_plugin_install_report(opts CommunityPluginOptions) CommandResult {
	if opts.value.len == 0 {
		return fail_result('plugin install', 'missing HTTPS Git URL.\nExample: horneroctl plugin install https://github.com/example/my-plugin.git --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return fail_result('plugin install', 'refusing to install without --yes (preview with --dry-run).\nExample: horneroctl plugin install https://github.com/example/my-plugin.git --dry-run')
	}
	if !community_plugin_safe_source(opts.value) {
		return fail_result('plugin install', 'source must be an HTTPS Git URL without credentials, query strings, or fragments')
	}
	root, _ := community_plugin_roots()
	if opts.dry_run {
		return ok_result('plugin install', 'would clone, validate, and copy the inert plugin package under ${root}; this does not load or sandbox its QML.', {
			'dry_run': 'true'
			'source':  opts.value
		})
	}
	git := if os.getenv('HORNERO_GIT_BIN').len > 0 {
		os.getenv('HORNERO_GIT_BIN')
	} else {
		find_on_path('git')
	}
	env := find_on_path('env')
	if git.len == 0 || env.len == 0 {
		return fail_result('plugin install', 'git and env are required to install a plugin')
	}
	os.mkdir_all(root) or { return fail_result('plugin install', 'cannot create plugin data directory: ${err.msg()}') }
	stage := os.join_path(root, '.staging-${os.getpid()}-${time.now().unix_milli()}')
	clone := run_exec(ExecSpec{
		prog:        env
		args:        ['GIT_TERMINAL_PROMPT=0', 'GIT_CONFIG_NOSYSTEM=1', 'GIT_CONFIG_GLOBAL=/dev/null',
			git, '-c', 'core.hooksPath=/dev/null', '-c', 'credential.helper=', '-c',
			'protocol.allow=never', '-c', 'protocol.https.allow=always', 'clone', '--depth', '1',
			'--no-tags', '--', opts.value, stage]
		timeout_sec: 120
	})
	if !clone.ok {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', 'git clone failed: ${clone.output}')
	}
	revision_result := run_exec(ExecSpec{
		prog:        git
		args:        ['-C', stage, 'rev-parse', '--verify', 'HEAD^{commit}']
		timeout_sec: 10
	})
	revision := revision_result.output.trim_space()
	if !revision_result.ok || !community_plugin_valid_revision(revision) {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', 'cannot record a valid Git commit for the staged plugin; refusing to install unpinned data')
	}
	if os.is_dir(os.join_path(stage, '.git')) {
		os.rmdir_all(os.join_path(stage, '.git')) or {
			os.rmdir_all(stage) or {}
			return fail_result('plugin install', 'cannot remove Git metadata from staged package: ${err.msg()}')
		}
	}
	community_plugin_run_validator(stage) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', err.msg())
	}
	manifest := community_plugin_manifest(stage) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', err.msg())
	}
	id := community_plugin_string(manifest['id'] or { json2.Any('') }) or { '' }
	name := community_plugin_string(manifest['name'] or { json2.Any('') }) or { '' }
	version := community_plugin_string(manifest['version'] or { json2.Any('') }) or { '' }
	if !community_plugin_valid_id(id) || name.len == 0 || version.len == 0 {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', 'validated manifest is missing a usable id, name, or version')
	}
	destination := os.join_path(root, id)
	if os.exists(destination) || os.is_link(destination) {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', 'plugin ${id} already has a data directory; remove it explicitly before reinstalling')
	}
	os.rename(stage, destination) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install', 'cannot install validated package: ${err.msg()}')
	}
	now_ms := time.now().unix_milli().str()
	receipt := CommunityPluginReceipt{
		schema_version: plugin_receipt_schema_version
		id:             id
		name:           name
		version:        version
		source:         opts.value
		revision:       revision
		installed_at:   now_ms
		install_scope:  'user'
		user_decision:  'unset'
	}
	_, receipts := community_plugin_roots()
	community_plugin_write_receipt(os.join_path(receipts, '${id}.json'), receipt) or {
		os.rmdir_all(destination) or {}
		return fail_result('plugin install', 'cannot save plugin receipt: ${err.msg()}')
	}
	return ok_result('plugin install', 'installed ${name} ${version} as inert package data. Third-party QML is not loaded or sandboxed.', {
		'id':       id
		'path':     destination
		'revision': revision
	})
}

fn community_plugin_find_symlink(path string) string {
	if os.is_link(path) {
		return path
	}
	if !os.is_dir(path) {
		return ''
	}
	entries := os.ls(path) or { return '' }
	for entry in entries {
		found := community_plugin_find_symlink(os.join_path(path, entry))
		if found.len > 0 {
			return found
		}
	}
	return ''
}

fn community_plugin_find_vcs(path string) string {
	if !os.is_dir(path) || os.is_link(path) {
		return ''
	}
	entries := os.ls(path) or { return '' }
	for entry in entries {
		full := os.join_path(path, entry)
		if entry == '.git' {
			return full
		}
		found := community_plugin_find_vcs(full)
		if found.len > 0 {
			return found
		}
	}
	return ''
}

// community_plugin_symlink_component returns the first symlinked path
// component of an absolute path (including parents), or ''.
fn community_plugin_symlink_component(path string) string {
	mut cur := ''
	for part in path.split('/') {
		if part.len == 0 {
			continue
		}
		cur += '/' + part
		if os.is_link(cur) {
			return cur
		}
	}
	return ''
}

fn community_plugin_copy_local_dir(src string, dst string) ! {
	if os.is_link(src) {
		return error('refusing to copy a symbolic link in the local plugin package: ${src}')
	}
	os.mkdir_all(dst)!
	for entry in os.ls(src)! {
		if entry == '.git' {
			return error('refusing to copy VCS metadata in the local plugin package: ${os.join_path(src, entry)}')
		}
		s := os.join_path(src, entry)
		d := os.join_path(dst, entry)
		if os.is_link(s) {
			return error('refusing to copy a symbolic link in the local plugin package: ${s}')
		} else if os.is_dir(s) {
			community_plugin_copy_local_dir(s, d)!
		} else if os.is_file(s) {
			os.cp(s, d)!
		} else {
			return error('refusing to copy a non-regular entry in the local plugin package: ${s}')
		}
	}
}

pub fn community_plugin_install_local_report(opts CommunityPluginOptions) CommandResult {
	if opts.value.len == 0 {
		return fail_result('plugin install-local', 'missing local package directory.\nExample: horneroctl plugin install-local ./my-plugin --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return fail_result('plugin install-local', 'refusing to install without --yes (preview with --dry-run).\nExample: horneroctl plugin install-local ./my-plugin --dry-run')
	}
	source := os.abs_path(opts.value)
	symlink_component := community_plugin_symlink_component(source)
	if symlink_component.len > 0 {
		return fail_result('plugin install-local', 'refusing to install from a path with a symlinked component: ${symlink_component}')
	}
	if !os.is_dir(source) {
		return fail_result('plugin install-local', 'local package directory not found: ${source}')
	}
	vcs := community_plugin_find_vcs(source)
	if vcs.len > 0 {
		return fail_result('plugin install-local', 'refusing to install a local package containing VCS metadata; remove .git directories and retry: ${vcs}')
	}
	link := community_plugin_find_symlink(source)
	if link.len > 0 {
		return fail_result('plugin install-local', 'refusing to install a local package containing a symbolic link: ${link}')
	}
	root, _ := community_plugin_roots()
	if opts.dry_run {
		return ok_result('plugin install-local', 'would validate and copy the inert plugin package from ${source} under ${root}. Third-party QML is not loaded or sandboxed.', {
			'dry_run': 'true'
			'source':  source
		})
	}
	os.mkdir_all(root) or {
		return fail_result('plugin install-local', 'cannot create plugin data directory: ${err.msg()}')
	}
	stage := os.join_path(root, '.staging-${os.getpid()}-${time.now().unix_milli()}')
	community_plugin_copy_local_dir(source, stage) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', 'cannot copy local plugin package: ${err.msg()}')
	}
	community_plugin_run_validator(stage) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', err.msg())
	}
	manifest := community_plugin_manifest(stage) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', err.msg())
	}
	id := community_plugin_string(manifest['id'] or { json2.Any('') }) or { '' }
	name := community_plugin_string(manifest['name'] or { json2.Any('') }) or { '' }
	version := community_plugin_string(manifest['version'] or { json2.Any('') }) or { '' }
	if !community_plugin_valid_id(id) || name.len == 0 || version.len == 0 {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', 'validated manifest is missing a usable id, name, or version')
	}
	revision := plugin_payload_sha256(stage, manifest)
	destination := os.join_path(root, id)
	if os.exists(destination) || os.is_link(destination) {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', 'plugin ${id} already has a data directory; remove it explicitly before reinstalling')
	}
	os.rename(stage, destination) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin install-local', 'cannot install validated package: ${err.msg()}')
	}
	now_ms := time.now().unix_milli().str()
	receipt := CommunityPluginReceipt{
		schema_version: plugin_receipt_schema_version
		id:             id
		name:           name
		version:        version
		source:         source
		revision:       revision
		installed_at:   now_ms
		install_scope:  'user'
		user_decision:  'unset'
	}
	_, receipts := community_plugin_roots()
	community_plugin_write_receipt(os.join_path(receipts, '${id}.json'), receipt) or {
		os.rmdir_all(destination) or {}
		return fail_result('plugin install-local', 'cannot save plugin receipt: ${err.msg()}')
	}
	return ok_result('plugin install-local', 'installed ${name} ${version} as inert package data. Third-party QML is not loaded or sandboxed.', {
		'id':       id
		'path':     destination
		'revision': revision
		'source':   source
	})
}

// community_plugin_new_report creates a reviewable static package scaffold.
// It deliberately does not install or load the generated QML.
pub fn community_plugin_new_report(opts CommunityPluginOptions, name string, author string, description string, license string, output_dir string) CommandResult {
	if opts.value.len == 0 || !community_plugin_valid_id(opts.value) {
		return fail_result('plugin new', 'plugin id must use lowercase letters, digits, and internal hyphens (1–48 characters)')
	}
	if name.trim_space().len == 0 || name.len > 64 || author.trim_space().len == 0 || author.len > 120
		|| description.trim_space().len == 0 || description.len > 280 {
		return fail_result('plugin new', 'name, author, and description must be non-empty and within the manifest limits')
	}
	if license != 'MIT' {
		return fail_result('plugin new', 'only the MIT license text is generated; other licenses must be added manually')
	}
	if output_dir.trim_space().len == 0 {
		return fail_result('plugin new', 'missing output directory.\nExample: horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --dry-run')
	}
	path := os.abs_path(output_dir)
	if community_plugin_path_occupied(path) {
		return fail_result('plugin new', 'output path already exists; refusing to overwrite: ${path}')
	}
	parent := os.dir(path)
	if !os.is_dir(parent) {
		return fail_result('plugin new', 'output parent directory does not exist: ${parent}')
	}
	if opts.dry_run {
		return ok_result('plugin new', 'would create an inert plugin scaffold at ${path}; no files were written or loaded', {
			'dry_run': 'true'
			'id':      opts.value
			'path':    path
		})
	}
	if !opts.yes {
		return fail_result('plugin new', 'refusing to create files without --yes (preview with --dry-run).\nExample: horneroctl plugin new example-clock --name "Example Clock" --author "Your Name" --description "A clock widget" --license MIT --dir ./example-clock --yes')
	}
	stage := os.join_path(parent, '.${os.file_name(path)}.hornero-${os.getpid()}')
	if os.exists(stage) {
		return fail_result('plugin new', 'temporary scaffold path already exists: ${stage}')
	}
	os.mkdir(stage) or { return fail_result('plugin new', 'cannot create temporary scaffold directory: ${err.msg()}') }
	manifest := '{\n' +
		'  "schemaVersion": 1,\n' +
		'  "id": ${community_plugin_json_string(opts.value)},\n' +
		'  "name": ${community_plugin_json_string(name)},\n' +
		'  "version": "0.1.0",\n' +
		'  "description": ${community_plugin_json_string(description)},\n' +
		'  "author": ${community_plugin_json_string(author)},\n' +
		'  "license": "MIT",\n' +
		'  "entrypoint": "Main.qml",\n' +
		'  "files": ["Main.qml", "README.md", "LICENSE"],\n' +
		'  "capabilities": {"processCommands": [], "networkHosts": [], "settings": {}}\n' +
		'}\n'
	qml := 'import QtQuick\nimport QtQuick.Controls\n\nItem {\n    id: root\n\n    implicitWidth: 240\n    implicitHeight: 64\n\n    Rectangle {\n        anchors.fill: parent\n        radius: 12\n        color: "#202127"\n        border.color: "#41434c"\n\n        Label {\n            anchors.centerIn: parent\n            text: qsTr("Plugin scaffold")\n            color: "#f0eee9"\n        }\n    }\n}\n'
	readme := '# ${name}\n\n${description}\n\n## Package contract\n\nThis repository is a static community extension package for Hornero Shell. The current Shell does not discover or load third-party QML packages. The horneroctl plugin new command creates files only; it does not install or execute them.\n\nQuickshell QML runs with the logged-in user’s permissions and is not sandboxed. Manifest capability declarations and static validation support review; they are not enforcement or a security certification. Review every source file before running code.\n\n## Validate\n\nFrom this directory, run:\n\n```sh\nhorneroctl plugin validate .\n```\n\n## License\n\nThis package declares MIT. Keep the manifest and LICENSE file aligned if you choose a different license.\n'
	license_text := 'MIT License\n\nCopyright (c) ${time.now().year} ${author}\n\nPermission is hereby granted, free of charge, to any person obtaining a copy\nof this software and associated documentation files (the "Software"), to deal\nin the Software without restriction, including without limitation the rights\nto use, copy, modify, merge, publish, distribute, sublicense, and/or sell\ncopies of the Software, and to permit persons to whom the Software is\nfurnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all\ncopies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\nIMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\nFITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\nAUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\nLIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\nOUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\nSOFTWARE.\n'
	for file, contents in {
		'manifest.json': manifest
		'Main.qml':      qml
		'README.md':     readme
		'LICENSE':       license_text
	} {
		os.write_file(os.join_path(stage, file), contents) or {
			os.rmdir_all(stage) or {}
			return fail_result('plugin new', 'cannot write ${file}: ${err.msg()}')
		}
	}
	community_plugin_rename_noreplace(stage, path) or {
		os.rmdir_all(stage) or {}
		return fail_result('plugin new', 'cannot publish scaffold at ${path} without replacing an existing path: ${err.msg()}')
	}
	return ok_result('plugin new', 'created inert plugin scaffold at ${path}; inspect and validate it before distribution', {
		'id':   opts.value
		'path': path
	})
}

fn community_plugin_path_occupied(path string) bool {
	mut metadata := C.stat{}
	if C.lstat(&char(path.str), &metadata) == 0 {
		return true
	}
	// Read errno immediately; even constructing an error object may overwrite it.
	return C.errno != C.ENOENT
}

fn community_plugin_rename_noreplace(source string, destination string) ! {
	$if linux {
		// RENAME_NOREPLACE makes publication atomic and preserves any path that
		// appears after the preflight check. A missing kernel/libc capability
		// fails safely rather than falling back to an overwriting rename.
		if C.renameat2(-100, &char(source.str), -100, &char(destination.str), 1) != 0 {
			return error(os.get_error_msg(int(C.errno)))
		}
	} $else {
		return error('atomic no-replace directory publication is only supported on Linux')
	}
}

// plugin_fail is a failed lifecycle result with a stable machine code in
// data.error (docs/PLUGIN_LIFECYCLE_JSON.md). Control Center maps the
// code to guidance; the message stays the human explanation. Codes are
// part of the JSON contract: rename one only with a deprecation.
fn plugin_fail(command string, code string, message string) CommandResult {
	return CommandResult{
		command: command
		ok:      false
		message: message
		data:    {
			'error': code
		}
	}
}

fn community_plugin_json_string(value string) string {
	return json2.encode(value, escape_unicode: true)
}

struct BundledCatalogInfo {
	root               string
	catalog_path       string
	raw                string
	revision           string
	entries_list       []PluginCatalogEntry
	entries            map[string]PluginCatalogEntry
	signature_present  bool
	signature_verified bool
	signature_error    string
}

struct SystemBundledPlugin {
	id             string
	name           string
	version        string
	path           string
	root           string
	source         string
	revision       string
	payload_sha256 string
	catalog_sha256 string
	trust          string
	provenance     string
	signer         string
	capabilities   json2.Any
}

fn community_plugin_minisign_line2(raw string) string {
	lines := raw.split_into_lines()
	if lines.len >= 2 {
		return lines[1].trim_space()
	}
	if lines.len == 1 {
		return lines[0].trim_space()
	}
	return ''
}

fn verify_bundled_catalog_signature(catalog_path string, raw string) (bool, bool, string) {
	sig_path := '${catalog_path}.minisig'
	pubkey_path := plugins_catalog_pubkey_path()
	if os.is_link(sig_path) || community_plugin_symlink_component(sig_path).len > 0 {
		return true, false, 'bundled catalog signature path contains a symbolic link'
	}
	if os.is_link(pubkey_path) || community_plugin_symlink_component(pubkey_path).len > 0 {
		return true, false, 'catalog public key path contains a symbolic link'
	}
	has_sig := os.is_file(sig_path)
	has_pub := os.is_file(pubkey_path)
	if !has_sig {
		if has_pub {
			return false, false, 'bundled catalog.json.minisig is missing while trusted public key exists'
		}
		return false, false, ''
	}
	if !has_pub {
		return true, false, 'trusted catalog public key missing at ${pubkey_path}'
	}
	if os.file_size(sig_path) > 4096 || os.file_size(pubkey_path) > 4096 {
		return true, false, 'bundled signature or public key exceeds maximum size'
	}
	minisign := find_on_path('minisign')
	if minisign.len > 0 {
		rep := run_exec(ExecSpec{
			prog:        minisign
			args:        ['-V', '-m', catalog_path, '-x', sig_path, '-p', pubkey_path]
			timeout_sec: 15
		})
		if rep.ok {
			return true, true, ''
		}
		return true, false, 'bundled catalog.json signature verification failed: ${rep.output}'
	}
	pub_raw := os.read_file(pubkey_path) or {
		return true, false, 'cannot read catalog public key: ${err.msg()}'
	}
	sig_raw := os.read_file(sig_path) or {
		return true, false, 'cannot read bundled catalog signature: ${err.msg()}'
	}
	pub_b64 := community_plugin_minisign_line2(pub_raw)
	sig_b64 := community_plugin_minisign_line2(sig_raw)
	sig_decoded := base64.decode(sig_b64)
	if sig_decoded.len >= 2 && sig_decoded[0] == `E` && sig_decoded[1] == `D` {
		return true, false, 'minisign binary is required to verify prehashed (ED) catalog signatures; install minisign'
	}
	if minisign_verify(pub_b64, sig_b64, raw.bytes()) {
		return true, true, ''
	}
	return true, false, 'bundled catalog.json signature verification failed'
}

fn load_bundled_catalog_at(dir string) ?BundledCatalogInfo {
	if os.is_link(dir) || community_plugin_symlink_component(dir).len > 0 || !os.is_dir(dir) {
		return none
	}
	catalog_path := os.join_path(dir, 'catalog.json')
	if os.is_link(catalog_path) || !os.is_file(catalog_path) {
		return none
	}
	if os.file_size(catalog_path) > u64(plugin_bundled_catalog_max_bytes) {
		return BundledCatalogInfo{
			root:            dir
			catalog_path:    catalog_path
			signature_error: 'bundled catalog.json exceeds size limit'
		}
	}
	raw := os.read_file(catalog_path) or {
		return BundledCatalogInfo{
			root:            dir
			catalog_path:    catalog_path
			signature_error: 'cannot read bundled catalog.json: ${err.msg()}'
		}
	}
	sig_present, sig_verified, sig_err := verify_bundled_catalog_signature(catalog_path,
		raw)
	entries_list := plugin_catalog_entries(raw)
	mut by_id := map[string]PluginCatalogEntry{}
	mut rev := ''
	for entry in entries_list {
		if entry.id.len > 0 {
			by_id[entry.id] = entry
		}
		if rev.len == 0 && entry.generated_from.len > 0 {
			rev = entry.generated_from
		}
	}
	if rev.len == 0 {
		rev = 'bundled'
	}
	return BundledCatalogInfo{
		root:               dir
		catalog_path:       catalog_path
		raw:                raw
		revision:           rev
		entries_list:       entries_list
		entries:            by_id
		signature_present:  sig_present
		signature_verified: sig_verified
		signature_error:    sig_err
	}
}

fn find_bundled_catalog() ?BundledCatalogInfo {
	for dir in system_plugins_dirs() {
		if info := load_bundled_catalog_at(dir) {
			return info
		}
	}
	return none
}

fn discover_system_plugins() map[string]SystemBundledPlugin {
	mut out := map[string]SystemBundledPlugin{}
	for dir in system_plugins_dirs() {
		if os.is_link(dir) || community_plugin_symlink_component(dir).len > 0 || !os.is_dir(dir) {
			continue
		}
		store_dir := os.join_path(dir, 'store')
		if os.is_link(store_dir) || !os.is_dir(store_dir) {
			continue
		}
		bundled := load_bundled_catalog_at(dir) or { BundledCatalogInfo{} }
		has_catalog := bundled.catalog_path.len > 0
		names := os.ls(store_dir) or { continue }
		for id in names.sorted() {
			if id in out || !community_plugin_valid_id(id) {
				continue
			}
			payload := os.join_path(store_dir, id)
			if os.is_link(payload) || !os.is_dir(payload)
				|| community_plugin_find_symlink(payload).len > 0 {
				continue
			}
			manifest := community_plugin_manifest(payload) or { continue }
			name := community_plugin_string(manifest['name'] or { json2.Any('') }) or { id }
			version := community_plugin_string(manifest['version'] or { json2.Any('') }) or {
				'0.0.0'
			}
			digest := plugin_payload_sha256(payload, manifest)
			mut caps := if 'capabilities' in manifest
				&& manifest['capabilities'] is map[string]json2.Any {
				manifest['capabilities']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			mut trust := 'unverified'
			mut provenance := 'local'
			mut signer := ''
			mut catalog_sha := ''
			mut rev := digest
			if has_catalog {
				if bundled.signature_error.len > 0 {
					trust = 'unverified'
					provenance = 'unverified'
				} else if id in bundled.entries {
					cat := bundled.entries[id]
					catalog_sha = cat.sha256
					if bundled.revision.len > 0 {
						rev = bundled.revision
					}
					if cat.capabilities is map[string]json2.Any {
						caps = cat.capabilities
					}
					if cat.sha256.len > 0 && digest == cat.sha256 {
						if bundled.signature_verified {
							trust = 'official'
							provenance = 'bundled-official'
							signer = 'HorneroOS/plugins (official catalogue)'
						} else {
							trust = 'unverified'
							provenance = 'bundled-unsigned'
							signer = ''
						}
					} else {
						trust = 'modified'
						provenance = if bundled.signature_verified {
							'bundled-official'
						} else {
							'bundled-unsigned'
						}
					}
				}
			}
			out[id] = SystemBundledPlugin{
				id:             id
				name:           name
				version:        version
				path:           payload
				root:           dir
				source:         '${plugin_system_source_prefix}hornero-plugins'
				revision:       rev
				payload_sha256: digest
				catalog_sha256: catalog_sha
				trust:          trust
				provenance:     provenance
				signer:         signer
				capabilities:   caps
			}
		}
	}
	return out
}

fn community_plugin_load_receipts(receipts_dir string) map[string]CommunityPluginReceipt {
	mut out := map[string]CommunityPluginReceipt{}
	if !os.is_dir(receipts_dir) || os.is_link(receipts_dir) {
		return out
	}
	files := os.ls(receipts_dir) or { return out }
	for file in files.sorted() {
		if !file.ends_with('.json') {
			continue
		}
		path := os.join_path(receipts_dir, file)
		if os.is_link(path) {
			continue
		}
		raw := os.read_file(path) or { continue }
		record := json2.decode[CommunityPluginReceipt](raw) or { continue }
		if !community_plugin_receipt_valid(record, record.id) || file != '${record.id}.json' {
			continue
		}
		out[record.id] = record
	}
	return out
}

fn community_plugin_local_catalog_entries() map[string]PluginCatalogEntry {
	mut entries := map[string]PluginCatalogEntry{}
	if bundled := find_bundled_catalog() {
		if bundled.signature_error.len == 0 && bundled.signature_verified {
			for id, entry in bundled.entries {
				entries[id] = entry
			}
		}
	}
	cache_catalog := os.join_path(resolve_paths().cache_dir, 'hornero', 'plugins', 'catalog.json')
	if !os.is_link(cache_catalog) && community_plugin_symlink_component(cache_catalog).len == 0
		&& os.is_file(cache_catalog)
		&& os.file_size(cache_catalog) <= u64(plugin_bundled_catalog_max_bytes) {
		raw := os.read_file(cache_catalog) or { '' }
		for entry in plugin_catalog_entries(raw) {
			if entry.id.len > 0 {
				entries[entry.id] = entry
			}
		}
	}
	url_override := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	if url_override.len > 0 && os.is_dir(url_override) && !os.is_link(url_override) {
		cat_path := os.join_path(url_override, 'catalog.json')
		if !os.is_link(cat_path) && os.is_file(cat_path)
			&& os.file_size(cat_path) <= u64(plugin_bundled_catalog_max_bytes) {
			raw := os.read_file(cat_path) or { '' }
			for entry in plugin_catalog_entries(raw) {
				if entry.id.len > 0 {
					entries[entry.id] = entry
				}
			}
		}
	}
	return entries
}

fn community_plugin_list_entries() []CommunityPluginListEntry {
	root, receipts_dir := community_plugin_roots()
	receipts := community_plugin_load_receipts(receipts_dir)
	sys_plugins := discover_system_plugins()
	catalog_entries := community_plugin_local_catalog_entries()
	mut all_ids := []string{}
	for id, _ in receipts {
		all_ids << id
	}
	for id, _ in sys_plugins {
		if id !in all_ids {
			all_ids << id
		}
	}
	all_ids.sort()
	mut list_entries := []CommunityPluginListEntry{}
	for id in all_ids {
		has_receipt := id in receipts
		has_sys := id in sys_plugins
		user_payload := os.join_path(root, id)
		has_user_payload := os.is_dir(user_payload) && !os.is_link(user_payload)
		if has_receipt {
			record := receipts[id]
			scope := if has_user_payload {
				'user'
			} else if has_sys && community_plugin_effective_scope(record) == 'system' {
				'system'
			} else if has_sys && !os.exists(user_payload) {
				'system'
			} else {
				community_plugin_effective_scope(record)
			}
			decision := community_plugin_effective_decision(record)
			if scope == 'system' && has_sys {
				sys := sys_plugins[id]
				mut trust := sys.trust
				mut signer := sys.signer
				if trust != 'official' && record.trusted_hash.len > 0
					&& sys.payload_sha256 == record.trusted_hash {
					trust = 'trusted'
					signer = 'you (local trust record)'
				}
				mut baseline_caps := record.catalog_capabilities
				if record.authorized_capabilities is map[string]json2.Any {
					baseline_caps = record.authorized_capabilities
				}
				reauth_required := decision == 'enabled'
					&& community_plugin_capabilities_escalated(baseline_caps, sys.capabilities)
				auth_sha := community_plugin_effective_authorized_sha256(record)
				authorized := decision == 'enabled' && !reauth_required
					&& trust in ['official', 'trusted', 'signed']
					&& (auth_sha == sys.payload_sha256
						|| (trust == 'official' && auth_sha.len > 0))
				enabled := decision == 'enabled' && authorized && !reauth_required
				mut update_available := false
				if decision != 'removed' && id in catalog_entries {
					cat := catalog_entries[id]
					update_available = cat.version != sys.version
						|| (cat.sha256.len > 0 && sys.payload_sha256 != cat.sha256)
				}
				list_entries << CommunityPluginListEntry{
					id:                    id
					name:                  sys.name
					version:               sys.version
					installed:             true
					enabled:               enabled
					trust:                 trust
					source:                if record.source.len > 0 {
						record.source
					} else {
						sys.source
					}
					revision:              sys.revision
					catalog_sha256:        sys.catalog_sha256
					capabilities:          sys.capabilities
					capabilities_verified: trust == 'official'
					rollback_available:    false
					signer:                signer
					scope:                 'system'
					path:                  sys.path
					provenance:            sys.provenance
					authorized:            authorized
					user_decision:         decision
					update_available:      update_available
					reauth_required:       reauth_required
				}
				continue
			}
			// User-scoped plugin entry (with v1 backward compatibility).
			trust := community_plugin_trust_state(record, user_payload)
			caps := community_plugin_declared_capabilities(record, user_payload)
			mut baseline_caps := record.catalog_capabilities
			if record.authorized_capabilities is map[string]json2.Any {
				baseline_caps = record.authorized_capabilities
			}
			has_user_baseline := record.schema_version >= 2
				|| baseline_caps is map[string]json2.Any
			reauth_required := decision == 'enabled' && has_user_baseline
				&& community_plugin_capabilities_escalated(baseline_caps, caps)
			provenance := if record.source == plugin_catalog_source {
				'catalog-official'
			} else if trust == 'signed' {
				'signed'
			} else {
				'local'
			}
			auth_sha := community_plugin_effective_authorized_sha256(record)
			cur_sha := if has_user_payload {
				community_plugin_payload_hash(user_payload)
			} else {
				''
			}
			authorized := has_user_payload && record.enabled && decision == 'enabled'
				&& !reauth_required && trust in ['official', 'trusted', 'signed']
				&& auth_sha.len > 0 && (auth_sha == cur_sha || trust == 'official')
			mut update_available := false
			if has_user_payload && decision != 'removed' && record.source == plugin_catalog_source
				&& id in catalog_entries {
				cat := catalog_entries[id]
				update_available = cat.version != record.version
					|| (cat.sha256.len > 0 && record.catalog_sha256 != cat.sha256)
			}
			list_entries << CommunityPluginListEntry{
				id:                    record.id
				name:                  record.name
				version:               record.version
				installed:             has_user_payload
				enabled:               record.enabled && decision == 'enabled' && authorized
					&& !reauth_required
				trust:                 trust
				source:                record.source
				revision:              record.revision
				catalog_sha256:        record.catalog_sha256
				capabilities:          caps
				capabilities_verified: record.source == plugin_catalog_source
					&& record.catalog_capabilities is map[string]json2.Any
					&& record.catalog_sha256.len > 0
					&& cur_sha == record.catalog_sha256
				rollback_available:    community_plugin_rollback_available(record, record.id,
					user_payload)
				signer:                community_plugin_signer(record, user_payload)
				scope:                 'user'
				path:                  user_payload
				provenance:            provenance
				authorized:            authorized
				user_decision:         decision
				update_available:      update_available
				reauth_required:       reauth_required
			}
			continue
		}
		if has_sys {
			sys := sys_plugins[id]
			mut update_available := false
			if id in catalog_entries {
				cat := catalog_entries[id]
				update_available = cat.version != sys.version
					|| (cat.sha256.len > 0 && sys.payload_sha256 != cat.sha256)
			}
			list_entries << CommunityPluginListEntry{
				id:                    sys.id
				name:                  sys.name
				version:               sys.version
				installed:             true
				enabled:               false
				trust:                 sys.trust
				source:                sys.source
				revision:              sys.revision
				catalog_sha256:        sys.catalog_sha256
				capabilities:          sys.capabilities
				capabilities_verified: sys.trust == 'official'
				rollback_available:    false
				signer:                sys.signer
				scope:                 'system'
				path:                  sys.path
				provenance:            sys.provenance
				authorized:            false
				user_decision:         'unset'
				update_available:      update_available
				reauth_required:       false
			}
		}
	}
	return list_entries
}

pub fn community_plugin_list_report() CommandResult {
	_, receipts := community_plugin_roots()
	if os.is_link(receipts) {
		return fail_result('plugin list', 'cannot read plugin receipts: symlinked receipts directory')
	}
	list_entries := community_plugin_list_entries()
	data := json2.encode(list_entries, escape_unicode: true)
	return ok_result('plugin list', if list_entries.len > 0 {
		'${list_entries.len} community plugin receipt(s)'
	} else {
		'no community plugins installed'
	}, {
		'plugins': data
	})
}

pub fn community_plugin_remove_report(opts CommunityPluginOptions) CommandResult {
	id := opts.value
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin remove', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin remove example-clock --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin remove', 'confirmation-required', 'refusing to remove a plugin without --yes (preview with --dry-run).\nExample: horneroctl plugin remove example-clock --dry-run')
	}
	root, receipts := community_plugin_roots()
	payload := os.join_path(root, id)
	receipt := os.join_path(receipts, '${id}.json')
	if os.is_link(payload) || os.is_link(receipt) {
		return plugin_fail('plugin remove', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_receipt := os.is_file(receipt)
	if !has_receipt && !has_sys {
		return plugin_fail('plugin remove', 'not-installed', 'no Hornero receipt owns plugin ${id}')
	}
	has_user_payload := os.is_dir(payload)
	if has_user_payload && !has_receipt {
		return plugin_fail('plugin remove', 'not-installed', 'no Hornero receipt owns user plugin directory ${payload}; refusing to remove unowned files')
	}
	mut record := CommunityPluginReceipt{}
	if has_receipt {
		record = json2.decode[CommunityPluginReceipt](os.read_file(receipt) or { '' }) or {
			return plugin_fail('plugin remove', 'receipt-invalid', 'plugin receipt is malformed; refusing to remove unverified data')
		}
		if !community_plugin_receipt_valid(record, id) {
			return plugin_fail('plugin remove', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
		}
	}
	if !has_user_payload && has_sys {
		sys := sys_plugins[id]
		was_enabled := has_receipt && record.enabled
		if opts.dry_run {
			return ok_result('plugin remove', 'would mark system-bundled plugin ${id} as removed in user state (${receipt}) without touching read-only system files at ${sys.path}.', {
				'dry_run':       'true'
				'id':            id
				'version':       sys.version
				'was_enabled':   was_enabled.str()
				'rollback_copy': 'false'
				'scope':         'system'
				'user_decision': 'removed'
			})
		}
		now_ms := time.now().unix_milli().str()
		next_record := CommunityPluginReceipt{
			schema_version:          plugin_receipt_schema_version
			id:                      id
			name:                    sys.name
			version:                 sys.version
			source:                  sys.source
			revision:                sys.revision
			installed_at:            if has_receipt && record.installed_at.len > 0 {
				record.installed_at
			} else {
				now_ms
			}
			enabled:                 false
			user_decision:           'removed'
			authorized_sha256:       ''
			install_scope:           'system'
			authorized_capabilities: json2.Any(map[string]json2.Any{})
			catalog_sha256:          sys.catalog_sha256
			catalog_capabilities:    sys.capabilities
			decision_source:         'cli'
			decision_at:             now_ms
		}
		community_plugin_write_receipt(receipt, next_record) or {
			return plugin_fail('plugin remove', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		return ok_result('plugin remove', 'marked system-bundled plugin ${id} as removed in user state. System files at ${sys.path} remain read-only; upgrades preserve this decision.', {
			'id':            id
			'version':       sys.version
			'was_enabled':   was_enabled.str()
			'rollback_copy': 'false'
			'scope':         'system'
			'user_decision': 'removed'
		})
	}
	// The rollback copy kept by `plugin catalog update` and a staged
	// rollback leftover are receipt-owned too: removing the plugin must
	// not strand them (a later install would otherwise inherit a stale
	// rollback target).
	mut siblings := []string{}
	for suffix in ['.previous', '.rollback-current'] {
		sibling := '${payload}${suffix}'
		if os.is_link(sibling) {
			return plugin_fail('plugin remove', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
		}
		if os.exists(sibling) {
			siblings << sibling
		}
	}
	was_enabled := record.enabled
	if opts.dry_run {
		return ok_result('plugin remove', 'would remove only the receipt-owned payload ${payload}${if siblings.len > 0 {
			', its kept rollback copy'
		} else {
			''
		}} and its receipt. Its settings in the shell configuration are kept.', {
			'dry_run':       'true'
			'id':            id
			'version':       record.version
			'was_enabled':   was_enabled.str()
			'rollback_copy': (siblings.len > 0).str()
		})
	}
	if has_sys {
		mut staged_paths := map[string]string{}
		stamp := '${os.getpid()}-${time.now().unix_milli()}'
		if os.exists(payload) {
			staged := '${payload}.removing-${stamp}'
			os.rename(payload, staged) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove owned plugin payload: ${err.msg()}')
			}
			staged_paths[payload] = staged
		}
		for idx, sibling in siblings {
			staged := '${sibling}.removing-${stamp}-${idx}'
			os.rename(sibling, staged) or {
				for orig, tmp_dir in staged_paths {
					os.rename(tmp_dir, orig) or {}
				}
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove the kept rollback copy: ${err.msg()}')
			}
			staged_paths[sibling] = staged
		}
		sys := sys_plugins[id]
		now_ms := time.now().unix_milli().str()
		record.schema_version = plugin_receipt_schema_version
		record.install_scope = 'system'
		record.enabled = false
		record.user_decision = 'removed'
		record.authorized_sha256 = ''
		record.authorized_capabilities = json2.Any(map[string]json2.Any{})
		record.decision_source = 'cli'
		record.decision_at = now_ms
		record.source = sys.source
		record.version = sys.version
		record.catalog_sha256 = sys.catalog_sha256
		record.catalog_capabilities = sys.capabilities
		community_plugin_write_receipt(receipt, record) or {
			for orig, tmp_dir in staged_paths {
				os.rename(tmp_dir, orig) or {}
			}
			return plugin_fail('plugin remove', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		for _, tmp_dir in staged_paths {
			os.rmdir_all(tmp_dir) or {}
		}
	} else {
		if os.exists(payload) {
			os.rmdir_all(payload) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove owned plugin payload: ${err.msg()}')
			}
		}
		for sibling in siblings {
			os.rmdir_all(sibling) or {
				return plugin_fail('plugin remove', 'io-failed', 'cannot remove the kept rollback copy: ${err.msg()}')
			}
		}
		os.rm(receipt) or {
			return plugin_fail('plugin remove', 'io-failed', 'cannot remove plugin receipt: ${err.msg()}')
		}
	}
	return ok_result('plugin remove', 'removed Hornero-owned data for ${id}. A running shell drops it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Its settings in the shell configuration are kept, so a reinstall picks them up.', {
		'id':            id
		'version':       record.version
		'was_enabled':   was_enabled.str()
		'rollback_copy': (siblings.len > 0).str()
	})
}

fn community_plugin_set_enabled_report(opts CommunityPluginOptions, enable bool) CommandResult {
	verb := if enable { 'enable' } else { 'disable' }
	id := opts.value
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin ${verb}', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin ${verb} example-clock --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin ${verb}', 'confirmation-required', 'refusing to ${verb} a plugin without --yes (preview with --dry-run).\nExample: horneroctl plugin ${verb} ${id} --dry-run')
	}
	root, receipts := community_plugin_roots()
	payload := os.join_path(root, id)
	receipt_path := os.join_path(receipts, '${id}.json')
	if os.is_link(payload) || os.is_link(receipt_path) {
		return plugin_fail('plugin ${verb}', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_user_payload := os.is_dir(payload)
	has_receipt := os.is_file(receipt_path)

	if !has_user_payload && has_sys {
		sys := sys_plugins[id]
		mut record := CommunityPluginReceipt{}
		if has_receipt {
			record = json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
				return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt is malformed; refusing to change lifecycle state')
			}
			if !community_plugin_receipt_valid(record, id) {
				return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
			}
		}
		if enable {
			community_plugin_run_validator(sys.path) or {
				return plugin_fail('plugin enable', 'validation-failed', 'system payload no longer validates, so it stays disabled: ${err.msg()}')
			}
			mut trust := sys.trust
			if trust != 'official' && has_receipt && record.trusted_hash.len > 0
				&& sys.payload_sha256 == record.trusted_hash {
				trust = 'trusted'
			}
			if !opts.dry_run && trust !in ['official', 'trusted', 'signed'] {
				return plugin_fail('plugin enable', 'trust-required', 'system-bundled plugin ${id} is ${trust}; cannot verify official provenance. Check /etc/hornero/plugins-catalog.pub and catalog.json.minisig, or trust explicitly.')
			}
		}
		current_decision := if has_receipt {
			community_plugin_effective_decision(record)
		} else {
			'unset'
		}
		target_decision := if enable { 'enabled' } else { 'disabled' }
		mut baseline_caps := record.catalog_capabilities
		if record.authorized_capabilities is map[string]json2.Any {
			baseline_caps = record.authorized_capabilities
		}
		escalated := community_plugin_capabilities_escalated(baseline_caps, sys.capabilities)
		auth_sha := community_plugin_effective_authorized_sha256(record)
		if enable && record.enabled && current_decision == 'enabled' && !escalated
			&& record.authorized_capabilities is map[string]json2.Any && auth_sha.len > 0
			&& auth_sha == sys.payload_sha256 {
			return ok_result('plugin enable', 'plugin ${id} is already enabled; nothing changed', {
				'id':            id
				'enabled':       'true'
				'scope':         'system'
				'user_decision': 'enabled'
			})
		}
		if !enable && current_decision == 'disabled' && !record.enabled {
			return ok_result('plugin disable', 'plugin ${id} is already disabled; nothing changed', {
				'id':            id
				'enabled':       'false'
				'scope':         'system'
				'user_decision': 'disabled'
			})
		}
		if opts.dry_run {
			return ok_result('plugin ${verb}', 'would mark system-bundled plugin ${id} as ${verb}d in user receipt ${receipt_path}. Running QML has full user privileges and is not sandboxed.', {
				'dry_run':       'true'
				'id':            id
				'scope':         'system'
				'user_decision': target_decision
			})
		}
		now_ms := time.now().unix_milli().str()
		sys_caps := community_plugin_normalize_caps(sys.capabilities)
		next_record := CommunityPluginReceipt{
			schema_version:          plugin_receipt_schema_version
			id:                      id
			name:                    sys.name
			version:                 sys.version
			source:                  sys.source
			revision:                sys.revision
			installed_at:            if has_receipt && record.installed_at.len > 0 {
				record.installed_at
			} else {
				now_ms
			}
			enabled:                 enable
			trusted_hash:            record.trusted_hash
			catalog_sha256:          sys.catalog_sha256
			catalog_capabilities:    sys_caps
			user_decision:           target_decision
			authorized_sha256:       if enable { sys.payload_sha256 } else { '' }
			install_scope:           'system'
			authorized_capabilities: if enable {
				sys_caps
			} else {
				json2.Any(map[string]json2.Any{})
			}
			decision_source:         'cli'
			decision_at:             now_ms
		}
		community_plugin_write_receipt(receipt_path, next_record) or {
			return plugin_fail('plugin ${verb}', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
		}
		state := if enable { 'enabled' } else { 'disabled' }
		return ok_result('plugin ${verb}', 'plugin ${id} ${state}. ${if enable {
			'A running shell picks it up with `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list), otherwise at next start. Reminder: plugin QML runs with your user privileges; it is not sandboxed.'
		} else {
			'A running shell stops hosting it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list); it is not loaded at next start.'
		}}', {
			'id':            id
			'enabled':       enable.str()
			'scope':         'system'
			'user_decision': target_decision
		})
	}

	if !has_receipt {
		return plugin_fail('plugin ${verb}', 'not-installed', 'no Hornero receipt owns plugin ${id}. Install it first: horneroctl plugin install <https-url> --yes')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt is malformed; refusing to change lifecycle state')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin ${verb}', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	if !has_user_payload {
		return plugin_fail('plugin ${verb}', 'payload-missing', 'plugin payload is missing at ${payload}; reinstall the package before changing its state')
	}
	if enable {
		// Fail closed: an installed payload must still pass the static
		// contract before it may be marked runnable.
		community_plugin_run_validator(payload) or {
			return plugin_fail('plugin enable', 'validation-failed', 'installed payload no longer validates, so it stays disabled: ${err.msg()}')
		}
		// Local trust model (shell#251): non-official plugins need an
		// explicit, hash-pinned trust step before they may run.
		// Official-catalogue installs carry reviewed provenance.
		trust := community_plugin_trust_state(record, payload)
		if !opts.dry_run && trust != 'official' && trust != 'trusted' && trust != 'signed' {
			return plugin_fail('plugin enable', 'trust-required', 'plugin ${id} is ${trust}: it did not come from the official catalogue, and no trust is recorded for the current payload. Review the code, then run: horneroctl plugin trust ${id} --yes')
		}
	}
	target_decision := if enable { 'enabled' } else { 'disabled' }
	current_decision := community_plugin_effective_decision(record)
	cur_hash := community_plugin_payload_hash(payload)
	caps := community_plugin_declared_capabilities(record, payload)
	mut baseline_caps := record.catalog_capabilities
	if record.authorized_capabilities is map[string]json2.Any {
		baseline_caps = record.authorized_capabilities
	}
	has_user_baseline := record.schema_version >= 2 || baseline_caps is map[string]json2.Any
	escalated := has_user_baseline && community_plugin_capabilities_escalated(baseline_caps, caps)
	auth_sha := community_plugin_effective_authorized_sha256(record)
	if enable && record.enabled && current_decision == 'enabled' && !escalated
		&& record.authorized_capabilities is map[string]json2.Any && auth_sha.len > 0
		&& (auth_sha == cur_hash || community_plugin_trust_state(record, payload) == 'official') {
		return ok_result('plugin enable', 'plugin ${id} is already enabled; nothing changed', {
			'id':            id
			'enabled':       'true'
			'scope':         'user'
			'user_decision': 'enabled'
		})
	}
	if !enable && current_decision == 'disabled' && !record.enabled {
		return ok_result('plugin disable', 'plugin ${id} is already disabled; nothing changed', {
			'id':            id
			'enabled':       'false'
			'scope':         'user'
			'user_decision': 'disabled'
		})
	}
	if opts.dry_run {
		return ok_result('plugin ${verb}', 'would mark plugin ${id} as ${verb}d in its receipt. The Shell loads enabled plugins at next start; running QML has full user privileges and is not sandboxed.', {
			'dry_run': 'true'
			'id':      id
		})
	}
	now_ms := time.now().unix_milli().str()
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.enabled = enable
	record.user_decision = target_decision
	record.decision_source = 'cli'
	record.decision_at = now_ms
	if enable {
		record.authorized_sha256 = cur_hash
		record.authorized_capabilities = caps
	}
	community_plugin_write_receipt(receipt_path, record) or {
		return plugin_fail('plugin ${verb}', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
	}
	state := if enable { 'enabled' } else { 'disabled' }
	return ok_result('plugin ${verb}', 'plugin ${id} ${state}. ${if enable {
		'A running shell picks it up with `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list), otherwise at next start. Reminder: plugin QML runs with your user privileges; it is not sandboxed.'
	} else {
		'A running shell stops hosting it after `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list); it is not loaded at next start.'
	}}', {
		'id':            id
		'enabled':       enable.str()
		'scope':         'user'
		'user_decision': target_decision
	})
}

// Payload hash of an installed plugin directory ('' when unreadable).
fn community_plugin_payload_hash(payload string) string {
	raw := os.read_file(os.join_path(payload, 'manifest.json')) or { return '' }
	manifest := json2.decode[map[string]json2.Any](raw) or { return '' }
	return plugin_payload_sha256(payload, manifest)
}

fn community_plugin_rollback_available(record CommunityPluginReceipt, id string, payload string) bool {
	previous := '${payload}.previous'
	if !community_plugin_receipt_valid(record, id) || record.source != plugin_catalog_source
		|| record.previous_payload_sha256.len == 0 || os.is_link(payload) || os.is_link(previous)
		|| !os.is_dir(previous) {
		return false
	}
	return community_plugin_payload_hash(previous) == record.previous_payload_sha256
}

// Hash of the plugin's listed files only (manifest.json excluded).
// This is what an author signature signs: the manifest carries the
// signature, so the manifest itself cannot be inside the signed hash.
fn plugin_files_sha256(plugin_dir string, manifest map[string]json2.Any) string {
	mut names := []string{}
	if 'files' in manifest && manifest['files'] is []json2.Any {
		for f in manifest['files'].as_array() {
			if f is string && f.str() !in names {
				names << f.str()
			}
		}
	}
	names.sort()
	mut acc := ''
	for name in names {
		acc += name + '\0' + (os.read_file(os.join_path(plugin_dir, name)) or { '' }) + '\0'
	}
	return sha256.hexhash(acc)
}

// Verify a minisign legacy Ed25519 signature. Minisign public-key files
// store base64("Ed" + 8-byte key id + 32-byte key); the signature line
// stores base64("Ed" + the same key id + 64-byte signature). Authors
// sign the fixed-length files-hash text with `minisign -Sl`; default
// prehashed signatures use the incompatible `ED` BLAKE2b format.
fn minisign_verify(public_key_b64 string, signature string, message []u8) bool {
	pub_raw := base64.decode(public_key_b64)
	if pub_raw.len != 42 || pub_raw[0] != `E` || pub_raw[1] != `d` {
		return false
	}
	sig_raw := base64.decode(signature)
	if sig_raw.len != 74 || sig_raw[0] != `E` || sig_raw[1] != `d` {
		return false
	}
	for i in 2 .. 10 {
		if pub_raw[i] != sig_raw[i] {
			return false
		}
	}
	verify_key := ed25519.PublicKey(pub_raw[10..].clone())
	return ed25519.verify(verify_key, message, sig_raw[10..]) or { false }
}

// Author-signature state of an installed payload:
// none | signed | bad-signature. A present-but-invalid signature is
// always reported, never silently ignored.
fn community_plugin_signature_state(payload string) string {
	raw := os.read_file(os.join_path(payload, 'manifest.json')) or { return 'none' }
	manifest := json2.decode[map[string]json2.Any](raw) or { return 'none' }
	if 'signing' !in manifest {
		return 'none'
	}
	signing := manifest['signing']
	if signing !is map[string]json2.Any {
		return 'bad-signature'
	}
	signing_map := signing as map[string]json2.Any
	public_key := if 'publicKey' in signing_map { signing_map['publicKey'].str() } else { '' }
	signature := if 'signature' in signing_map { signing_map['signature'].str() } else { '' }
	if public_key.len == 0 || signature.len == 0 {
		return 'bad-signature'
	}
	message := plugin_files_sha256(payload, manifest)
	if minisign_verify(public_key, signature, message.bytes()) {
		return 'signed'
	}
	return 'bad-signature'
}

// Trust state of a receipt relative to the current payload on disk.
// Precedence: official provenance, then a broken signature (fail
// closed), then a verified author signature, then the local
// hash-pinned trust recorded via `plugin trust`.
fn community_plugin_trust_state(record CommunityPluginReceipt, payload string) string {
	if record.source == plugin_catalog_source {
		current := community_plugin_payload_hash(payload)
		if record.catalog_sha256.len > 0 && current == record.catalog_sha256 {
			return 'official'
		}
		if record.trusted_hash.len > 0 && current.len > 0 && current == record.trusted_hash {
			return 'trusted'
		}
		return if record.catalog_sha256.len == 0 { 'unverified' } else { 'modified' }
	}
	signature := community_plugin_signature_state(payload)
	if signature == 'bad-signature' {
		return 'bad-signature'
	}
	if signature == 'signed' {
		return 'signed'
	}
	if record.trusted_hash.len == 0 {
		return 'untrusted'
	}
	current := community_plugin_payload_hash(payload)
	if current.len > 0 && current == record.trusted_hash {
		return 'trusted'
	}
	return 'stale-trust'
}

// community_plugin_signer names who vouches for the current payload, for
// display next to the trust state: the reviewed official catalogue, a
// verified author key (minisign key id, as `minisign -V` prints it), or
// a local trust record. Empty when nobody vouches for it.
fn community_plugin_signer(record CommunityPluginReceipt, payload string) string {
	trust := community_plugin_trust_state(record, payload)
	match trust {
		'official' {
			return 'HorneroOS/plugins (official catalogue)'
		}
		'signed' {
			key_id := community_plugin_signing_key_id(payload)
			return if key_id.len > 0 { 'author key ${key_id}' } else { 'author key' }
		}
		'trusted' {
			return 'you (local trust record)'
		}
		else {
			return ''
		}
	}
}

// Minisign key id of the payload's signing key: the 8 id bytes after
// the "Ed" prefix, printed as minisign does (little-endian, upper hex).
fn community_plugin_signing_key_id(payload string) string {
	manifest := community_plugin_manifest(payload) or { return '' }
	signing := manifest['signing'] or { return '' }
	if signing !is map[string]json2.Any {
		return ''
	}
	signing_map := signing as map[string]json2.Any
	public_key := (signing_map['publicKey'] or { json2.Any('') }).str()
	raw := base64.decode(public_key)
	if raw.len != 42 {
		return ''
	}
	mut out := ''
	for i := 9; i >= 2; i-- {
		out += '${raw[i]:02X}'
	}
	return out
}

// `plugin trust <id>`: the explicit "I trust this code" step
// (shell#251). Records the current payload hash in the receipt;
// never enables. Any later payload change invalidates the trust.
pub fn community_plugin_trust_report(opts CommunityPluginOptions) CommandResult {
	id := opts.value
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin trust', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin trust example-clock --dry-run')
	}
	root, receipts := community_plugin_roots()
	user_payload := os.join_path(root, id)
	receipt_path := os.join_path(receipts, '${id}.json')
	if os.is_link(user_payload) || os.is_link(receipt_path) {
		return plugin_fail('plugin trust', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	sys_plugins := discover_system_plugins()
	has_sys := id in sys_plugins
	has_user := os.is_dir(user_payload)
	has_receipt := os.is_file(receipt_path)
	if !has_user && !has_sys {
		if !has_receipt {
			return plugin_fail('plugin trust', 'not-installed', 'no Hornero receipt owns plugin ${id}. Install it first: horneroctl plugin install <https-url> --yes')
		}
		return plugin_fail('plugin trust', 'payload-missing', 'plugin payload is missing at ${user_payload}; reinstall before trusting it')
	}
	payload := if has_user { user_payload } else { sys_plugins[id].path }
	mut record := CommunityPluginReceipt{}
	if has_receipt {
		record = json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
			return plugin_fail('plugin trust', 'receipt-invalid', 'plugin receipt is malformed; refusing to record trust')
		}
		if !community_plugin_receipt_valid(record, id) {
			return plugin_fail('plugin trust', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
		}
	} else if !has_user && has_sys {
		sys := sys_plugins[id]
		record = CommunityPluginReceipt{
			schema_version:       plugin_receipt_schema_version
			id:                   id
			name:                 sys.name
			version:              sys.version
			source:               sys.source
			revision:             sys.revision
			installed_at:         time.now().unix_milli().str()
			install_scope:        'system'
			user_decision:        'unset'
			catalog_sha256:       sys.catalog_sha256
			catalog_capabilities: sys.capabilities
		}
	}
	community_plugin_run_validator(payload) or {
		return plugin_fail('plugin trust', 'validation-failed', 'payload does not validate, so it cannot be trusted: ${err.msg()}')
	}
	hash := community_plugin_payload_hash(payload)
	if hash.len == 0 {
		return plugin_fail('plugin trust', 'io-failed', 'cannot compute the payload hash for ${id}; refusing to record trust')
	}
	if opts.dry_run {
		return ok_result('plugin trust', 'would record trust for plugin ${id} from ${record.source} (revision ${record.revision}) at payload hash ${hash}. Trusting is not enabling: this code would still need `plugin enable`. Plugin QML runs with your user privileges and is not sandboxed.', {
			'dry_run': 'true'
			'id':      id
			'hash':    hash
			'source':  record.source
		})
	}
	if !opts.yes {
		return plugin_fail('plugin trust', 'confirmation-required', 'refusing to record trust without --yes (preview with --dry-run).\nExample: horneroctl plugin trust ${id} --dry-run')
	}
	was_trusted := community_plugin_trust_state(record, payload) in ['official', 'trusted', 'signed']
	caps := if has_user {
		community_plugin_declared_capabilities(record, payload)
	} else {
		sys_plugins[id].capabilities
	}
	normalized_caps := community_plugin_normalize_caps(caps)
	now_ms := time.now().unix_milli().str()
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = if has_user { 'user' } else { 'system' }
	record.trusted_hash = hash
	record.authorized_sha256 = hash
	record.authorized_capabilities = normalized_caps
	if !has_user && has_sys {
		sys := sys_plugins[id]
		record.catalog_sha256 = sys.catalog_sha256
		record.catalog_capabilities = normalized_caps
	}
	record.decision_source = 'cli'
	record.decision_at = now_ms
	// Trust records review of a specific payload; it is never an implicit
	// enable. If a previously enabled payload lost integrity, keep it disabled
	// after trust so the user must explicitly enable it again.
	if !was_trusted {
		record.enabled = false
		if record.user_decision == '' || record.user_decision == 'enabled' {
			record.user_decision = 'disabled'
		}
	}
	community_plugin_write_receipt(receipt_path, record) or {
		return plugin_fail('plugin trust', 'io-failed', 'cannot save plugin receipt: ${err.msg()}')
	}
	enabled_text := if record.enabled {
		'It remains enabled.'
	} else {
		'It remains disabled; enable it explicitly.'
	}
	return ok_result('plugin trust', 'trust recorded for plugin ${id} at payload hash ${hash}. ${enabled_text} If the payload changes, trust must be recorded again.', {
		'id':    id
		'hash':  hash
		'trust': 'trusted'
	})
}

pub fn community_plugin_enable_report(opts CommunityPluginOptions) CommandResult {
	return community_plugin_set_enabled_report(opts, true)
}

pub fn community_plugin_disable_report(opts CommunityPluginOptions) CommandResult {
	return community_plugin_set_enabled_report(opts, false)
}

// --- Official catalogue (HorneroOS/plugins marketplace) ---------------
// The catalogue repo carries one directory per official plugin plus a
// generated catalog.json (payload SHA-256 + pinned revision). Catalog
// installs verify the hash before the shell validator runs, then
// publish through the same receipt path as direct installs.

pub const plugin_catalog_source = 'https://github.com/HorneroOS/plugins.git'

pub struct PluginCatalogEntry {
pub:
	id             string
	name           string
	version        string
	description    string
	author         string
	license        string
	placement      string
	category       string
	trust          string
	path           string
	sha256         string
	homepage       string
	generated_from string
	capabilities   json2.Any
	// Store fields (HorneroOS/plugins gen_catalog.py): marketplace
	// metadata, catalogue screenshots with SHA-256, and bilingual
	// permission lines. Passed through as data; never executed.
	marketplace json2.Any
	screenshots json2.Any
	permissions json2.Any
	plugin_kit  int
}

pub fn plugin_catalog_entries(catalog_json string) []PluginCatalogEntry {
	decoded := json2.decode[json2.Any](catalog_json) or { return [] }
	if decoded !is map[string]json2.Any {
		return []
	}
	root := decoded.as_map()
	generated_from := if 'generatedFrom' in root && root['generatedFrom'] is string {
		root['generatedFrom'].str()
	} else {
		''
	}
	if !('plugins' in root) || root['plugins'] !is []json2.Any {
		return []
	}
	mut entries := []PluginCatalogEntry{}
	for item in root['plugins'].as_array() {
		if item !is map[string]json2.Any {
			continue
		}
		m := item as map[string]json2.Any
		get := fn [m] (k string) string {
			if k in m && m[k] is string {
				return m[k].str()
			}
			return ''
		}
		entries << PluginCatalogEntry{
			id:             get('id')
			name:           get('name')
			version:        get('version')
			description:    get('description')
			author:         get('author')
			license:        get('license')
			placement:      get('placement')
			category:       get('category')
			trust:          get('trust')
			path:           get('path')
			sha256:         get('sha256')
			homepage:       get('homepage')
			generated_from: generated_from
			capabilities:   if 'capabilities' in m && m['capabilities'] is map[string]json2.Any {
				m['capabilities']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			marketplace:    if 'marketplace' in m && m['marketplace'] is map[string]json2.Any {
				m['marketplace']
			} else {
				json2.Any(map[string]json2.Any{})
			}
			screenshots:    plugin_catalog_array_field(m, 'screenshots')
			permissions:    plugin_catalog_array_field(m, 'permissions')
			plugin_kit:     if 'pluginKit' in m { m['pluginKit'].int() } else { 3 }
		}
	}
	return entries
}

// PluginCatalogInstallState is what the catalogue row needs to know
// about a local install of the same id.
struct PluginCatalogInstallState {
	installed_version string
	enabled           bool
	update_available  bool
	source            string
	user_decision     string
	scope             string
	reauth_required   bool
}

fn plugin_catalog_entry_json(entry PluginCatalogEntry, state string, rollback_available bool) json2.Any {
	return plugin_catalog_row_json(entry, state, rollback_available, PluginCatalogInstallState{},
		[]json2.Any{})
}

fn plugin_catalog_row_json(entry PluginCatalogEntry, state string, rollback_available bool, local PluginCatalogInstallState, screenshot_files []json2.Any) json2.Any {
	return json2.Any({
		'id':                 json2.Any(entry.id)
		'name':               json2.Any(entry.name)
		'version':            json2.Any(entry.version)
		'description':        json2.Any(entry.description)
		'author':             json2.Any(entry.author)
		'license':            json2.Any(entry.license)
		'homepage':           json2.Any(entry.homepage)
		'placement':          json2.Any(entry.placement)
		'category':           json2.Any(entry.category)
		'trust':              json2.Any(entry.trust)
		'sha256':             json2.Any(entry.sha256)
		'generatedFrom':      json2.Any(entry.generated_from)
		'capabilities':       entry.capabilities
		'state':              json2.Any(state)
		'rollback_available': json2.Any(rollback_available)
		'marketplace':        entry.marketplace
		'screenshots':        entry.screenshots
		'screenshot_files':   json2.Any(screenshot_files)
		'permissions':        entry.permissions
		'pluginKit':          json2.Any(entry.plugin_kit)
		'signer':             json2.Any('HorneroOS/plugins (official catalogue)')
		'installed_version':  json2.Any(local.installed_version)
		'enabled':            json2.Any(local.enabled)
		'update_available':   json2.Any(local.update_available)
		'installed_source':   json2.Any(local.source)
		'local':              json2.Any({
			'installed_version': json2.Any(local.installed_version)
			'enabled':           json2.Any(local.enabled)
			'update_available':  json2.Any(local.update_available)
			'source':            json2.Any(local.source)
			'user_decision':     json2.Any(local.user_decision)
			'scope':             json2.Any(local.scope)
			'reauth_required':   json2.Any(local.reauth_required)
		})
	})
}

// plugin_catalog_array_field returns m[key] when it is a JSON array and
// an empty array otherwise (no smart cast: the array sum-type variant
// trips the C backend when cast inside an if-expression).
fn plugin_catalog_array_field(m map[string]json2.Any, key string) json2.Any {
	value := m[key] or { return json2.Any([]json2.Any{}) }
	listed := value is []json2.Any
	if !listed {
		return json2.Any([]json2.Any{})
	}
	return json2.Any(value.as_array())
}

const plugin_screenshot_max_bytes = 4 * 1024 * 1024

fn plugin_screenshot_path_safe(path string) bool {
	if !path.starts_with('docs/screenshots/') || path.contains('..') || path.contains('//')
		|| path.contains('\\') {
		return false
	}
	lower := path.to_lower()
	if !(lower.ends_with('.png') || lower.ends_with('.jpg') || lower.ends_with('.jpeg')
		|| lower.ends_with('.webp')) {
		return false
	}
	for c in path.bytes() {
		if !(c.is_alnum() || c in [`/`, `.`, `-`, `_`]) {
			return false
		}
	}
	return true
}

// plugin_catalog_cache_screenshots copies the catalogue screenshots of
// one entry out of the staged catalogue into the user cache, keyed by
// content hash, after checking path, size and SHA-256. The pane shows
// these local files; it never fetches images itself. Anything that
// fails a check is skipped, never cached.
fn plugin_catalog_cache_screenshots(stage string, entry PluginCatalogEntry) []json2.Any {
	mut out := []json2.Any{}
	shots := entry.screenshots
	listed := shots is []json2.Any
	if !listed {
		return out
	}
	cache := os.join_path(resolve_paths().cache_dir, 'hornero', 'plugins', 'catalog-screenshots')
	for item in shots.as_array() {
		if item !is map[string]json2.Any {
			continue
		}
		shot := item.as_map()
		path := (shot['path'] or { json2.Any('') }).str()
		want := (shot['sha256'] or { json2.Any('') }).str()
		alt := (shot['alt'] or { json2.Any('') }).str()
		if !plugin_screenshot_path_safe(path) || want.len != 64 || !community_plugin_lower_hex(want) {
			continue
		}
		ext := os.file_ext(path).to_lower()
		mut source := os.join_path(stage, path)
		if !os.is_file(source) {
			bundled_shot := os.join_path(stage, 'screenshots', '${want}${ext}')
			if os.is_file(bundled_shot) {
				source = bundled_shot
			}
		}
		if os.is_link(source) || !os.is_file(source) || os.file_size(source) > plugin_screenshot_max_bytes {
			continue
		}
		bytes := os.read_bytes(source) or { continue }
		if sha256.sum(bytes).hex() != want {
			continue
		}
		target := os.join_path(cache, '${want}${ext}')
		if !os.is_file(target) || os.is_link(target) {
			os.mkdir_all(cache) or { continue }
			tmp := '${target}.tmp-${os.getpid()}'
			os.write_file_array(tmp, bytes) or { continue }
			os.rename(tmp, target) or {
				os.rm(tmp) or {}
				continue
			}
		}
		out << json2.Any({
			'file':   json2.Any(target)
			'alt':    json2.Any(alt)
			'sha256': json2.Any(want)
		})
	}
	return out
}

fn community_plugin_lower_hex(value string) bool {
	for c in value.bytes() {
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`)) {
			return false
		}
	}
	return true
}

// Same framing as HorneroOS/plugins scripts/gen_catalog.py:
// for each name in sorted(manifest.json + files): name NUL bytes NUL.
pub fn plugin_payload_sha256(plugin_dir string, manifest map[string]json2.Any) string {
	mut names := ['manifest.json']
	if 'files' in manifest && manifest['files'] is []json2.Any {
		for f in manifest['files'].as_array() {
			if f is string && f.str() !in names {
				names << f.str()
			}
		}
	}
	names.sort()
	mut acc := ''
	for name in names {
		acc += name + '\0' + (os.read_file(os.join_path(plugin_dir, name)) or { '' }) + '\0'
	}
	return sha256.hexhash(acc)
}

fn community_plugin_clone_catalog(expected_revision string) !(string, string) {
	if expected_revision.len > 0 && !community_plugin_valid_revision(expected_revision) {
		return error('catalogue revision must be a full Git commit hash')
	}
	expected := expected_revision.to_lower()
	git := if os.getenv('HORNERO_GIT_BIN').len > 0 {
		os.getenv('HORNERO_GIT_BIN')
	} else {
		find_on_path('git')
	}
	env := find_on_path('env')
	if git.len == 0 || env.len == 0 {
		return error('git and env are required to read the plugin catalogue')
	}
	source := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	stage := os.join_path(os.temp_dir(), 'hornero-catalog-${os.getpid()}-${time.now().unix_milli()}')
	if source.len > 0 && os.is_dir(source) {
		copy_dir(source, stage)!
		return stage, 'local'
	}
	url := if source.len > 0 { source } else { plugin_catalog_source }
	if !community_plugin_safe_source(url) {
		return error('catalogue source must be an HTTPS Git URL')
	}
	clone := community_plugin_run_catalog_git(git, env, [
		'-c',
		'core.hooksPath=/dev/null',
		'-c',
		'credential.helper=',
		'-c',
		'protocol.allow=never',
		'-c',
		'protocol.https.allow=always',
		'clone',
		'--depth',
		'1',
		'--no-tags',
		'--',
		url,
		stage,
	], 120)
	if !clone.ok {
		os.rmdir_all(stage) or {}
		return error('git clone of the catalogue failed: ${clone.output}')
	}
	if expected_revision.len > 0 {
		fetch := community_plugin_run_catalog_git(git, env, [
			'-C',
			stage,
			'-c',
			'core.hooksPath=/dev/null',
			'-c',
			'credential.helper=',
			'-c',
			'protocol.allow=never',
			'-c',
			'protocol.https.allow=always',
			'fetch',
			'--depth=1',
			'--no-tags',
			'--no-recurse-submodules',
			'origin',
			expected,
		], 120)
		if !fetch.ok {
			os.rmdir_all(stage) or {}
			return error('cannot fetch the requested catalogue revision ${expected_revision}: ${fetch.output}; refusing to install different catalogue content')
		}
		checkout := community_plugin_run_catalog_git(git, env, [
			'-C',
			stage,
			'-c',
			'core.hooksPath=/dev/null',
			'checkout',
			'--detach',
			expected,
		], 30)
		if !checkout.ok {
			os.rmdir_all(stage) or {}
			return error('cannot check out the requested catalogue revision ${expected_revision}: ${checkout.output}; refusing to install different catalogue content')
		}
	}
	rev := community_plugin_run_catalog_git(git, env, [
		'-C',
		stage,
		'rev-parse',
		'--verify',
		'HEAD^{commit}',
	], 10)
	revision := rev.output.trim_space()
	if !rev.ok || !community_plugin_valid_revision(revision) {
		os.rmdir_all(stage) or {}
		return error('cannot pin a catalogue revision; refusing unpinned data')
	}
	if expected.len > 0 && revision.to_lower() != expected {
		os.rmdir_all(stage) or {}
		return error('checked out catalogue revision ${revision}, expected ${expected_revision}; refusing to use different catalogue content')
	}
	return stage, revision
}

fn community_plugin_run_catalog_git(git string, env string, args []string, timeout int) ExecReport {
	mut command_args := []string{}
	for name in ['GIT_DIR', 'GIT_WORK_TREE', 'GIT_INDEX_FILE', 'GIT_OBJECT_DIRECTORY',
		'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_COMMON_DIR', 'GIT_NAMESPACE', 'GIT_SHALLOW_FILE',
		'GIT_QUARANTINE_PATH', 'GIT_CONFIG', 'GIT_CONFIG_COUNT', 'GIT_CONFIG_PARAMETERS',
		'GIT_CONFIG_SYSTEM', 'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0', 'GIT_EXEC_PATH',
		'GIT_TEMPLATE_DIR', 'GIT_CEILING_DIRECTORIES', 'GIT_DISCOVERY_ACROSS_FILESYSTEM'] {
		command_args << '-u'
		command_args << name
	}
	command_args << [
		'GIT_TERMINAL_PROMPT=0',
		'GIT_CONFIG_NOSYSTEM=1',
		'GIT_CONFIG_GLOBAL=/dev/null',
	]
	command_args << git
	command_args << args
	return run_exec(ExecSpec{
		prog:        env
		args:        command_args
		timeout_sec: timeout
	})
}

fn copy_dir(src string, dst string) ! {
	os.mkdir_all(dst)!
	for entry in os.ls(src)! {
		if entry == '.git' {
			continue
		}
		s := os.join_path(src, entry)
		d := os.join_path(dst, entry)
		if os.is_dir(s) {
			copy_dir(s, d)!
		} else if os.is_file(s) {
			os.cp(s, d)!
		}
	}
}

pub fn community_plugin_catalog_report() CommandResult {
	return community_plugin_catalog_report_with_options(CommunityPluginOptions{})
}

pub fn community_plugin_catalog_report_with_options(opts CommunityPluginOptions) CommandResult {
	url_override := os.getenv('HORNERO_PLUGINS_CATALOG_URL')
	force_offline := opts.offline || os.getenv('HORNERO_PLUGINS_OFFLINE') == '1'
	mut stage := ''
	mut revision := ''
	mut catalog_source := plugin_catalog_source
	mut offline_bundled := false
	mut cleanup_stage := false
	if url_override.len == 0 {
		if bundled := find_bundled_catalog() {
			if bundled.signature_error.len > 0 {
				return plugin_fail('plugin catalog', 'catalogue-invalid', bundled.signature_error)
			}
			if bundled.signature_verified {
				stage = bundled.root
				revision = bundled.revision
				catalog_source = 'bundled://${bundled.catalog_path}'
				offline_bundled = true
			} else if force_offline {
				return plugin_fail('plugin catalog', 'catalogue-invalid', 'bundled catalog.json is unsigned (missing catalog.json.minisig and trusted catalog public key)')
			}
		} else if force_offline {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', 'no local bundled plugin catalog found under system plugin directories')
		}
	}
	if stage.len == 0 {
		if force_offline && (url_override.len == 0 || !os.is_dir(url_override)) {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', 'offline mode requested and no local bundled or directory catalog exists')
		}
		cloned_stage, cloned_rev := community_plugin_clone_catalog('') or {
			return plugin_fail('plugin catalog', 'catalogue-unavailable', err.msg())
		}
		stage = cloned_stage
		revision = cloned_rev
		cleanup_stage = true
	}
	defer {
		if cleanup_stage && stage.len > 0 {
			os.rmdir_all(stage) or {}
		}
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	entries := plugin_catalog_entries(raw)
	root, receipts := community_plugin_roots()
	sys_plugins := discover_system_plugins()
	mut lines := []string{}
	mut rows := []json2.Any{}
	for e in entries {
		receipt := os.join_path(receipts, '${e.id}.json')
		has_receipt := os.is_file(receipt) && !os.is_link(receipt)
		has_sys := e.id in sys_plugins
		user_payload := os.join_path(root, e.id)
		has_user_payload := os.is_dir(user_payload) && !os.is_link(user_payload)
		mut state := if has_receipt || has_sys { 'installed' } else { 'available' }
		mut rollback_available := false
		mut local := PluginCatalogInstallState{}
		if has_receipt {
			raw_receipt := os.read_file(receipt) or { '' }
			record := json2.decode[CommunityPluginReceipt](raw_receipt) or {
				CommunityPluginReceipt{}
			}
			decision := community_plugin_effective_decision(record)
			if has_user_payload || !has_sys {
				eff_scope := if has_user_payload {
					'user'
				} else {
					community_plugin_effective_scope(record)
				}
				if decision == 'removed' || (!has_user_payload && eff_scope == 'system') {
					state = 'available'
					local = PluginCatalogInstallState{
						installed_version: ''
						enabled:           false
						update_available:  false
						source:            record.source
						user_decision:     decision
						scope:             eff_scope
						reauth_required:   false
					}
				} else if has_user_payload {
					rollback_available = community_plugin_rollback_available(record, e.id,
						user_payload)
					trust := community_plugin_trust_state(record, user_payload)
					caps := community_plugin_declared_capabilities(record, user_payload)
					mut baseline_caps := record.catalog_capabilities
					if record.authorized_capabilities is map[string]json2.Any {
						baseline_caps = record.authorized_capabilities
					}
					has_user_baseline := record.schema_version >= 2
						|| baseline_caps is map[string]json2.Any
					reauth_required := decision == 'enabled' && has_user_baseline
						&& community_plugin_capabilities_escalated(baseline_caps, caps)
					auth_sha := community_plugin_effective_authorized_sha256(record)
					cur_sha := community_plugin_payload_hash(user_payload)
					authorized := record.enabled && decision == 'enabled' && !reauth_required
						&& trust in ['official', 'trusted', 'signed'] && auth_sha.len > 0
						&& (auth_sha == cur_sha || trust == 'official')
					local = PluginCatalogInstallState{
						installed_version: record.version
						enabled:           record.enabled && decision == 'enabled' && authorized
							&& !reauth_required
						update_available:  record.source == plugin_catalog_source
							&& (record.version != e.version
								|| (e.sha256.len > 0 && record.catalog_sha256 != e.sha256))
						source:            record.source
						user_decision:     decision
						scope:             'user'
						reauth_required:   reauth_required
					}
				} else {
					local = PluginCatalogInstallState{
						installed_version: record.version
						enabled:           false
						update_available:  record.source == plugin_catalog_source
							&& (record.version != e.version
								|| (e.sha256.len > 0 && record.catalog_sha256 != e.sha256))
						source:            record.source
						user_decision:     decision
						scope:             eff_scope
						reauth_required:   false
					}
				}
			} else if has_sys {
				sys := sys_plugins[e.id]
				if decision == 'removed' {
					state = 'available'
					local = PluginCatalogInstallState{
						installed_version: ''
						enabled:           false
						update_available:  false
						source:            sys.source
						user_decision:     'removed'
						scope:             'system'
						reauth_required:   false
					}
				} else {
					mut trust := sys.trust
					if trust != 'official' && record.trusted_hash.len > 0
						&& sys.payload_sha256 == record.trusted_hash {
						trust = 'trusted'
					}
					mut baseline_caps := record.catalog_capabilities
					if record.authorized_capabilities is map[string]json2.Any {
						baseline_caps = record.authorized_capabilities
					}
					reauth_required := decision == 'enabled'
						&& community_plugin_capabilities_escalated(baseline_caps, sys.capabilities)
					auth_sha := community_plugin_effective_authorized_sha256(record)
					authorized := decision == 'enabled' && !reauth_required
						&& trust in ['official', 'trusted', 'signed']
						&& (auth_sha == sys.payload_sha256
							|| (trust == 'official' && auth_sha.len > 0))
					local = PluginCatalogInstallState{
						installed_version: sys.version
						enabled:           decision == 'enabled' && authorized && !reauth_required
						update_available:  sys.version != e.version
							|| (e.sha256.len > 0 && sys.payload_sha256 != e.sha256)
						source:            sys.source
						user_decision:     decision
						scope:             'system'
						reauth_required:   reauth_required
					}
				}
			}
		} else if has_sys {
			sys := sys_plugins[e.id]
			local = PluginCatalogInstallState{
				installed_version: sys.version
				enabled:           false
				update_available:  sys.version != e.version
					|| (e.sha256.len > 0 && sys.payload_sha256 != e.sha256)
				source:            sys.source
				user_decision:     'unset'
				scope:             'system'
				reauth_required:   false
			}
		}
		update_note := if local.update_available {
			' (update: ${local.installed_version} -> ${e.version})'
		} else {
			''
		}
		lines << '${e.id} ${e.version} [${e.trust}/${e.placement}] ${e.name} — ${state}${update_note}'
		rows << plugin_catalog_row_json(e, state, rollback_available, local, plugin_catalog_cache_screenshots(stage,
			e))
	}
	return ok_result('plugin catalog', 'Official HorneroOS catalogue (${entries.len} plugins):\n${lines.join('\n')}', {
		'plugins':  json2.encode(rows, escape_unicode: true)
		'source':   catalog_source
		'revision': revision
		'offline':  offline_bundled.str()
	})
}

pub fn community_plugin_catalog_install_report(id string, opts CommunityPluginOptions) CommandResult {
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog install', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog install hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog install', 'confirmation-required', 'refusing to install without --yes (preview with --dry-run)')
	}
	stage, revision := community_plugin_clone_catalog(opts.expected_revision) or {
		return plugin_fail('plugin catalog install', 'catalogue-unavailable', err.msg())
	}
	defer {
		os.rmdir_all(stage) or {}
	}
	if opts.expected_revision.len > 0 && opts.expected_revision.to_lower() != revision.to_lower() {
		return plugin_fail('plugin catalog install', 'catalogue-changed', 'catalogue changed since it was displayed; refresh the catalogue and review the new version before installing')
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog install', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	mut found := PluginCatalogEntry{}
	for e in plugin_catalog_entries(raw) {
		if e.id == id {
			found = e
		}
	}
	if found.id.len == 0 {
		return plugin_fail('plugin catalog install', 'not-in-catalogue', 'plugin ${id} is not in the official catalogue')
	}
	pkg := os.join_path(stage, found.path)
	if !os.is_dir(pkg) {
		return plugin_fail('plugin catalog install', 'catalogue-invalid', 'catalogue entry path missing: ${found.path}')
	}
	manifest := community_plugin_manifest(pkg) or {
		return plugin_fail('plugin catalog install', 'manifest-invalid', err.msg())
	}
	digest := plugin_payload_sha256(pkg, manifest)
	if found.sha256.len == 0 || digest != found.sha256 {
		return plugin_fail('plugin catalog install', 'hash-mismatch', 'payload hash mismatch for ${id} (catalog ${found.sha256}, computed ${digest}); refusing to install')
	}
	if opts.dry_run {
		return ok_result('plugin catalog install', 'would install ${found.name} ${found.version} [${found.trust}] from the official catalogue at ${revision}; hash verified. This copies inert data only — enabling is a separate consent step.', {
			'dry_run':  'true'
			'id':       id
			'sha256':   digest
			'revision': revision
		})
	}
	community_plugin_run_validator(pkg) or {
		return plugin_fail('plugin catalog install', 'validation-failed', err.msg())
	}
	root, receipts := community_plugin_roots()
	destination := os.join_path(root, id)
	if os.exists(destination) || os.is_link(destination) {
		return plugin_fail('plugin catalog install', 'already-installed', 'plugin ${id} is already installed; remove it explicitly before reinstalling')
	}
	os.mkdir_all(root) or { return plugin_fail('plugin catalog install', 'io-failed', 'cannot create plugin data directory') }
	copy_dir(pkg, destination) or {
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot copy validated package: ${err.msg()}')
	}
	receipt := CommunityPluginReceipt{
		schema_version:       plugin_receipt_schema_version
		id:                   found.id
		name:                 found.name
		version:              found.version
		source:               plugin_catalog_source
		revision:             revision
		installed_at:         time.now().unix_milli().str()
		install_scope:        'user'
		user_decision:        'unset'
		catalog_sha256:       digest
		catalog_capabilities: found.capabilities
	}
	os.mkdir_all(receipts) or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot create plugin receipt directory')
	}
	receipt_path := os.join_path(receipts, '${id}.json')
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(receipt, escape_unicode: true) + '\n') or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rmdir_all(destination) or {}
		return plugin_fail('plugin catalog install', 'io-failed', 'cannot save plugin receipt')
	}
	return ok_result('plugin catalog install', 'installed ${found.name} ${found.version} [${found.trust}] as inert package data. QML is not loaded or sandboxed; enable explicitly when you have reviewed it.', {
		'id':       id
		'path':     destination
		'revision': revision
		'sha256':   digest
	})
}

// community_plugin_catalog_update_report implements
// `plugin catalog update <id>`: replace a catalogue-installed
// payload with the current catalogue revision. Safety rules:
// the new payload is hash-verified and validated BEFORE the old
// one is touched; the previous payload is kept under
// `<id>.previous` so `plugin catalog rollback <id>` can restore it;
// the enabled flag is preserved (updating never enables, and an
// enabled plugin stays enabled only across a validated payload —
// enable itself re-validates anyway). Receipt must name the
// official catalogue as its source: URL-installed plugins are not
// silently re-sourced.
pub fn community_plugin_catalog_update_report(id string, opts CommunityPluginOptions) CommandResult {
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog update', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog update hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog update', 'confirmation-required', 'refusing to update without --yes (preview with --dry-run)')
	}
	root, receipts := community_plugin_roots()
	receipt_path := os.join_path(receipts, '${id}.json')
	destination := os.join_path(root, id)
	if os.is_link(receipt_path) || os.is_link(destination) {
		return plugin_fail('plugin catalog update', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	if !os.is_file(receipt_path) {
		return plugin_fail('plugin catalog update', 'not-installed', 'plugin ${id} is not installed; install it first')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin catalog update', 'receipt-invalid', 'plugin receipt is malformed; refusing to update unverified data')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin catalog update', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	if record.source != plugin_catalog_source {
		return plugin_fail('plugin catalog update', 'not-catalogue-source', 'plugin ${id} was not installed from the official catalogue (source: ${record.source}); refusing to re-source it')
	}
	stage, revision := community_plugin_clone_catalog(opts.expected_revision) or {
		return plugin_fail('plugin catalog update', 'catalogue-unavailable', err.msg())
	}
	defer {
		os.rmdir_all(stage) or {}
	}
	if opts.expected_revision.len > 0 && opts.expected_revision.to_lower() != revision.to_lower() {
		return plugin_fail('plugin catalog update', 'catalogue-changed', 'catalogue changed since it was displayed; refresh the catalogue and review the new version before updating')
	}
	raw := os.read_file(os.join_path(stage, 'catalog.json')) or {
		return plugin_fail('plugin catalog update', 'catalogue-invalid', 'catalogue has no catalog.json')
	}
	mut found := PluginCatalogEntry{}
	for e in plugin_catalog_entries(raw) {
		if e.id == id {
			found = e
		}
	}
	if found.id.len == 0 {
		return plugin_fail('plugin catalog update', 'not-in-catalogue', 'plugin ${id} is no longer in the official catalogue; refusing to guess')
	}
	pkg := os.join_path(stage, found.path)
	if !os.is_dir(pkg) {
		return plugin_fail('plugin catalog update', 'catalogue-invalid', 'catalogue entry path missing: ${found.path}')
	}
	manifest := community_plugin_manifest(pkg) or {
		return plugin_fail('plugin catalog update', 'manifest-invalid', err.msg())
	}
	digest := plugin_payload_sha256(pkg, manifest)
	if found.sha256.len == 0 || digest != found.sha256 {
		return plugin_fail('plugin catalog update', 'hash-mismatch', 'payload hash mismatch for ${id} (catalog ${found.sha256}, computed ${digest}); refusing to update')
	}
	installed_payload_hash := community_plugin_payload_hash(destination)
	if found.version == record.version && record.catalog_sha256 == digest && record.revision == revision && installed_payload_hash == digest {
		return ok_result('plugin catalog update', 'plugin ${id} is already current at catalogue version ${found.version}; nothing to do', {
			'id':       id
			'version':  found.version
			'revision': revision
		})
	}
	if found.version == record.version && installed_payload_hash != digest && record.trusted_hash != installed_payload_hash {
		return plugin_fail('plugin catalog update', 'locally-modified', 'installed payload for ${id} differs from the official catalogue. Trust the current payload explicitly or reinstall the official package before updating')
	}
	if opts.dry_run {
		return ok_result('plugin catalog update', 'would update ${found.name} ${record.version} -> ${found.version} from the official catalogue at ${revision}; hash verified. The current payload is kept for rollback.', {
			'dry_run': 'true'
			'id':      id
			'from':    record.version
			'to':      found.version
			'sha256':  digest
		})
	}
	community_plugin_run_validator(pkg) or {
		return plugin_fail('plugin catalog update', 'validation-failed', err.msg())
	}
	previous := '${destination}.previous'
	old_payload_digest := community_plugin_payload_hash(destination)
	old_trusted_hash := record.trusted_hash
	was_integrity_trusted := community_plugin_trust_state(record, destination) in [
		'official',
		'trusted',
		'signed',
	]
	if os.exists(previous) || os.is_link(previous) {
		os.rmdir_all(previous) or {
			return plugin_fail('plugin catalog update', 'io-failed', 'cannot clear the previous rollback copy')
		}
	}
	if os.is_dir(destination) {
		os.rename(destination, previous) or {
			return plugin_fail('plugin catalog update', 'io-failed', 'cannot preserve the current payload for rollback')
		}
	}
	copy_dir(pkg, destination) or {
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) {
			os.rename(previous, destination) or {}
		}
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot copy validated package: ${err.msg()}')
	}
	old_version := record.version
	enabled_before := record.enabled
	prev_decision := community_plugin_effective_decision(record)
	mut baseline_caps := record.catalog_capabilities
	if record.authorized_capabilities is map[string]json2.Any {
		baseline_caps = record.authorized_capabilities
	}
	escalated := enabled_before && was_integrity_trusted
		&& community_plugin_capabilities_escalated(baseline_caps, found.capabilities)
	record.previous_catalog_sha256 = record.catalog_sha256
	record.previous_catalog_capabilities = record.catalog_capabilities
	record.previous_revision = record.revision
	record.previous_version = record.version
	record.previous_payload_sha256 = old_payload_digest
	record.previous_trusted_hash = old_trusted_hash
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.id = found.id
	record.name = found.name
	record.version = found.version
	record.source = plugin_catalog_source
	record.revision = revision
	record.installed_at = time.now().unix_milli().str()
	record.enabled = enabled_before && was_integrity_trusted && !escalated
	record.catalog_sha256 = digest
	record.catalog_capabilities = found.capabilities
	if record.enabled {
		record.user_decision = 'enabled'
		record.authorized_sha256 = digest
		record.authorized_capabilities = found.capabilities
	} else if escalated {
		record.user_decision = 'enabled'
		record.authorized_capabilities = community_plugin_normalize_caps(baseline_caps)
	} else {
		record.user_decision = if prev_decision in ['disabled', 'removed'] {
			prev_decision
		} else {
			'unset'
		}
	}
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(record, escape_unicode: true) + '\n') or {
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) { os.rename(previous, destination) or {} }
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rm(tmp) or {}
		os.rmdir_all(destination) or {}
		if os.is_dir(previous) { os.rename(previous, destination) or {} }
		return plugin_fail('plugin catalog update', 'io-failed', 'cannot save plugin receipt')
	}
	reauth_note := if escalated {
		' New capabilities require explicit re-authorization (`horneroctl plugin enable ${id} --yes`), so the plugin was disabled.'
	} else {
		''
	}
	return ok_result('plugin catalog update', 'updated ${found.name} from ${old_version} to ${found.version} [${found.trust}] from the official catalogue. Previous payload kept for `plugin catalog rollback ${id}`. A running shell applies this without a restart: run `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Enabled state is ${if record.enabled {
		'enabled'
	} else {
		'disabled'
	}} (was ${if enabled_before { 'enabled' } else { 'disabled' }}).${reauth_note}', {
		'id':              id
		'from':            old_version
		'version':         found.version
		'revision':        revision
		'sha256':          digest
		'reauth_required': escalated.str()
	})
}

// community_plugin_catalog_rollback_report implements
// `plugin catalog rollback <id>`: restore the payload kept by the
// last update. The kept payload is validated before anything moves;
// rollback consumes the kept copy (a second rollback has nothing to
// restore and says so). Receipt version follows the restored
// manifest; enabled state is preserved.
pub fn community_plugin_catalog_rollback_report(id string, opts CommunityPluginOptions) CommandResult {
	if !community_plugin_valid_id(id) {
		return plugin_fail('plugin catalog rollback', 'invalid-id', 'invalid plugin id.\nExample: horneroctl plugin catalog rollback hornero-pomodoro --dry-run')
	}
	if !opts.dry_run && !opts.yes {
		return plugin_fail('plugin catalog rollback', 'confirmation-required', 'refusing to roll back without --yes (preview with --dry-run)')
	}
	root, receipts := community_plugin_roots()
	receipt_path := os.join_path(receipts, '${id}.json')
	destination := os.join_path(root, id)
	previous := '${destination}.previous'
	if os.is_link(receipt_path) || os.is_link(destination) || os.is_link(previous) {
		return plugin_fail('plugin catalog rollback', 'unsafe-path', 'refusing to follow a symbolic link in the owned plugin paths')
	}
	if !os.is_dir(previous) {
		return plugin_fail('plugin catalog rollback', 'nothing-to-roll-back', 'no previous payload is kept for ${id}; nothing to roll back to')
	}
	if !os.is_file(receipt_path) {
		return plugin_fail('plugin catalog rollback', 'not-installed', 'plugin ${id} has a kept payload but no receipt; refusing to guess ownership')
	}
	mut record := json2.decode[CommunityPluginReceipt](os.read_file(receipt_path) or { '' }) or {
		return plugin_fail('plugin catalog rollback', 'receipt-invalid', 'plugin receipt is malformed; refusing to roll back unverified data')
	}
	if !community_plugin_receipt_valid(record, id) {
		return plugin_fail('plugin catalog rollback', 'receipt-invalid', 'plugin receipt does not own the requested plugin id')
	}
	prev_manifest := community_plugin_manifest(previous) or {
		return plugin_fail('plugin catalog rollback', 'payload-missing', 'kept payload is unreadable: ${err.msg()}')
	}
	prev_version := (prev_manifest['version'] or { json2.Any('') }).str()
	prev_digest := community_plugin_payload_hash(previous)
	if record.source == plugin_catalog_source && (record.previous_payload_sha256.len == 0 || prev_digest != record.previous_payload_sha256) {
		return plugin_fail('plugin catalog rollback', 'hash-mismatch', 'kept payload does not match the previous catalogue hash; refusing to restore unverified data')
	}
	if opts.dry_run {
		return ok_result('plugin catalog rollback', 'would restore ${id} from the kept previous payload (version ${prev_version}); the current payload is discarded', {
			'dry_run': 'true'
			'id':      id
			'to':      prev_version
		})
	}
	community_plugin_run_validator(previous) or {
		return plugin_fail('plugin catalog rollback', 'validation-failed', err.msg())
	}
	staged_current := '${destination}.rollback-current'
	if os.exists(staged_current) || os.is_link(staged_current) {
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot safely stage the current payload for rollback')
	}
	if os.is_dir(destination) {
		os.rename(destination, staged_current) or {
			return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot preserve the current payload before rollback')
		}
	}
	os.rename(previous, destination) or {
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot restore the kept payload')
	}
	enabled_before := record.enabled
	prev_decision := community_plugin_effective_decision(record)
	record.schema_version = plugin_receipt_schema_version
	record.install_scope = 'user'
	record.version = if record.previous_version.len > 0 {
		record.previous_version
	} else {
		prev_version
	}
	record.revision = record.previous_revision
	record.installed_at = time.now().unix_milli().str()
	record.enabled = enabled_before
	record.user_decision = if enabled_before {
		'enabled'
	} else if prev_decision == 'removed' {
		'removed'
	} else if prev_decision in ['disabled', 'enabled'] {
		'disabled'
	} else {
		'unset'
	}
	record.catalog_sha256 = record.previous_catalog_sha256
	record.catalog_capabilities = record.previous_catalog_capabilities
	record.trusted_hash = record.previous_trusted_hash
	if enabled_before {
		record.authorized_sha256 = prev_digest
		if record.previous_catalog_capabilities is map[string]json2.Any {
			record.authorized_capabilities = record.previous_catalog_capabilities
		} else if 'capabilities' in prev_manifest
			&& prev_manifest['capabilities'] is map[string]json2.Any {
			record.authorized_capabilities = prev_manifest['capabilities']
		} else {
			record.authorized_capabilities = json2.Any(map[string]json2.Any{})
		}
	} else {
		record.authorized_sha256 = ''
		record.authorized_capabilities = json2.Any(map[string]json2.Any{})
	}
	record.previous_catalog_sha256 = ''
	record.previous_catalog_capabilities = json2.Any(map[string]json2.Any{})
	record.previous_revision = ''
	record.previous_version = ''
	record.previous_payload_sha256 = ''
	record.previous_trusted_hash = ''
	tmp := '${receipt_path}.tmp-${time.now().unix_milli()}'
	os.write_file(tmp, json2.encode(record, escape_unicode: true) + '\n') or {
		os.rename(destination, previous) or {}
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot write plugin receipt')
	}
	os.chmod(tmp, 0o600) or {}
	os.rename(tmp, receipt_path) or {
		os.rm(tmp) or {}
		os.rename(destination, previous) or {}
		if os.is_dir(staged_current) { os.rename(staged_current, destination) or {} }
		return plugin_fail('plugin catalog rollback', 'io-failed', 'cannot save plugin receipt')
	}
	os.rmdir_all(staged_current) or {}
	return ok_result('plugin catalog rollback', 'rolled back ${id} to the kept previous payload (version ${prev_version}). A running shell applies this without a restart: run `qs ipc call plugins reload` (or Settings > Extensions > Reload plugin list). Enabled state unchanged (${if enabled_before {
		'enabled'
	} else {
		'disabled'
	}}).', {
		'id':      id
		'version': prev_version
	})
}
