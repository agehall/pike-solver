#pike 8.0

//! Development measurement only; timing is not a pass/fail test threshold.
int main()
{
    // Load input and target names before starting any timing interval.
    string root = combine_path(dirname(__FILE__), "..");
    string text = Stdio.read_file(combine_path(root, "equations.txt"));
    mapping(string:mixed) reference = Standards.JSON.decode(
        Stdio.read_file(combine_path(root, "tests/fixtures/corpus.json")));
    array(string) names = sort(indices(reference->values));
    int start = gethrtime();
    LinearEquations.System system = LinearEquations.parse(text);
    write("Corpus parse: %.3f ms\n", (gethrtime() - start) / 1000.0);
    start = gethrtime();
    // The first known-name query performs the lazy whole-system reduction.
    system->solve(names[0]);
    write("Whole-system reduction: %.3f ms\n", (gethrtime() - start) / 1000.0);
    start = gethrtime();
    // All subsequent queries measure cached classification and snapshot creation.
    foreach (names, string name) system->solve(name);
    write("Cached sweep (%d queries): %.3f ms\n",
          sizeof(names), (gethrtime() - start) / 1000.0);
    // Independent binomials force 4096 terms before the two sides cancel.
    array(string) factors = ({});
    for (int i = 0; i < 12; i++) factors += ({sprintf("(a%d+b%d)", i, i)});
    string product = factors * "*";
    start = gethrtime();
    LinearEquations.parse(product + "=" + product);
    write("4096-term expansion and cancellation: %.3f ms\n",
          (gethrtime() - start) / 1000.0);
}
