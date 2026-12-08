#pike 8.0
#pragma strict_types

//! Detached exact value. The denominator is positive and the fraction reduced.
int numerator;
//! Positive denominator; zero values are normalized to numerator 0, denominator 1.
int denominator;

//! Normalize n/d exactly; reject zero denominators with a standard Pike error.
protected void create(int n, int d)
{
    if (!d) error("A rational denominator must be nonzero.\n");
    // GMP canonicalizes signs and common factors before we export integer fields.
    Gmp.mpq value = [object(Gmp.mpq)](Gmp.mpq(n) / Gmp.mpq(d));
    numerator = (int)value->num();
    denominator = (int)value->den();
}

//! Return exact human-readable integer or fraction notation.
string format()
{
    return denominator == 1 ? (string)numerator : sprintf("%d/%d", numerator, denominator);
}

//! Return an independent normalized value for cached finite-result replay.
this_program duplicate() { return this_program(numerator, denominator); }
