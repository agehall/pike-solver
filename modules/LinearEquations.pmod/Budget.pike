#pike 8.0
#pragma strict_types

//! Reusable resource-limit policy for exact equation parsing and solving.
//!
//! Construct a budget with a mapping of resource names to positive integer
//! limits, then pass it as the second argument to LinearEquations.parse().
//! The returned System retains the same policy for subsequent solve() calls;
//! there is no separate solve-time budget argument.
//!
//! Supported names are "input", "tokens", "token_length", "depth", "terms",
//! "degree", "bits", and "work". Their defaults and units are documented by
//! the MAX_* constants below. Unspecified resources retain their defaults.
//! These limits guard accounted work and intermediate expression growth,
//! not elapsed time or process memory. Raising one limit does not disable
//! the others, so a larger calculation can still exceed another resource.

//! Default input-character limit, checked before tokenization.
constant MAX_INPUT = 1000000;
//! Default token limit, including equation separators and the final end token.
constant MAX_TOKENS = 200000;
//! Default maximum identifier or integer-literal length.
constant MAX_TOKEN_LENGTH = 4096;
//! Default maximum unary/parenthesis frames or retained operator-tree height.
constant MAX_DEPTH = 64;
//! Default terms per polynomial/linear row, and total retained polynomial basis.
constant MAX_TERMS = 4096;
//! Default maximum variable factors per intermediate monomial.
constant MAX_DEGREE = 128;
//! Default maximum bits in a coefficient numerator magnitude or denominator.
constant MAX_BITS = 16384;
//! Default accounted arithmetic/copy work per parse or reduction.
constant MAX_WORK = 2000000;

protected mapping(string:int) maximums = ([
    "input": MAX_INPUT,
    "tokens": MAX_TOKENS,
    "token_length": MAX_TOKEN_LENGTH,
    "depth": MAX_DEPTH,
    "terms": MAX_TERMS,
    "degree": MAX_DEGREE,
    "bits": MAX_BITS,
    "work": MAX_WORK
]);

//! Construct a policy, optionally overriding any subset of the default limits.
//!
//! All supplied values must be positive integers. Unknown resource names,
//! zero limits, and negative limits raise a standard Pike error during
//! construction. Values are copied from the mapping; changing that mapping
//! afterward does not change this policy. Omitting it keeps every default.
//!
//! For example, give parsing and solving more work and nesting headroom while
//! retaining the default input, token, polynomial-growth, and coefficient limits:
//! @code
//! int main()
//! {
//!     LinearEquations.Budget budget =
//!         LinearEquations.Budget((["work":4000000, "depth":96]));
//!     LinearEquations.System system =
//!         LinearEquations.parse("x=3/2", budget);
//!     LinearEquations.SolveResult result = system->solve("x");
//!     write("%s\n", result->value->format()); // Prints 3/2.
//!     return 0;
//! }
//! @endcode
//!
//! Usage counters belong to individual parse and solve attempts, not this
//! object. Reusing the policy does not spend a shared allowance across systems
//! or retries. Within one solve attempt, staged elimination and polynomial
//! solving share cumulative accounting. Completed cached queries do not
//! repeat budget checks; a new polynomial target can require fresh bounded work.
protected void create(mapping(string:int)|void overrides)
{
    foreach (overrides || ([]); string resource; int maximum) {
        if (!has_index(maximums, resource))
            error("Unknown budget resource %O.\n", resource);
        if (maximum <= 0)
            error("Budget limit for %s must be a positive integer.\n", resource);
        maximums[resource] = maximum;
    }
}

//! Return a configured maximum; unknown resource names raise a standard Pike error.
int limit(string resource)
{
    if (!has_index(maximums, resource))
        error("Unknown budget resource %O.\n", resource);
    return maximums[resource];
}

//! Check observed usage during phase "parse" or "solve", throwing resource_limit.
//! Usage equal to the configured maximum is allowed; exceeding it throws a
//! LinearEquations.SolverError with code "resource_limit".
//!
//! For custom accounting or cancellation, inherit LinearEquations.Budget and
//! override this method. Call ::check(resource, used, phase, line, column)
//! from the override to retain the configured numeric limits. Omitting that
//! call makes the override responsible for enforcement. Custom exceptions
//! propagate unchanged. Any state added by a subclass is shared wherever that
//! policy object is reused, unlike the solver-owned usage counters.
//!
//! Checks run at resource-accounting points, not on every query. Cached results
//! and unknown targets do not initiate solve-time checks. Line/column are
//! 1-based when available, otherwise zero.
void check(string resource, int used, string phase,
           int|void line, int|void column)
{
    int maximum = limit(resource);
    if (used > maximum)
        throw(LinearEquations.SolverError("resource_limit",
              sprintf("%s budget exceeded during %s (%d > %d).",
                      resource, phase, used, maximum), line, column));
}
