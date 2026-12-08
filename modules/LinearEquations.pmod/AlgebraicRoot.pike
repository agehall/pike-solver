#pike 8.0
#pragma strict_types

//! Primitive square-free integer polynomial, in ascending degree order.
//! Together with root_index this defines an exact complex number, not an estimate.
array(int) coefficients;
//! Zero-based ordering of distinct roots by real part, then imaginary part.
int root_index;

//! Copy a normalized defining polynomial and its valid root index.
//! Constructors are internal; invalid arguments raise a standard Pike error.
protected void create(array(int) polynomial, int index)
{
    if (sizeof(polynomial) < 2 || polynomial[-1] <= 0 ||
        index < 0 || index >= sizeof(polynomial)-1)
        error("Invalid algebraic-root definition.\n");
    coefficients = polynomial + ({});
    root_index = index;
}

//! Return an independent exact definition for callers or cached result replay.
this_program duplicate() { return this_program(coefficients, root_index); }

//! Format simple quadratics explicitly and other roots with exact RootOf notation.
//! No floating-point evaluation, isolation approximation, or radical search occurs.
string format()
{
    if (sizeof(coefficients) == 3) {
        int c = coefficients[0], b = coefficients[1], a = coefficients[2];
        int discriminant = b*b - 4*a*c;
        int sign = root_index ? 1 : -1;
        if (discriminant < 0) {
            int square = (int)Gmp.mpz(-discriminant)->sqrt();
            if (square*square == -discriminant) {
                LinearEquations.Rational real = LinearEquations.Rational(-b, 2*a);
                LinearEquations.Rational imaginary = LinearEquations.Rational(square, 2*a);
                string part = imaginary->numerator == imaginary->denominator ?
                              "i" : imaginary->format() + "*i";
                if (!real->numerator) return (sign < 0 ? "-" : "") + part;
                return real->format() + (sign < 0 ? " - " : " + ") + part;
            }
        }
        if (a == 1 && !b) {
            string part = c > 0 ? sprintf("i*sqrt(%d)", c) :
                                  sprintf("sqrt(%d)", -c);
            return (sign < 0 ? "-" : "") + part;
        }
        string radical = discriminant < 0 ?
            sprintf("i*sqrt(%d)", -discriminant) : sprintf("sqrt(%d)", discriminant);
        return sprintf("(%d %s %s)/%d", -b, sign < 0 ? "-" : "+", radical, 2*a);
    }
    return sprintf("RootOf([%s], %d)", map(coefficients, lambda(int n) {
        return (string)n;
    }) * ", ", root_index);
}
