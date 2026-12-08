#pike 8.0
#pragma strict_types

//! Per-phase counters, isolated even when systems share a public budget policy.
protected int work;
protected int depth;
protected LinearEquations.Budget policy;
protected string phase;

//! Start fresh counters for a parse or reduction using the caller's policy.
protected void create(LinearEquations.Budget configured, string operation)
{
    policy = configured;
    phase = operation;
}

//! Delegate a usage observation to the injected policy without intercepting errors.
void check(string resource, int used, int|void line, int|void column)
{
    policy->check(resource, used, phase, line, column);
}

//! Charge nonnegative work to this phase and fail before exceeding its budget.
void spend(int amount, int|void line, int|void column)
{
    work += amount;
    check("work", work, line, column);
}

//! Enter a recursive parsing frame, rejecting excessive nesting at its location.
void enter(int line, int column)
{
    check("depth", ++depth, line, column);
}

//! Release a successfully parsed frame; failed parses discard the whole budget.
void leave() { depth--; }

//! Bound both components of an exact coefficient without floating conversion.
void coefficient(Gmp.mpq value, int line, int column)
{
    check("bits", max(value->num()->size(2), value->den()->size(2)), line, column);
}
