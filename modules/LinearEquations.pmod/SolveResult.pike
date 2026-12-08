#pike 8.0
#pragma strict_types

//! Mathematical query outcomes; inconsistency describes the whole system.
enum Status {
    //! The target has one exact value throughout the consistent system's solutions.
    UNIQUE,
    //! The known target has infinitely many possible values.
    UNDERDETERMINED,
    //! The complete system has no simultaneous solution.
    INCONSISTENT,
    //! The target name was absent from the original input.
    UNKNOWN_VARIABLE,
    //! The target has a finite set of at least two distinct exact values.
    MULTIPLE
};

//! Query outcome; constants are also re-exported by LinearEquations.
Status status;
//! Detached exact value for UNIQUE, otherwise the absent-value sentinel 0.
LinearEquations.Rational|int(0..0) value;
//! Exact alternatives in a finite target projection.
typedef LinearEquations.Rational|LinearEquations.AlgebraicRoot ExactValue;
//! Detached finite values for MULTIPLE; empty for every other outcome.
array(ExactValue) values = ({});

//! Only UNIQUE carries a value; numeric zero is represented by a Rational.
//! Reject mismatched constructor arguments with a standard Pike error.
protected void create(Status outcome, LinearEquations.Rational|void exact,
                      array(ExactValue)|void finite)
{
    if ((outcome == UNIQUE) != !!exact)
        error("Only a unique result may carry an exact value.\n");
    if ((outcome == MULTIPLE && (!finite || sizeof(finite) < 2)) ||
        (outcome != MULTIPLE && finite && sizeof(finite)))
        error("Only a multiple result carries a finite list of at least two values.\n");
    status = outcome;
    value = exact;
    foreach (finite || ({}), ExactValue member)
        values += ({member->duplicate()});
}
