#pike 8.0
#pragma strict_types

//! Interactive command reference; commands are data, never evaluated as Pike.
constant HELP = "Commands:\n"
                "  load FILE       Load equations, replacing the current system on success.\n"
                "  solve VARIABLE[,VARIABLE...]  Solve each variable in order.\n"
                "  list [PATTERN]  Show equations mentioning variables matching * or ?.\n"
                "  remove ID       Remove one equation.\n"
                "  replace ID EQUATION  Replace one equation, keeping its ID.\n"
                "  clear           Remove all equations.\n"
                "  debug [on|off]  Show or change resolution tracing (on stderr).\n"
                "  help            Show this help.\n"
                "  quit            Exit the session (or use EOF).\n"
                "Enter equations directly to add simultaneous constraints.\n"
                "Separate commands/equations with newlines or ';'; EOF executes the last.\n"
                "Tab completes commands, variables and load paths; Up/Down recall history.\n"
                "Filenames may contain spaces; optional outer quotes are accepted.\n";

//! Command words shared by dispatch classification and terminal completion.
protected constant COMMANDS =
    ({"load", "solve", "list", "remove", "replace", "clear", "debug", "help", "quit"});

//! One equation line and its original location, independent of combined parsing.
class EquationLine
{
    //! Original text and source path; stdin is identified as <stdin>.
    string text, path;
    //! One-based line number in that source, including blank and command lines.
    int number;
    //! Stable session ID; zero denotes a blank line or an unaccepted equation.
    int id;
    //! Characters preceding this equation on its original physical source line.
    int column_offset;
    //! Identifiers in the original equation, including canceled occurrences.
    multiset(string) variables = (<>);

    //! Keep source provenance when several input sources form one immutable system.
    protected void create(string value, string source, int line, int|void column)
    {
        text = value; path = source; number = line;
        column_offset = column || 0;
    }
}

protected LinearEquations.System|int(0..0) system;
protected array(EquationLine) equations = ({}), pending = ({});
protected array(string) variables = ({});
protected int equation_characters, pending_characters;
//! IDs are assigned only after successful parsing and never reused in a session.
protected int next_equation_id = 1;
protected string input_path = "<stdin>";
protected int input_line, batch;
protected int input_column_offset;
protected int debug;
//! Invocation shown in startup usage; the installed tool adapter supplies its own.
protected string command_name = "solve.sh";

//! Report command failures with batch source locations, but keep terminal output terse.
protected void command_error(string format, mixed ... arguments)
{
    if (batch && input_line) {
        if (input_column_offset)
            werror("%s:%d:%d: ", input_path, input_line, input_column_offset+1);
        else werror("%s:%d: ", input_path, input_line);
    }
    werror(format, @arguments);
}

//! Format exact values for humans without losing rational precision.
protected string format_value(LinearEquations.SolveResult.ExactValue value)
{
    return value->format();
}

//! Display one confirmed resolution; the library itself remains console-independent.
protected void resolved(string name, LinearEquations.Rational value)
{
    werror("resolved %s = %s\n", name, format_value(value));
}

//! Report expected solver diagnostics with their filename; rethrow programmer errors.
protected void report_solver_error(mixed failure, string path,
                                   array(EquationLine)|void locations)
{
    if (objectp(failure) &&
        Program.inherits(object_program(failure), LinearEquations.SolverError)) {
        LinearEquations.SolverError diagnostic =
            [object(LinearEquations.SolverError)]failure;
        string message = diagnostic->message();
        if (locations && diagnostic->line > 0 && diagnostic->line <= sizeof(locations)) {
            EquationLine origin = locations[diagnostic->line-1];
            path = origin->path;
            string prefix = sprintf("%s at %d:%d:", diagnostic->code,
                                    diagnostic->line, diagnostic->column);
            int column = diagnostic->column;
            if (column > 0) column += origin->column_offset;
            message = sprintf("%s at %d:%d:%s", diagnostic->code, origin->number,
                              column, message[sizeof(prefix)..]);
        }
        werror("%s: %s", path, message);
        return;
    }
    throw(failure);
}

//! Read a bounded regular file; report I/O errors without changing session state.
protected string|int(0..0) read_file(string path)
{
    // Reject devices and pipes before opening, since opening a pipe can block.
    object(Stdio.Stat)|int(0..0) information = file_stat(path);
    if (!information) {
        command_error("Cannot read %s: %s\n", path, strerror(errno()));
        return 0;
    }
    if (!information->isreg) {
        command_error("Cannot read %s: expected a regular file.\n", path);
        return 0;
    }
    Stdio.File file = Stdio.File();
    if (!file->open(path, "r")) {
        command_error("Cannot read %s: %s\n", path, strerror(errno()));
        return 0;
    }
    information = file->stat();
    if (!information || !information->isreg) {
        file->close();
        command_error("Cannot read %s: expected a regular file.\n", path);
        return 0;
    }
    // Read one character beyond the default limit so parsing can diagnose excess,
    // without first allocating an arbitrarily large file in the command adapter.
    LinearEquations.Budget budget = LinearEquations.Budget();
    string|int(0..0) text = file->read(budget->limit("input") + 1);
    int read_error = errno();
    file->close();
    if (!stringp(text)) {
        command_error("Cannot read %s: %s\n", path, strerror(read_error));
        return 0;
    }
    mixed failure = catch { budget->check("input", sizeof(text), "parse", 1, 1); };
    if (failure) { report_solver_error(failure, path); return 0; }
    return text;
}

//! Parse a complete candidate, retaining only successfully validated constraints.
protected int accept(array(EquationLine) candidate)
{
    array(string) lines = ({});
    foreach (candidate, EquationLine line) lines += ({line->text});
    string text = lines * "\n";
    LinearEquations.System parsed;
    array(multiset(string)) memberships = ({});
    multiset(string) known = (<>);
    mixed failure = catch {
        parsed = LinearEquations.parse(text);
        for (int i = 0; i < sizeof(candidate); i++) memberships += ({(<>)});
        // Index original tokens, not normalized dependencies: x-x still mentions x.
        LinearEquations.Internal.Tokenizer lexer = LinearEquations.Internal.Tokenizer(
            text, LinearEquations.Internal.Budget(LinearEquations.Budget(), "parse"));
        while (1) {
            LinearEquations.Internal.Tokenizer.Token token = lexer->next();
            if (token->kind == lexer->END) break;
            if (token->kind == lexer->NAME) {
                memberships[token->line-1][token->text] = 1;
                known[token->text] = 1;
            }
        }
    };
    if (failure) {
        report_solver_error(failure, input_path, candidate);
        return 0;
    }
    foreach (candidate; int index; EquationLine line) {
        line->variables = memberships[index];
        if (!line->id && sizeof(String.trim_all_whites(line->text)))
            line->id = next_equation_id++;
    }
    system = parsed;
    equations = candidate;
    variables = sort(indices(known));
    equation_characters = sizeof(text);
    return 1;
}

//! Supply a detached, current completion catalog without initiating any solving.
protected array(string) known_variables()
{
    return variables + ({});
}

//! Filter whole identifier names, never substrings or indirect dependencies.
protected int list_equations(string pattern)
{
    if (has_value(pattern, ' ') || has_value(pattern, '\t')) {
        command_error("Usage: list [PATTERN]\n");
        return -1;
    }
    if (!system) { write("No equations loaded.\n"); return 0; }
    int count;
    foreach (equations, EquationLine line) {
        if (!line->id || sizeof(pattern) &&
            !sizeof(glob(pattern, indices(line->variables)))) continue;
        write("%d: %s\n", line->id, String.trim_all_whites(line->text));
        count++;
    }
    if (!count && sizeof(pattern)) write("No equations match %s.\n", pattern);
    return 0;
}

//! Load equations atomically; unlike the startup file this command executes no commands.
protected int load_file(string path)
{
    string|int(0..0) text = read_file(path);
    if (!stringp(text)) return 0;
    array(EquationLine) candidate = ({});
    object(LinearEquationsInput) input = LinearEquationsInput();
    foreach (input->feed(text, 1), LinearEquationsInput.Statement statement)
        candidate += ({EquationLine(statement->text, path, statement->line, statement->column)});
    if (!accept(candidate)) return 0;
    write("Loaded %s.\n", path);
    return 1;
}

//! Commit a contiguous equation block before commands or EOF, parsing it only once.
protected int flush_equations()
{
    if (!sizeof(pending)) return 1;
    array(EquationLine) additions = pending;
    pending = ({});
    pending_characters = 0;
    return accept(equations + additions);
}

//! Drop constraints and solve caches without changing debug, history, or ID allocation.
protected void clear_equations()
{
    system = 0;
    equations = ({});
    pending = ({});
    variables = ({});
    equation_characters = pending_characters = 0;
}

//! Find a positive decimal equation ID; diagnose malformed or unknown IDs explicitly.
protected int equation_index(string identifier)
{
    int valid = sizeof(identifier) > 0;
    for (int position = 0; position < sizeof(identifier); position++)
        if (identifier[position] < '0' || identifier[position] > '9') valid = 0;
    int id = valid ? (int)identifier : 0;
    if (id <= 0) {
        command_error("Expected a positive equation ID.\n");
        return -1;
    }
    foreach (equations; int index; EquationLine line)
        if (line->id == id) return index;
    command_error("Unknown equation ID: %s.\n", identifier);
    return -1;
}

//! Remove just the selected constraint, including from repeated left-hand variables.
protected int remove_equation(string identifier)
{
    if (!sizeof(identifier)) { command_error("Usage: remove ID\n"); return -1; }
    int index = equation_index(identifier);
    if (index < 0) return -1;
    int id = equations[index]->id;
    array(EquationLine) candidate = ({});
    foreach (equations; int i; EquationLine line)
        if (i != index && line->id) candidate += ({line});
    if (!sizeof(candidate)) clear_equations();
    else if (!accept(candidate)) return -1;
    write("Removed equation %d.\n", id);
    return 0;
}

//! Validate a replacement atomically and retain its ID and original command location.
//! source_offset is the argument's zero-based column in the untrimmed source line.
protected int replace_equation(string argument, int source_offset)
{
    int end;
    while (end < sizeof(argument) && !has_value(" \t", argument[end])) end++;
    int start = end;
    while (start < sizeof(argument) && has_value(" \t", argument[start])) start++;
    if (start == sizeof(argument)) {
        command_error("Usage: replace ID EQUATION\n");
        return -1;
    }
    int index = equation_index(argument[..end-1]);
    if (index < 0) return -1;
    EquationLine replacement = EquationLine(argument[start..], input_path, input_line);
    replacement->id = equations[index]->id;
    replacement->column_offset = source_offset + start;
    array(EquationLine) candidate = equations + ({});
    candidate[index] = replacement;
    if (!accept(candidate)) return -1;
    write("Replaced equation %d.\n", replacement->id);
    return 0;
}

//! Query the loaded system and keep mathematical failures distinct in diagnostics.
protected int solve_variable(string name)
{
    if (!system) {
        command_error("No equations loaded. Use: load FILE\n");
        return -1;
    }
    LinearEquations.SolveResult result;
    mixed failure = catch { result = system->solve(name, debug ? resolved : 0); };
    if (failure) { report_solver_error(failure, input_path, equations); return -1; }
    switch (result->status) {
    case LinearEquations.UNIQUE:
        write("%s = %s\n", name, format_value(result->value));
        break;
    case LinearEquations.MULTIPLE:
        array(string) alternatives = ({});
        foreach (result->values, LinearEquations.SolveResult.ExactValue value)
            alternatives += ({format_value(value)});
        write("%s = {%s}\n", name, alternatives * ", ");
        break;
    case LinearEquations.UNDERDETERMINED:
        werror("%s is underdetermined.\n", name);
        break;
    case LinearEquations.INCONSISTENT:
        werror("System is inconsistent; no simultaneous solution exists.\n");
        break;
    case LinearEquations.UNKNOWN_VARIABLE:
        werror("Unknown variable: %s.\n", name);
        break;
    }
    return 0;
}

//! Dispatch a command: zero continues, one quits, and minus one reports failure.
//! The load argument occupies the rest of the line, allowing unescaped spaces.
protected int execute(string raw)
{
    string line = String.trim_all_whites(raw);
    if (!sizeof(line)) return 0;
    int end;
    while (end < sizeof(line) && line[end] != ' ' && line[end] != '\t') end++;
    string command = line[..end-1];
    string argument = String.trim_all_whites(line[end..]);
    switch (command) {
    case "load":
        if (sizeof(argument) && has_value("'\"", argument[0])) {
            if (sizeof(argument) < 2 || argument[-1] != argument[0]) {
                command_error("Unclosed quoted filename.\n");
                return -1;
            }
            argument = argument[1..sizeof(argument)-2];
        }
        if (!sizeof(argument)) { command_error("Usage: load FILE\n"); return -1; }
        if (!load_file(argument)) return -1;
        break;
    case "solve":
        array(string) names = map(argument / ",", String.trim_all_whites);
        foreach (names, string name)
            if (!sizeof(name) || has_value(name, ' ') || has_value(name, '\t'))
                { command_error("Usage: solve VARIABLE[,VARIABLE...]\n"); return -1; }
        int result;
        foreach (names, string name) {
            if (solve_variable(name) < 0) {
                if (batch) return -1;
                result = -1;
            }
        }
        return result;
    case "list":
        return list_equations(argument);
    case "remove":
        return remove_equation(argument);
    case "replace":
        return replace_equation(argument,
            input_column_offset + search(raw, argument, search(raw, line)+end));
    case "clear":
        if (sizeof(argument)) { command_error("Usage: clear\n"); return -1; }
        clear_equations();
        write("Cleared all equations.\n");
        break;
    case "debug":
        if (argument == "on") debug = 1;
        else if (argument == "off") debug = 0;
        else if (sizeof(argument)) { command_error("Usage: debug [on|off]\n"); return -1; }
        write("Debug %s.\n", debug ? "on" : "off");
        break;
    case "help":
        if (sizeof(argument)) { command_error("Usage: help\n"); return -1; }
        else write("%s", HELP);
        break;
    case "quit":
        if (sizeof(argument)) { command_error("Usage: quit\n"); return -1; }
        else return 1;
        break;
    default:
        command_error("Unknown command: %s. Type 'help' for commands.\n", command);
        return -1;
    }
    return 0;
}

//! Classify mixed input; command words take precedence except for direct assignments.
//! Parenthesize command-named variables in more complex raw equation expressions.
protected int equation_line(string line)
{
    if (!has_value(line, '=')) return 0;
    int end;
    while (end < sizeof(line) && !has_value(" \t", line[end])) end++;
    string command = line[..end-1];
    string argument = String.trim_all_whites(line[end..]);
    return !has_value(COMMANDS, command) || has_prefix(argument, "=");
}

//! Consume one statement, batching equations only when no terminal response is due.
//! Batch failures stop the input; terminal failures preserve prior accepted state.
protected int consume(LinearEquationsInput.Statement statement, string path, int interactive)
{
    string raw = statement->text;
    input_path = path; input_line = statement->line; batch = !interactive;
    input_column_offset = statement->column;
    string line = String.trim_all_whites(raw);
    if (!sizeof(line)) return 0;
    if (equation_line(line)) {
        pending += ({EquationLine(raw, path, statement->line, statement->column)});
        pending_characters += sizeof(raw)+1;
        if (interactive || equation_characters + pending_characters >
                           LinearEquations.Budget.MAX_INPUT)
            return flush_equations() ? 0 : -1;
        return 0;
    }
    if (!flush_equations()) return -1;
    return execute(raw);
}

//! Execute a bounded startup input file in order; quit skips all remaining input.
protected int run_file(string path)
{
    string|int(0..0) text = read_file(path);
    if (!stringp(text)) return -1;
    object(LinearEquationsInput) input = LinearEquationsInput(1);
    foreach (input->feed(text, 1), LinearEquationsInput.Statement statement) {
        int result = consume(statement, path, 0);
        if (result) return result;
    }
    if (!flush_equations()) return -1;
    write("Loaded %s.\n", path);
    return 0;
}

//! Execute an optional startup stream before reading terminal or piped input.
//! Return 2 for invalid startup arguments, 1 for batch failure, otherwise 0.
//! Interactive Ctrl-C exits with 130 after running Readline's terminal cleanup.
int main(int argc, array(string) argv)
{
    array(string) files = ({});
    int options = 1;
    foreach (argv[1..], string argument) {
        if (options && argument == "--") { options = 0; continue; }
        if (options && argument == "--debug") debug = 1;
        else if (options && (argument == "--help" || argument == "-h")) {
            write("Usage: %s [--debug] [FILE]\n%s", command_name, HELP);
            return 0;
        } else if (options && has_prefix(argument, "-")) {
            werror("Unknown option: %s\nUsage: %s [--debug] [FILE]\n", argument, command_name);
            return 2;
        } else files += ({argument});
    }
    if (sizeof(files) > 1) {
        werror("Usage: %s [--debug] [FILE]\n", command_name);
        return 2;
    }
    if (sizeof(files)) {
        int result = run_file(files[0]);
        if (result) return result < 0 ? 1 : 0;
    }
    int interactive = Stdio.stdin->isatty();
    object(LinearEquationsReadline)|int(0..0) reader;
    if (interactive) signal(signum("SIGINT"), lambda(int number) {
        if (reader) reader->get_output_controller()->newline();
        // Default signal termination bypasses Readline's atexit restorers.
        exit(128 + number);
    });
    if (interactive && Stdio.stdout->isatty())
        reader = LinearEquationsReadline(COMMANDS, known_variables);
    if (interactive) write("LinearEquations. Type 'help' for commands.\n");
    object(LinearEquationsInput) input = LinearEquationsInput(1);
    while (1) {
        if (interactive && !reader) write("solver> ");
        string|int(0..0) chunk;
        if (interactive) {
            chunk = reader ? reader->read("solver> ") : Stdio.stdin->gets();
            if (stringp(chunk)) chunk += "\n";
        } else chunk = Stdio.stdin->read(4096, 1);
        int at_eof = !stringp(chunk) || !sizeof(chunk);
        foreach (input->feed(stringp(chunk) ? chunk : "", at_eof),
                 LinearEquationsInput.Statement statement) {
            int result = consume(statement, "<stdin>", interactive);
            if (result > 0) return 0;
            if (result < 0 && !interactive) return 1;
        }
        if (at_eof) break;
    }
    if (!flush_equations()) return 1;
    if (interactive) write("\n");
    return 0;
}
