#pike 8.0
#pragma strict_types

//! Exact public values used in a finite target projection.
typedef LinearEquations.Rational|LinearEquations.AlgebraicRoot Value;

//! Remove trailing zero coefficients without changing the supplied array.
protected array(Gmp.mpq) trim(array(Gmp.mpq) polynomial)
{
    int size = sizeof(polynomial);
    while (size && !polynomial[size-1]) size--;
    return size ? polynomial[..size-1] : ({});
}

//! Divide univariate polynomials exactly, returning quotient and remainder.
protected array(array(Gmp.mpq)) divide(
    array(Gmp.mpq) numerator, array(Gmp.mpq) denominator,
    LinearEquations.Internal.Budget budget, int line, int column)
{
    if (!sizeof(denominator)) error("Internal polynomial division by zero.\n");
    budget->spend(sizeof(numerator), line, column);
    array(Gmp.mpq) remainder = numerator + ({});
    array(Gmp.mpq) quotient = allocate(
        max(0, sizeof(numerator)-sizeof(denominator)+1), Gmp.mpq(0));
    while (sizeof(remainder) >= sizeof(denominator)) {
        int offset = sizeof(remainder)-sizeof(denominator);
        Gmp.mpq factor = [object(Gmp.mpq)](remainder[-1] / denominator[-1]);
        budget->coefficient(factor, line, column);
        quotient[offset] = factor;
        foreach (denominator; int i; Gmp.mpq coefficient) {
            budget->spend(1, line, column);
            Gmp.mpq product = [object(Gmp.mpq)](factor * coefficient);
            budget->coefficient(product, line, column);
            remainder[i+offset] -= product;
            budget->coefficient(remainder[i+offset], line, column);
        }
        remainder = trim(remainder);
    }
    return ({trim(quotient), remainder});
}

//! Scale a nonzero polynomial to leading coefficient one.
protected array(Gmp.mpq) monic(array(Gmp.mpq) polynomial,
                              LinearEquations.Internal.Budget budget,
                              int line, int column)
{
    if (!sizeof(polynomial)) return ({});
    array(Gmp.mpq) out = ({});
    foreach (polynomial, Gmp.mpq coefficient) {
        budget->spend(1, line, column);
        Gmp.mpq scaled = [object(Gmp.mpq)](coefficient / polynomial[-1]);
        budget->coefficient(scaled, line, column);
        out += ({scaled});
    }
    return out;
}

//! Remove multiplicities with p/gcd(p,p'), over exact rational coefficients.
protected array(Gmp.mpq) square_free(array(Gmp.mpq) polynomial,
                                    LinearEquations.Internal.Budget budget,
                                    int line, int column)
{
    array(Gmp.mpq) derivative = ({});
    for (int i = 1; i < sizeof(polynomial); i++) {
        budget->spend(1, line, column);
        Gmp.mpq coefficient = [object(Gmp.mpq)](polynomial[i] * i);
        budget->coefficient(coefficient, line, column);
        derivative += ({coefficient});
    }
    array(Gmp.mpq) a = polynomial, b = trim(derivative);
    while (sizeof(b)) {
        array(Gmp.mpq) remainder = divide(a, b, budget, line, column)[1];
        a = b;
        b = monic(remainder, budget, line, column);
    }
    array(array(Gmp.mpq)) division = divide(polynomial, a, budget, line, column);
    if (sizeof(division[1])) error("Internal square-free division left a remainder.\n");
    return monic(division[0], budget, line, column);
}

//! Clear denominators and content to obtain a primitive positive-leading polynomial.
protected array(int) primitive(array(Gmp.mpq) polynomial,
                               LinearEquations.Internal.Budget budget,
                               int line, int column)
{
    int denominator = 1;
    foreach (polynomial, Gmp.mpq coefficient) {
        budget->spend(1, line, column);
        int d = (int)coefficient->den();
        denominator = (denominator / (int)Gmp.mpz(denominator)->gcd(d)) * d;
        budget->coefficient(Gmp.mpq(denominator), line, column);
    }
    array(int) out = ({});
    int content;
    foreach (polynomial, Gmp.mpq coefficient) {
        budget->spend(1, line, column);
        int n = (int)coefficient->num() * (denominator / (int)coefficient->den());
        budget->coefficient(Gmp.mpq(n), line, column);
        out += ({n});
        content = (int)Gmp.mpz(content)->gcd(n);
    }
    if (out[-1] < 0) content = -content;
    foreach (out; int i; int n) out[i] = n / content;
    return out;
}

//! Construct every distinct complex root as a rational or exact indexed root.
//! General RootOf indices are symbolic definitions, not numerical approximations.
array(Value) roots(array(Gmp.mpq) polynomial,
                   LinearEquations.Internal.Budget budget, int line, int column)
{
    polynomial = trim(polynomial);
    if (sizeof(polynomial) < 2) error("Expected a nonconstant target polynomial.\n");
    array(int) p = primitive(square_free(polynomial, budget, line, column),
                             budget, line, column);
    int degree = sizeof(p)-1;
    budget->check("degree", degree, line, column);
    if (degree == 1) return ({LinearEquations.Rational(-p[0], p[1])});
    if (degree == 2) {
        int discriminant = p[1]*p[1] - 4*p[2]*p[0];
        budget->spend(1, line, column);
        budget->coefficient(Gmp.mpq(discriminant), line, column);
        if (discriminant >= 0) {
            int square = (int)Gmp.mpz(discriminant)->sqrt();
            if (square*square == discriminant)
                return ({LinearEquations.Rational(-p[1]-square, 2*p[2]),
                         LinearEquations.Rational(-p[1]+square, 2*p[2])});
        }
    }
    array(Value) values = ({});
    for (int i = 0; i < degree; i++) {
        budget->spend(sizeof(p), line, column);
        values += ({LinearEquations.AlgebraicRoot(p, i)});
    }
    return values;
}
