module hornero_cli

fn test_perf_help_examples_and_completions() {
	assert root_help().contains('perf')
	assert bash_completion().contains('perf')
	assert zsh_completion().contains('perf')
	assert fish_completion().contains('-a perf ')
	for sub in ['', 'status', 'list', 'set', 'scheduler'] {
		key := if sub.len > 0 { 'perf ${sub}' } else { 'perf' }
		assert command_help(key).contains('Examples:'), 'missing Examples in ${key}'
	}
	assert dispatch(['horneroctl', 'perf', '--help']) == 0
	assert dispatch(['horneroctl', 'perf', 'set', '--help']) == 0
}

fn test_perf_dispatch_usage_and_dry_run() {
	assert dispatch(['horneroctl', 'perf']) == 2
	assert dispatch(['horneroctl', 'perf', 'bogus']) == 2
	assert dispatch(['horneroctl', 'perf', 'status', '--bogus']) == 2
	assert dispatch(['horneroctl', '--json', 'perf', 'status']) == 0
	assert dispatch(['horneroctl', '--json', 'perf', 'list']) == 0
	assert dispatch(['horneroctl', 'perf', 'set', 'gaming']) == 1
	assert dispatch(['horneroctl', 'perf', 'set', 'gaming', '--dry-run']) == 0
	assert dispatch(['horneroctl', 'perf', 'scheduler', 'list']) == 0
	assert dispatch(['horneroctl', 'perf', 'scheduler', 'disable', '--dry-run']) == 0
}
