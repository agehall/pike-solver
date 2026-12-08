#pike 8.0
inherit "TestSupport.pike";

//! Exercise discovery, local module precedence, stream forwarding, and fail-fast exits.
int main()
{
    string root = combine_path(dirname(__FILE__), "..");
    string temporary = combine_path(getenv("TMPDIR") || getenv("TEMP") || getenv("TMP") || getcwd(),
        "linear-equations-runner-test." + String.string2hex(Crypto.Random.random_string(12)));
    if (!mkdir(temporary, 0700)) error("Cannot create runner test directory.\n");
    mixed failure = catch {
        string checkout = combine_path(temporary, "source tree with spaces");
        string tests = combine_path(checkout, "tests");
        string modules = combine_path(checkout, "modules");
        string installed = combine_path(temporary, "other modules");
        if (!Stdio.mkdirhier(tests) || !Stdio.mkdirhier(modules) || !Stdio.mkdirhier(installed) ||
            !Stdio.cp(combine_path(root, "test.pike"), combine_path(checkout, "test.pike")) ||
            !Stdio.write_file(combine_path(modules, "RunnerFixture.pmod"),
                              "constant marker = \"local\";\n") ||
            !Stdio.write_file(combine_path(installed, "RunnerFixture.pmod"),
                              "constant marker = \"wrong\";\n") ||
            !Stdio.mkdirhier(combine_path(tests, "test_directory.pike")) ||
            !Stdio.write_file(combine_path(tests, "helper.pike"), "int main() { return 99; }\n") ||
            !Stdio.write_file(combine_path(tests, "test_b.pike"),
                              "int main() { write(\"second\\n\"); return 0; }\n") ||
            !Stdio.write_file(combine_path(tests, "test_a.pike"),
                              "int main() { if (RunnerFixture.marker != \"local\") return 99;"
                              " write(\"first\\n\"); return 0; }\n"))
            error("Cannot create isolated runner fixtures.\n");
        string pike = Process.search_path(master()->_pike_file_name);
        array(string) command = ({pike, "-M", installed, combine_path(checkout, "test.pike")});
        mapping options = (["cwd":temporary, "env":getenv() + (["PATH":temporary])]);
        mapping run = Process.run(command, options);
        check(run->exitcode == 0 && !sizeof(run->stderr) &&
              run->stdout == "Running test_a.pike\nfirst\nRunning test_b.pike\nsecond\n",
              sprintf("The Pike-only runner discovers regular tests in order and loads local modules "
                      "outside the checkout: %O", run));
        if (!Stdio.write_file(combine_path(tests, "test_a.pike"),
                              "int main() { write(\"failed\\n\");"
                              " werror(\"failure marker\\n\"); return 7; }\n"))
            error("Cannot create a failing test fixture.\n");
        run = Process.run(command, options);
        check(run->exitcode == 7 && run->stdout == "Running test_a.pike\nfailed\n" &&
              run->stderr == "failure marker\n",
              "A failed test forwards both streams, preserves its exit code and skips later tests");
        if (!rm(combine_path(tests, "test_a.pike")) || !rm(combine_path(tests, "test_b.pike")))
            error("Cannot remove the runnable test fixtures.\n");
        run = Process.run(command, options);
        check(run->exitcode == 1 && !sizeof(run->stdout) &&
              has_value(run->stderr, "No Pike tests found."),
              "An empty suite is an explicit failure rather than a successful no-op");
    };
    if (!Stdio.recursive_rm(temporary)) error("Cannot remove runner test directory %s\n", temporary);
    if (failure) throw(failure);
    done();
}
