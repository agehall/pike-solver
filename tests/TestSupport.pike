#pike 8.0

protected int assertions;

//! Count an assertion and stop the test immediately if its condition is false.
void check(int condition, string description)
{
    assertions++;
    if (!condition) error("Assertion failed: %s\n", description);
}

//! Parse and solve through the public interface, requiring an exact integer pair.
void expect_value(string text, string name, int numerator, int denominator)
{
    LinearEquations.SolveResult result = LinearEquations.parse(text)->solve(name);
    // Validate the outcome before dereferencing its optional rational value.
    check(result->status == LinearEquations.UNIQUE && !sizeof(result->values),
          "Expected unique value for " + name);
    check(result->value->numerator == numerator &&
          result->value->denominator == denominator,
          sprintf("%s should be %d/%d, got %d/%d", name, numerator, denominator,
                  result->value->numerator, result->value->denominator));
}

//! Require a non-unique outcome and verify that it carries no rational object.
void expect_status(string text, string name, LinearEquations.SolveResult.Status status)
{
    LinearEquations.SolveResult result = LinearEquations.parse(text)->solve(name);
    check(result->status == status, "Unexpected query status for " + name);
    check(!result->value && !sizeof(result->values),
          "Non-valued outcomes must not carry exact values");
}

//! Inspect a caught failure's type, stable code, and optional source coordinates.
void check_error(mixed failure, string code, int|void line, int|void column)
{
    // catch can also return zero or an untyped Pike error; rule those out first.
    check(objectp(failure) && Program.inherits(object_program(failure),
          LinearEquations.SolverError), "Expected a typed SolverError");
    check(failure->code == code, "Expected error code " + code);
    if (line) check(failure->line == line, "Unexpected error line");
    if (column) check(failure->column == column, "Unexpected error column");
    check(sizeof(failure->message()) > 0, "Expected a diagnostic message");
}

//! Require parsing to throw the specified diagnostic rather than return a system.
void expect_error(string text, string code, int|void line, int|void column)
{
    check_error(catch { LinearEquations.parse(text); }, code, line, column);
}

//! Require a known-target query to fail rather than misclassify unsupported input.
void expect_solve_error(string text, string name, string code,
                        int|void line, int|void column)
{
    LinearEquations.System system = LinearEquations.parse(text);
    check_error(catch { system->solve(name); }, code, line, column);
}

//! Check a complete finite result, including exact public display and value shape.
void expect_multiple(string text, string name, array(string) expected)
{
    LinearEquations.SolveResult result = LinearEquations.parse(text)->solve(name);
    check(result->status == LinearEquations.MULTIPLE && !result->value,
          "Expected a finite multiple-value result for " + name);
    array(string) actual = ({});
    foreach (result->values, LinearEquations.SolveResult.ExactValue value)
        actual += ({value->format()});
    check(equal(actual, expected), sprintf("Expected %O, got %O", expected, actual));
}

//! Report the completed assertion count after all checks have succeeded.
void done() { write("Passed %d assertions\n", assertions); }
