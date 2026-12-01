module hornero_core

fn test_wifi_powersave_doctor_skips_without_rtw89() {
	checks := wifi_powersave_doctor_checks(false, [
		WifiConnectionPowersave{
			name:      'Skypiea'
			powersave: 'default'
		},
	])
	assert checks.len == 0
}

fn test_wifi_powersave_doctor_skips_without_connections() {
	checks := wifi_powersave_doctor_checks(true, []WifiConnectionPowersave{})
	assert checks.len == 0
}

fn test_wifi_powersave_doctor_warns_when_powersave_not_disabled() {
	for value in ['default', 'enable', '1', 'ignore', '-1', '0', ''] {
		checks := wifi_powersave_doctor_checks(true, [
			WifiConnectionPowersave{
				name:      'Skypiea'
				powersave: value
			},
		])
		assert checks.len == 1, 'expected one check for powersave=${value}'
		assert checks[0].name == 'wifi-powersave'
		assert checks[0].ok == true
		assert checks[0].warn == true
		assert checks[0].detail.contains('Skypiea')
		assert checks[0].detail.contains('nmcli connection modify "Skypiea" 802-11-wireless.powersave 2')
	}
}

fn test_wifi_powersave_doctor_passes_when_disabled() {
	for value in ['2', 'disable', 'disabled', 'DISABLE'] {
		checks := wifi_powersave_doctor_checks(true, [
			WifiConnectionPowersave{
				name:      'Skypiea'
				powersave: value
			},
		])
		assert checks.len == 1, 'expected one check for powersave=${value}'
		assert checks[0].name == 'wifi-powersave'
		assert checks[0].ok == true
		assert checks[0].warn == false
	}
}

fn test_wifi_powersave_doctor_reports_each_active_connection() {
	checks := wifi_powersave_doctor_checks(true, [
		WifiConnectionPowersave{
			name:      'Skypiea'
			powersave: 'default'
		},
		WifiConnectionPowersave{
			name:      'Home 5G'
			powersave: '2'
		},
	])
	assert checks.len == 2
	assert checks[0].warn == true
	assert checks[1].warn == false
	assert checks[1].detail.contains('Home 5G')
}
