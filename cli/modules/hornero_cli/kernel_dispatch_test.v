module hornero_cli

fn test_kernel_help_examples_and_completions() {
	assert root_help().contains('kernel')
	assert bash_completion().contains('kernel')
	assert zsh_completion().contains('kernel')
	assert fish_completion().contains('-a kernel ')
	for sub in ['', 'list', 'status', 'recommend', 'plan', 'install', 'switch', 'remove', 'migrate'] {
		key := if sub.len > 0 { 'kernel ${sub}' } else { 'kernel' }
		assert command_help(key).contains('Examples:'), 'missing Examples in ${key}'
	}
	assert dispatch(['horneroctl', 'kernel', '--help']) == 0
	assert dispatch(['horneroctl', 'kernel', 'list', '--help']) == 0
	assert dispatch(['horneroctl', 'kernel', 'install', '--help']) == 0
}

fn test_kernel_dispatch_usage_and_read_only() {
	assert dispatch(['horneroctl', 'kernel']) == 2
	assert dispatch(['horneroctl', 'kernel', 'bogus']) == 2
	assert dispatch(['horneroctl', 'kernel', 'list', '--bogus']) == 2
	assert dispatch(['horneroctl', '--json', 'kernel', 'list']) == 0
	assert dispatch(['horneroctl', '--json', 'kernel', 'status']) == 0
	assert dispatch(['horneroctl', '--json', 'kernel', 'recommend', '--mode', 'gaming']) == 0
	assert dispatch(['horneroctl', 'kernel', 'install', 'linux-lts']) == 1
	assert dispatch(['horneroctl', 'kernel', 'install', 'linux-lts', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'kernel', 'migrate', '--target', 'linux-cachyos', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'package', 'repair', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'package', 'repair']) == 1
}
