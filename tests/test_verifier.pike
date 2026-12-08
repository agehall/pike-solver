#pike 8.0
inherit "TestSupport.pike";

//! Validate the independent reference with hand-derived results and the frozen oracle.
int main()
{
    string root = combine_path(dirname(__FILE__), "..");
    object verifier = compile_file(combine_path(root, "tests/verify_corpus.pike"))();
    mapping result = verifier->reference("x=(y+z)/2\ny=-1\nz=0");
    check(result->consistent == Val.true && result->rank == 3 &&
          equal(result->values, (["x":({"-1","2"}), "y":({"-1","1"}), "z":({"0","1"})])),
          "Independent integer elimination and fractions produce exact negative halves");
    result = verifier->reference("x=y+3\r\nx=10\r\n");
    check(result->equations == 2 && result->rank == 2 &&
          equal(result->values, (["x":({"10","1"}), "y":({"7","1"})])),
          "Repeated left sides retain constraints and solve backwards across CRLF");
    result = verifier->reference("x=(y+y)/2\nz=x+1\n_x=_x+0");
    check(result->consistent == Val.true && result->rank == 2 &&
          equal(result->values, (["x":Val.null, "y":Val.null, "z":Val.null, "_x":Val.null])),
          "Free dependence and canceled lexical identifiers remain underdetermined");
    result = verifier->reference("x=1\nx=2\ny=7");
    check(result->consistent == Val.false && result->rank == 2 &&
          equal(result->values, (["x":Val.null, "y":Val.null])),
          "A contradiction invalidates unique expectations in disconnected groups");
    result = verifier->reference("x=100000000000000000000000000000000000000003\ny=x+2");
    check(equal(result->values->y, ({"100000000000000000000000000000000000000005","1"})),
          "The independent reference retains integers beyond machine word size");
    result = verifier->reference("a=(x+y)/2\na=1\nz=(x+y)/2");
    check(result->rank == 3 &&
          equal(result->values, (["a":({"1","1"}), "z":({"1","1"}),
                                 "x":Val.null, "y":Val.null])),
          "Canceling free-variable coefficients exposes unique values in an infinite system");
    result = verifier->reference("x=0008\ny=x-0002");
    check(equal(result->values, (["x":({"8","1"}), "y":({"6","1"})])),
          "Corpus integer literals remain decimal even with leading zeroes");
    foreach (({"x=1; y=2", "x=x*x", "x=1\n\n", "x=1.5", "x=+1", "x=1\nsolve x",
               "x=(y+z)/3", "x=1=2", "x=1\n\200=2"}), string invalid) {
        mixed failure = catch { verifier->reference(invalid); };
        check(!!failure, "The corpus reference rejects unsupported data instead of evaluating it");
    }
    string corpus = Stdio.read_file(combine_path(root, "equations.txt"));
    string fixture = Stdio.read_file(combine_path(root, "tests/fixtures/corpus.json"));
    check(equal(verifier->reference(corpus), Standards.JSON.decode(fixture)),
          "Every recomputed corpus value, classification, rank and checksum matches the frozen oracle");

    string temporary = combine_path(getenv("TMPDIR") || getenv("TEMP") || getenv("TMP") || getcwd(),
        "linear-equations-verifier-test." + String.string2hex(Crypto.Random.random_string(12)));
    if (!mkdir(temporary, 0700)) error("Cannot create verifier test directory.\n");
    mixed failure = catch {
        string tests = combine_path(temporary, "tests");
        if (!Stdio.mkdirhier(combine_path(tests, "fixtures")) ||
            !Stdio.cp(combine_path(root, "tests/verify_corpus.pike"),
                      combine_path(tests, "verify_corpus.pike")) ||
            !Stdio.write_file(combine_path(temporary, "equations.txt"), corpus))
            error("Cannot create the isolated reference fixture.\n");
        string output = combine_path(tests, "fixtures/corpus.json");
        if (!Stdio.write_file(output, "{}\n")) error("Cannot seed a mismatching fixture.\n");
        string pike = Process.search_path(master()->_pike_file_name);
        array(string) command = ({pike, combine_path(tests, "verify_corpus.pike")});
        mapping(string:string) environment = getenv() + (["PATH":temporary, "PIKE_MODULE_PATH":""]);
        mapping options = (["cwd":temporary, "env":environment]);
        mapping checked = Process.run(command + ({"--check"}), options);
        check(checked->exitcode == 1 && has_value(checked->stderr, "fixture disagrees") &&
              Stdio.read_file(output) == "{}\n", "Check mode reports disagreement without changing expectations");
        mapping written = Process.run(command + ({"--write"}), options);
        check(written->exitcode == 0 && !sizeof(written->stderr) &&
              equal(Standards.JSON.decode(Stdio.read_file(output)), Standards.JSON.decode(fixture)),
              "Explicit regeneration reproduces the oracle using Pike alone, without solver modules");
        string regenerated = Stdio.read_file(output);
        written = Process.run(command + ({"--write"}), options);
        check(written->exitcode == 0 && !sizeof(written->stderr) &&
              Stdio.read_file(output) == regenerated, "Regenerated fixtures have deterministic JSON ordering");
        checked = Process.run(command + ({"--check"}), options);
        check(checked->exitcode == 0 && !sizeof(checked->stderr) &&
              checked->stdout == "1606 equations, 1816 variables, rank 1606, consistent=True, "
                                 "1222 unique, 594 undetermined\n",
              "Standalone check succeeds with the original summary and no external tools");
        mapping invalid = Process.run(command + ({"--check", "--write"}), options);
        check(invalid->exitcode == 2, "Check and regeneration modes remain mutually exclusive");
    };
    if (!Stdio.recursive_rm(temporary)) error("Cannot remove verifier test directory %s\n", temporary);
    if (failure) throw(failure);
    done();
}
