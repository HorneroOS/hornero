module hornero_core

// XKB keymap probe. Linking libxkbcommon from the V CLI is not wired
// (no vendored binding, CI has no libxkbcommon-dev), so this reports
// an honest unavailable instead of fabricating keysyms.

pub fn keyboard_keymap_result() CommandResult {
	return fail_result_data('hardware keyboard keymap', 'XKB keymap probe unavailable: libxkbcommon is not linked in this horneroctl build; no keysyms were inspected.', {
		'available': 'false'
		'status':    'unavailable'
		'reason':    'libxkbcommon-not-linked'
	})
}
