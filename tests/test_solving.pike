#pike 8.0
inherit "TestSupport.pike";

//! Verify group-scoped confirmed trace order, cache replay, and observer isolation.
void resolution_traces()
{
    LinearEquations.System system = LinearEquations.parse("x=y+3\nx=10\nz=99");
    array(string) events = ({});
    function(string, LinearEquations.Rational:void) observe =
        lambda(string name, LinearEquations.Rational value) {
            events += ({sprintf("%s=%d/%d", name, value->numerator, value->denominator)});
            value->numerator = 999;
        };
    LinearEquations.SolveResult result = system->solve("x", observe);
    check(equal(events, ({"y=7/1", "x=10/1"})), "Trace order and group filtering");
    check(result->value->numerator == 10, "Observer values are detached");
    events = ({});
    system->solve("x", observe);
    check(equal(events, ({"y=7/1", "x=10/1"})), "Cached trace replays discovery order");
    events = ({});
    system->solve("absent", observe);
    check(!sizeof(events), "Unknown names emit no resolutions");
    LinearEquations.parse("x=1\ny=2\ny=3")->solve("x", observe);
    check(!sizeof(events), "Disconnected contradiction suppresses every resolution");
    result = LinearEquations.parse("x+y=2\nx+y+z=5")->solve("x", observe);
    check(result->status == LinearEquations.UNDERDETERMINED &&
          equal(events, ({"z=3/1"})), "Underdetermined target may have resolved neighbors");
    events = ({});
    LinearEquations.parse("x-x=0")->solve("x", observe);
    check(!sizeof(events), "Canceled-only variable has no resolution events");
    Error.Generic stopped = Error.Generic("Observer stopped.\n");
    mixed failure = catch {
        system->solve("x", lambda(string name, LinearEquations.Rational value) {
            throw(stopped);
        });
    };
    check(failure == stopped, "Observer exceptions propagate unchanged");
    check(system->solve("x")->value->numerator == 10, "Observer failure preserves cache");
}

//! Verify exact elimination, result precedence, and isolation across query reuse.
int main()
{
    resolution_traces();
    // Solve in both directions and retain rational coefficients and answers.
    expect_value("x=y+3\nx=10", "y", 7, 1);
    expect_value("x+y=10\nx-y=2", "x", 6, 1);
    expect_value("x+y=10\nx-y=2", "y", 4, 1);
    string coupled = "6*x+3*y-5*z=-6\n2*x-6*y+5*z=12\n4*x+3*y+5*z=7";
    expect_value(coupled, "x", 1, 2);
    expect_value(coupled, "y", -2, 3);
    expect_value(coupled, "z", 7, 5);
    expect_value("x/2+y/3=1\nx/4-y/3=0", "x", 4, 3);
    expect_value("x/2+y/3=1\nx/4-y/3=0", "y", 1, 1);
    // Unique targets and free targets can coexist inside the same variable group.
    expect_value("x+y=2\nx+y+z=5", "z", 3, 1);
    expect_status("x+y=2\nx+y+z=5", "x", LinearEquations.UNDERDETERMINED);
    expect_value("x=1\n2*x=2", "x", 1, 1);
    expect_status("x=y+1\ny=x-1", "x", LinearEquations.UNDERDETERMINED);
    // Contradictions are global, but absent-name validation takes precedence.
    expect_status("x=1\nx=2", "x", LinearEquations.INCONSISTENT);
    expect_status("x=1\ny=2\ny=3", "x", LinearEquations.INCONSISTENT);
    expect_status("x=1\n0=1", "x", LinearEquations.INCONSISTENT);
    expect_status("x-x=1", "x", LinearEquations.INCONSISTENT);
    expect_status("x=1\nx=2", "z", LinearEquations.UNKNOWN_VARIABLE);
    expect_status("0=0", "x", LinearEquations.UNKNOWN_VARIABLE);
    expect_value("x=1\n0=0", "x", 1, 1);
    // The free terms cancel only after back-substitution through both pivots.
    expect_value("a=b+c\nb=d\nc=-d", "a", 0, 1);
    string text = "a=b+c\nb=d\nc=-d\nz=9/2";
    // Changing equation order or a returned snapshot must not change later queries.
    foreach (({text, "z=9/2\nc=-d\nb=d\na=b+c"}), string equations) {
        LinearEquations.System system = LinearEquations.parse(equations);
        check(system->solve("z")->value->numerator == 9, "Initial query");
        check(system->solve("b")->status == LinearEquations.UNDERDETERMINED,
              "Free-dependent pivot");
        LinearEquations.SolveResult result = system->solve("a");
        result->value->numerator = 99;
        result->status = LinearEquations.INCONSISTENT;
        check(system->solve("a")->value->numerator == 0, "Results are detached");
        check(system->solve("z")->value->denominator == 2, "Repeated query");
    }
    done();
}
