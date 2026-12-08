#pike 8.0
inherit "TestSupport.pike";

//! Verify accepted token/precedence rules and source-located syntax rejections.
int main()
{
    // Accepted forms establish whitespace, name identity, and exact precedence.
    expect_value("\r\n \t_x = -(-3) \r\n_y = +_x + 2\r\n", "_y", 5, 1);
    expect_value("a=1\nA=2\n_x=3\n_y=4", "A", 2, 1);
    expect_value("x=8/4/2", "x", 1, 1);
    expect_value("x=10-3-2*2", "x", 3, 1);
    expect_value("x=123456789012345678901234567890/3", "x",
                 41152263004115226300411522630, 1);
    expect_value(";;x=3/2; y=x+1;;\r\n;z=y*2", "z", 5, 1);
    expect_value("x=y+3;x=10;", "y", 7, 1);
    expect_status("x=1;x=2", "x", LinearEquations.INCONSISTENT);
    expect_multiple("x*x+x=12;y=x+1", "x", ({"-4", "3"}));
    LinearEquations.System bounded = LinearEquations.parse(
        "x=1;y=2", LinearEquations.Budget((["tokens":8])));
    check(bounded->solve("y")->value->numerator == 2, "Semicolons count as separator tokens");
    check_error(catch { LinearEquations.parse("x=1;y=2",
        LinearEquations.Budget((["tokens":7]))); }, "resource_limit", 1, 8);
    // Invalid forms must fail at their original position, including after CRLF.
    expect_error("", "syntax_error", 1, 1);
    expect_error(" \n\t", "syntax_error", 2, 2);
    expect_error("x=1\r\ny=@", "syntax_error", 2, 3);
    expect_error("x=(1+2", "syntax_error", 1, 7);
    expect_error("x=1=2", "syntax_error", 1, 4);
    expect_error("x=1 y=2", "syntax_error", 1, 5);
    expect_error("x=2y", "syntax_error", 1, 4);
    expect_error("x=1.5", "syntax_error", 1, 4);
    expect_error("x=1\r", "syntax_error", 1, 4);
    expect_error("x=\ny=2", "syntax_error", 1, 3);
    expect_error("x=1 # comment", "syntax_error", 1, 5);
    expect_error("x=1\nbad", "syntax_error", 2, 4);
    expect_error(";;", "syntax_error", 1, 3);
    expect_error("x=1;y=@", "syntax_error", 1, 7);
    expect_error("x=1;\r\n;y=@", "syntax_error", 2, 4);
    expect_error("x=(1;2)", "syntax_error", 1, 5);
    expect_error("x=;y=2", "syntax_error", 1, 3);
    expect_error("x=1;solve x", "syntax_error", 1, 11);
    check_error(catch { LinearEquations.parse("x/y=3;y=0")->solve("x"); },
                "division_by_zero", 1, 2);
    done();
}
