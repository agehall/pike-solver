#pike 8.0
inherit "TestSupport.pike";

protected string root = combine_path(dirname(__FILE__), "..");
protected string fixture = combine_path(root, "tests/fixtures/cli equations.txt");

//! Run the real shell launcher from outside the project with a scripted session.
mapping(string:mixed) session(string commands, array(string)|void arguments)
{
    return Process.run(({combine_path(root, "solve.sh")}) + (arguments || ({})),
                       (["stdin":commands, "cwd":"/"]));
}

//! A semicolon executes while the pipe stays open; EOF flushes an unseparated tail.
void streaming_statements()
{
    Stdio.File input = Stdio.File();
    Stdio.File writer = input->pipe();
    Stdio.File output = Stdio.File();
    Stdio.File sink = output->pipe();
    Process.create_process child = Process.create_process(({combine_path(root, "solve.sh")}),
        (["stdin":input, "stdout":sink, "stderr":sink, "cwd":"/"]));
    input->close(); sink->close();
    mixed failure = catch {
        writer->write("x=2;solve x;");
        check(output->peek(3) > 0 && output->read(65536, 1) == "x = 2\n",
              "Semicolon executes a piped command without waiting for newline or EOF");
        writer->write("solve x");
        writer->close();
        check(output->peek(3) > 0 && output->read(65536, 1) == "x = 2\n",
              "EOF executes the final piped command without a separator");
        int deadline = time()+3;
        while (child->status() != 2 && time() < deadline) sleep(0.01);
        check(child->status() == 2 && child->wait() == 0, "Streaming session exits cleanly");
    };
    if (child->status() != 2) { child->kill(9); child->wait(); }
    writer->close(); output->close();
    if (failure) throw(failure);
}

//! Verify mixed batch input, fail-fast diagnostics, stream separation, and trace policy.
int main()
{
    mapping(string:mixed) run = session(
        "load \"" + fixture + "\"\nsolve x\ndebug on\nsolve x\n"
        "debug off\nsolve half\nsolve free\nsolve missing\nquit\nsolve z\n");
    check(run->exitcode == 0, "Valid piped commands exit successfully");
    check(run->stdout == "Loaded " + fixture + ".\nx = 10\nDebug on.\nx = 10\n"
                         "Debug off.\nhalf = 3/2\n", "Exact answers and debug toggles");
    check(run->stderr == "resolved y = 7\nresolved x = 10\n"
                         "free is underdetermined.\nUnknown variable: missing.\n",
          "Trace goes to stderr, stays group-scoped, and quit stops processing");

    run = session("debug on\nsolve x\nsolve x\nquit\n", ({fixture}));
    check(run->stdout == "Loaded " + fixture + ".\nDebug on.\nx = 10\nx = 10\n",
          "Startup load and repeated queries");
    check(run->stderr == "resolved y = 7\nresolved x = 10\n"
                         "resolved y = 7\nresolved x = 10\n", "Cached debug replay");

    run = session("X=1\nY=2\nZ=3\nsolve X,Y,Z\n");
    check(run->exitcode == 0 && run->stdout == "X = 1\nY = 2\nZ = 3\n" &&
          !sizeof(run->stderr), "Comma-separated targets print exact answers in order");
    run = session("solve x, half,\tfree, missing, x\n", ({"--debug", fixture}));
    mapping(string:mixed) separate = session(
        "solve x\nsolve half\nsolve free\nsolve missing\nsolve x\n", ({"--debug", fixture}));
    check(run->exitcode == separate->exitcode && run->stdout == separate->stdout &&
          run->stderr == separate->stderr,
          "Lists preserve separate-command diagnostics, traces, and duplicate targets");
    foreach (({"solve", "solve x,", "solve ,x", "solve x,,y",
               "solve x, \t ,y", "solve x, y z"}), string command) {
        run = session("x=1\ny=2\n" + command + "\nhelp\n");
        check(run->exitcode == 1 && !sizeof(run->stdout) &&
              has_value(run->stderr, "Usage: solve VARIABLE[,VARIABLE...]"),
              "Malformed lists fail before any query or subsequent command executes");
    }

    string invalid = combine_path(root, "tests/fixtures/cli_invalid.txt");
    foreach (([invalid:"syntax_error", fixture+".missing":"Cannot read",
               root:"expected a regular file"]); string path; string message) {
        run = session("load " + path + "\nsolve x\n", ({fixture}));
        check(run->exitcode == 1 && !has_value(run->stdout, "x = 10") &&
              has_value(run->stderr, message), "Invalid batch loads stop before later commands");
    }

    run = session("solve x\nquit\n", ({"--debug",
          combine_path(root, "tests/fixtures/cli_inconsistent.txt")}));
    check(run->stderr == "System is inconsistent; no simultaneous solution exists.\n",
          "Inconsistency never leaks provisional debug values");

    string staged = combine_path(root, "tests/fixtures/cli_staged.txt");
    string nonlinear = combine_path(root, "tests/fixtures/cli_nonlinear.txt");
    string zero_divisor = combine_path(root, "tests/fixtures/cli_zero_divisor.txt");
    run = session("solve x\nload " + nonlinear + "\nsolve x\nload " + staged +
                  "\nsolve x\nquit\n",
                  ({"--debug", staged}));
    check(run->exitcode == 0 &&
          has_value(run->stdout, "x = 6\n") &&
          has_value(run->stdout, "Loaded " + nonlinear + ".\nx = 1\n"),
          "Staged and polynomial files load and solve");
    check(sizeof(run->stderr / "resolved z = 2\nresolved y = 2\nresolved x = 6\n") == 3 &&
          has_value(run->stderr, "resolved x = 1\n") &&
          !has_value(run->stderr, "resolved y = 0"),
          "Only fully validated staged queries publish resolution events");
    run = session("solve missing,x,after_error\nhelp\n", ({"--debug", zero_divisor}));
    check(run->exitcode == 1 && has_value(run->stderr, zero_divisor + ": division_by_zero") &&
          has_value(run->stderr, "Unknown variable: missing.") &&
          !has_value(run->stderr, "after_error") &&
          !has_value(run->stderr, "resolved ") && !has_value(run->stdout, "Commands:"),
          "Batch solver errors stop processing without provisional traces");

    string polynomial = combine_path(root, "tests/fixtures/cli_polynomial.txt");
    string domains = combine_path(root, "tests/fixtures/cli_domains.txt");
    string contradiction = combine_path(root, "tests/fixtures/cli_polynomial_inconsistent.txt");
    run = session("solve x,imag,irr,fifth,free\n"
                  "load " + domains + "\nsolve x\nsolve y\nload " + contradiction +
                  "\nsolve x\nquit\n", ({"--debug", polynomial}));
    check(run->exitcode == 0 &&
          has_value(run->stdout, "x = {-4, 3}\nimag = {-i, i}\n"
                                 "irr = {-sqrt(2), sqrt(2)}\n") &&
          has_value(run->stdout, "fifth = {RootOf([1, -1, 0, 0, 0, 1], 0)") &&
          has_value(run->stdout, "x = -1\ny = -1/2\n"),
          "CLI prints complete exact finite sets and filtered unique answers");
    check(run->stderr == "free is underdetermined.\nresolved x = -1\n"
                         "resolved y = -1/2\n"
                         "System is inconsistent; no simultaneous solution exists.\n",
          "No candidate branch or inconsistent polynomial values leak into debug");

    run = session("help\ndebug\nquit\n");
    check(has_value(run->stdout, "Commands:\n") &&
          has_value(run->stdout, "Debug off.\n"), "Help and current setting");
    foreach ((["debug invalid":"Usage: debug", "load \"unfinished":"Unclosed quoted filename",
               "load \"\"":"Usage: load", "solve x y":"Usage: solve",
               "unknown":"Unknown command: unknown", "quit unexpected":"Usage: quit",
               "solve x":"No equations loaded"]); string command; string message) {
        run = session(command + "\nhelp\nquit\n");
        check(run->exitcode == 1 && has_value(run->stderr, "<stdin>:1: " + message) &&
              !has_value(run->stdout, "Commands:"), "Invalid piped commands fail fast");
    }
    run = session("x=2\ny=x+3\nsolve y\nz=y*2\nsolve z\nquit\nbroken=(\n");
    check(run->exitcode == 0 && run->stdout == "y = 5\nz = 10\n" && !sizeof(run->stderr),
          "Pipes mix equations and commands; quit ignores later input");
    run = session("x=2\nsolve x\n");
    check(run->exitcode == 0 && run->stdout == "x = 2\n", "Pipe EOF exits normally");
    run = session("x=2\nx=3\nsolve x\n");
    check(run->exitcode == 0 && has_value(run->stderr, "System is inconsistent"),
          "Raw equations append simultaneous constraints rather than assignments");
    string literal = combine_path(root, "tests/fixtures/cli[1]=equations.txt");
    run = session("x=2\nload " + literal + "\nsolve x\n");
    check(run->exitcode == 0 && run->stdout == "Loaded " + literal + ".\nx = 11\n",
          "Load replaces streamed constraints and accepts literal equals signs in paths");
    run = session("x=2\nsolve x\nbroken=(\nsolve x\n");
    check(run->exitcode == 1 && run->stdout == "x = 2\n" &&
          has_value(run->stderr, "<stdin>: syntax_error at 3:"),
          "Piped equation errors preserve original source line numbers and stop");
    run = session("load " + fixture + "\nbroken=(\nsolve x\n");
    check(run->exitcode == 1 &&
          has_value(run->stderr, "<stdin>: syntax_error at 2:"),
          "Source locations are remapped after combining loaded and streamed equations");
    string input = combine_path(root, "tests/fixtures/cli_input.txt");
    run = session("solve a\nquit\n", ({input}));
    check(run->exitcode == 0 && run->stdout == "b = 5\nc = 10\nLoaded " + input +
          ".\na = 2\n", "Startup files execute line by line, then continue on stdin");
    input = combine_path(root, "tests/fixtures/cli_input_quit.txt");
    run = session("help\n", ({input}));
    check(run->exitcode == 0 && run->stdout == "x = 7\n" && !sizeof(run->stderr),
          "Quit in the startup file skips its remaining lines and stdin");
    input = combine_path(root, "tests/fixtures/cli_input_invalid.txt");
    run = session("help\n", ({input}));
    check(run->exitcode == 1 && run->stdout == "x = 7\n" &&
          has_value(run->stderr, input + ": syntax_error at 3:"),
          "Startup input errors exit nonzero before stdin is read");

    run = session("x=1\nx=1\nx+y=3\nlist\nremove 2\nreplace 1 x=4\nlist\ny=9\nlist\n");
    check(run->exitcode == 0 && !sizeof(run->stderr) &&
          run->stdout == "1: x=1\n2: x=1\n3: x+y=3\nRemoved equation 2.\n"
                         "Replaced equation 1.\n1: x=4\n3: x+y=3\n"
                         "1: x=4\n3: x+y=3\n4: y=9\n",
          "Stable IDs distinguish duplicates and general equations without renumbering");
    run = session("x=2\ny=x+1\nsolve y\nreplace 1 x=5\nsolve y\n"
                  "remove 1\nsolve x,y\n", ({"--debug"}));
    check(run->exitcode == 0 &&
          run->stdout == "y = 3\nReplaced equation 1.\ny = 6\nRemoved equation 1.\n" &&
          run->stderr == "resolved y = 3\nresolved x = 2\nresolved y = 6\n"
                         "resolved x = 5\nx is underdetermined.\ny is underdetermined.\n",
          "Replacement and removal discard cached answers and debug traces");
    run = session("remove 1\nlist\n", ({literal}));
    check(run->exitcode == 0 && run->stdout == "Loaded " + literal +
          ".\nRemoved equation 1.\nNo equations loaded.\n" && !sizeof(run->stderr),
          "Removing the last loaded equation also handles trailing blank lines");
    run = session("list\nx=1\nclear\nclear\nlist\nx=2\nlist\nload " + literal +
                  "\nlist\ndebug\n", ({"--debug"}));
    check(run->exitcode == 0 && !sizeof(run->stderr) &&
          run->stdout == "No equations loaded.\nCleared all equations.\n"
                         "Cleared all equations.\nNo equations loaded.\n2: x=2\nLoaded " +
                         literal + ".\n3: x=11\nDebug on.\n",
          "Clear is idempotent and preserves debug and ID allocation across reloads");
    run = session("x=1\nclear\nsolve x\nhelp\n");
    check(run->exitcode == 1 && has_value(run->stderr, "No equations loaded.") &&
          run->stdout == "Cleared all equations.\n",
          "Clear leaves no old system or cached query available");
    foreach ((["remove":"Usage: remove ID", "remove 0":"Expected a positive equation ID",
               "remove 1x":"Expected a positive equation ID",
               "remove 99":"Unknown equation ID: 99", "replace 1":"Usage: replace ID EQUATION",
               "replace 99 x=7":"Unknown equation ID: 99",
               "clear extra":"Usage: clear", "list x y":"Usage: list"]);
             string command; string message) {
        run = session("x=1\n" + command + "\nhelp\n");
        check(run->exitcode == 1 && !sizeof(run->stdout) &&
              has_value(run->stderr, "<stdin>:2: " + message),
              "Invalid edit commands fail explicitly before subsequent batch commands");
    }
    run = session("x=2\n  replace 1 bad=)\nhelp\n");
    check(run->exitcode == 1 && !sizeof(run->stdout) &&
          has_value(run->stderr, "<stdin>: syntax_error at 2:17:"),
          "Replacement parse diagnostics preserve command indentation and source columns");
    run = session("x=1\ny=0\nreplace 1 x/y=2\nremove 2\ny=0\nsolve x\n");
    check(run->exitcode == 1 &&
          has_value(run->stderr, "<stdin>: division_by_zero at 3:12:"),
          "Later solve diagnostics preserve replacement provenance across further edits");
    run = session("list\nreplace 1 a=4\nsolve b\n", ({
                  combine_path(root, "tests/fixtures/cli_input.txt")}));
    check(run->exitcode == 0 &&
          has_value(run->stdout, "1: a=2\n2: b=a+3\n3: c=b*2\n"
                                "Replaced equation 1.\nb = 7\n"),
          "Mixed startup files allocate stable IDs usable by subsequent input");
    string filter_input = "x=1\nxx=2\na=x\nb=a\nX=3\n_x=4\ngone-gone=0\n"
                          "n=123\nx=x\n0=0\n";
    foreach ((["x":"1: x=1\n3: a=x\n9: x=x\n",
               "*x":"1: x=1\n2: xx=2\n3: a=x\n6: _x=4\n9: x=x\n",
               "?x":"2: xx=2\n6: _x=4\n", "X":"5: X=3\n",
               "gone":"7: gone-gone=0\n",
               "123":"No equations match 123.\n",
               "missing*":"No equations match missing*.\n"]);
             string pattern; string expected) {
        run = session(filter_input + "list " + pattern + "\n");
        check(run->exitcode == 0 && run->stdout == expected && !sizeof(run->stderr),
              "List matches whole, direct, case-sensitive identifiers with wildcards");
    }
    run = session(filter_input + "list *\n");
    check(run->exitcode == 0 &&
          run->stdout == "1: x=1\n2: xx=2\n3: a=x\n4: b=a\n5: X=3\n6: _x=4\n"
                         "7: gone-gone=0\n8: n=123\n9: x=x\n",
          "Wildcard filters include canceled variables but exclude variable-free equations");
    run = session("x=1/y\ny=0\nlist x\n");
    check(run->exitcode == 0 && run->stdout == "1: x=1/y\n" && !sizeof(run->stderr),
          "Filtering indexes original equations without initiating a failing solve");
    run = session("x=1\ny=x\nreplace 1 newest=7\nremove 2\nlist x\nlist newest\nclear\nlist *\n");
    check(run->exitcode == 0 && run->stdout ==
          "Replaced equation 1.\nRemoved equation 2.\nNo equations match x.\n"
          "1: newest=7\nCleared all equations.\nNo equations loaded.\n",
          "Variable filtering refreshes membership after replacements, removals and clear");
    run = session(";;x=2;y=x+1;solve y;replace 1 x=5;solve y;list *;quit;broken=(");
    check(run->exitcode == 0 && !sizeof(run->stderr) &&
          run->stdout == "y = 3\nReplaced equation 1.\ny = 6\n1: x=5\n2: y=x+1\n",
          "Semicolon statements preserve order, IDs, editing, filtering and immediate quit");
    run = session("x=2;y=3");
    check(run->exitcode == 0 && !sizeof(run->stderr),
          "EOF validates a final equation without a separator");
    run = session("x=2;y=(");
    check(run->exitcode == 1 && has_value(run->stderr, "<stdin>: syntax_error at 1:8:"),
          "EOF parses and rejects an invalid unterminated final equation");
    run = session("x=2;solve x;y=@;solve x");
    check(run->exitcode == 1 && run->stdout == "x = 2\n" &&
          has_value(run->stderr, "<stdin>: syntax_error at 1:15:"),
          "Batch errors stop later statements and preserve physical source columns");
    run = session("x=2; replace 1 bad=);help");
    check(run->exitcode == 1 && !sizeof(run->stdout) &&
          has_value(run->stderr, "<stdin>: syntax_error at 1:20:"),
          "Replacement columns include earlier statements and the command prefix");
    string semicolons = combine_path(root, "tests/fixtures/cli;equations.txt");
    foreach (({"\"", "'"}), string quote) {
        run = session("load " + quote + semicolons + quote + ";solve y");
        check(run->exitcode == 0 && !sizeof(run->stderr) &&
              run->stdout == "Loaded " + semicolons + ".\ny = 3\n",
              "Quoted semicolons in filenames remain literal; loaded rules split by equation");
    }
    run = session("list;remove 1;solve y", ({semicolons}));
    check(run->exitcode == 0 && has_value(run->stdout, "1: x=2\n2: y=x+1\nRemoved equation 1.") &&
          run->stderr == "y is underdetermined.\n",
          "A semicolon file gives each equation its own independently editable ID");
    run = session("help", ({combine_path(root, "tests/fixtures/cli_semicolons.txt")}));
    check(run->exitcode == 0 && run->stdout == "y = 3\nReplaced equation 1.\ny = 6\n",
          "Startup files mix separators and quit ignores trailing file and stdin commands");
    string mixed_file = combine_path(root, "tests/fixtures/cli_semicolons.txt");
    run = session("load '" + mixed_file + "';help");
    check(run->exitcode == 1 && !sizeof(run->stdout) &&
          has_value(run->stderr, mixed_file + ": syntax_error at 1:17:"),
          "Equation-only loads reject commands at their original physical file column");
    object(LinearEquationsInput) framer = LinearEquationsInput(1);
    array(LinearEquationsInput.Statement) framed = ({});
    string fragmented = "load \"a;b.txt\";x=1;\r\ny=2";
    for (int i = 0; i < sizeof(fragmented); i++)
        framed += framer->feed(fragmented[i..i]);
    framed += framer->feed("", 1);
    check(sizeof(framed) == 4 && framed[0]->text == "load \"a;b.txt\"" &&
          framed[1]->text == "x=1" && framed[1]->column == 15 &&
          framed[2]->text == "" && framed[3]->text == "y=2" && framed[3]->line == 2 &&
          framed[3]->column == 0 && framed[3]->offset == 21,
          "Framing handles quotes, CRLF and final input across single-character chunks");
    streaming_statements();
    check(session("", ({"--invalid"}))->exitcode == 2, "Invalid startup option");
    check(session("", ({fixture + ".missing"}))->exitcode == 1, "Failed startup load");
    run = session("", ({"--help"}));
    check(run->exitcode == 0 && has_value(run->stdout, "Usage: solve.sh [--debug] [FILE]"),
          "Startup help retains the source launcher's name");
    check(session("", ({fixture}))->exitcode == 0, "EOF exits a session");
    done();
}
