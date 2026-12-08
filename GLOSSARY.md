# Equation solving

Language for interpreting simultaneous equations and queries about their values.

## Language

**Equation**:
An equality imposing a constraint on the values of its **Variables**.
_Avoid_: Assignment, definition

**Linear equation**:
An **Equation** whose two sides have a difference that simplifies to a constant
plus constant multiples of individual **Variables**.

**Polynomial equation**:
An **Equation** whose two sides have a difference expressible as a finite sum
of rational coefficients times products of **Variables**.

**Variable**:
A case-sensitive name denoting an unknown value in its **System**'s
**Number domain**.

**Number domain**:
The set from which **Variables** take their values, such as the rational
numbers or the complex numbers.

**System**:
The complete collection of **Equations** supplied together, interpreted as
simultaneous constraints.
_Avoid_: Assignment map

**Solution**:
An assignment of values from a **System**'s **Number domain** to every
**Variable** that satisfies every **Equation**, with all expressions defined.

**Target**:
The **Variable** whose value a caller requests.

**Unique target value**:
The same exact rational value for a **Target** in every **Solution** of a
consistent **System**; other **Variables** need not have unique values.

**Underdetermined target**:
A known **Target** with infinitely many possible values across the
**Solutions** of a consistent **System**.
_Avoid_: Unknown variable

**Multiple target values**:
A finite set of two or more distinct possible values of a **Target** across
the **Solutions** of a consistent **System**.

**Algebraic target value**:
A complex value of a **Target** that is a root of a nonzero single-variable
polynomial with rational coefficients.

**Inconsistent system**:
A **System** with no **Solution**, including when the contradiction involves
**Variables** unrelated to the **Target**.

**Unknown target**:
A requested name that never appeared as a **Variable** in the input.
_Avoid_: Underdetermined target

**Constraint-dependent simplification**:
Simplification of an **Equation** using uniquely determined values of
**Variables** derived from other **Equations** in the **System**.
