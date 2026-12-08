#pike 8.0
#pragma strict_types
import LinearEquations.Internal.Algebra;

//! Internal immutable expression: normalize eagerly unless a divisor is unknown.
//! A nonzero polynomial object also represents the identically zero polynomial.
Polynomial|int(0..0) polynomial;
//! Retained operator-tree height, bounded separately from parser recursion.
int height = 1;
protected int line, column, operation;
protected this_program|int(0..0) left, right;

//! Store either a normalized polynomial or a deferred binary operation.
//! Internal callers retain ownership without mutating supplied expressions.
protected void create(Polynomial|int(0..0) value, int l, int c,
                      int|void op, this_program|void a, this_program|void b)
{
    polynomial = value;
    line = l; column = c;
    operation = op;
    left = a; right = b;
    if (!value) height = 1 + max(a->height, b->height);
}

//! Normalize an operation when possible; retain every unresolved divisor domain.
//! A known zero divisor fails immediately, even under multiplication by zero.
this_program combine(this_program other, int op,
                     LinearEquations.Internal.Budget budget, int l, int c)
{
    if (polynomial && other->polynomial &&
        (op != '/' || other->polynomial->is_constant())) {
        Polynomial result;
        switch (op) {
        case '+': result = polynomial->add(other->polynomial, 1, l, c); break;
        case '-': result = polynomial->add(other->polynomial, -1, l, c); break;
        case '*': result = polynomial->multiply(other->polynomial, l, c); break;
        case '/': result = polynomial->divide(other->polynomial, l, c); break;
        default: error("Unknown internal expression operator.\n");
        }
        return this_program(result, l, c);
    }
    // Validate a constant divisor even if its numerator is still deferred.
    if (op == '/' && other->polynomial && other->polynomial->is_constant())
        other->polynomial->constant_divisor(l, c);
    budget->check("depth", 1 + max(height, other->height), l, c);
    return this_program(0, l, c, op, this_object(), other);
}

//! Reevaluate with exact known values and one cumulative solve-phase budget.
//! Evaluate both children before outer simplification to preserve divisor checks.
this_program substitute(mapping(string:Gmp.mpq) known,
                        LinearEquations.Internal.Budget budget)
{
    budget->spend(1, line, column);
    if (polynomial)
        return this_program(polynomial->substitute(known, budget, line, column),
                            line, column);
    this_program a = left->substitute(known, budget);
    this_program b = right->substitute(known, budget);
    return a->combine(b, operation, budget, line, column);
}

//! Collect surviving dependencies, including deferred divisors, for trace groups.
multiset(string) variables(LinearEquations.Internal.Budget budget)
{
    budget->spend(1, line, column);
    if (!polynomial) return left->variables(budget) | right->variables(budget);
    multiset(string) names = (<>);
    foreach (indices(polynomial->terms), string key)
        foreach (sizeof(key) ? key / "*" : ({}), string name) {
            budget->spend(1, line, column);
            names[name] = 1;
        }
    return names;
}

//! Compile to guarded polynomial constraints through a caller-owned inverse maker.
//! Both children are visited even if outer cancellation would remove their value.
Polynomial polynomialize(LinearEquations.Internal.Budget budget,
                         function(Polynomial, int, int:Polynomial) inverse)
{
    budget->spend(1, line, column);
    if (polynomial) {
        budget->spend(sizeof(polynomial->terms), line, column);
        return Polynomial(polynomial->terms + ([]), budget);
    }
    Polynomial a = left->polynomialize(budget, inverse);
    Polynomial b = right->polynomialize(budget, inverse);
    switch (operation) {
    case '+': return a->add(b, 1, line, column);
    case '-': return a->add(b, -1, line, column);
    case '*': return a->multiply(b, line, column);
    case '/': return a->multiply(inverse(b, line, column), line, column);
    default: error("Unknown internal expression operator.\n");
    }
}
