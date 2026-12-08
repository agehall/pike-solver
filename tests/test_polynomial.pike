#pike 8.0
inherit "TestSupport.pike";

//! Validate every defining coefficient and index, not approximate root evaluations.
void expect_roots(string text, string name, array(int) coefficients)
{
    LinearEquations.SolveResult result = LinearEquations.parse(text)->solve(name);
    check(result->status == LinearEquations.MULTIPLE &&
          sizeof(result->values) == sizeof(coefficients)-1,
          "Every distinct algebraic root is returned");
    foreach (result->values; int i; LinearEquations.SolveResult.ExactValue value) {
        check(Program.inherits(object_program(value), LinearEquations.AlgebraicRoot),
              "Expected an exact algebraic-root definition");
        LinearEquations.AlgebraicRoot root = value;
        check(equal(root->coefficients, coefficients) && root->root_index == i,
              "Canonical polynomial and deterministic root index");
    }
}

//! Check result isolation, target-local cache replay, and confirmed unique traces.
void query_reuse()
{
    LinearEquations.System system = LinearEquations.parse("x*x=2");
    LinearEquations.SolveResult first = system->solve("x");
    first->values[0]->coefficients[0] = 999;
    first->values[0]->root_index = 99;
    first->values += ({LinearEquations.Rational(7, 1)});
    first->status = LinearEquations.INCONSISTENT;
    LinearEquations.SolveResult again = system->solve("x");
    check(again->status == LinearEquations.MULTIPLE && sizeof(again->values) == 2 &&
          equal(again->values[0]->coefficients, ({-2, 0, 1})) &&
          again->values[0]->root_index == 0, "Finite values and arrays are detached");
    system = LinearEquations.parse("x*x=1\ny=x*x");
    array(string) events = ({});
    function(string, LinearEquations.Rational:void) observe =
        lambda(string name, LinearEquations.Rational value) {
            events += ({name + "=" + value->format()});
        };
    check(system->solve("x", observe)->status == LinearEquations.MULTIPLE &&
          !sizeof(events), "Alternative roots are never confirmed resolutions");
    check(system->solve("y", observe)->value->numerator == 1 &&
          equal(events, ({"y=1"})), "Elimination confirms a unique target in a family");
    events = ({});
    system->solve("y", observe);
    check(equal(events, ({"y=1"})), "Cached polynomial trace replay");
    events = ({});
    system->solve("x", observe);
    check(!sizeof(events), "Other cached targets retain their own discovery sequence");
    check(system->solve("missing", observe)->status == LinearEquations.UNKNOWN_VARIABLE &&
          !sizeof(events), "Unknown names precede polynomial work");
    LinearEquations.parse("x=1\ny*y=0\ny*y=1")->solve("x", observe);
    check(!sizeof(events), "Disconnected polynomial contradiction suppresses all events");
    Error.Generic stopped = Error.Generic("Stopped.\n");
    mixed failure = catch {
        system->solve("y", lambda(string name, LinearEquations.Rational value) {
            throw(stopped);
        });
    };
    check(failure == stopped && system->solve("y")->value->numerator == 1,
          "Observer failure does not invalidate completed elimination");
}

//! Exercise exact complex target projections, including positive-dimensional ones.
int main()
{
    expect_multiple("x*x+x=12", "x", ({"-4", "3"}));
    LinearEquations.SolveResult rational = LinearEquations.parse("x*x+x=12")->solve("x");
    check(rational->values[0]->numerator == -4 &&
          rational->values[0]->denominator == 1 &&
          rational->values[1]->numerator == 3 &&
          rational->values[1]->denominator == 1, "Rational alternatives stay rational");
    expect_multiple("x*x=2", "x", ({"-sqrt(2)", "sqrt(2)"}));
    expect_multiple("x*x+1=0", "x", ({"-i", "i"}));
    expect_multiple("x*x+2*x+2=0", "x", ({"-1 - i", "-1 + i"}));
    expect_multiple("4*x*x+1=0", "x", ({"-1/2*i", "1/2*i"}));
    expect_multiple("x*x+x/2-3/2=0", "x", ({"-3/2", "1"}));
    expect_roots("2*x*x=1", "x", ({-1, 0, 2}));
    expect_roots("(x*x-2)*(x*x-2)=0", "x", ({-2, 0, 1}));
    expect_roots("x*x*x*x*x-x+1=0", "x", ({1, -1, 0, 0, 0, 1}));
    expect_multiple("(x*x-1)*(x*x-1)=0", "x", ({"-1", "1"}));
    expect_value("x*x-2*x+1=0", "x", 1, 1);
    expect_value("x*x*x=0", "x", 0, 1);
    foreach (({"x+y=5\nx*y=6", "x*y=6\nx+y=5"}), string equations) {
        expect_multiple(equations, "x", ({"2", "3"}));
        expect_multiple(equations, "y", ({"2", "3"}));
    }
    // These require nontrivial S-polynomial reductions, not only substitution.
    foreach (({"x*y=1\ny*y=1", "y*y=1\nx*y=1"}), string equations) {
        expect_multiple(equations, "x", ({"-1", "1"}));
        expect_multiple(equations, "y", ({"-1", "1"}));
    }
    expect_status("x*y=1\ny*z=1\nx+z=0", "x", LinearEquations.INCONSISTENT);
    expect_roots("x*x=y\ny*y=x+1", "x", ({-1, -1, 0, 0, 1}));
    expect_multiple("x*x=1\ny-y=0", "x", ({"-1", "1"}));
    expect_status("x*x=1\ny-y=0", "y", LinearEquations.UNDERDETERMINED);
    expect_value("x*x=0\nx*y=0", "x", 0, 1);
    expect_status("x*x=0\nx*y=0", "y", LinearEquations.UNDERDETERMINED);
    expect_value("x=y\ny*y=0", "x", 0, 1);
    expect_value("x=y\ny*y=0", "y", 0, 1);
    expect_status("x*y=1", "x", LinearEquations.UNDERDETERMINED);
    expect_status("x*y=1", "y", LinearEquations.UNDERDETERMINED);
    expect_status("x*x+y*y=0", "x", LinearEquations.UNDERDETERMINED);
    expect_value("x*x=1\nz=x*x\ny-y=0", "z", 1, 1);
    expect_status("x*x=1\nz=x*x\ny-y=0", "y", LinearEquations.UNDERDETERMINED);
    expect_roots("x*x+y*y=1\nx*y=0", "x", ({0, -1, 0, 1}));
    expect_status("x*y=0\nx*y=1", "x", LinearEquations.INCONSISTENT);
    expect_status("x*x=0\nx*x=1", "x", LinearEquations.INCONSISTENT);
    expect_value("i=7\nx*x+1=0", "i", 7, 1);
    expect_multiple("i=7\nx*x+1=0", "x", ({"-i", "i"}));

    expect_value("x*x=1\ny=1/(x-1)", "x", -1, 1);
    expect_value("x*x=1\ny=1/(x-1)", "y", -1, 2);
    expect_status("x*x=1\ny=1/(x*x-1)", "x", LinearEquations.INCONSISTENT);
    expect_value("(x*x-1)/(x-1)=0", "x", -1, 1);
    expect_status("x/x=1", "x", LinearEquations.UNDERDETERMINED);
    expect_value("x*x/x=1", "x", 1, 1);
    expect_status("x*x/x=0", "x", LinearEquations.INCONSISTENT);
    expect_status("1/(1/x)=x", "x", LinearEquations.UNDERDETERMINED);
    expect_value("x=0*(1/y)", "x", 0, 1);
    expect_status("x=0*(1/y)", "y", LinearEquations.UNDERDETERMINED);
    expect_status("0*(1/x)=0\nx*x=0", "x", LinearEquations.INCONSISTENT);
    expect_value("x*x=1\ny=(1/(x-1))*0", "x", -1, 1);
    expect_value("x*x=1\ny=(1/(x-1))*0", "y", 0, 1);
    expect_value("x/(y/y)=1", "x", 1, 1);
    expect_solve_error("x/y=3\ny=0", "x", "division_by_zero", 1, 2);
    expect_solve_error("x=0*(1/y)\ny=0", "x", "division_by_zero", 1, 7);
    query_reuse();
    done();
}
