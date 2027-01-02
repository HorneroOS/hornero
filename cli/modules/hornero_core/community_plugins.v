module hornero_core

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
	if blocked := community_plugin_check_edition_policy('plugin install', opts.value) {
		return blocked
	}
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
	if blocked := community_plugin_check_edition_policy('plugin install-local', opts.value) {
		return blocked
	}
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
