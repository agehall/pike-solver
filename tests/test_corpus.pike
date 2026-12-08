#pike 8.0
inherit "TestSupport.pike";

//! Compare every supplied-corpus target against the independent checked oracle.
int main()
{
    string root = combine_path(dirname(__FILE__), "..");
    string text = Stdio.read_file(combine_path(root, "equations.txt"));
    mapping(string:mixed) reference = Standards.JSON.decode(
        Stdio.read_file(combine_path(root, "tests/fixtures/corpus.json")));
    // The oracle is valid only for the exact, unmodified acceptance corpus.
    check(String.string2hex(Crypto.SHA256.hash(text)) == reference->sha256,
          "Supplied corpus must remain unchanged");
    mapping(string:mixed) values = reference->values;
    LinearEquations.System system = LinearEquations.parse(text);
    int unique, undetermined;
    // Query one reusable system so this also exercises whole-corpus cache reuse.
    foreach (sort(indices(values)), string name) {
        LinearEquations.SolveResult result = system->solve(name);
        if (!reference->consistent)
            check(result->status == LinearEquations.INCONSISTENT, "Corpus inconsistency");
        else if (values[name]) {
            array(string) pair = values[name];
            check(result->status == LinearEquations.UNIQUE, "Unique corpus target " + name);
            check(result->value->numerator == (int)pair[0] &&
                  result->value->denominator == (int)pair[1], "Exact corpus value " + name);
            unique++;
        } else {
            check(result->status == LinearEquations.UNDERDETERMINED,
                  "Undetermined corpus target " + name);
            undetermined++;
        }
    }
    write("Corpus: %d unique, %d undetermined\n", unique, undetermined);
    done();
}
