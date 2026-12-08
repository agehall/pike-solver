#pike 8.0
#pragma strict_types

//! Module release version, also used for PMAR metadata and default archive names.
constant VERSION = "1.0.0";

//! Target has the same exact value in every solution of the consistent system.
constant UNIQUE = .SolveResult.UNIQUE;
//! Known target varies between solutions of the consistent system.
constant UNDERDETERMINED = .SolveResult.UNDERDETERMINED;
//! At least one supplied constraint contradicts the others; no solution exists.
constant INCONSISTENT = .SolveResult.INCONSISTENT;
//! Requested name never appeared in the input, even before cancellation.
constant UNKNOWN_VARIABLE = .SolveResult.UNKNOWN_VARIABLE;
//! Target has finitely many distinct exact values, at least two.
constant MULTIPLE = .SolveResult.MULTIPLE;

//! Parse simultaneous equations as data, using exact rational arithmetic.
//! Separate equations with LF, CRLF, or ';'; empty separators are ignored.
//! The final equation needs no separator. Diagnostics retain physical coordinates.
//! Solving interprets variables over the complex numbers with exact root values.
//! Throws SolverError for invalid syntax, known zero divisors, or resource limits.
//! Retain nonlinear constraints and variable divisors for staged solve-time checks.
//! Each call returns an independent System; parsing performs no file access.
//! An optional Budget policy controls both phases with independent usage counters.
.System parse(string text, .Budget|void budget)
{
    .Budget policy = budget || .Budget();
    return .System(.Internal.Parser(policy)->parse(text), policy);
}
