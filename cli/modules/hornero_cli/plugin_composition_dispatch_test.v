module hornero_cli

import os

fn test_plugin_composition_and_offline_catalog_dispatch() {
	assert command_help('plugin composition').contains('Examples:')
	assert command_help('plugin').contains('plugin composition')
	assert dispatch(['horneroctl', 'plugin', 'composition', '--help']) == 0
	assert dispatch(['horneroctl', 'plugin', 'composition', '--edition', 'bogus']) == 2
	assert dispatch(['horneroctl', 'plugin', 'composition', '--yes']) == 2
	assert dispatch(['horneroctl', 'plugin', 'catalog', 'install', '--offline']) == 2

	opts := parse_plugin(['composition', '--edition', 'gaming']) or { panic(err) }
	assert opts.leaf == 'composition'
	assert opts.edition == 'gaming'

	cat_opts := parse_plugin(['catalog', '--offline']) or { panic(err) }
	assert cat_opts.leaf == 'catalog'
	assert cat_opts.offline

	saved_comp := os.getenv('HORNERO_PLUGINS_COMPOSITION_FILE')
	repo_yaml := os.real_path(os.join_path(os.dir(@FILE), '..', '..', '..', 'editions',
		'extensions-composition.yaml'))
	os.setenv('HORNERO_PLUGINS_COMPOSITION_FILE', repo_yaml, true)
	defer {
		if saved_comp.len == 0 {
			os.unsetenv('HORNERO_PLUGINS_COMPOSITION_FILE')
		} else {
			os.setenv('HORNERO_PLUGINS_COMPOSITION_FILE', saved_comp, true)
		}
	}
	assert dispatch(['horneroctl', 'plugin', 'composition', '--edition', 'server', '--json']) == 0
}
