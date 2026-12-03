module hornero_cli

import os

fn test_repo_help_examples_and_completions() {
	assert root_help().contains('repo')
	assert bash_completion().contains('repo')
	assert zsh_completion().contains('repo')
	assert fish_completion().contains('-a repo ')
	for sub in ['', 'status', 'plan', 'apply', 'remove-provider'] {
		key := if sub.len > 0 { 'repo ${sub}' } else { 'repo' }
		assert command_help(key).contains('Examples:'), 'missing Examples in ${key}'
	}
	assert dispatch(['horneroctl', 'repo', '--help']) == 0
	assert dispatch(['horneroctl', 'repo', 'plan', '--help']) == 0
}

fn test_repo_dispatch_usage_and_dry_run() {
	assert dispatch(['horneroctl', 'repo']) == 2
	assert dispatch(['horneroctl', 'repo', 'bogus']) == 2
	assert dispatch(['horneroctl', 'repo', 'status', '--bogus']) == 2
	assert dispatch(['horneroctl', '--json', 'repo', 'status']) == 0

	root := os.join_path(os.temp_dir(), 'hornero-repo-dispatch-${os.getpid()}')
	os.mkdir_all(root) or { assert false }
	conf := os.join_path(root, 'pacman.conf')
	os.write_file(conf, '[options]\nSigLevel = Required DatabaseOptional\n[core]\n[extra]\n') or {
		assert false
	}
	os.setenv('HORNERO_PACMAN_CONF', conf, true)
	defer {
		os.unsetenv('HORNERO_PACMAN_CONF')
		os.rmdir_all(root) or {}
	}
	assert dispatch(['horneroctl', '--json', 'repo', 'plan', 'level1']) == 0
	assert dispatch(['horneroctl', 'repo', 'apply', 'level1']) == 1
	assert dispatch(['horneroctl', 'repo', 'apply', 'level1', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'repo', 'remove-provider', 'cachyos']) == 1
}
