#pike 8.0
inherit "TestSupport.pike";

//! Build independent binomial factors with exactly 2^factors distinct monomials.
string expanded(int factors)
{
    array(string) terms = ({});
    for (int i = 0; i < factors; i++)
        terms += ({sprintf("(a%d+b%d)", i, i)});
    return terms * "*";
}

//! Caller-owned policy that observes both phases and can cancel a reduction.
class ObservingBudget
{
    inherit LinearEquations.Budget;

    mapping(string:int) calls = ([]);
    int cancel_solving;
    int cancel_after_work;
    Error.Generic cancellation = Error.Generic("Canceled by the caller.\n");

    //! Observe checks and propagate caller cancellation without replacing base limits.
    void check(string resource, int used, string phase,
               int|void line, int|void column)
    {
        calls[phase]++;
        if (phase == "solve" && (cancel_solving ||
            (resource == "work" && cancel_after_work && used > cancel_after_work)))
            throw(cancellation);
        ::check(resource, used, phase, line, column);
    }
}

//! Bound the whole staged attempt rather than granting an allowance per pass.
void staged_budgets()
{
    string equations = "x*y=6\ny=2";
    LinearEquations.System limited = LinearEquations.parse(
        equations, LinearEquations.Budget((["work":10])));
    // Parsing and each individual pass fit; cumulative work fails in pass two.
    for (int attempt = 0; attempt < 2; attempt++)
        check_error(catch { limited->solve("x"); }, "resource_limit", 2, 1);

    ObservingBudget policy = ObservingBudget((["work":32]));
    LinearEquations.System retry = LinearEquations.parse(equations, policy);
    policy->cancel_after_work = 10;
    mixed failure = catch { retry->solve("x"); };
    check(failure == policy->cancellation, "Cancellation after staged progress propagates");
    policy->cancel_after_work = 0;
    check(retry->solve("x")->value->numerator == 3,
          "Retry retains original expressions and gets a fresh cumulative allowance");
    int calls = policy->calls["solve"];
    retry->solve("y");
    check(policy->calls["solve"] == calls, "Completed staged reductions are cached");

    LinearEquations.System growing = LinearEquations.parse(
        "x*y*z=1\ny=4\nz=4", LinearEquations.Budget((["bits":3])));
    check_error(catch { growing->solve("x"); }, "resource_limit", 1, 1);
    // Deferred left-associative trees also need a bound, not just parentheses.
    expect_value("x=1/y" + "+1" * 61 + "\ny=2", "x", 123, 2);
    expect_error("x=1/y" + "+1" * 62, "resource_limit");
}

//! Fail inside polynomial elimination, retry safely, and isolate target caches.
void polynomial_budgets()
{
    string equations = "known=1\nx*y=1\ny*y=1";
    ObservingBudget policy = ObservingBudget();
    LinearEquations.System system = LinearEquations.parse(equations, policy);
    int events;
    function(string, LinearEquations.Rational:void) observe =
        lambda(string name, LinearEquations.Rational value) { events++; };
    policy->cancel_after_work = 100;
    for (int attempt = 0; attempt < 2; attempt++)
        check(catch { system->solve("known", observe); } == policy->cancellation &&
              !events, "Polynomial cancellation never confirms provisional values");
    policy->cancel_after_work = 0;
    check(system->solve("known")->value->numerator == 1,
          "Retry completes after cancellation inside polynomial work");
    int calls = policy->calls["solve"];
    system->solve("known");
    check(policy->calls["solve"] == calls, "Polynomial query cache avoids budget checks");
    policy->cancel_after_work = 100;
    check(catch { system->solve("x"); } == policy->cancellation,
          "Another target has a separately bounded elimination attempt");
    check(system->solve("known")->value->numerator == 1,
          "Failure for a new target preserves earlier completed classifications");
    policy->cancel_after_work = 0;
    check(system->solve("x")->status == LinearEquations.MULTIPLE,
          "Retry of a new target does not reuse a partial elimination");

    mapping(string:string) cases = ([
        "bits":"x*x*x*x=1",
        "degree":"x*x=y\ny*y=x+1",
        "terms":"x*y=1\ny*y=1"
    ]);
    mapping(string:int) limits = (["bits":1, "degree":2, "terms":4]);
    foreach (cases; string resource; string text) {
        LinearEquations.System limited = LinearEquations.parse(
            text, LinearEquations.Budget(([resource:limits[resource]])));
        check_error(catch { limited->solve("x"); }, "resource_limit", 1, 1);
    }
}

//! Verify injected limits, reusable policies, and custom hooks at the public seam.
void injected_budgets()
{
    LinearEquations.Budget deeper = LinearEquations.Budget((["depth":65]));
    check(LinearEquations.parse("x=" + "(" * 64 + "1" + ")" * 64, deeper)
          ->solve("x")->value->numerator == 1, "Caller can raise a default limit");
    check_error(catch {
        LinearEquations.parse("x=1", LinearEquations.Budget((["input":2])));
    }, "resource_limit", 1, 1);
    check_error(catch {
        LinearEquations.parse("8-8+x=1", LinearEquations.Budget((["bits":3])));
    }, "resource_limit", 1, 1);
    LinearEquations.System limited = LinearEquations.parse(
        "a+b=1\na-b=0", LinearEquations.Budget((["bits":1])));
    check_error(catch { limited->solve("a"); }, "resource_limit", 2, 1);

    // Sharing a policy shares hooks, not parsing/reduction consumption counters.
    mapping(string:int) settings = (["work":2]);
    ObservingBudget policy = ObservingBudget(settings);
    settings["work"] = 1;
    check_error(catch { LinearEquations.parse("x=1+1", policy); }, "resource_limit");
    LinearEquations.System first = LinearEquations.parse("x=1", policy);
    LinearEquations.System second = LinearEquations.parse("x=1", policy);
    check(first->solve("x")->value->numerator == 1, "Independent parse/solve work");
    check(second->solve("x")->value->numerator == 1, "Independent system work");
    check(policy->calls["parse"] > 0 && policy->calls["solve"] > 0,
          "The same custom policy observes both phases");
    int calls = policy->calls["solve"];
    first->solve("x");
    check(policy->calls["solve"] == calls, "Cached queries do not consume reduction work");

    // Hook exceptions propagate unchanged; retries start a new reduction allowance.
    ObservingBudget cancellable = ObservingBudget((["work":2]));
    LinearEquations.System retry = LinearEquations.parse("x=1", cancellable);
    cancellable->cancel_solving = 1;
    check(retry->solve("unknown")->status == LinearEquations.UNKNOWN_VARIABLE,
          "Unknown names still bypass reduction and its hooks");
    mixed failure = catch { retry->solve("x"); };
    check(failure == cancellable->cancellation, "Custom failure must propagate unchanged");
    cancellable->cancel_solving = 0;
    check(retry->solve("x")->value->numerator == 1, "Retry after caller cancellation");

    check(!!catch { LinearEquations.Budget((["unknown":1])); },
          "Reject unknown resource names");
    check(!!catch { LinearEquations.Budget((["work":0])); },
          "Reject zero resource limits");
    check(!!catch { LinearEquations.Budget((["depth":-1])); },
          "Reject negative resource limits");
}

//! Exercise structural budget boundaries and parse/solve-time resource failures.
int main()
{
    injected_budgets();
    staged_budgets();
    polynomial_budgets();
    // Successful boundary cases distinguish enforced limits from blanket rejection.
    string maximum = "x=1" + " " * 999997;
    expect_value(maximum, "x", 1, 1);
    expect_error(maximum + " ", "resource_limit", 1, 1);

    string name = "a" * 4096;
    expect_value(name + "=1", name, 1, 1);
    expect_error(name + "a=1", "resource_limit", 1, 1);
    // The innermost literal consumes a frame as well as each surrounding parenthesis.
    expect_value("x=" + "(" * 63 + "1" + ")" * 63, "x", 1, 1);
    expect_error("x=" + "(" * 64 + "1" + ")" * 64, "resource_limit");

    // Large degree and large term count are independent expansion hazards.
    string power = (allocate(128, "x") * "*");
    expect_status(power + "=" + power, "x", LinearEquations.UNDERDETERMINED);
    expect_error(power + "*x=0", "resource_limit");
    string product = expanded(12);
    expect_status(product + "=" + product, "a0", LinearEquations.UNDERDETERMINED);
    expect_error(expanded(13) + "=0", "resource_limit");

    // Construct adjacent bit-size cases without using the solver to derive answers.
    string large = (string)(1 << 8191);
    expect_value("x=" + large + "*" + large + "*2", "x", 1 << 16383, 1);
    expect_error("x=" + large + "*" + large + "*4", "resource_limit");

    // Each line has four tokens; the final END token also counts.
    LinearEquations.parse("x=1\n" * 49999);
    expect_error("x=1\n" * 50000, "resource_limit");
    // Bounded-size equations can still exhaust cumulative arithmetic work.
    expect_error((product + "=" + product + "\n") * 100, "resource_limit");

    string coefficient = (string)(1 << 8193);
    // These input coefficients fit, but eliminating a variable grows them too far.
    LinearEquations.System growing = LinearEquations.parse(
        "a+" + coefficient + "*b=1\na+b/" + coefficient + "=0");
    check(growing->solve("absent")->status == LinearEquations.UNKNOWN_VARIABLE,
          "Unknown names must not initiate an oversized reduction");
    // A failed reduction must not publish a partial cache for the next attempt.
    for (int attempt = 0; attempt < 2; attempt++)
        check_error(catch { growing->solve("a"); }, "resource_limit", 2, 1);
    done();
}
