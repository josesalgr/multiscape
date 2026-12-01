# Gurobi R versus Rcpp: first parity experiment

This standalone experiment solves exactly the same explicit linear model list
with `gurobi::gurobi()` and with Rcpp calling the Gurobi C API. There are no
callbacks. The production multiscape solver integration is unchanged.

## Requirements and execution

- R with Matrix, Rcpp, gurobi and its dependency slam.
- A working R C++ toolchain (normally Rtools on Windows).
- Gurobi headers, native library and a valid license for the same installation
  used by the gurobi R package.
- `GUROBI_HOME` pointing at that installation, e.g. `C:/gurobi1202/win64`.

From the repository root:

```sh
Rscript experiments/gurobi-rcpp/run.R
```

To compare additional exported models and save a report:

```sh
Rscript experiments/gurobi-rcpp/run.R path/to/model-directory report.csv
```

Each `.rds` must contain one explicit model list with `A` (dgCMatrix), `obj`,
`rhs`, `sense`, `lb`, `ub`, `vtype` and `modelsense`; `objcon` is optional.
Only linear B/I/C models are supported. Other fields, including quadratic,
general constraints and starts, fail explicitly. This is a prototype, not a
drop-in replacement for the official R interface. Do not silently remove
unsupported mathematical fields to make a model pass.

## Checks

Nine deterministic fixtures cover binary selection, integer maximization,
continuous variables, mixed constraint senses, mixed variable types, objective
constants, alternative optima, infeasibility, unboundedness and negative bounds.
The spatial fixture covers two feature targets and a boundary penalty on a 3x3
grid, using auxiliary variables to linearize neighboring selection differences.
It is a hand-built model, not an exported multiscape model.

The two interfaces receive the same model and parameters (one thread, fixed
seed, zero relative/absolute MIP gap). Tests compare status, independently verify
both solutions against constraints/bounds/integrality, recompute their objective,
and compare objective values with a relative tolerance of 1e-7. Unique-solution
fixtures also require identical decisions within tolerance. Other fixtures
report vector equality but allow different equally optimal decisions.
Unknown model fields and invalid solver parameters must raise errors; a solve
after a parameter error checks that the bridge remains usable.

`results.csv` records the successful Windows run on 2026-12-01: R 4.4.1,
Rcpp 1.1.1, Matrix 1.7-0, gurobi 12.0-2 and Gurobi 12.0.2. All nine statuses
matched; all seven models with solutions had zero objective difference and
matching vectors. These fixtures establish initial parity, not equivalence for
all multiscape models. Runtime equality is not asserted.

## Implementation

`bridge.cpp` uses Gurobi's C API from C++ through Rcpp, avoiding the MSVC C++ ABI
on Windows. It creates rows, adds variables with the original sparse CSC
coefficients, sets objective direction/constant, and calls `GRBoptimize`.
RAII releases the model and environment on success or C++ exceptions.
The Windows loader links directly to the Gurobi C DLL. No Gurobi binaries,
headers or license files are committed.

Next: compare exported multiscape models (including runtime updates and numeric
conditioning) before integrating the bridge or adding callbacks.
