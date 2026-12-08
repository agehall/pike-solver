#pike 8.0
inherit "TestSupport.pike";

protected string root = combine_path(dirname(__FILE__), "..");

//! A real terminal session using Pike's PTY facilities, with bounded reads.
class Terminal
{
    protected Stdio.File master;
    protected Stdio.File slave;
    protected mapping(string:mixed) original_settings;
    protected Process.create_process child;

    //! Attach the actual launcher to a PTY; no Python or external terminal tool.
    protected void create(string|void term)
    {
        master = Stdio.File();
        if (!master->openpt("rw")) error("Cannot open a pseudo-terminal: %s\n", strerror(errno()));
        string path = master->grantpt();
        slave = Stdio.File();
        if (!slave->open(path, "rw")) error("Cannot open PTY slave: %s\n", strerror(errno()));
        original_settings = terminal_settings();
        child = Process.create_process(({combine_path(root, "solve.sh")}),
            (["stdin":slave, "stdout":slave, "stderr":slave, "cwd":root,
              "env":getenv() + (["TERM":term || "xterm"])]));
    }

    protected mapping(string:mixed) terminal_settings()
    {
        mapping(string:mixed) settings = slave->tcgetattr();
        // The kernel updates pending-input state when canonical mode is restored.
        m_delete(settings, "PENDIN");
        return settings;
    }

    //! Send literal keystrokes, including Tab and terminal escape sequences.
    void send(string keys)
    {
        if (master->write(keys) != sizeof(keys)) error("Incomplete PTY write.\n");
    }

    //! Wait for application output and optionally a subsequent prompt.
    //! History redraws can contain prompts before the command actually executes.
    string receive(string marker, int|void next_prompt)
    {
        string output = "";
        int deadline = time()+5;
        while (time() < deadline) {
            int found = search(output, marker);
            if (found >= 0 && (!next_prompt ||
                search(output, "solver> ", found+sizeof(marker)) >= 0))
                return output;
            if (master->peek(0.1) > 0) {
                string chunk = master->read(65536, 1);
                if (!chunk || !sizeof(chunk)) break;
                output += chunk;
            }
        }
        error("Timed out waiting for %O in terminal output: %O\n", marker, output);
    }

    //! Execute edited keystrokes and wait until the next command can be entered.
    string command(string keys, string expected)
    {
        send(keys + "\r");
        return receive(expected, 1);
    }

    //! Quit through completion or Ctrl-D, bounding the wait so failures cannot hang.
    void finish(int|void at_eof)
    {
        send(at_eof ? "\004" : "qu\t\r");
        int deadline = time()+5;
        while (child->status() != 2 && time() < deadline) sleep(0.01);
        check(child->status() == 2 && child->wait() == 0, "Terminal session quits cleanly");
        check(equal(terminal_settings(), original_settings),
              "Normal quit restores the original terminal attributes");
    }

    //! Ctrl-C must leave neither alternate-screen scrolling nor raw input active.
    void interrupt(string output)
    {
        child->kill(signum("SIGINT"));
        int deadline = time()+5;
        while (child->status() != 2 && time() < deadline) {
            if (master->peek(0.1) > 0) output += master->read(65536, 1);
        }
        check(child->status() == 2, "Ctrl-C exits the terminal session");
        check(child->wait() == 130, "Ctrl-C exits with the conventional interrupt status");
        while (master->peek(0.1) > 0) output += master->read(65536, 1);
        foreach (({47, 1047, 1049}), int mode) {
            int entered = search(output, sprintf("\033[?%dh", mode));
            if (entered >= 0)
                check(search(output, sprintf("\033[?%dl", mode), entered) >= 0,
                      sprintf("Ctrl-C restores the normal screen and scrolling: %O", output));
        }
        check(equal(terminal_settings(), original_settings),
              sprintf("Ctrl-C restores terminal attributes: before=%O after=%O output=%O",
                      original_settings, terminal_settings(), output));
    }

    //! Release only this test's child and descriptors, including on an assertion failure.
    void close()
    {
        if (child && child->status() != 2) { child->kill(9); child->wait(); }
        if (slave) slave->close();
        if (master) master->close();
    }
}

//! Verify completion, editable in-memory history, and interactive error recovery.
int main()
{
    // Closing a PTY can send HUP to a session-leading test runner, not just its child.
    signal(signum("SIGHUP"), lambda(int number) {});
    Terminal terminal = Terminal();
    mixed failure = catch {
        terminal->interrupt(terminal->receive("solver> "));
    };
    terminal->close();
    if (failure) throw(failure);

    terminal = Terminal("xterm-256color");
    failure = catch {
        terminal->interrupt(terminal->receive("solver> "));
    };
    terminal->close();
    if (failure) throw(failure);

    terminal = Terminal();
    failure = catch {
        terminal->receive("solver> ");
        terminal->finish(1);
    };
    terminal->close();
    if (failure) throw(failure);

    terminal = Terminal();
    failure = catch {
        terminal->receive("solver> ");
        check(has_value(terminal->command("he\t", "Commands:"), "load FILE"),
              "Tab completes commands in a real terminal");
        terminal->command("load tests/fixtures/cl\t equations.txt",
                          "Loaded tests/fixtures/cli equations.txt.");
        terminal->send("load tests/fixtures/cli_\t");
        check(has_value(terminal->receive("cli_inconsistent.txt", 1), "cli_invalid.txt"),
              "Ambiguous filenames are listed without executing a command");
        terminal->command("\025lo\t\"tests/fi\tcli eq\t",
                          "Loaded tests/fixtures/cli equations.txt.");
        check(has_value(terminal->command("solve x", "x = 10"), "x = 10"),
              "Directory and quoted space-containing filename completion load the file");
        check(has_value(terminal->command("\033[A", "x = 10"), "x = 10"),
              "Up recalls an entered command");
        terminal->command("debug on", "Debug on.");
        check(has_value(terminal->command("debug off\033[A\033[B", "Debug off."),
                        "Debug off."), "Down restores the edited draft");
        terminal->command("load tests/fixtures/cli_invalid.txt", "syntax_error");
        check(has_value(terminal->command("solve x", "x = 10"), "x = 10"),
              "Interactive load errors preserve the previous system and session");
        terminal->send("n=3\r");
        terminal->receive("solver> ");
        terminal->command("solve n", "n = 3");
        terminal->command("broken=(", "syntax_error");
        check(has_value(terminal->command("solve n", "n = 3"), "n = 3"),
              "Invalid interactive equations do not erase accepted constraints");
        terminal->send("load = 2\r");
        terminal->receive("solver> ");
        terminal->command("solve load", "load = 2");
        terminal->command("load tests/fixtures/cli[1]=\t",
                          "Loaded tests/fixtures/cli[1]=equations.txt.");
        check(has_value(terminal->command("solve x", "x = 11"), "x = 11"),
              "Filename completion treats glob characters and equals signs literally");
        terminal->command("load tests/fixtures/cli_zero_divisor.txt",
                          "Loaded tests/fixtures/cli_zero_divisor.txt.");
        terminal->command("debug on", "Debug on.");
        check(!has_value(terminal->command("solve x", "division_by_zero"), "resolved "),
              "Interactive solver errors do not publish provisional traces");
        check(has_value(terminal->command("solve x,missing", "Unknown variable: missing."),
                        "division_by_zero"),
              "Interactive target lists continue after recoverable solver errors");
        terminal->command("debug off", "Debug off.");
        terminal->command("nonesuch", "Unknown command: nonesuch");
        terminal->finish();
    };
    terminal->close();
    if (failure) throw(failure);

    terminal = Terminal();
    failure = catch {
        terminal->receive("solver> ");
        terminal->send("\033[A\r");
        string output = terminal->receive("solver> ");
        check(!has_value(output, "Loaded ") && !has_value(output, "Commands:") &&
              !has_value(output, "Unknown command"), "New sessions start with empty history");
        terminal->command("cl\t", "Cleared all equations.");
        terminal->send("x=2\r");
        terminal->receive("solver> ");
        terminal->send("y=x+1\r");
        terminal->receive("solver> ");
        check(has_value(terminal->command("li\t", "2: y=x+1"), "1: x=2"),
              "List completion exposes stable equation IDs in the terminal");
        terminal->command("solve y", "y = 3");
        terminal->command("rep\t1 x=5", "Replaced equation 1.");
        terminal->command("solve y", "y = 6");
        terminal->command("replace 1 broken=(", "syntax_error");
        terminal->command("replace 99 x=7", "Unknown equation ID: 99.");
        check(has_value(terminal->command("list", "2: y=x+1"), "1: x=5"),
              "Invalid replacements preserve equations and stable IDs");
        terminal->command("solve y", "y = 6");
        terminal->command("rem\t1", "Removed equation 1.");
        terminal->command("solve y", "y is underdetermined.");
        terminal->command("rem\t2", "Removed equation 2.");
        terminal->command("solve y", "No equations loaded.");
        terminal->send("z=7\r");
        terminal->receive("solver> ");
        check(has_value(terminal->command("list", "3: z=7"), "3: z=7"),
              "Removed IDs and failed replacements do not consume or reuse new IDs");
        terminal->command("cl\t", "Cleared all equations.");
        terminal->command("list", "No equations loaded.");
        terminal->finish();
    };
    terminal->close();
    if (failure) throw(failure);

    terminal = Terminal();
    failure = catch {
        terminal->receive("solver> ");
        terminal->command("load tests/fixtures/cli_variables.txt",
                          "Loaded tests/fixtures/cli_variables.txt.");
        terminal->command("solve Al\tha", "Alpha = 2");
        terminal->send("solve Alp\t");
        check(has_value(terminal->receive("Alpine", 1), "Alpha"),
              "Ambiguous variables display matches after common-prefix completion");
        string output = terminal->command("\025solve Alph\t,Be\t,_\t,alph\t", "alpha = 5");
        check(has_value(output, "Alpha = 2") && has_value(output, "Beta = 3") &&
              has_value(output, "_x = 4"),
              "Solve completes comma-separated case-sensitive and underscore names");
        terminal->send("Alph\t=Be\t-1\r");
        terminal->receive("solver> ");
        check(has_value(terminal->command("list Alph\t", "6: Alpha=Beta-1"), "1: Alpha=2"),
              "New equations complete left and right sides; list completes plain names");
        terminal->send("Gamma=(Alph\t+Alpi\t)\r");
        terminal->receive("solver> ");
        terminal->command("solve Gam\t", "Gamma = 5");
        terminal->command("replace 7 Gam\t=Be\t+_x", "Replaced equation 7.");
        terminal->command("solve Gam\t", "Gamma = 7");
        output = terminal->command("solve Gama,Beta\001" + "\006"*8 + "\t", "Beta = 3");
        check(has_value(output, "Gamma = 7"),
              "Completion inside an identifier preserves its suffix and later targets");
        terminal->send("Alpha+hel\t=2\r");
        terminal->receive("solver> ");
        terminal->command("solve hel", "hel = 0");
        terminal->send("Canceled-Canceled=0\r");
        terminal->receive("solver> ");
        terminal->command("solve Canc\t", "Canceled is underdetermined.");
        terminal->command("replace 7 NewName=(", "syntax_error");
        terminal->command("solve New\t", "Unknown variable: New.");
        terminal->command("solve Gam\t", "Gamma = 7");
        terminal->command("remove 5", "Removed equation 5.");
        terminal->command("solve alph\t", "Unknown variable: alph.");
        terminal->command("replace 2 Summit=3", "Replaced equation 2.");
        terminal->command("solve Alpi\t", "Unknown variable: Alpi.");
        terminal->command("solve Summ\t", "Summit = 3");
        terminal->command("load tests/fixtures/cli[1]=equations.txt",
                          "Loaded tests/fixtures/cli[1]=equations.txt.");
        terminal->command("solve Gam\t", "Unknown variable: Gam.");
        terminal->command("clear", "Cleared all equations.");
        terminal->send("Zed=1\r");
        terminal->receive("solver> ");
        check(has_value(terminal->command("solve \t", "Zed = 1"), "Zed = 1"),
              "Completion reflects successful additions, edits, removals, loads and clear");
        output = terminal->command("debug;sol\t Ze\t", "Zed = 1");
        check(has_value(output, "Debug off."),
              "Command and variable completion use the active semicolon statement");
        output = terminal->command("solve Ze;debug\001" + "\006"*8 + "\t", "Debug off.");
        check(has_value(output, "Zed = 1"),
              "Completion before a semicolon preserves subsequent commands");
        terminal->command("debug;new=Ze\t;solve new", "new = 1");
        string prefix = "debug;load \"tests/fixtures/cli;";
        output = terminal->command(prefix + "\";solve y\001" +
                                   "\006"*sizeof(prefix) + "\t", "y = 3");
        check(has_value(output, "Loaded tests/fixtures/cli;equations.txt."),
              "Quoted filename completion preserves literal semicolons and following commands");
        check(has_value(terminal->command("bad=(;solve y", "y = 3"), "syntax_error"),
              "Interactive errors recover before the next semicolon statement");
        terminal->finish();
    };
    terminal->close();
    if (failure) throw(failure);
    done();
}
