#pike 8.0
inherit "TestSupport.pike";

//! Verify first discoveries, original dependency groups, and completed-cache reuse.
void staged_traces()
{
    LinearEquations.System system = LinearEquations.parse(
        "x/y=3\ny*z=4\nz=2\nunrelated=99");
    array(string) events = ({});
    function(string, LinearEquations.Rational:void) observe =
        lambda(string name, LinearEquations.Rational value) {
            events += ({sprintf("%s=%d/%d", name, value->numerator, value->denominator)});
            value->numerator = 999;
        };
    LinearEquations.SolveResult result = system->solve("x", observe);
    array(string) expected = ({"z=2/1", "y=2/1", "x=6/1"});
    check(result->value->numerator == 6 && equal(events, expected),
          "Stage discovery order, group filtering, and detached observer values");
    result->value->numerator = 88;
    events = ({});
    check(system->solve("z", observe)->value->numerator == 2 &&
          equal(events, expected), "Other targets replay the completed group trace");
    check(system->solve("x")->value->numerator == 6, "Staged results are detached");

    events = ({});
    LinearEquations.parse("x*y=0\ny=0")->solve("x", observe);
    check(equal(events, ({"y=0/1"})), "Zero factor validates a free target's group");
    events = ({});
    LinearEquations.parse("x/(y-y+z)=2\nz=3")->solve("y", observe);
    check(!sizeof(events), "Canceled names stay known without acquiring dependencies");

    events = ({});
    result = LinearEquations.parse("x*y=6\ny=2\nx=4")->solve("x", observe);
    check(result->status == LinearEquations.INCONSISTENT && !sizeof(events),
          "A contradiction found after substitution suppresses all discoveries");
    foreach (({"x=1\ny/z=2\nz=0"}), string equations) {
        LinearEquations.System failed = LinearEquations.parse(equations);
        for (int attempt = 0; attempt < 2; attempt++) {
            mixed failure = catch { failed->solve("x", observe); };
            check_error(failure, "division_by_zero", 2);
            check(!sizeof(events), "Failed queries never cache or emit provisional values");
        }
    }

    Error.Generic stopped = Error.Generic("Observer stopped.\n");
    mixed failure = catch {
        system->solve("x", lambda(string name, LinearEquations.Rational value) {
            throw(stopped);
        });
    };
    check(failure == stopped && system->solve("x")->value->numerator == 6,
          "Observer exceptions preserve the completed staged cache");
}

//! Exercise exact substitution without inferring free values or clearing domains.
int main()
{
    staged_traces();
    expect_value("x*y=6\ny=2", "x", 3, 1);
    expect_value("x*y=1\ny=3/2", "x", 2, 3);
    foreach (({"x*y=6\ny*z=4\nz=2", "z=2\ny*z=4\nx*y=6"}), string text)
        expect_value(text, "x", 3, 1);
    expect_value("x*y+z=7\nx*y-z=5\ny=2", "x", 3, 1);
    expect_value("x*y+z=7\nx*y-z=5\ny=2", "z", 1, 1);
    expect_value("x*y+x=3\ny=0", "x", 3, 1);
    expect_status("x*y=0\ny=0", "x", LinearEquations.UNDERDETERMINED);
    expect_status("x*y=1\ny=0", "x", LinearEquations.INCONSISTENT);
    expect_value("x*x=4\nx=-2", "x", -2, 1);
    expect_status("x*x=4\nx=3", "x", LinearEquations.INCONSISTENT);
    expect_status("x=1\ny*y=3\ny=2", "x", LinearEquations.INCONSISTENT);
    // A proven contradiction takes precedence over stalled nonlinear constraints.
    expect_status("x*x=2\nz=1\nz=2", "x", LinearEquations.INCONSISTENT);
    expect_status("x*x=2\ny*z=1\nz=0", "x", LinearEquations.INCONSISTENT);
    expect_status("x/y=1\nz=1\nz=2", "x", LinearEquations.INCONSISTENT);

    expect_value("x/y=3\ny=2", "x", 6, 1);
    expect_value("x/y=3\ny*z=4\nz=2", "x", 6, 1);
    expect_value("x/y=3\ny=z+1\nz=1", "x", 6, 1);
    expect_value("x=1/y\ny=2", "x", 1, 2);
    expect_value("x=1/(1/y)\ny=2", "x", 2, 1);
    expect_value("x/(1/y)=3\ny=2", "x", 3, 2);
    expect_value("x/y=x/y+x-3\ny=2", "x", 3, 1);
    expect_value("x/(y*y-3)=2\ny=2", "x", 2, 1);
    expect_value("x/(y-y+z)=2\nz=3", "x", 6, 1);
    expect_value("x/x=1\nx=2", "x", 2, 1);
    expect_value("x=0*(1/y)\ny=2", "x", 0, 1);
    // Even a zero numerator or outer product must validate every retained divisor.
    expect_solve_error("x/(y*y-4)=2\ny=2", "x", "division_by_zero", 1, 2);
    expect_solve_error("x/(y*z)=1\ny=0", "x", "division_by_zero", 1, 2);
    expect_solve_error("x=1/(1/y)\ny=0", "x", "division_by_zero", 1, 7);
    expect_solve_error("x=0*(1/y)\ny=0", "x", "division_by_zero", 1, 7);
    expect_solve_error("x/y=3\ny*z=0\nz=2", "x", "division_by_zero", 1, 2);
    expect_solve_error("\n  x / y = 2\n y=0", "x", "division_by_zero", 2, 5);
    expect_solve_error("(x/y)*(y-y)=0\ny=0", "x", "division_by_zero", 1, 3);
    expect_error("x=(1/y)/0", "division_by_zero", 1, 8);

    // The fallback now handles residuals without guessing free values or domains.
    expect_value("x*x=0", "x", 0, 1);
    expect_multiple("x*y=6\nx+y=5", "x", ({"2", "3"}));
    expect_status("x/y=1\nx=0", "x", LinearEquations.INCONSISTENT);
    expect_value("x=x/x", "x", 1, 1);
    expect_value("x=0*(1/y)", "x", 0, 1);
    expect_value("x=1\ny*y=2", "x", 1, 1);
    expect_status("x*y=6", "missing", LinearEquations.UNKNOWN_VARIABLE);
    expect_status("x/y=1\ny=0", "missing", LinearEquations.UNKNOWN_VARIABLE);
    done();
}
