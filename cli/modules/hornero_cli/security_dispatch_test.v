module hornero_cli

import os

fn test_security_and_boot_help_examples_and_completions() {
	for cmd in ['security', 'boot'] {
		assert root_help().contains(cmd)
		assert bash_completion().contains(cmd)
		assert zsh_completion().contains(cmd)
		assert fish_completion().contains('-a ${cmd} ')
		assert command_help(cmd).contains('Examples:')
		assert dispatch(['horneroctl', cmd, '--help']) == 0
	}
	for sub in ['status', 'probe', 'eac-check', 'plan'] {
		assert command_help('security ${sub}').contains('Examples:')
		assert dispatch(['horneroctl', 'security', sub, '--help']) == 0
	}
	for sub in ['status', 'entries', 'eac-plan'] {
		assert command_help('boot ${sub}').contains('Examples:')
		assert dispatch(['horneroctl', 'boot', sub, '--help']) == 0
	}
}

fn test_security_and_boot_dispatch_usage_and_hermetic_probes() {
	assert dispatch(['horneroctl', 'security']) == 2
	assert dispatch(['horneroctl', 'security', 'bogus']) == 2
	assert dispatch(['horneroctl', 'boot']) == 2
	assert dispatch(['horneroctl', 'boot', 'bogus']) == 2

	root := os.join_path(os.temp_dir(), 'hornero-sec-dispatch-${os.getpid()}')
	os.mkdir_all(os.join_path(root, 'efi')) or { assert false }
	os.setenv('HORNERO_EFI_DIR', os.join_path(root, 'efi'), true)
	defer {
		os.unsetenv('HORNERO_EFI_DIR')
		os.rmdir_all(root) or {}
	}
	assert dispatch(['horneroctl', '--json', 'security', 'status']) == 0
	assert dispatch(['horneroctl', '--json', 'security', 'eac-check']) == 0
	assert dispatch(['horneroctl', '--json', 'security', 'plan', '--mode', 'eac']) == 0
	assert dispatch(['horneroctl', '--json', 'boot', 'status']) == 0
	assert dispatch(['horneroctl', '--json', 'boot', 'entries']) == 0
	assert dispatch(['horneroctl', '--json', 'boot', 'eac-plan', '--dry-run']) == 0
}
