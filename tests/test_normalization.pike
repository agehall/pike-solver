#pike 8.0
inherit "TestSupport.pike";

//! Verify polynomial cancellation, exact scaling, and strict divisor semantics.
int main()
{
    // Products may cancel within an expression or across the complete equality.
    expect_value("m=(a+b)/2\na=1\nb=2", "m", 3, 2);
    expect_value("x*x=x*x+x-3", "x", 3, 1);
    expect_value("(x+1)*(x-1)-x*x=2*y", "y", -1, 2);
    expect_value("a*b-b*a+x=9", "x", 9, 1);
    expect_value("x/(y*y-y*y+2)=1", "x", 2, 1);
    expect_value("x=1/(-2)", "x", -1, 2);
    expect_value("x=0/2", "x", 0, 1);
    // Lexically mentioned variables remain known after their coefficients vanish.
    expect_status("x/(y*y-y*y+2)=1", "y", LinearEquations.UNDERDETERMINED);
    expect_status("x-x=0", "x", LinearEquations.UNDERDETERMINED);
    // Residual polynomials now use exact complex polynomial solving.
    expect_multiple("x*x+x=3", "x", ({"(-1 - sqrt(13))/2", "(-1 + sqrt(13))/2"}));
    expect_value("x*y=6\ny=2", "x", 3, 1);
    expect_status("x/x=1", "x", LinearEquations.UNDERDETERMINED);
    expect_value("x*x/x=1", "x", 1, 1);
    expect_error("x=1/(y-y)", "division_by_zero", 1, 4);
    expect_value("x=0*(1/y)", "x", 0, 1);
    expect_error("x=0*(1/0)", "division_by_zero", 1, 7);
    done();
}
