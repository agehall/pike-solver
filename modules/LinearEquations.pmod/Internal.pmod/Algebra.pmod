#pike 8.0
#pragma strict_types

//! A normalized constraint: sum(coefficients[name] * name) = constant.
class LinearRow
{
    //! Nonzero variable coefficients on the left side of the constraint.
    mapping(string:Gmp.mpq) coefficients;
    //! Exact right-hand-side constant.
    Gmp.mpq rhs;
    //! Original equation location, retained for reduction diagnostics.
    int line;
    int column;

    //! Copy the coefficient mapping and retain the exact values and location.
    protected void create(mapping(string:Gmp.mpq) values, Gmp.mpq value, int l, int c)
    {
        coefficients = values + ([]);
        rhs = value;
        line = l; column = c;
    }

    //! Return a row with an independent mapping for destructive elimination.
    LinearRow duplicate() { return LinearRow(coefficients, rhs, line, column); }
}

//! Keys are sorted '*' separated identifiers; the empty key is the constant.
//! Identifiers cannot contain '*', so this encoding is unambiguous.
//! Soft type assertions cover Pike 8's mixed GMP operator declarations.
class Polynomial
{
    //! Canonical monomials with nonzero exact coefficients; no stored zero terms.
    mapping(string:Gmp.mpq) terms;
    protected LinearEquations.Internal.Budget budget;

    //! Adopt a canonical term mapping and the current phase's shared budget.
    //! Internal callers must not subsequently modify the adopted mapping.
    protected void create(mapping(string:Gmp.mpq) values,
                          LinearEquations.Internal.Budget limits)
    {
        terms = values;
        budget = limits;
    }

    //! Merge one coefficient into a working result, enforcing size/work limits.
    //! Zero results are removed so sparsity and constant detection stay reliable.
    protected void accumulate(mapping(string:Gmp.mpq) into, string key,
                              Gmp.mpq value, int line, int column,
                              LinearEquations.Internal.Budget limits)
    {
        limits->spend(1, line, column);
        if (has_index(into, key)) value += into[key];
        limits->coefficient(value, line, column);
        // Cancellation must remove the monomial, not leave a zero-valued entry.
        if (value) into[key] = value;
        else m_delete(into, key);
        limits->check("terms", sizeof(into), line, column);
    }

    //! Return this + sign*other, using sign 1 or -1 without changing either input.
    Polynomial add(Polynomial other, int sign, int line, int column)
    {
        budget->spend(sizeof(terms), line, column);
        mapping(string:Gmp.mpq) out = terms + ([]);
        foreach (other->terms; string key; Gmp.mpq q)
            accumulate(out, key, [object(Gmp.mpq)](q * sign), line, column, budget);
        return Polynomial(out, budget);
    }

    //! Expand a product exactly, combining like terms within the shared budget.
    //! Linearity is deliberately checked later, after the full equality cancels.
    Polynomial multiply(Polynomial other, int line, int column)
    {
        mapping(string:Gmp.mpq) out = ([]);
        // Distribute each left monomial over every right monomial.
        foreach (terms; string left; Gmp.mpq a)
            foreach (other->terms; string right; Gmp.mpq b) {
                array(string) factors = (sizeof(left) ? left / "*" : ({})) +
                                        (sizeof(right) ? right / "*" : ({}));
                budget->check("degree", sizeof(factors), line, column);
                // Sorting gives a*b and b*a the same key before accumulation.
                string key = sort(factors) * "*";
                accumulate(out, key, [object(Gmp.mpq)](a * b), line, column, budget);
            }
        return Polynomial(out, budget);
    }

    //! Whether this polynomial contains no variable terms, including zero.
    int is_constant()
    {
        return !sizeof(terms) || (sizeof(terms) == 1 && has_index(terms, ""));
    }

    //! Whether conversion to a linear row is possible after complete cancellation.
    int is_linear()
    {
        foreach (indices(terms), string key)
            if (has_value(key, '*')) return 0;
        return 1;
    }

    //! Validate a divisor independently of its numerator and return its value.
    //! Zero and nonconstant divisors raise source-located diagnostics.
    Gmp.mpq constant_divisor(int line, int column)
    {
        if (!is_constant())
            throw(LinearEquations.SolverError("nonlinear_expression",
                  "A divisor must simplify to a constant.", line, column));
        if (!sizeof(terms))
            throw(LinearEquations.SolverError("division_by_zero",
                  "The divisor simplifies to zero.", line, column));
        return terms[""];
    }

    //! Divide by a nonzero constant; validate even when the numerator is zero.
    Polynomial divide(Polynomial other, int line, int column)
    {
        Gmp.mpq divisor = other->constant_divisor(line, column);
        // With the divisor validated, division only scales existing coefficients.
        mapping(string:Gmp.mpq) out = ([]);
        foreach (terms; string key; Gmp.mpq q)
            accumulate(out, key, [object(Gmp.mpq)](q / divisor), line, column, budget);
        return Polynomial(out, budget);
    }

    //! Substitute only established values, using the solve attempt's accounting.
    //! Return a new canonical polynomial; never modify the parsed constraint.
    Polynomial substitute(mapping(string:Gmp.mpq) known,
                          LinearEquations.Internal.Budget limits,
                          int line, int column)
    {
        mapping(string:Gmp.mpq) out = ([]);
        foreach (terms; string key; Gmp.mpq coefficient) {
            array(string) remaining = ({});
            limits->coefficient(coefficient, line, column);
            foreach (sizeof(key) ? key / "*" : ({}), string factor) {
                limits->spend(1, line, column);
                if (has_index(known, factor)) {
                    coefficient *= known[factor];
                    limits->coefficient(coefficient, line, column);
                    if (!coefficient) break;
                } else remaining += ({factor});
            }
            if (coefficient)
                accumulate(out, remaining * "*", coefficient, line, column, limits);
        }
        return Polynomial(out, limits);
    }

    //! Interpret this fully combined polynomial as an equality to zero.
    //! Move the constant right and reject any surviving higher-degree monomial.
    LinearRow linear_row(int line, int column)
    {
        mapping(string:Gmp.mpq) coefficients = ([]);
        Gmp.mpq rhs = Gmp.mpq(0);
        // Degree is checked here, after both sides have had a chance to cancel.
        foreach (terms; string key; Gmp.mpq q) {
            if (!sizeof(key)) rhs = [object(Gmp.mpq)](-q);
            else if (has_value(key, '*'))
                throw(LinearEquations.SolverError("nonlinear_expression",
                      "The complete equation has a surviving nonlinear term.",
                      line, column));
            else coefficients[key] = q;
        }
        return LinearRow(coefficients, rhs, line, column);
    }
}

//! Check an integer literal's coefficient size before it can cancel or grow.
//! Represent zero with an empty term mapping.
Polynomial number(int value, LinearEquations.Internal.Budget budget, int line, int column)
{
    Gmp.mpq coefficient = Gmp.mpq(value);
    budget->coefficient(coefficient, line, column);
    return Polynomial(value ? ([ "":coefficient ]) : ([]), budget);
}

//! Build a variable with coefficient one; names must not contain '*'.
//! Parsed names are lexer-validated; private inverse names use an impossible NUL.
Polynomial variable(string name, LinearEquations.Internal.Budget budget)
{
    return Polynomial(([ name:Gmp.mpq(1) ]), budget);
}
