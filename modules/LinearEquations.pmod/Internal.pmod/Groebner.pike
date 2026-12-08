#pike 8.0
#pragma strict_types
import LinearEquations.Internal.Algebra;

//! An S-polynomial, or zero when the product criterion makes it unnecessary.
typedef Polynomial|int(0..0) OptionalPolynomial;
//! Exact lexicographic basis computation over Q, interpreted over complex points.
int inconsistent;
protected array(Polynomial) basis = ({});
protected array(string) leaders = ({});
protected array(string) variables;
protected mapping(string:int) positions = ([]);
protected mapping(string:array(int)) exponent_cache = ([]);
protected LinearEquations.Internal.Budget budget;
protected string target;
protected int line, column, retained_terms;

//! Decode a canonical monomial once, charging storage proportional to ring size.
protected array(int) exponents(string key)
{
    if (has_index(exponent_cache, key)) return exponent_cache[key];
    budget->spend(sizeof(variables), line, column);
    array(int) powers = allocate(sizeof(variables));
    foreach (sizeof(key) ? key / "*" : ({}), string name) powers[positions[name]]++;
    exponent_cache[key] = powers;
    return powers;
}

//! Compare monomials in lexicographic order, with the target eliminated last.
protected int greater(string a, string b)
{
    array(int) left = exponents(a), right = exponents(b);
    budget->spend(sizeof(variables), line, column);
    foreach (left; int i; int power)
        if (power != right[i]) return power > right[i];
    return 0;
}

//! Select a nonzero polynomial's leading monomial deterministically.
protected string leading(Polynomial polynomial)
{
    string result = "";
    int first = 1;
    foreach (indices(polynomial->terms), string key) {
        budget->spend(1, line, column);
        if (first || greater(key, result)) { result = key; first = 0; }
    }
    return result;
}

//! Encode exponents using the shared polynomial monomial convention.
protected string monomial(array(int) powers)
{
    array(string) factors = ({});
    foreach (powers; int i; int power)
        factors += allocate(power, variables[i]);
    budget->spend(sizeof(powers) + sizeof(factors), line, column);
    budget->check("degree", sizeof(factors), line, column);
    return sort(factors) * "*";
}

//! Return a/b as a monomial, or zero when b does not divide a.
protected string|int(0..0) quotient(string a, string b)
{
    array(int) left = exponents(a), right = exponents(b), difference = ({});
    budget->spend(sizeof(variables), line, column);
    foreach (left; int i; int power) {
        if (power < right[i]) return 0;
        difference += ({power-right[i]});
    }
    return monomial(difference);
}

//! Multiply by one exact monomial through the existing guarded algebra.
protected Polynomial scale(Polynomial polynomial, string key, Gmp.mpq factor)
{
    return polynomial->multiply(Polynomial(([key:factor]), budget), line, column);
}

//! Compute a normal form by canceling leading terms against the current basis.
//! Unreducible terms move to the remainder; each step strictly lowers the leader.
protected Polynomial normal_form(Polynomial polynomial)
{
    Polynomial remainder = Polynomial(([]), budget);
    while (sizeof(polynomial->terms)) {
        string key = leading(polynomial);
        Gmp.mpq factor = polynomial->terms[key];
        int reduced;
        foreach (basis; int i; Polynomial divisor) {
            budget->spend(1, line, column);
            string|int(0..0) ratio = quotient(key, leaders[i]);
            if (stringp(ratio)) {
                polynomial = polynomial->add(scale(divisor, ratio, factor),
                                               -1, line, column);
                reduced = 1;
                break;
            }
        }
        if (!reduced) {
            Polynomial term = Polynomial(([key:factor]), budget);
            remainder = remainder->add(term, 1, line, column);
            polynomial = polynomial->add(term, -1, line, column);
        }
    }
    return remainder;
}

//! Normalize and retain a nonzero remainder, or recognize the unit ideal.
protected void append(Polynomial polynomial)
{
    if (!sizeof(polynomial->terms)) return;
    if (polynomial->is_constant()) { inconsistent = 1; return; }
    string key = leading(polynomial);
    polynomial = polynomial->divide(
        Polynomial((["":polynomial->terms[key]]), budget), line, column);
    retained_terms += sizeof(polynomial->terms);
    budget->check("terms", retained_terms, line, column);
    basis += ({polynomial});
    leaders += ({key});
}

//! Form an S-polynomial; coprime leaders need no pair reduction.
protected OptionalPolynomial pair(int i, int j)
{
    array(int) a = exponents(leaders[i]), b = exponents(leaders[j]);
    array(int) left = ({}), right = ({});
    int shared;
    budget->spend(sizeof(variables), line, column);
    foreach (a; int k; int power) {
        if (power && b[k]) shared = 1;
        int common = max(power, b[k]);
        left += ({common-power});
        right += ({common-b[k]});
    }
    // Buchberger's product criterion: coprime leading monomials reduce to zero.
    if (!shared) return 0;
    Polynomial f = scale(basis[i], monomial(left), Gmp.mpq(1));
    Polynomial g = scale(basis[j], monomial(right), Gmp.mpq(1));
    return f->add(g, -1, line, column);
}

//! Build a complete basis or throw resource_limit; never publish partial proofs.
//! The last ring variable is the only one retained by target elimination.
protected void create(array(Polynomial) source, string requested,
                      LinearEquations.Internal.Budget limits, int l, int c)
{
    budget = limits;
    target = requested;
    line = l; column = c;
    multiset(string) names = (<>);
    foreach (source, Polynomial polynomial)
        foreach (indices(polynomial->terms), string key)
            foreach (sizeof(key) ? key / "*" : ({}), string name) {
                budget->spend(1, line, column);
                names[name] = 1;
            }
    names[target] = 0;
    variables = sort(indices(names)) + ({target});
    foreach (variables; int i; string name) positions[name] = i;
    foreach (source, Polynomial polynomial) {
        append(normal_form(polynomial));
        if (inconsistent) return;
    }
    // Appended remainders introduce new pairs, visited by the expanding outer loop.
    for (int j = 0; j < sizeof(basis); j++)
        for (int i = 0; i < j; i++) {
            budget->spend(1, line, column);
            OptionalPolynomial s = pair(i, j);
            if (s) append(normal_form(s));
            if (inconsistent) return;
        }
}

//! Return a generator of the target elimination ideal, or zero for infinite image.
//! A finite projection is closed; an infinite projection need not be all of C.
array(Gmp.mpq)|int(0..0) target_polynomial()
{
    array(Gmp.mpq)|int(0..0) result;
    foreach (basis, Polynomial polynomial) {
        mapping(int:Gmp.mpq) coefficients = ([]);
        int degree, other;
        foreach (polynomial->terms; string key; Gmp.mpq coefficient) {
            array(string) factors = sizeof(key) ? key / "*" : ({});
            budget->spend(1 + sizeof(factors), line, column);
            foreach (factors, string name)
                if (name != target) { other = 1; break; }
            if (other) break;
            coefficients[sizeof(factors)] = coefficient;
            degree = max(degree, sizeof(factors));
        }
        if (!other && (!result || degree < sizeof(result)-1)) {
            result = allocate(degree+1, Gmp.mpq(0));
            foreach (coefficients; int power; Gmp.mpq coefficient)
                result[power] = coefficient;
        }
    }
    return result;
}
