module hornero_core

import os
import time

// ExecSpec describes one external invocation. With dry_run set, nothing is
// executed: callers get the exact command line back for preview.
// timeout_sec bounds wall-clock execution via GNU timeout when > 0;
// a 124 exit then means the backend hung and its output names the limit.
pub struct ExecSpec {
pub:
	prog        string
	args        []string
	dry_run     bool
	timeout_sec int
}

pub struct ExecReport {
pub:
	command_line string
	ok           bool
	output       string
	exit_code    int
	was_dry_run  bool
}

fn quote_arg(a string) string {
	if a.len > 0 {
		mut shell_safe := true
		for c in a.bytes() {
			if !(c.is_alnum() || c in [`_`, `-`, `.`, `/`, `:`, `+`, `=`, `,`, `@`, `%`]) {
				shell_safe = false
				break
			}
		}
		if shell_safe {
			return a
		}
	}
	return os.quoted_path(a)
}

pub fn command_line(prog string, args []string) string {
	mut parts := [quote_arg(prog)]
	for a in args {
		parts << quote_arg(a)
	}
	return parts.join(' ')
}

// shell_quote single-quotes arbitrary CLI words across the process-launch
// boundary so shell metacharacters (including `;`, `$`, whitespace, and quotes)
// are passed literally without shell expansion.
pub fn shell_quote(s string) string {
	return "'" + s.replace("'", '\'"\'"\'') + "'"
}

// strict_command_line single-quotes prog and every arg uniformly.
pub fn strict_command_line(prog string, args []string) string {
	mut parts := [shell_quote(prog)]
	for a in args {
		parts << shell_quote(a)
	}
	return parts.join(' ')
}

// strict_exec runs prog with args under strict quoting, or previews the
// exact line when dry_run is set. Dry-run previews never execute.
pub fn strict_exec(prog string, args []string, dry_run bool) ExecReport {
	line := strict_command_line(prog, args)
	if dry_run {
		return ExecReport{
			command_line: line
			ok:           true
			output:       '(dry-run: not executed)'
			exit_code:    0
			was_dry_run:  true
		}
	}
	r := run_exec(ExecSpec{
		prog: prog
		args: args
	})
	return ExecReport{
		command_line: line
		ok:           r.ok
		output:       r.output
		exit_code:    r.exit_code
		was_dry_run:  false
	}
}

// run_exec executes prog with literal argv, or previews when dry_run is set.
// No shell parses executable names or arguments. With timeout_sec > 0, GNU
// timeout is invoked as another argv vector so a hung backend cannot block
// the CLI indefinitely.
pub fn run_exec(spec ExecSpec) ExecReport {
	line := command_line(spec.prog, spec.args)
	if spec.dry_run {
		return ExecReport{
			command_line: line
			ok:           true
			output:       '(dry-run: not executed)'
			exit_code:    0
			was_dry_run:  true
		}
	}
	mut exec_args := []string{}
	if spec.timeout_sec > 0 {
		exec_args = ['timeout', '-k', '10s', spec.timeout_sec.str(), spec.prog]
	} else {
		exec_args << spec.prog
	}
	exec_args << spec.args
	t0 := time.now().unix()
	r := os.exec(exec_args)
	elapsed := time.now().unix() - t0
	// A wrapped run that never returns in time dies by timeout's hand:
	// GNU timeout reports 124 or 128+signal (137 with `-s KILL`). Any other
	// failure that still consumed the whole window also means the backend hung for
	// practical purposes, so it gets the timeout message too; fast
	// genuine failures keep their real exit and output below. The +1s
	// absorbs unix() truncation on short test windows.
	if spec.timeout_sec > 0 && r.exit_code != 0 && (r.exit_code == 124
		|| r.exit_code == 137 || elapsed + 1 >= spec.timeout_sec) {
		return ExecReport{
			command_line: line
			ok:           false
			output:       'backend timed out after ${spec.timeout_sec}s: ${line}'
			exit_code:    r.exit_code
			was_dry_run:  false
		}
	}
	return ExecReport{
		command_line: line
		ok:           r.exit_code == 0
		output:       r.output.trim_space()
		exit_code:    r.exit_code
		was_dry_run:  false
	}
}

// find_on_path resolves a bare program name via PATH, or '' when absent.
pub fn find_on_path(prog string) string {
	if prog.contains('/') {
		if os.is_file(prog) {
			return prog
		}
		return ''
	}
	return os.find_abs_path_of_executable(prog) or { '' }
}

// run_interactive_exec attaches directly to the inherited TTY when both stdin
// and stdout are terminals, and falls back to run_exec in non-interactive or
// dry-run contexts. Never invokes a shell.
pub fn run_interactive_exec(spec ExecSpec) ExecReport {
	line := command_line(spec.prog, spec.args)
	if spec.dry_run {
		return ExecReport{
			command_line: line
			ok:           true
			output:       '(dry-run: not executed)'
			exit_code:    0
			was_dry_run:  true
		}
	}
	if os.is_atty(0) > 0 && os.is_atty(1) > 0 {
		mut p := os.new_process(spec.prog)
		p.set_args(spec.args)
		p.run()
		p.wait()
		code := p.code
		p.close()
		return ExecReport{
			command_line: line
			ok:           code == 0
			output:       ''
			exit_code:    code
			was_dry_run:  false
		}
	}
	return run_exec(spec)
}
