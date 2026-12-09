module hornero_core

import x.json2

// RenderMode selects the output shape. Global flags: --json, --quiet.
pub enum RenderMode {
	human
	json
	quiet
}

// CommandResult is the single success envelope every command returns.
// Core never prints; the cli adapter renders this value.
pub struct CommandResult {
pub:
	command string
	ok      bool
	message string
	data    map[string]string
	payload map[string]json2.Any
}

pub fn ok_result(command string, message string, data map[string]string) CommandResult {
	return CommandResult{
		command: command
		ok:      true
		message: message
		data:    data
	}
}

// ok_result_payload builds an ok CommandResult carrying native typed JSON
// values under `payload` alongside string compatibility keys in `data`.
pub fn ok_result_payload(command string, message string, data map[string]string, payload map[string]json2.Any) CommandResult {
	return CommandResult{
		command: command
		ok:      true
		message: message
		data:    data
		payload: payload
	}
}

pub fn fail_result(command string, message string) CommandResult {
	return CommandResult{
		command: command
		ok:      false
		message: message
		data:    map[string]string{}
	}
}

// fail_result_data is fail_result that keeps a structured payload.
// Pending approval/clarification outcomes are failures for the exit
// code (nothing succeeded yet) but machine consumers (the shell
// Workbench) must still receive the run id, the pending kind and the
// redacted detail from `data`, never by parsing the message prose.
pub fn fail_result_data(command string, message string, data map[string]string) CommandResult {
	return CommandResult{
		command: command
		ok:      false
		message: message
		data:    data
	}
}
