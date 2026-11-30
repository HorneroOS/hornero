module hornero_core

import crypto.ed25519
import crypto.sha256
import encoding.base64
import os
import time
import x.json2

fn community_plugins_test_new_root(suffix string) string {
	root := os.join_path(os.temp_dir(), 'hornero-community-plugins-${os.getpid()}-${time.now().unix_milli()}-${suffix}')
	if os.exists(root) {
		panic('refusing to reuse an existing plugin test directory: ${root}')
	}
	os.mkdir_all(root) or { panic(err) }
	return root
}

fn community_plugins_test_restore(saved map[string]string) {
	for key, value in saved {
		if value.len == 0 {
			os.unsetenv(key)
		} else {
			os.setenv(key, value, true)
		}
	}
}

fn community_plugins_test_env(root string) map[string]string {
	keys := ['XDG_DATA_HOME', 'XDG_STATE_HOME', 'HORNERO_PLUGIN_VALIDATOR', 'HORNERO_GIT_BIN',
		'HORNERO_TEST_PLUGIN_SOURCE', 'HORNERO_TEST_REVISION', 'HORNERO_PLUGIN_TEST_ROOT',
		'HORNERO_TEST_REQUESTED_REVISION', 'HORNERO_TEST_STAGE_LOG', 'HORNERO_TEST_FETCH_FAIL',
		'HORNERO_PLUGINS_CATALOG_URL', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_CONFIG_COUNT',
		'GIT_CONFIG_KEY_0', 'GIT_CONFIG_VALUE_0']
	mut saved := map[string]string{}
	for key in keys { saved[key] = os.getenv(key) }
	os.setenv('HORNERO_PLUGIN_TEST_ROOT', root, true)
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('XDG_STATE_HOME', '${root}/state', true)
	return saved
}

fn community_plugins_test_write_executable(path string, content string) {
	os.write_file(path, content) or { panic(err) }
	os.chmod(path, 0o755) or { panic(err) }
}

fn community_plugins_test_fixture(root string) string {
	fixture := os.join_path(root, 'fixture')
	os.mkdir_all(fixture) or { panic(err) }
	os.write_file('${fixture}/manifest.json', '{"schemaVersion":1,"id":"example-clock","name":"Example Clock","version":"1.0.0","capabilities":{"processCommands":["notify-send"],"networkHosts":[],"settings":{}}}') or {
		panic(err)
	}
	os.write_file('${fixture}/Main.qml', 'import QtQuick\nItem {}\n') or { panic(err) }
	return fixture
}

fn test_community_plugin_install_validate_list_remove_round_trip() {
	root := community_plugins_test_new_root('round-trip')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir()\nelif "rev-parse" in args:\n revision=os.environ.get("HORNERO_TEST_REVISION", "0123456789abcdef0123456789abcdef01234567")\n if revision == "fail": raise SystemExit(1)\n print(revision)\nelse:\n raise SystemExit(2)\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', fixture, true)
	source := 'https://example.invalid/community/example-clock.git'
	installed := community_plugin_install_report(CommunityPluginOptions{ value: source, yes: true })
	assert installed.ok, installed.message
	assert os.is_file('${root}/data/hornero/plugins/example-clock/Main.qml')
	assert !os.exists('${root}/data/hornero/plugins/example-clock/.git')
	listed := community_plugin_list_report()
	assert listed.ok
	assert listed.data['plugins'].contains('Example Clock')
	assert listed.data['plugins'].contains('"processCommands":["notify-send"]')
	removed := community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock', yes: true })
	assert removed.ok, removed.message
	assert !os.exists('${root}/data/hornero/plugins/example-clock')
	assert !os.exists('${root}/state/hornero/plugins/receipts/example-clock.json')
}

fn test_community_plugin_rejected_by_validator_is_not_installed() {
	root := community_plugins_test_new_root('validator-reject')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(validator, '#!/bin/sh\necho contract violation >&2\nexit 1\n')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir()\nelif "rev-parse" in args:\n print("0123456789abcdef0123456789abcdef01234567")\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', fixture, true)
	r := community_plugin_install_report(CommunityPluginOptions{
		value: 'https://example.invalid/community/example-clock.git'
		yes:   true
	})
	assert !r.ok
	assert r.message.contains('contract violation')
	assert !os.exists('${root}/data/hornero/plugins/example-clock')
}

fn test_community_plugin_install_refuses_missing_or_invalid_commit_revision() {
	root := community_plugins_test_new_root('revision-reject')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir()\nelif "rev-parse" in args:\n revision=os.environ.get("HORNERO_TEST_REVISION", "fail")\n if revision == "fail": raise SystemExit(1)\n print(revision)\nelse:\n raise SystemExit(2)\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', fixture, true)
	for revision in ['fail', 'not-a-commit'] {
		os.setenv('HORNERO_TEST_REVISION', revision, true)
		result := community_plugin_install_report(CommunityPluginOptions{
			value: 'https://example.invalid/community/example-clock.git'
			yes:   true
		})
		assert !result.ok
		assert result.message.contains('valid Git commit')
		assert !os.exists('${root}/data/hornero/plugins/example-clock')
	}
}

fn test_community_plugin_mutations_require_yes_and_sources_are_restricted() {
	assert !community_plugin_install_report(CommunityPluginOptions{
		value: 'https://example.invalid/plugin.git'
	}).ok
	assert !community_plugin_install_report(CommunityPluginOptions{
		value:   'https://user:password@example.invalid/plugin.git'
		dry_run: true
	}).ok
	assert !community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock' }).ok
}

fn test_community_plugin_install_local_dry_run_consent_symlink_and_success() {
	root := community_plugins_test_new_root('install-local')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	// Missing consent is refused.
	assert !community_plugin_install_local_report(CommunityPluginOptions{ value: fixture }).ok
	// Dry-run writes nothing.
	dry := community_plugin_install_local_report(CommunityPluginOptions{
		value:   fixture
		dry_run: true
	})
	assert dry.ok, dry.message
	assert dry.message.contains('not loaded or sandboxed')
	assert !os.exists('${root}/data/hornero/plugins/example-clock')
	assert !os.exists('${root}/state/hornero/plugins/receipts/example-clock.json')
	// Symlinked source directory is refused.
	link_source := os.join_path(root, 'linked-source')
	os.symlink(fixture, link_source) or { panic(err) }
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: link_source
		yes:   true
	}).ok
	// A symlinked entry inside the package is refused.
	os.symlink(os.join_path(fixture, 'Main.qml'), os.join_path(fixture, 'Linked.qml')) or {
		panic(err)
	}
	linked := community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	})
	assert !linked.ok && linked.message.contains('symbolic link'), linked.message
	os.rm(os.join_path(fixture, 'Linked.qml')) or { panic(err) }
	// A top-level .git directory is refused (documented choice).
	os.mkdir_all(os.join_path(fixture, '.git')) or { panic(err) }
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	}).ok
	os.rmdir_all(os.join_path(fixture, '.git')) or { panic(err) }
	// A nested .git directory is also refused.
	os.mkdir_all(os.join_path(fixture, 'sub', '.git')) or { panic(err) }
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	}).ok
	os.rmdir_all(os.join_path(fixture, 'sub')) or { panic(err) }
	// A symlinked parent component is refused.
	parent_link := os.join_path(root, 'parent-link')
	os.symlink(os.dir(fixture), parent_link) or { panic(err) }
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: os.join_path(parent_link, os.base(fixture))
		yes:   true
	}).ok
	os.rm(parent_link) or { panic(err) }
	// Success copies files, writes a payload-pinned receipt, stays disabled.
	installed := community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	})
	assert installed.ok, installed.message
	assert installed.message.contains('not loaded or sandboxed')
	assert os.is_file('${root}/data/hornero/plugins/example-clock/Main.qml')
	receipt_raw := os.read_file('${root}/state/hornero/plugins/receipts/example-clock.json') or {
		panic(err)
	}
	record := json2.decode[CommunityPluginReceipt](receipt_raw) or { panic(err) }
	assert record.source == os.abs_path(fixture), record.source
	assert record.revision.len == 64
	assert record.revision == installed.data['revision']
	assert !record.enabled
	manifest := community_plugin_manifest('${root}/data/hornero/plugins/example-clock') or {
		panic(err)
	}
	assert record.revision == plugin_payload_sha256('${root}/data/hornero/plugins/example-clock',
		manifest)
	listed := community_plugin_list_report()
	assert listed.data['plugins'].contains('"enabled":false'), listed.data['plugins']
	// Existing destination is refused.
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	}).ok
}

fn test_community_plugin_install_local_invalid_manifest_and_validator_failure() {
	root := community_plugins_test_new_root('install-local-invalid')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\necho contract violation >&2\nexit 1\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	rejected := community_plugin_install_local_report(CommunityPluginOptions{
		value: fixture
		yes:   true
	})
	assert !rejected.ok && rejected.message.contains('contract violation'), rejected.message
	assert !os.exists('${root}/data/hornero/plugins/example-clock')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	bad := os.join_path(root, 'bad')
	os.mkdir_all(bad) or { panic(err) }
	os.write_file(os.join_path(bad, 'manifest.json'), 'not json') or { panic(err) }
	assert !community_plugin_install_local_report(CommunityPluginOptions{
		value: bad
		yes:   true
	}).ok
	assert !os.exists('${root}/data/hornero/plugins/example-clock')
}

fn test_community_plugin_new_writes_complete_mit_scaffold_and_refuses_overwrite() {
	base := community_plugins_test_new_root('new-scaffold')
	defer {
		os.rmdir_all(base) or {}
	}
	destination := os.join_path(base, 'custom-location')
	preview := community_plugin_new_report(CommunityPluginOptions{
		value:   'example-clock'
		dry_run: true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'MIT', destination)
	assert preview.ok
	assert !os.exists(destination)
	created := community_plugin_new_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'MIT', destination)
	assert created.ok
	assert os.is_file(os.join_path(destination, 'manifest.json'))
	assert os.is_file(os.join_path(destination, 'Main.qml'))
	assert os.is_file(os.join_path(destination, 'README.md'))
	assert os.is_file(os.join_path(destination, 'LICENSE'))
	manifest := os.read_file(os.join_path(destination, 'manifest.json')) or {
		assert false, err.msg()
		return
	}
	assert manifest.contains('example-clock')
	assert manifest.contains('MIT')
	assert manifest.contains('Main.qml')
	readme := os.read_file(os.join_path(destination, 'README.md')) or { '' }
	assert readme.contains('horneroctl plugin validate .')
	assert !readme.contains('horneroctl plugin validate ./example-clock')
	assert os.read_file(os.join_path(destination, 'LICENSE')) or { '' }.contains('MIT License')
	assert !community_plugin_new_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'MIT', destination).ok
}

fn test_community_plugin_new_refuses_dangling_symlink_destination() {
	base := community_plugins_test_new_root('dangling-destination')
	defer {
		os.rmdir_all(base) or {}
	}
	destination := os.join_path(base, 'occupied')
	os.symlink(os.join_path(base, 'missing-target'), destination) or { panic(err) }
	assert community_plugin_path_occupied(destination)
	result := community_plugin_new_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'MIT', destination)
	assert !result.ok
	assert os.is_link(destination)
	assert !os.exists(os.join_path(base, 'missing-target'))
}

fn test_community_plugin_publish_never_replaces_existing_directory() {
	base := community_plugins_test_new_root('no-replace-publish')
	defer {
		os.rmdir_all(base) or {}
	}
	source := os.join_path(base, 'staged')
	destination := os.join_path(base, 'destination')
	os.mkdir(source) or { panic(err) }
	os.write_file(os.join_path(source, 'owned.txt'), 'staged') or { panic(err) }
	os.mkdir(destination) or { panic(err) }
	os.write_file(os.join_path(destination, 'keep.txt'), 'preserve') or { panic(err) }
	mut refused := false
	community_plugin_rename_noreplace(source, destination) or { refused = true }
	assert refused
	assert os.read_file(os.join_path(destination, 'keep.txt')) or { '' } == 'preserve'
	assert os.is_file(os.join_path(source, 'owned.txt'))
}

fn test_community_plugin_new_validates_license_metadata_and_output_parent() {
	assert !community_plugin_new_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'GPL-3.0', '/tmp/plugin-new').ok
	assert !community_plugin_new_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	}, 'Example Clock', 'Your Name', 'A clock widget', 'MIT', '/tmp/no-such-parent-hornero/plugin').ok
}

fn test_community_plugin_enable_disable_lifecycle() {
	root := community_plugins_test_new_root('lifecycle')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir()\nelif "rev-parse" in args:\n print(os.environ.get("HORNERO_TEST_REVISION", "0123456789abcdef0123456789abcdef01234567"))\nelse:\n raise SystemExit(2)\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', fixture, true)
	installed := community_plugin_install_report(CommunityPluginOptions{
		value: 'https://example.invalid/community/example-clock.git'
		yes:   true
	})
	assert installed.ok, installed.message
	// Fresh installs start disabled.
	listed := community_plugin_list_report()
	assert listed.data['plugins'].contains('"enabled":false'), listed.data['plugins']
	// Mutations require consent.
	refused := community_plugin_enable_report(CommunityPluginOptions{ value: 'example-clock' })
	assert !refused.ok
	preview := community_plugin_enable_report(CommunityPluginOptions{
		value:   'example-clock'
		dry_run: true
	})
	assert preview.ok
	still := community_plugin_list_report()
	assert still.data['plugins'].contains('"enabled":false')
	assert still.data['plugins'].contains('"trust":"untrusted"'), still.data['plugins']
	// Local trust model (shell#251): a non-official plugin cannot be
	// enabled until trust is recorded for the exact current payload.
	untrusted := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert !untrusted.ok && untrusted.message.contains('untrusted'), untrusted.message
	trust_refused := community_plugin_trust_report(CommunityPluginOptions{ value: 'example-clock' })
	assert !trust_refused.ok
	trusted := community_plugin_trust_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert trusted.ok, trusted.message
	// Trust records provenance but never enables by itself.
	trust_listed := community_plugin_list_report()
	assert trust_listed.data['plugins'].contains('"trust":"trusted"'), trust_listed.data['plugins']
	assert trust_listed.data['plugins'].contains('"enabled":false'), trust_listed.data['plugins']
	enabled := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert enabled.ok, enabled.message
	after := community_plugin_list_report()
	assert after.data['plugins'].contains('"enabled":true'), after.data['plugins']
	again := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert again.ok && again.message.contains('already enabled')
	disabled := community_plugin_disable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert disabled.ok, disabled.message
	final := community_plugin_list_report()
	assert final.data['plugins'].contains('"enabled":false')
	// A payload change after trust invalidates it (stale-trust) and
	// blocks enabling until trust is recorded again.
	payload_root, _ := community_plugin_roots()
	manifest_path := os.join_path(payload_root, 'example-clock', 'manifest.json')
	orig_manifest := os.read_file(manifest_path) or { '' }
	os.write_file(manifest_path, orig_manifest.replace('1.0.0', '6.6.6')) or {
		assert false, 'cannot tamper payload'
	}
	stale := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert !stale.ok && stale.message.contains('stale-trust'), stale.message
	stale_listed := community_plugin_list_report()
	assert stale_listed.data['plugins'].contains('"trust":"stale-trust"'), stale_listed.data['plugins']
}

fn test_minisign_verify_and_signed_plugin_enables() {
	// Unit: minisign framing (key-id match, Ed25519 verify, tamper).
	pub_key, priv := ed25519.generate_key() or { panic(err) }
	key_id := []u8{len: 8, init: u8(index + 1)}
	// The standard minisign public-key line starts with "RW" in base64,
	// which decodes to the binary algorithm tag "Ed".
	mut pub_raw := 'Ed'.bytes()
	pub_raw << key_id
	pub_raw << pub_key
	pub_str := base64.encode(pub_raw)
	assert pub_str.starts_with('RW')
	msg := 'abc123'.bytes()
	sig := priv.sign(msg) or { panic(err) }
	mut sig_raw := 'Ed'.bytes()
	sig_raw << key_id
	sig_raw << sig
	sig_str := base64.encode(sig_raw)
	assert minisign_verify(pub_str, sig_str, msg)
	assert !minisign_verify(pub_str, sig_str, 'tampered'.bytes())
	mut prehashed_raw := 'ED'.bytes()
	prehashed_raw << key_id
	prehashed_raw << sig
	assert !minisign_verify(pub_str, base64.encode(prehashed_raw), msg)
	mut other_id := []u8{len: 8, init: u8(index + 1)}
	other_id[0] = 9
	mut bad_raw := 'Ed'.bytes()
	bad_raw << other_id
	bad_raw << sig
	bad_id_sig := base64.encode(bad_raw)
	assert !minisign_verify(pub_str, bad_id_sig, msg)

	// Integration: a signed non-official plugin enables without the
	// local trust step; a broken signature fails closed.
	root := community_plugins_test_new_root('signed')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	fixture := community_plugins_test_fixture(root)
	validator := os.join_path(root, 'validator')
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir()\nelif "rev-parse" in args:\n print(os.environ.get("HORNERO_TEST_REVISION", "0123456789abcdef0123456789abcdef01234567"))\nelse:\n raise SystemExit(2)\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', fixture, true)
	installed := community_plugin_install_report(CommunityPluginOptions{
		value: 'https://example.invalid/community/example-clock.git'
		yes:   true
	})
	assert installed.ok, installed.message
	payload_root, _ := community_plugin_roots()
	manifest_path := os.join_path(payload_root, 'example-clock', 'manifest.json')
	manifest := json2.decode[map[string]json2.Any](os.read_file(manifest_path) or { '' }) or {
		panic(err)
	}
	files_hash := plugin_files_sha256(os.join_path(payload_root, 'example-clock'), manifest)
	good_sig := priv.sign(files_hash.bytes()) or { panic(err) }
	mut good_raw := 'Ed'.bytes()
	good_raw << key_id
	good_raw << good_sig
	good_sig_str := base64.encode(good_raw)
	mut raw_manifest := os.read_file(manifest_path) or { '' }
	raw_manifest = raw_manifest.trim_space()
	raw_manifest = raw_manifest[..raw_manifest.len - 1] +
		',"signing":{"publicKey":"${pub_str}","signature":"${good_sig_str}"}}'
	os.write_file(manifest_path, raw_manifest) or { panic(err) }
	signed_listed := community_plugin_list_report()
	assert signed_listed.data['plugins'].contains('"trust":"signed"'), signed_listed.data['plugins']
	enabled := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert enabled.ok, enabled.message
	disabled := community_plugin_disable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert disabled.ok, disabled.message
	// Break the signature: sign a different message with the same key.
	wrong_sig := priv.sign('deadbeef'.bytes()) or { panic(err) }
	mut wrong_raw := 'Ed'.bytes()
	wrong_raw << key_id
	wrong_raw << wrong_sig
	wrong_sig_str := base64.encode(wrong_raw)
	os.write_file(manifest_path, raw_manifest.replace(good_sig_str, wrong_sig_str)) or {
		panic(err)
	}
	bad_listed := community_plugin_list_report()
	assert bad_listed.data['plugins'].contains('"trust":"bad-signature"'), bad_listed.data['plugins']
	refused := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-clock'
		yes:   true
	})
	assert !refused.ok && refused.message.contains('bad-signature'), refused.message
}

fn test_community_plugin_enable_unknown_and_invalid_payload() {
	root := community_plugins_test_new_root('lifecycle-bad')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	unknown := community_plugin_enable_report(CommunityPluginOptions{ value: 'nope', yes: true })
	assert !unknown.ok && unknown.message.contains('no Hornero receipt')
	bad_id := community_plugin_enable_report(CommunityPluginOptions{ value: '../evil', yes: true })
	assert !bad_id.ok
}

fn test_plugin_catalog_entries_and_payload_hash() {
	catalog := '{"schemaVersion":1,"generatedFrom":"0123456789abcdef0123456789abcdef01234567","plugins":[{"id":"hornero-pomodoro","name":"Hornero Pomodoro","version":"1.0.0","description":"Clock with \\"ticks\\"","author":"HorneroOS contributors","license":"MIT","homepage":"https://example.invalid/plugin","trust":"official","placement":"bar","category":"utilities","path":"plugins/hornero-pomodoro","sha256":"abc","capabilities":{"processCommands":["notify-send"],"networkHosts":[],"settings":{}}}]}'
	entries := plugin_catalog_entries(catalog)
	assert entries.len == 1
	assert entries[0].id == 'hornero-pomodoro'
	assert entries[0].trust == 'official'
	assert entries[0].description == 'Clock with "ticks"'
	assert entries[0].homepage == 'https://example.invalid/plugin'
	assert entries[0].generated_from == '0123456789abcdef0123456789abcdef01234567'
	encoded := json2.encode([plugin_catalog_entry_json(entries[0], 'available', false)],
		escape_unicode: true
	)
	assert encoded.contains('"processCommands":["notify-send"]')
	assert encoded.contains('"description":"Clock with \\"ticks\\""')
	assert encoded.contains('"sha256":"abc"')
	assert plugin_catalog_entries('not json').len == 0
	assert plugin_catalog_entries('{}').len == 0
	// Hash framing must match scripts/gen_catalog.py in HorneroOS/plugins.
	dir := '/tmp/hx-catalog-hash-fixture'
	os.mkdir_all(dir) or { panic('mkdir') }
	os.write_file('${dir}/manifest.json', '{"files":["Main.qml"]}') or { panic('write') }
	os.write_file('${dir}/Main.qml', 'import QtQuick\n') or { panic('write') }
	manifest := community_plugin_manifest(dir) or { panic('manifest') }
	digest := plugin_payload_sha256(dir, manifest)
	assert digest.len == 64
	assert digest == plugin_payload_sha256(dir, manifest)
	os.rmdir_all(dir) or {}
}

fn test_official_plugin_metadata_comes_from_catalog_and_payload_changes_break_official_trust() {
	root := community_plugins_test_new_root('official-metadata')
	payload := os.join_path(root, 'payload')
	os.mkdir_all(payload) or { panic(err) }
	manifest := '{"schemaVersion":1,"id":"example-clock","name":"Example Clock","version":"1.0.0","files":["Main.qml"],"capabilities":{"processCommands":[],"networkHosts":[],"settings":{}}}'
	os.write_file(os.join_path(payload, 'manifest.json'), manifest) or { panic(err) }
	os.write_file(os.join_path(payload, 'Main.qml'), 'import QtQuick\nItem {}\n') or { panic(err) }
	current_hash := community_plugin_payload_hash(payload)
	record := CommunityPluginReceipt{
		schema_version:       1
		id:                   'example-clock'
		source:               plugin_catalog_source
		catalog_sha256:       current_hash
		catalog_capabilities: json2.Any({
			'processCommands': json2.Any([json2.Any('notify-send')])
			'networkHosts':    json2.Any([json2.Any('api.example.com')])
			'settings':        json2.Any(map[string]json2.Any{})
		})
	}
	assert community_plugin_trust_state(record, payload) == 'official'
	os.write_file(os.join_path(payload, 'manifest.json'), manifest.replace('"networkHosts":[]', '"networkHosts":["attacker.invalid"]')) or {
		panic(err)
	}
	os.write_file(os.join_path(payload, 'Main.qml'), 'import QtQuick\nItem { property string changed: "yes" }\n') or {
		panic(err)
	}
	assert community_plugin_trust_state(record, payload) == 'modified'
	declared := json2.encode(community_plugin_declared_capabilities(record, payload))
	assert declared.contains('attacker.invalid')
	assert !declared.contains('api.example.com')
	mut trusted_record := record
	trusted_record.trusted_hash = community_plugin_payload_hash(payload)
	assert community_plugin_trust_state(trusted_record, payload) == 'trusted'
	trusted_declared := json2.encode(community_plugin_declared_capabilities(trusted_record, payload))
	assert trusted_declared.contains('attacker.invalid')
	os.rmdir_all(root) or {}
}

fn test_catalog_install_refuses_to_apply_a_revision_other_than_the_displayed_snapshot() {
	root := community_plugins_test_new_root('catalog-revision')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	catalog := os.join_path(root, 'catalog')
	os.mkdir_all(catalog) or { panic(err) }
	os.write_file(os.join_path(catalog, 'catalog.json'), '{"plugins":[]}') or { panic(err) }
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', catalog, true)
	result := community_plugin_catalog_install_report('hornero-pomodoro', CommunityPluginOptions{
		yes:               true
		expected_revision: '0123456789abcdef0123456789abcdef01234567'
	})
	assert !result.ok
	assert result.message.contains('catalogue changed since it was displayed')
}

fn test_catalog_clone_fetches_and_checks_out_the_requested_full_revision() {
	root := community_plugins_test_new_root('catalog-pinned-fetch')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	source := os.join_path(root, 'source')
	os.mkdir_all(source) or { panic(err) }
	requested := '0123456789ABCDEF0123456789ABCDEF01234567'
	requested_lower := requested.to_lower()
	current := 'abcdef0123456789abcdef0123456789abcdef01'
	git := os.join_path(root, 'git')
	community_plugins_test_write_executable(git, '#!/usr/bin/env python3\nimport os, pathlib, shutil, sys\nargs=sys.argv[1:]\nfor key in ("GIT_DIR", "GIT_WORK_TREE", "GIT_CONFIG_COUNT", "GIT_CONFIG_KEY_0", "GIT_CONFIG_VALUE_0"):\n if key in os.environ: raise SystemExit("inherited Git environment: " + key)\nif "clone" in args:\n dst=pathlib.Path(args[-1]); shutil.copytree(os.environ["HORNERO_TEST_PLUGIN_SOURCE"], dst); (dst/".git").mkdir(); pathlib.Path(os.environ["HORNERO_TEST_STAGE_LOG"]).write_text(str(dst))\nelif "fetch" in args:\n if args[-1] != os.environ["HORNERO_TEST_REQUESTED_REVISION"]: raise SystemExit(3)\n if os.environ.get("HORNERO_TEST_FETCH_FAIL"): raise SystemExit(4)\nelif "checkout" in args:\n repo=pathlib.Path(args[args.index("-C")+1]); (repo/".git"/"hornero-requested-head").write_text(args[-1])\nelif "rev-parse" in args:\n repo=pathlib.Path(args[args.index("-C")+1]); head=repo/".git"/"hornero-requested-head"; print(head.read_text() if head.exists() else os.environ["HORNERO_TEST_REVISION"])\nelse:\n raise SystemExit(2)\n')
	os.setenv('HORNERO_GIT_BIN', git, true)
	os.setenv('HORNERO_TEST_PLUGIN_SOURCE', source, true)
	os.setenv('HORNERO_TEST_REQUESTED_REVISION', requested_lower, true)
	os.setenv('HORNERO_TEST_REVISION', current, true)
	stage_log := os.join_path(root, 'stage-path')
	os.setenv('HORNERO_TEST_STAGE_LOG', stage_log, true)
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', 'https://example.invalid/catalog.git', true)
	os.setenv('GIT_DIR', os.join_path(root, 'wrong-repository'), true)
	os.setenv('GIT_WORK_TREE', root, true)
	os.setenv('GIT_CONFIG_COUNT', '1', true)
	os.setenv('GIT_CONFIG_KEY_0', 'protocol.allow', true)
	os.setenv('GIT_CONFIG_VALUE_0', 'never', true)

	stage, revision := community_plugin_clone_catalog(requested) or { panic(err) }
	defer { os.rmdir_all(stage) or {} }
	assert revision == requested_lower
	head := os.read_file(os.join_path(stage, '.git', 'hornero-requested-head')) or { '' }
	assert head == requested_lower

	os.setenv('HORNERO_TEST_FETCH_FAIL', '1', true)
	_, _ := community_plugin_clone_catalog(requested) or {
		assert err.msg().contains('cannot fetch the requested catalogue revision'), err.msg()
		failed_stage := os.read_file(stage_log) or { '' }
		assert failed_stage.len > 0
		assert !os.exists(failed_stage)
		return
	}
	assert false
}

fn test_catalog_clone_rejects_a_non_full_requested_revision_before_git() {
	_, _ := community_plugin_clone_catalog('main') or {
		assert err.msg().contains('full Git commit hash'), err.msg()
		return
	}
	assert false
}

fn test_catalog_update_requires_catalogue_source() {
	root := community_plugins_test_new_root('upd-src')
	saved := community_plugins_test_env(root)
	data := os.join_path(root, 'data', 'hornero', 'plugins')
	receipts := os.join_path(root, 'state', 'hornero', 'plugins', 'receipts')
	os.mkdir_all(os.join_path(data, 'hornero-pomodoro')) or { panic(err) }
	os.mkdir_all(receipts) or { panic(err) }
	receipt := '{"schema_version":1,"id":"hornero-pomodoro","name":"Hornero Pomodoro","version":"1.0.0","source":"https://example.com/other.git","revision":"local","installed_at":"1","enabled":false}'
	os.write_file(os.join_path(receipts, 'hornero-pomodoro.json'), receipt) or { panic(err) }
	res := community_plugin_catalog_update_report('hornero-pomodoro', CommunityPluginOptions{
		yes: true
	})
	assert !res.ok
	assert res.message.contains('not installed from the official catalogue')
	community_plugins_test_restore(saved)
	os.rmdir_all(root) or {}
}

fn test_catalog_rollback_without_previous_kept_refuses() {
	root := community_plugins_test_new_root('rb-none')
	saved := community_plugins_test_env(root)
	res := community_plugin_catalog_rollback_report('hornero-pomodoro', CommunityPluginOptions{
		yes: true
	})
	assert !res.ok
	assert res.message.contains('nothing to roll back to')
	community_plugins_test_restore(saved)
	os.rmdir_all(root) or {}
}

fn test_catalog_update_requires_yes() {
	res := community_plugin_catalog_update_report('hornero-pomodoro', CommunityPluginOptions{})
	assert !res.ok
	assert res.message.contains('without --yes')
}

fn test_catalog_entry_reports_rollback_availability() {
	entry := PluginCatalogEntry{
		id:      'hornero-example'
		name:    'Hornero Example'
		version: '1.0.0'
	}
	encoded := json2.encode(plugin_catalog_entry_json(entry, 'installed', true))
	assert encoded.contains('"rollback_available":true')
}

fn test_catalog_rollback_availability_requires_receipt_and_matching_previous_payload() {
	root := community_plugins_test_new_root('rollback-availability')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	data_root := os.join_path(root, 'data', 'hornero', 'plugins')
	receipt_root := os.join_path(root, 'state', 'hornero', 'plugins', 'receipts')
	catalog_root := os.join_path(root, 'catalog')
	current := os.join_path(data_root, 'example-clock')
	previous := '${current}.previous'
	os.mkdir_all(current) or { panic(err) }
	os.mkdir_all(previous) or { panic(err) }
	os.mkdir_all(receipt_root) or { panic(err) }
	os.mkdir_all(catalog_root) or { panic(err) }
	os.write_file(os.join_path(current, 'manifest.json'), '{"schemaVersion":1,"id":"example-clock","name":"Example Clock","version":"2.0.0","files":["Main.qml"]}') or {
		panic(err)
	}
	os.write_file(os.join_path(current, 'Main.qml'), 'import QtQuick\nItem { property string version: "2.0.0" }\n') or {
		panic(err)
	}
	os.write_file(os.join_path(previous, 'manifest.json'), '{"schemaVersion":1,"id":"example-clock","name":"Example Clock","version":"1.0.0","files":["Main.qml"]}') or {
		panic(err)
	}
	os.write_file(os.join_path(previous, 'Main.qml'), 'import QtQuick\nItem { property string version: "1.0.0" }\n') or {
		panic(err)
	}
	previous_hash := community_plugin_payload_hash(previous)
	record := CommunityPluginReceipt{
		schema_version:          1
		id:                      'example-clock'
		source:                  plugin_catalog_source
		previous_payload_sha256: previous_hash
	}
	os.write_file(os.join_path(receipt_root, 'example-clock.json'), json2.encode(record)) or {
		panic(err)
	}
	os.write_file(os.join_path(catalog_root, 'catalog.json'), '{"plugins":[{"id":"example-clock","name":"Example Clock","version":"2.0.0","path":"plugins/example-clock"}]}') or {
		panic(err)
	}
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', catalog_root, true)

	listed := community_plugin_list_report()
	catalogued := community_plugin_catalog_report()
	assert listed.ok && listed.data['plugins'].contains('"rollback_available":true')
	assert catalogued.ok && catalogued.data['plugins'].contains('"rollback_available":true')

	os.write_file(os.join_path(previous, 'Main.qml'), 'import QtQuick\nItem { property string changed: "yes" }\n') or {
		panic(err)
	}
	listed_after_change := community_plugin_list_report()
	catalogued_after_change := community_plugin_catalog_report()
	assert listed_after_change.ok && listed_after_change.data['plugins'].contains('"rollback_available":false')
	assert catalogued_after_change.ok && catalogued_after_change.data['plugins'].contains('"rollback_available":false')
}

fn test_catalog_rollback_restores_kept_payload() {
	root := community_plugins_test_new_root('rb-ok')
	saved := community_plugins_test_env(root)
	data := os.join_path(root, 'data', 'hornero', 'plugins')
	receipts := os.join_path(root, 'state', 'hornero', 'plugins', 'receipts')
	current := os.join_path(data, 'hornero-pomodoro')
	previous := '${current}.previous'
	for dir, ver in {
		current:  '9.9.9'
		previous: '1.0.0'
	} {
		os.mkdir_all(dir) or { panic(err) }
		manifest := '{"schemaVersion":1,"id":"hornero-pomodoro","name":"Hornero Pomodoro","version":"${ver}","description":"d","author":"a","license":"MIT","entrypoint":"Main.qml","files":["Main.qml"],"capabilities":{"processCommands":[],"networkHosts":[],"settings":{}}}'
		os.write_file(os.join_path(dir, 'manifest.json'), manifest) or { panic(err) }
		os.write_file(os.join_path(dir, 'Main.qml'), 'import QtQuick\nItem {}\n') or { panic(err) }
	}
	os.mkdir_all(receipts) or { panic(err) }
	receipt := CommunityPluginReceipt{
		schema_version:          1
		id:                      'hornero-pomodoro'
		name:                    'Hornero Pomodoro'
		version:                 '9.9.9'
		source:                  plugin_catalog_source
		revision:                'current-revision'
		installed_at:            '1'
		catalog_sha256:          community_plugin_payload_hash(current)
		previous_catalog_sha256: community_plugin_payload_hash(previous)
		previous_payload_sha256: community_plugin_payload_hash(previous)
		previous_revision:       'previous-revision'
		previous_version:        '1.0.0'
	}
	os.write_file(os.join_path(receipts, 'hornero-pomodoro.json'), json2.encode(receipt)) or { panic(err) }
	validator := os.join_path(root, 'validator.py')
	os.write_file(validator, '#!/bin/sh\nexit 0\n') or { panic(err) }
	os.chmod(validator, 0o755) or { panic(err) }
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	res := community_plugin_catalog_rollback_report('hornero-pomodoro', CommunityPluginOptions{
		yes: true
	})
	assert res.ok, res.message
	restored := os.read_file(os.join_path(current, 'manifest.json')) or { panic(err) }
	assert restored.contains('"version":"1.0.0"') || restored.contains('"version": "1.0.0"')
	assert !os.exists(previous)
	saved2 := os.getenv('HORNERO_PLUGIN_VALIDATOR')
	_ = saved2
	os.unsetenv('HORNERO_PLUGIN_VALIDATOR')
	community_plugins_test_restore(saved)
	os.rmdir_all(root) or {}
}

// Extensions 2.0 manifest acceptance (shell#373/#374/#375, hornero#408).
// horneroctl delegates strict manifest validation to the packaged shell
// validator (community_plugin_run_validator); the V layer only needs a
// usable id/name/version plus payload hashing. These tests pin that the
// V layer does not reject the evolved manifest shapes on its own: with
// a validator that accepts (as the current shell validator does for
// v2/surfaces, typed settings and translations), install-local, trust,
// enable and list must behave identically to a v1 package. Malformed
// manifests still fail at the V layer, and a rejecting validator still
// fails closed (existing tests cover the rejection plumbing).

fn manifest_v2_test_package(root string, dir string, manifest string, files map[string]string) string {
	pkg := os.join_path(root, dir)
	os.mkdir_all(pkg) or { panic(err) }
	os.write_file(os.join_path(pkg, 'manifest.json'), manifest) or { panic(err) }
	for name, body in files {
		target := os.join_path(pkg, name)
		os.mkdir_all(os.dir(target)) or { panic(err) }
		os.write_file(target, body) or { panic(err) }
	}
	return pkg
}

fn manifest_v2_test_install_trust_enable(id string) {
	installed_payloaddir := os.join_path(os.getenv('XDG_DATA_HOME'), 'hornero', 'plugins',
		id)
	assert os.is_dir(installed_payloaddir), 'payload missing for ${id}'
	trusted := community_plugin_trust_report(CommunityPluginOptions{
		value: id
		yes:   true
	})
	assert trusted.ok, trusted.message
	enabled := community_plugin_enable_report(CommunityPluginOptions{
		value: id
		yes:   true
	})
	assert enabled.ok, enabled.message
	listed := community_plugin_list_report()
	assert listed.ok, listed.message
	assert listed.data['plugins'].contains('"id":"${id}"'), listed.data['plugins']
	assert listed.data['plugins'].contains('"enabled":true'), listed.data['plugins']
}

fn test_manifest_v2_surfaces_install_enable_round_trip() {
	root := community_plugins_test_new_root('manifest-v2-surfaces')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	pkg := manifest_v2_test_package(root, 'pkg', '{"schemaVersion":2,"id":"example-two-surface","name":"Example Two Surface","version":"1.0.0","description":"Two surfaces.","author":"Probe","license":"MIT","placement":"bar","entrypoint":"Main.qml","files":["Main.qml","Dashboard.qml","README.md","LICENSE"],"surfaces":{"dashboard":{"entrypoint":"Dashboard.qml"}},"capabilities":{"processCommands":[],"networkHosts":[],"settings":{}}}',
		{
			'Main.qml':      'import QtQuick\nItem {}\n'
			'Dashboard.qml': 'import QtQuick\nItem {}\n'
			'README.md':     '# Example\n'
			'LICENSE':       'MIT\n'
		})
	installed := community_plugin_install_local_report(CommunityPluginOptions{
		value: pkg
		yes:   true
	})
	assert installed.ok, installed.message
	assert os.is_file('${root}/data/hornero/plugins/example-two-surface/Dashboard.qml')
	manifest_v2_test_install_trust_enable('example-two-surface')
	// The payload hash covers every files[] entry, surface entrypoints
	// included: tampering with the dashboard surface breaks trust.
	payload := '${root}/data/hornero/plugins/example-two-surface'
	before := community_plugin_payload_hash(payload)
	assert before.len == 64
	os.write_file(os.join_path(payload, 'Dashboard.qml'), 'import QtQuick\nItem { /* changed */ }\n') or {
		panic(err)
	}
	assert community_plugin_payload_hash(payload) != before
	disabled := community_plugin_disable_report(CommunityPluginOptions{
		value: 'example-two-surface'
		yes:   true
	})
	assert disabled.ok, disabled.message
	stale := community_plugin_enable_report(CommunityPluginOptions{
		value: 'example-two-surface'
		yes:   true
	})
	assert !stale.ok && stale.message.contains('stale-trust'), stale.message
}

fn test_manifest_typed_settings_enum_constraints_round_trip() {
	root := community_plugins_test_new_root('manifest-typed-settings')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	pkg := manifest_v2_test_package(root, 'pkg', '{"schemaVersion":1,"id":"example-typed-settings","name":"Example Typed Settings","version":"1.0.0","description":"Typed settings.","author":"Probe","license":"MIT","entrypoint":"Main.qml","files":["Main.qml","README.md","LICENSE"],"capabilities":{"processCommands":[],"networkHosts":[],"settings":{"mode":{"type":"enum","default":"auto","options":["auto","manual"]},"count":{"type":"integer","default":3,"minimum":1,"maximum":10},"label":{"type":"string","default":"hi","minLength":1,"maxLength":16},"ratio":{"type":"number","default":0.5,"minimum":0,"maximum":1},"flag":{"type":"boolean","default":true}}}}',
		{
			'Main.qml':  'import QtQuick\nItem {}\n'
			'README.md': '# Example\n'
			'LICENSE':   'MIT\n'
		})
	installed := community_plugin_install_local_report(CommunityPluginOptions{
		value: pkg
		yes:   true
	})
	assert installed.ok, installed.message
	manifest_v2_test_install_trust_enable('example-typed-settings')
	// Declared capabilities pass through to `plugin list` verbatim so
	// the shell settings UI sees the enum options and constraints.
	listed := community_plugin_list_report()
	plugins := listed.data['plugins']
	assert plugins.contains('"mode"'), plugins
	assert plugins.contains('"enum"'), plugins
	assert plugins.contains('"auto"'), plugins
	assert plugins.contains('"manual"'), plugins
	assert plugins.contains('"minimum"'), plugins
	assert plugins.contains('"maxLength"'), plugins
	caps := community_plugin_declared_capabilities(CommunityPluginReceipt{
		source: os.abs_path(pkg)
	}, '${root}/data/hornero/plugins/example-typed-settings')
	assert json2.encode(caps).contains('"options"')
}

fn test_manifest_translations_block_and_catalog_round_trip() {
	root := community_plugins_test_new_root('manifest-translations')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	pkg := manifest_v2_test_package(root, 'pkg', '{"schemaVersion":1,"id":"example-i18n","name":"Example I18n","version":"1.0.0","description":"Translated.","author":"Probe","license":"MIT","entrypoint":"Main.qml","files":["Main.qml","README.md","LICENSE","translations/es.json"],"translations":{"sourceLocale":"en","locales":["es"],"directory":"translations"},"capabilities":{"processCommands":[],"networkHosts":[],"settings":{}}}',
		{
			'Main.qml':             'import QtQuick\nItem {}\n'
			'README.md':            '# Example\n'
			'LICENSE':              'MIT\n'
			'translations/es.json': '{"Hello":"Hola"}\n'
		})
	installed := community_plugin_install_local_report(CommunityPluginOptions{
		value: pkg
		yes:   true
	})
	assert installed.ok, installed.message
	catalog := '${root}/data/hornero/plugins/example-i18n/translations/es.json'
	assert os.is_file(catalog)
	assert (os.read_file(catalog) or { '' }).contains('Hola')
	manifest_v2_test_install_trust_enable('example-i18n')
	// Catalogs listed in files[] are inside the payload hash, so a
	// catalog edit is a payload change and invalidates trust.
	payload := '${root}/data/hornero/plugins/example-i18n'
	before := community_plugin_payload_hash(payload)
	os.write_file(catalog, '{"Hello":"Che"}\n') or { panic(err) }
	assert community_plugin_payload_hash(payload) != before
}

fn test_manifest_capabilities_actions_v_layer_accepts() {
	root := community_plugins_test_new_root('manifest-actions')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	// capabilities.actions is the hornero broker declaration (#408).
	// The V layer parses and preserves it; whether a given packaged
	// shell validator accepts the field is the shell contract's call,
	// surfaced unchanged through the delegation error when it does not.
	pkg := manifest_v2_test_package(root, 'pkg', '{"schemaVersion":1,"id":"example-actions","name":"Example Actions","version":"1.0.0","description":"Broker actions.","author":"Probe","license":"MIT","entrypoint":"Main.qml","files":["Main.qml","README.md","LICENSE"],"capabilities":{"processCommands":[],"networkHosts":[],"settings":{},"actions":["system_info"]}}',
		{
			'Main.qml':  'import QtQuick\nItem {}\n'
			'README.md': '# Example\n'
			'LICENSE':   'MIT\n'
		})
	installed := community_plugin_install_local_report(CommunityPluginOptions{
		value: pkg
		yes:   true
	})
	assert installed.ok, installed.message
	manifest_v2_test_install_trust_enable('example-actions')
	manifest := community_plugin_manifest('${root}/data/hornero/plugins/example-actions') or {
		panic(err)
	}
	declared := plugin_broker_declared_actions(manifest) or { panic(err) }
	assert declared == ['system_info']
	listed := community_plugin_list_report()
	assert listed.data['plugins'].contains('"actions"'), listed.data['plugins']
}

fn test_manifest_v2_malformed_still_fails_at_v_layer() {
	root := community_plugins_test_new_root('manifest-v2-malformed')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	// Even a permissive validator cannot rescue a manifest the V layer
	// cannot identify: bad JSON, unusable id, missing name/version.
	validator := os.join_path(root, 'validator')
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)
	cases := [
		'not json',
		'{"schemaVersion":2,"id":"Bad Id","name":"X","version":"1.0.0"}',
		'{"schemaVersion":2,"id":"example-x","version":"1.0.0"}',
		'{"schemaVersion":2,"id":"example-x","name":"X"}',
	]
	for i, body in cases {
		pkg := manifest_v2_test_package(root, 'bad${i}', body, {
			'Main.qml': 'import QtQuick\nItem {}\n'
		})
		result := community_plugin_install_local_report(CommunityPluginOptions{
			value: pkg
			yes:   true
		})
		assert !result.ok, 'malformed case ${i} must fail: ${body}'
	}
	assert !os.exists('${root}/data/hornero/plugins/example-x')
	// And a rejecting validator (the shell contract) still fails closed
	// for an otherwise well-formed v2 package.
	community_plugins_test_write_executable(validator, '#!/bin/sh\necho schemaVersion must be 1 or 2 >&2\nexit 1\n')
	pkg := manifest_v2_test_package(root, 'good', '{"schemaVersion":2,"id":"example-good","name":"Example Good","version":"1.0.0","files":["Main.qml"],"capabilities":{"processCommands":[],"networkHosts":[],"settings":{}}}',
		{
			'Main.qml': 'import QtQuick\nItem {}\n'
		})
	rejected := community_plugin_install_local_report(CommunityPluginOptions{
		value: pkg
		yes:   true
	})
	assert !rejected.ok && rejected.message.contains('schemaVersion'), rejected.message
	assert !os.exists('${root}/data/hornero/plugins/example-good')
}

// Validator resolution (plugins E2E): the validator must match the running
// Shell generation, never silently the first one found on disk.
fn test_community_plugin_validator_supports_requires_current_schema() {
	root := community_plugins_test_new_root('validator-supports')
	defer { os.rmdir_all(root) or {} }
	old_validator := os.join_path(root, 'old-validator')
	community_plugins_test_write_executable(old_validator, '#!/bin/sh\necho "usage: validate <dir>" >&2\nexit 2\n')
	legacy := os.join_path(root, 'legacy-validator')
	community_plugins_test_write_executable(legacy, '#!/bin/sh\necho \'{"schemaVersions": [1, 2], "pluginKit": 2}\'\n')
	current := os.join_path(root, 'current-validator')
	community_plugins_test_write_executable(current, '#!/bin/sh\necho \'{"schemaVersions": [3], "pluginKit": 3}\'\n')
	assert !community_plugin_validator_supports(old_validator)
	assert !community_plugin_validator_supports(legacy)
	assert community_plugin_validator_supports(current)
}

fn test_community_plugin_validator_prefers_the_running_shell_tree() {
	root := community_plugins_test_new_root('validator-tree')
	saved_env := os.getenv('HORNERO_QUICKSHELL_CONFIG_DIR')
	saved_validator := os.getenv('HORNERO_PLUGIN_VALIDATOR')
	defer {
		if saved_env.len == 0 {
			os.unsetenv('HORNERO_QUICKSHELL_CONFIG_DIR')
		} else {
			os.setenv('HORNERO_QUICKSHELL_CONFIG_DIR', saved_env, true)
		}
		if saved_validator.len > 0 {
			os.setenv('HORNERO_PLUGIN_VALIDATOR', saved_validator, true)
		}
		os.rmdir_all(root) or {}
	}
	os.unsetenv('HORNERO_PLUGIN_VALIDATOR')
	shell := os.join_path(root, 'shell')
	os.mkdir_all(os.join_path(shell, 'scripts')) or { panic(err) }
	tree := os.join_path(shell, 'scripts', 'validate_plugin.py')
	// Not executable on purpose: the shell tree ships it mode 0644 and
	// horneroctl must run it through python3.
	os.write_file(tree, 'import sys\nif sys.argv[1:] == ["--info"]:\n    print(\'{"schemaVersions": [3], "pluginKit": 3}\')\n') or {
		panic(err)
	}
	os.setenv('HORNERO_QUICKSHELL_CONFIG_DIR', shell, true)
	assert community_plugin_validator_candidates()[0] == tree
	assert resolve_community_plugin_validator() == tree
}

// Control Center store contract (competitive gap #4): the catalogue row
// carries the store fields, the local install state and verified cached
// screenshots; lifecycle failures carry a stable data.error code.
fn test_catalog_report_carries_store_fields_update_state_and_verified_screenshots() {
	root := community_plugins_test_new_root('store-fields')
	saved := community_plugins_test_env(root)
	saved_cache := os.getenv('XDG_CACHE_HOME')
	os.setenv('XDG_CACHE_HOME', '${root}/cache', true)
	defer {
		community_plugins_test_restore(saved)
		if saved_cache.len == 0 {
			os.unsetenv('XDG_CACHE_HOME')
		} else {
			os.setenv('XDG_CACHE_HOME', saved_cache, true)
		}
		os.rmdir_all(root) or {}
	}
	catalog_root := os.join_path(root, 'catalog')
	os.mkdir_all(os.join_path(catalog_root, 'docs', 'screenshots')) or { panic(err) }
	good := 'PNG-good-bytes'
	os.write_file(os.join_path(catalog_root, 'docs', 'screenshots', 'example-clock.png'), good) or {
		panic(err)
	}
	os.write_file(os.join_path(catalog_root, 'docs', 'screenshots', 'other.png'), 'tampered') or {
		panic(err)
	}
	good_hash := sha256.hexhash(good)
	catalog := '{"plugins":[{"id":"example-clock","name":"Example Clock","version":"2.0.0","sha256":"${'b'.repeat(64)}","path":"plugins/example-clock",' +
		'"marketplace":{"changelog":[{"version":"2.0.0","notes":"New face."}]},' +
		'"permissions":[{"kind":"program","value":"date","en":"Reads the date.","es":"Lee la fecha."}],' +
		'"screenshots":[{"path":"docs/screenshots/example-clock.png","sha256":"${good_hash}","alt":"Clock"},' +
		'{"path":"docs/screenshots/other.png","sha256":"${'c'.repeat(64)}","alt":"Bad"},' +
		'{"path":"docs/../../etc/passwd.png","sha256":"${good_hash}","alt":"Escape"}]}]}'
	os.write_file(os.join_path(catalog_root, 'catalog.json'), catalog) or { panic(err) }
	os.setenv('HORNERO_PLUGINS_CATALOG_URL', catalog_root, true)
	receipts := os.join_path(root, 'state', 'hornero', 'plugins', 'receipts')
	os.mkdir_all(receipts) or { panic(err) }
	record := CommunityPluginReceipt{
		schema_version: 1
		id:             'example-clock'
		name:           'Example Clock'
		version:        '1.0.0'
		source:         plugin_catalog_source
		catalog_sha256: 'a'.repeat(64)
	}
	os.write_file(os.join_path(receipts, 'example-clock.json'), json2.encode(record)) or {
		panic(err)
	}
	res := community_plugin_catalog_report()
	assert res.ok, res.message
	rows := json2.decode[[]json2.Any](res.data['plugins']) or { panic(err) }
	row := rows[0].as_map()
	assert row['installed_version']!.str() == '1.0.0'
	assert row['update_available']! as bool
	assert row['signer']!.str().contains('official catalogue')
	assert row['permissions']!.as_array().len == 1
	assert row['marketplace']!.as_map()['changelog']!.as_array().len == 1
	files := row['screenshot_files']!.as_array()
	assert files.len == 1, 'only the hash-verified, in-tree screenshot is cached'
	cached := files[0].as_map()['file']!.str()
	assert cached.starts_with('${root}/cache/hornero/plugins/catalog-screenshots/')
	assert os.read_file(cached) or { '' } == good
	assert res.message.contains('update: 1.0.0 -> 2.0.0')
}

fn test_remove_drops_the_kept_rollback_copy_and_reports_state() {
	root := community_plugins_test_new_root('remove-previous')
	saved := community_plugins_test_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	data := os.join_path(root, 'data', 'hornero', 'plugins')
	receipts := os.join_path(root, 'state', 'hornero', 'plugins', 'receipts')
	for dir in ['${data}/example-clock', '${data}/example-clock.previous', receipts] {
		os.mkdir_all(dir) or { panic(err) }
	}
	record := CommunityPluginReceipt{
		schema_version: 1
		id:             'example-clock'
		version:        '2.0.0'
		enabled:        true
		source:         plugin_catalog_source
	}
	os.write_file(os.join_path(receipts, 'example-clock.json'), json2.encode(record)) or {
		panic(err)
	}
	preview := community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock', dry_run: true })
	assert preview.ok
	assert preview.data['rollback_copy'] == 'true'
	assert preview.data['was_enabled'] == 'true'
	assert os.is_dir('${data}/example-clock.previous')
	removed := community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock', yes: true })
	assert removed.ok, removed.message
	assert !os.exists('${data}/example-clock')
	assert !os.exists('${data}/example-clock.previous')
	assert !os.exists('${receipts}/example-clock.json')
	again := community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock', yes: true })
	assert !again.ok
	assert again.data['error'] == 'not-installed'
}

fn test_lifecycle_failures_carry_stable_error_codes() {
	assert community_plugin_remove_report(CommunityPluginOptions{ value: 'Bad Id' }).data['error'] == 'invalid-id'
	assert community_plugin_remove_report(CommunityPluginOptions{ value: 'example-clock' }).data['error'] == 'confirmation-required'
	assert community_plugin_catalog_install_report('example-clock', CommunityPluginOptions{}).data['error'] == 'confirmation-required'
	assert community_plugin_catalog_update_report('example-clock', CommunityPluginOptions{}).data['error'] == 'confirmation-required'
	assert community_plugin_catalog_rollback_report('example-clock', CommunityPluginOptions{}).data['error'] == 'confirmation-required'
	encoded := json2.encode(community_plugin_catalog_rollback_report('Bad Id', CommunityPluginOptions{}))
	assert encoded.contains('"ok":false')
	assert encoded.contains('"error":"invalid-id"')
}

fn test_signing_key_id_is_printed_like_minisign() {
	root := community_plugins_test_new_root('key-id')
	defer {
		os.rmdir_all(root) or {}
	}
	mut raw := [u8(`E`), `d`]
	for i in 0 .. 8 {
		raw << u8(i + 1)
	}
	for _ in 0 .. 32 {
		raw << u8(0)
	}
	key := base64.encode(raw)
	os.write_file(os.join_path(root, 'manifest.json'), '{"signing":{"publicKey":"${key}","signature":"x"}}') or {
		panic(err)
	}
	assert community_plugin_signing_key_id(root) == '0807060504030201'
}

fn community_plugins_test_full_env(root string) map[string]string {
	keys := ['XDG_DATA_HOME', 'XDG_STATE_HOME', 'XDG_CACHE_HOME', 'XDG_DATA_DIRS',
		'HORNERO_SYSTEM_PLUGINS_DIR', 'HORNERO_PLUGINS_CATALOG_PUBKEY', 'HORNERO_PLUGINS_CATALOG_URL',
		'HORNERO_PLUGINS_OFFLINE', 'HORNERO_PLUGIN_VALIDATOR', 'HORNERO_GIT_BIN',
		'HORNERO_ASSISTANT_POLICY_FILE', 'PATH']
	mut saved := map[string]string{}
	for k in keys {
		saved[k] = os.getenv(k)
		if k != 'PATH' {
			os.unsetenv(k)
		}
	}
	os.setenv('XDG_DATA_HOME', '${root}/data', true)
	os.setenv('XDG_STATE_HOME', '${root}/state', true)
	os.setenv('XDG_CACHE_HOME', '${root}/cache', true)
	os.setenv('XDG_DATA_DIRS', '${root}/sys/share', true)
	os.setenv('HORNERO_ASSISTANT_POLICY_FILE', '${root}/no-policy.json', true)
	return saved
}

fn community_plugins_test_write_v3_plugin(dir string, id string, name string, version string, caps_json string) string {
	os.mkdir_all(dir) or { panic(err) }
	manifest := '{"schemaVersion":3,"id":"${id}","name":"${name}","version":"${version}","description":"Test plugin","author":"HorneroOS","license":"MIT","entrypoint":"Main.qml","files":["Main.qml"],"capabilities":${caps_json}}'
	os.write_file(os.join_path(dir, 'manifest.json'), manifest) or { panic(err) }
	os.write_file(os.join_path(dir, 'Main.qml'), 'import QtQuick\nItem {}\n') or { panic(err) }
	return community_plugin_payload_hash(dir)
}

fn community_plugins_test_sign_catalog(root string, cat_path string, payload string) {
	pub_key, priv_key := ed25519.generate_key() or { panic(err) }
	key_id := [u8(1), 2, 3, 4, 5, 6, 7, 8]
	mut pub_raw := [u8(`E`), `d`]
	pub_raw << key_id
	pub_raw << pub_key
	pub_path := '${root}/etc/hornero/plugins-catalog.pub'
	os.mkdir_all(os.dir(pub_path)) or { panic(err) }
	os.write_file(pub_path, 'untrusted comment: test pub\n${base64.encode(pub_raw)}\n') or {
		panic(err)
	}
	sig_bytes := ed25519.sign(priv_key, payload.bytes()) or { panic(err) }
	mut sig_raw := [u8(`E`), `d`]
	sig_raw << key_id
	sig_raw << sig_bytes
	os.write_file('${cat_path}.minisig', 'untrusted comment: sig\n${base64.encode(sig_raw)}\ntrusted comment: test\n${base64.encode(sig_bytes)}\n') or {
		panic(err)
	}
	os.setenv('HORNERO_PLUGINS_CATALOG_PUBKEY', pub_path, true)
	if find_on_path('minisign').len > 0 {
		bin_dir := '${root}/test-bin'
		os.mkdir_all(bin_dir) or { panic(err) }
		for tool in ['timeout', 'git', 'env', 'sh'] {
			found := find_on_path(tool)
			if found.len > 0 && !os.exists('${bin_dir}/${tool}') {
				os.symlink(found, '${bin_dir}/${tool}') or {}
			}
		}
		os.setenv('PATH', bin_dir, true)
	}
}

fn test_h2_missing_capability_baseline_fails_closed_and_enable_does_not_short_circuit() {
	root := community_plugins_test_new_root('h2-baseline-fail-closed')
	saved := community_plugins_test_full_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := '${root}/validator.sh'
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	sys_plugins := '${root}/sys/share/hornero/plugins'
	h := community_plugins_test_write_v3_plugin('${sys_plugins}/store/plug-h2', 'plug-h2',
		'Plug H2', '1.0.0', '{"processCommands":["date"],"networkHosts":[],"actions":["system_info"],"settings":{}}')
	cat_json := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"plug-h2","name":"Plug H2","version":"1.0.0","trust":"official","path":"plugins/plug-h2","sha256":"${h}","capabilities":{"processCommands":["date"],"networkHosts":[],"actions":["system_info"],"settings":{}}}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, cat_json) or { panic(err) }
	community_plugins_test_sign_catalog(root, cat_path, cat_json)

	// Legacy/corrupt enabled system receipt lacking authorized_capabilities and catalog_capabilities.
	receipts := '${root}/state/hornero/plugins/receipts'
	os.mkdir_all(receipts) or { panic(err) }
	os.write_file('${receipts}/plug-h2.json', '{"schema_version":2,"id":"plug-h2","name":"Plug H2","version":"1.0.0","source":"system-bundle://hornero-plugins","revision":"${'a'.repeat(40)}","installed_at":"1","enabled":true,"user_decision":"enabled","install_scope":"system","authorized_sha256":"${h}","catalog_sha256":"${h}"}') or {
		panic(err)
	}

	listed := community_plugin_list_report()
	assert listed.ok, listed.message
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	assert rows.len == 1
	m := rows[0].as_map()
	assert m['reauth_required']! as bool
	assert !(m['authorized']! as bool)
	assert !(m['enabled']! as bool)

	// Action broker must also fail closed when capability baseline is missing.
	if _ := plugin_broker_subject('plug-h2') {
		assert false, 'broker must fail closed when capability baseline is missing'
	}

	// `plugin enable --yes` must NOT short-circuit even though authorized_sha256 == payload_sha256.
	re_enabled := community_plugin_enable_report(CommunityPluginOptions{
		value: 'plug-h2'
		yes:   true
	})
	assert re_enabled.ok, re_enabled.message
	assert !re_enabled.message.contains('already enabled'), re_enabled.message

	receipt_raw := os.read_file('${receipts}/plug-h2.json') or { panic(err) }
	assert receipt_raw.contains('"authorized_capabilities"'), receipt_raw

	listed_after := community_plugin_list_report()
	assert listed_after.ok
	rows_after := json2.decode[[]json2.Any](listed_after.data['plugins']) or { panic(err) }
	m_after := rows_after[0].as_map()
	assert !(m_after['reauth_required']! as bool)
	assert m_after['authorized']! as bool
	assert m_after['enabled']! as bool

	// Subsequent enable DOES short-circuit once baseline is persisted.
	idempotent := community_plugin_enable_report(CommunityPluginOptions{
		value: 'plug-h2'
		yes:   true
	})
	assert idempotent.ok && idempotent.message.contains('already enabled'), idempotent.message
}

fn test_h2_initial_enable_and_trust_persist_empty_capabilities_and_v2_user_baseline_guard() {
	root := community_plugins_test_new_root('h2-persist-empty-caps')
	saved := community_plugins_test_full_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := '${root}/validator.sh'
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	// 1. System plugin with empty capabilities ({}) -> initial enable persists authorized_capabilities: {}.
	sys_plugins := '${root}/sys/share/hornero/plugins'
	hs := community_plugins_test_write_v3_plugin('${sys_plugins}/store/sys-empty', 'sys-empty',
		'Sys Empty', '1.0.0', '{}')
	cat_json := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"sys-empty","name":"Sys Empty","version":"1.0.0","trust":"official","path":"plugins/sys-empty","sha256":"${hs}","capabilities":{}}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, cat_json) or { panic(err) }
	community_plugins_test_sign_catalog(root, cat_path, cat_json)

	en_sys := community_plugin_enable_report(CommunityPluginOptions{ value: 'sys-empty', yes: true })
	assert en_sys.ok, en_sys.message
	receipts := '${root}/state/hornero/plugins/receipts'
	sys_receipt_raw := os.read_file('${receipts}/sys-empty.json') or { panic(err) }
	assert sys_receipt_raw.contains('"authorized_capabilities":{}'), sys_receipt_raw

	// Adding a privileged capability (e.g., providers) must now trigger reauth_required.
	hs2 := community_plugins_test_write_v3_plugin('${sys_plugins}/store/sys-empty', 'sys-empty',
		'Sys Empty', '1.1.0', '{"providers":["custom-provider"]}')
	cat_json2 := '{"schemaVersion":1,"generatedFrom":"${'b'.repeat(40)}","plugins":[{"id":"sys-empty","name":"Sys Empty","version":"1.1.0","trust":"official","path":"plugins/sys-empty","sha256":"${hs2}","capabilities":{"providers":["custom-provider"]}}]}'
	os.write_file(cat_path, cat_json2) or { panic(err) }
	community_plugins_test_sign_catalog(root, cat_path, cat_json2)

	listed := community_plugin_list_report()
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	assert rows[0].as_map()['reauth_required']! as bool
	assert !(rows[0].as_map()['enabled']! as bool)

	// 2. User plugin with empty capabilities -> trust and enable persist authorized_capabilities: {}.
	user_src := '${root}/src-empty'
	community_plugins_test_write_v3_plugin(user_src, 'user-empty', 'User Empty', '1.0.0', '{}')
	assert community_plugin_install_local_report(CommunityPluginOptions{ value: user_src, yes: true }).ok
	assert community_plugin_trust_report(CommunityPluginOptions{ value: 'user-empty', yes: true }).ok
	user_receipt_after_trust := os.read_file('${receipts}/user-empty.json') or { panic(err) }
	assert user_receipt_after_trust.contains('"authorized_capabilities":{}'), user_receipt_after_trust
	assert community_plugin_enable_report(CommunityPluginOptions{ value: 'user-empty', yes: true }).ok
	user_receipt_after_enable := os.read_file('${receipts}/user-empty.json') or { panic(err) }
	assert user_receipt_after_enable.contains('"authorized_capabilities":{}'), user_receipt_after_enable

	// 3. v2 user receipt missing capability baseline fails closed on privileged capabilities.
	v2_payload := '${root}/data/hornero/plugins/v2-missing-caps'
	v2_hash := community_plugins_test_write_v3_plugin(v2_payload, 'v2-missing-caps', 'V2 Missing Caps',
		'1.0.0', '{"networkHosts":["api.example.invalid"]}')
	os.write_file('${receipts}/v2-missing-caps.json', '{"schema_version":2,"id":"v2-missing-caps","name":"V2 Missing Caps","version":"1.0.0","source":"https://example.invalid/v2.git","revision":"${'a'.repeat(40)}","installed_at":"1","enabled":true,"trusted_hash":"${v2_hash}","user_decision":"enabled","install_scope":"user","authorized_sha256":"${v2_hash}"}') or {
		panic(err)
	}
	listed_v2 := community_plugin_list_report()
	rows_v2 := json2.decode[[]json2.Any](listed_v2.data['plugins']) or { panic(err) }
	mut found_v2 := false
	for row in rows_v2 {
		rm := row.as_map()
		if rm['id']!.str() == 'v2-missing-caps' {
			found_v2 = true
			assert rm['reauth_required']! as bool
			assert !(rm['authorized']! as bool)
			assert !(rm['enabled']! as bool)
		}
	}
	assert found_v2
}

fn test_h3_user_empty_authorized_sha_fails_closed_and_update_available_computed() {
	root := community_plugins_test_new_root('h3-auth-and-updates')
	saved := community_plugins_test_full_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := '${root}/validator.sh'
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	// 1. User-scoped v1 signed plugin with empty authorized_sha256 / trusted_hash must fail closed.
	pub_key, priv_key := ed25519.generate_key() or { panic(err) }
	key_id := [u8(1), 2, 3, 4, 5, 6, 7, 8]
	mut pub_raw := [u8(`E`), `d`]
	pub_raw << key_id
	pub_raw << pub_key
	pub_str := base64.encode(pub_raw)

	signed_dir := '${root}/data/hornero/plugins/user-signed-no-sha'
	os.mkdir_all(signed_dir) or { panic(err) }
	os.write_file('${signed_dir}/Main.qml', 'import QtQuick\nItem {}\n') or { panic(err) }
	files_hash := plugin_files_sha256(signed_dir, {
		'files': json2.Any([json2.Any('Main.qml')])
	})
	sig_bytes := priv_key.sign(files_hash.bytes()) or { panic(err) }
	mut sig_raw := [u8(`E`), `d`]
	sig_raw << key_id
	sig_raw << sig_bytes
	sig_str := base64.encode(sig_raw)
	os.write_file('${signed_dir}/manifest.json', '{"schemaVersion":1,"id":"user-signed-no-sha","name":"Signed No Sha","version":"1.0.0","files":["Main.qml"],"signing":{"publicKey":"${pub_str}","signature":"${sig_str}"}}') or {
		panic(err)
	}
	receipts := '${root}/state/hornero/plugins/receipts'
	os.mkdir_all(receipts) or { panic(err) }
	os.write_file('${receipts}/user-signed-no-sha.json', '{"schema_version":1,"id":"user-signed-no-sha","name":"Signed No Sha","version":"1.0.0","source":"https://example.invalid/signed.git","revision":"${'a'.repeat(40)}","installed_at":"1","enabled":true}') or {
		panic(err)
	}

	// 2. User official catalog plugin + system plugins for update_available check.
	user_cat_dir := '${root}/data/hornero/plugins/user-cat'
	h_user_cat := community_plugins_test_write_v3_plugin(user_cat_dir, 'user-cat', 'User Cat',
		'1.0.0', '{}')
	os.write_file('${receipts}/user-cat.json', '{"schema_version":2,"id":"user-cat","name":"User Cat","version":"1.0.0","source":"${plugin_catalog_source}","revision":"${'a'.repeat(40)}","installed_at":"1","enabled":false,"user_decision":"unset","install_scope":"user","catalog_sha256":"${h_user_cat}"}') or {
		panic(err)
	}

	sys_plugins := '${root}/sys/share/hornero/plugins'
	h_sys_upd := community_plugins_test_write_v3_plugin('${sys_plugins}/store/sys-upd', 'sys-upd',
		'Sys Upd', '1.0.0', '{}')
	h_sys_cur := community_plugins_test_write_v3_plugin('${sys_plugins}/store/sys-cur', 'sys-cur',
		'Sys Cur', '1.0.0', '{}')
	h_sys_rem := community_plugins_test_write_v3_plugin('${sys_plugins}/store/sys-rem', 'sys-rem',
		'Sys Rem', '1.0.0', '{}')
	bundled_cat := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"sys-upd","name":"Sys Upd","version":"1.0.0","trust":"official","path":"plugins/sys-upd","sha256":"${h_sys_upd}"},{"id":"sys-cur","name":"Sys Cur","version":"1.0.0","trust":"official","path":"plugins/sys-cur","sha256":"${h_sys_cur}"},{"id":"sys-rem","name":"Sys Rem","version":"1.0.0","trust":"official","path":"plugins/sys-rem","sha256":"${h_sys_rem}"}]}'
	os.write_file('${sys_plugins}/catalog.json', bundled_cat) or { panic(err) }
	community_plugins_test_sign_catalog(root, '${sys_plugins}/catalog.json', bundled_cat)
	assert community_plugin_remove_report(CommunityPluginOptions{ value: 'sys-rem', yes: true }).ok

	// Cached catalog advertises newer versions for user-cat, sys-upd, and sys-rem, while sys-cur stays current.
	cache_dir := '${root}/cache/hornero/plugins'
	os.mkdir_all(cache_dir) or { panic(err) }
	os.write_file('${cache_dir}/catalog.json', '{"schemaVersion":1,"plugins":[{"id":"user-cat","name":"User Cat","version":"1.1.0","sha256":"${'f'.repeat(64)}"},{"id":"sys-upd","name":"Sys Upd","version":"1.2.0","sha256":"${'e'.repeat(64)}"},{"id":"sys-cur","name":"Sys Cur","version":"1.0.0","sha256":"${h_sys_cur}"},{"id":"sys-rem","name":"Sys Rem","version":"2.0.0","sha256":"${'d'.repeat(64)}"}]}') or {
		panic(err)
	}

	listed := community_plugin_list_report()
	assert listed.ok, listed.message
	rows := json2.decode[[]json2.Any](listed.data['plugins']) or { panic(err) }
	mut seen := map[string]bool{}
	for row in rows {
		m := row.as_map()
		id := m['id']!.str()
		seen[id] = true
		match id {
			'user-signed-no-sha' {
				assert m['trust']!.str() == 'signed'
				assert !(m['authorized']! as bool)
				assert !(m['enabled']! as bool)
			}
			'user-cat' {
				assert m['update_available']! as bool
			}
			'sys-upd' {
				assert m['update_available']! as bool
			}
			'sys-cur' {
				assert !(m['update_available']! as bool)
			}
			'sys-rem' {
				assert m['user_decision']!.str() == 'removed'
				assert !(m['update_available']! as bool)
			}
			else {}
		}
	}
	assert seen['user-signed-no-sha'] && seen['user-cat'] && seen['sys-upd'] && seen['sys-cur']
		&& seen['sys-rem']
}

fn test_h4_unsigned_bundled_catalog_rejected_and_catalog_row_local_parity() {
	root := community_plugins_test_new_root('h4-catalog-hardening')
	saved := community_plugins_test_full_env(root)
	defer {
		community_plugins_test_restore(saved)
		os.rmdir_all(root) or {}
	}
	validator := '${root}/validator.sh'
	community_plugins_test_write_executable(validator, '#!/bin/sh\nexit 0\n')
	os.setenv('HORNERO_PLUGIN_VALIDATOR', validator, true)

	sys_plugins := '${root}/sys/share/hornero/plugins'
	h_rem := community_plugins_test_write_v3_plugin('${sys_plugins}/store/cat-rem', 'cat-rem',
		'Cat Rem', '1.0.0', '{}')
	h_reauth := community_plugins_test_write_v3_plugin('${sys_plugins}/store/cat-reauth', 'cat-reauth',
		'Cat Reauth', '1.0.0', '{"processCommands":["date"]}')
	h_unset := community_plugins_test_write_v3_plugin('${sys_plugins}/store/cat-unset', 'cat-unset',
		'Cat Unset', '1.0.0', '{}')

	unsigned_cat := '{"schemaVersion":1,"generatedFrom":"${'a'.repeat(40)}","plugins":[{"id":"cat-rem","name":"Cat Rem","version":"1.0.0","trust":"official","path":"plugins/cat-rem","sha256":"${h_rem}"},{"id":"cat-reauth","name":"Cat Reauth","version":"1.0.0","trust":"official","path":"plugins/cat-reauth","sha256":"${h_reauth}","capabilities":{"processCommands":["date"]}},{"id":"cat-unset","name":"Cat Unset","version":"1.0.0","trust":"official","path":"plugins/cat-unset","sha256":"${h_unset}"}]}'
	cat_path := '${sys_plugins}/catalog.json'
	os.write_file(cat_path, unsigned_cat) or { panic(err) }

	// 1. Unsigned bundled catalog without .minisig or pubkey must fail closed offline,
	//    and must not claim offline_bundled=true online (falls back to clone).
	off_unsigned := community_plugin_catalog_report_with_options(CommunityPluginOptions{
		offline: true
	})
	assert !off_unsigned.ok
	assert off_unsigned.data['error'] == 'catalogue-invalid'
	assert off_unsigned.message.contains('unsigned'), off_unsigned.message

	git := '${root}/git-fail'
	community_plugins_test_write_executable(git, '#!/bin/sh\necho offline-clone-refused >&2\nexit 1\n')
	os.setenv('HORNERO_GIT_BIN', git, true)
	on_unsigned := community_plugin_catalog_report_with_options(CommunityPluginOptions{
		offline: false
	})
	assert !on_unsigned.ok
	assert on_unsigned.data['error'] == 'catalogue-unavailable'

	// 2. Sign bundled catalog, enable cat-reauth, remove cat-rem, then escalate cat-reauth.
	community_plugins_test_sign_catalog(root, cat_path, unsigned_cat)
	assert community_plugin_enable_report(CommunityPluginOptions{ value: 'cat-reauth', yes: true }).ok
	assert community_plugin_remove_report(CommunityPluginOptions{ value: 'cat-rem', yes: true }).ok

	h_reauth2 := community_plugins_test_write_v3_plugin('${sys_plugins}/store/cat-reauth', 'cat-reauth',
		'Cat Reauth', '1.1.0', '{"processCommands":["date","curl"]}')
	cat_v2 := '{"schemaVersion":1,"generatedFrom":"${'b'.repeat(40)}","plugins":[{"id":"cat-rem","name":"Cat Rem","version":"1.0.0","trust":"official","path":"plugins/cat-rem","sha256":"${h_rem}"},{"id":"cat-reauth","name":"Cat Reauth","version":"1.1.0","trust":"official","path":"plugins/cat-reauth","sha256":"${h_reauth2}","capabilities":{"processCommands":["date","curl"]}},{"id":"cat-unset","name":"Cat Unset","version":"1.0.0","trust":"official","path":"plugins/cat-unset","sha256":"${h_unset}"}]}'
	os.write_file(cat_path, cat_v2) or { panic(err) }
	community_plugins_test_sign_catalog(root, cat_path, cat_v2)

	cat_res := community_plugin_catalog_report_with_options(CommunityPluginOptions{ offline: true })
	assert cat_res.ok, cat_res.message
	assert cat_res.data['offline'] == 'true'
	assert cat_res.data['source'] == 'bundled://${cat_path}'

	cat_rows := json2.decode[[]json2.Any](cat_res.data['plugins']) or { panic(err) }
	assert cat_rows.len == 3
	list_res := community_plugin_list_report()
	assert list_res.ok
	list_rows := json2.decode[[]json2.Any](list_res.data['plugins']) or { panic(err) }
	mut list_by_id := map[string]map[string]json2.Any{}
	for lr in list_rows {
		lm := lr.as_map()
		list_by_id[lm['id']!.str()] = lm
	}

	for cr in cat_rows {
		rm := cr.as_map()
		id := rm['id']!.str()
		loc := rm['local']!.as_map()
		lm := list_by_id[id]
		assert (loc['enabled']! as bool) == (lm['enabled']! as bool)
		assert loc['user_decision']!.str() == lm['user_decision']!.str()
		assert loc['scope']!.str() == lm['scope']!.str()
		assert (loc['reauth_required']! as bool) == (lm['reauth_required']! as bool)
		match id {
			'cat-rem' {
				assert rm['state']!.str() == 'available'
				assert rm['installed_version']!.str() == ''
				assert !(rm['enabled']! as bool)
				assert !(rm['update_available']! as bool)
				assert loc['user_decision']!.str() == 'removed'
				assert loc['scope']!.str() == 'system'
				assert !(loc['reauth_required']! as bool)
			}
			'cat-reauth' {
				assert rm['state']!.str() == 'installed'
				assert !(rm['enabled']! as bool)
				assert !(loc['enabled']! as bool)
				assert loc['user_decision']!.str() == 'enabled'
				assert loc['scope']!.str() == 'system'
				assert loc['reauth_required']! as bool
			}
			'cat-unset' {
				assert rm['state']!.str() == 'installed'
				assert !(rm['enabled']! as bool)
				assert loc['user_decision']!.str() == 'unset'
				assert loc['scope']!.str() == 'system'
				assert !(loc['reauth_required']! as bool)
			}
			else {
				assert false
			}
		}
	}
}
