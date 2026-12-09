module hornero_cli

import hornero_core
import x.json2

fn test_error_json_uses_a_boolean_ok_field() {
	encoded := error_json(hornero_core.err_usage('flag.unknown', 'bad "flag"'))
	fields := json2.decode[map[string]json2.Any](encoded) or {
		assert false, err.msg()
		return
	}
	assert fields['ok'] is bool
	assert !fields['ok'].bool()
	assert fields['code'].str() == 'flag.unknown'
	assert fields['message'].str() == 'bad "flag"'
}

fn test_command_result_json_omits_empty_payload_and_embeds_typed_payload() {
	plain := command_result_json(hornero_core.ok_result('doctor', 'ok', {
		'status': 'pass'
	}))
	plain_fields := json2.decode[map[string]json2.Any](plain) or {
		assert false, err.msg()
		return
	}
	assert 'payload' !in plain_fields
	assert plain_fields['ok'] is bool
	assert plain_fields['ok'].bool()

	typed := command_result_json(hornero_core.ok_result_payload('github stats', 'ok', {
		'count': '1'
	}, {
		'count':   json2.Any(1)
		'records': json2.Any([json2.Any({
			'repo': json2.Any('HorneroOS/hornero')
		})])
	}))
	typed_fields := json2.decode[map[string]json2.Any](typed) or {
		assert false, err.msg()
		return
	}
	assert 'payload' in typed_fields
	payload := (typed_fields['payload'] or { json2.Any('') }).as_map()
	assert (payload['count'] or { json2.Any(0) }).int() == 1
	assert (payload['records'] or { json2.Any('') }) is []json2.Any
}
