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
Only linear B/I/C models are supported, including optional `start` vectors
(missing start entries remain unspecified). Other fields, including quadratic
and general constraints, fail explicitly. This is a prototype, not a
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

## Actual multiscape models

With this checkout of multiscape installed, run:

```sh
Rscript experiments/gurobi-rcpp/real-models.R
Rscript experiments/gurobi-rcpp/plot-real-results.R
```

`real-models.R` builds actual `Problem` objects through the package API and
traces entry/exit of the official Gurobi R function. It copies the model at the
solver boundary, **after** multiscape's runtime updates, objective scaling and
row conditioning. After the official solve returns, it solves that identical
mathematical model with the same parameters through Rcpp. Multiscape keeps the
official result; its production integration is not modified. The trace is
removed on exit. Solver-availability probes are excluded.

The audited metadata whitelist removes only multiscape bookkeeping (registry,
offsets, redundant bounds, etc.). Any unexpected fields fail explicitly.
Warm starts are preserved in both interfaces. Both receive one thread, seed 1,
zero relative/absolute MIP gap and a 180-second limit per solver call.
`DualReductions = 0` distinguishes infeasibility from unboundedness.

Coverage:

- The bundled 64-unit spatial **simulated** landscape: minimum cost, three
  weighted cost/fragmentation runs and three epsilon-constraint runs. The latter
  include changing right-hand sides and transition warm starts.
- The **full real Meseta Iberica dataset**, with 11,109 units, 155 features and
  four actions: minimum implementation cost, at most one action per unit, at
  0.5x, 1x and 1.5x the original absolute targets. No spatial penalty is added
  to these three real-data models. The supplied zero reference and explicit
  action outcomes are retained, as in the repository tutorial.

Every comparison requires the same solver status. Feasible cases require
`OPTIMAL` from both interfaces, relative objective difference <= 1e-8,
independently recomputed objectives and maximum absolute
row/bound/integrality violations <= 1e-6 in the exact model units. Binary and
action decision differences are reported separately: alternative optima need
not have identical vectors. These are checks at the solver boundary, not a
second full multiobjective workflow driven by the Rcpp outputs.
Infeasible cases require `INFEASIBLE` with no solution from either interface.
`validate-real-inputs.R` also recomputes coverage and implementation costs
directly from the original Meseta tables, independently of the compiled matrix.
If the 1.5x scenario is infeasible, it requires a certificate that some targets
exceed even the feature-wise maximum attainable outcome.

`real-results/comparison.csv` contains the measured comparisons and solver
runtimes; timings are diagnostic single runs, not a speed benchmark. PNG figures
summarize the results and map the original-target Meseta decisions. Full input
captures, map inputs and decision vectors are retained locally under
`real-results/` but ignored by Git; the scripts regenerate them. Environment
versions are recorded in `real-results/session.txt`.

Measured on 2026-12-01: all 10 actual solver calls agreed. Nine were optimal,
with exactly zero objective difference, no differing binary/action decisions,
and zero measured row/bound/integrality violations. The 1.5x Meseta scenario
was infeasible through both interfaces. Its data-level certificate identifies
27 targets exceeding feature-wise capacity (for example CARBON requests
12,994.8 units but at most 11,109 are available).

Each Meseta model contains 55,545 variables, 66,806 constraints and 1,512,698
nonzero coefficients. At 0.5x targets both interfaces choose 4,332 actions
at cost 6,885; at the original targets they choose 8,664 actions at cost
22,637. All 155 targets are satisfied in both feasible scenarios, also when
recomputed from the original action outcomes. These results establish parity
for this suite, not for every possible multiscape formulation.

## First native callback: MIPSOL recorder

```r
source("experiments/gurobi-rcpp/load-bridge.R")
result <- solve_gurobi_rcpp(model, params, record_mipsol = TRUE)
result$mipsol_events
```

This opt-in experiment registers a real native callback with
`GRBsetcallbackfunc` before `GRBoptimize`. On each `GRB_CB_MIPSOL` event it reads
elapsed time, candidate objective, bound, node count, Gurobi's solution counter
and candidate vector via `GRBcbget`. It independently recomputes the objective
from that vector and records the scalar results. The candidate buffer is reused;
full vectors are not retained. MIPSOL candidates need not improve on previous
ones; Gurobi's solution counter is not treated as an event identifier.

The callback contains only native C++/Gurobi operations, without calling R or
allocating R objects. Native exceptions/query failures are contained at the C
boundary and reported as R errors after optimization. Data belongs to one solve
and the callback is detached before releasing it. Recording is capped at 10,000
events; `mipsol_seen` and `mipsol_dropped` disclose truncation. Output R objects
are constructed after optimization. This records progress; it does not add
constraints, stop the search, or invoke arbitrary R callback functions.
It is not yet wired into the production `set_solver_gurobi()` interface.

Run the measured regression experiment after generating the real-model captures:

```sh
Rscript experiments/gurobi-rcpp/callback-tests.R
```

The script replays all 10 actual multiscape models with the same parameters
through the official R interface, plain Rcpp and Rcpp with the callback. On
2026-12-01 it recorded **49 MIPSOL events**, with no truncation. All three paths
agreed on nine optimal results and one infeasible case. Optimal objectives were
identical, final vectors with/without the callback had no changed variables,
and final primal violations were zero. Captured candidate objectives agreed
with the objective recomputed from each callback vector. Epsilon transition
warm starts were retained. Additional checks cover LPs (no MIPSOL events),
maximization with an objective constant, two threads and repeated solves.

`callback-results/` contains the comparisons, per-event CSV, environment and
progress figure. The figure plots the best observed MIPSOL candidate and the
bound sampled at MIPSOL events, not continuous monitoring of bound updates.
Runtimes are single-run diagnostics, not a callback overhead benchmark.

API references:
[callback registration and queries](https://docs.gurobi.com/projects/optimizer/en/12.0/reference/c/logging.html),
[callback event codes](https://docs.gurobi.com/projects/optimizer/en/12.0/reference/numericcodes/callbacks.html).

## Strict connectivity: lazy constraints versus flow and prioritizr

```sh
Rscript experiments/gurobi-rcpp/connectivity-tests.R
Rscript experiments/gurobi-rcpp/plot-connectivity.R
```

Requires prioritizr and igraph. The measured prioritizr version is **8.1.0**
(Windows binary available for this R 4.4 installation), with Gurobi 12.0.2.
It uses `add_contiguity_constraints(data = adjacency)` with explicit rook
adjacency, binary decisions, identical absolute targets and a locked-in root.
`solve(force = TRUE)` bypasses prioritizr's ecological presolve warning about
cells without features: those cells are deliberately valid corridors here.
This does not relax the optimization constraints.

The 7x7, 11x11 and 15x15 structured fixtures have one feature at each of two
mandatory terminal cells and strictly positive unit costs. The baseline is
built through multiscape's public API (one reserve action, zero action effect,
minimum PU cost). Connectivity applies to the compiler's PU selection columns.
Without connectivity, the two feature cells alone cost 2 and form two components.

The native callback receives `connectivity = list(columns, edges, root)`:
columns are one-based model indices, edges are pairs of one-based graph vertex
indices, and root is a one-based vertex index. Columns must be distinct binary
variables and the root's model bounds must both be one. On each MIPSOL event,
the callback computes selected components by BFS. For every component C not
containing the root it chooses v in C and adds
`sum(x[j] for j in external_vertex_boundary(C)) >= x[v]` using `GRBcblazy`.
This is valid for any connected selection containing the fixed root: selecting
v requires a selected path to the root, crossing that boundary. The cut also
allows dropping v; it does not force the entire component to remain selected.
`LazyConstraints = 1` is set on the model environment. Previously added cuts
can be submitted again when violated. Recording limits never disable enforcement.
No fractional-node separation or buffers are included.

The independent single-commodity flow formulation augments the **same compiled
multiscape base model**, with continuous flow on both directions of each edge.
Each selected non-root PU consumes one unit, the root supplies their sum, and
each arc has both endpoint capacities `(n-1)*x`. The flow model uses the same
native bridge without a callback. Prioritizr builds its own equivalent test
problem and uses its official Gurobi R adapter. The test captures its actual
solver call to verify common parameter values, status, runtime and model size.

All three connected formulations must attain the independently calculated
weighted shortest-path optimum and pass a graph-components check; the two
terminal features and cost are independently verified. Positive costs and only
two mandatory terminals make shortest path an exact oracle for these fixtures.
Three extra 3x3 cost instances are checked against **all 512 subsets**, including
callback enforcement with recording disabled. Tests also cover an intrinsically
disconnected graph (both lazy and flow must be infeasible) and rejection of an
unfixed root.

Performance protocol: one discarded warmup and five timed solves per method
and grid, same Gurobi, one thread, seed 1, presolve 2, zero relative/absolute gap,
same feasibility/integrality tolerances. `solver_seconds` is Gurobi's Runtime;
`wall_seconds` has different preparation scope: the native methods receive a
precompiled multiscape matrix, whereas prioritizr includes its problem setup
and compilation. Wall time therefore does not establish an end-to-end package
speedup. Results are three structured instances, not a general benchmark, and
millisecond differences should be interpreted cautiously.

`connectivity-results/` contains all repetitions, medians, initial model sizes,
lazy cut counts, candidate rejections, the 7x7 event trace, maps and timing plots.
This is an experimental rooted-connectivity implementation, inspired by
connectivity separation, not a reproduction of the complete Alvarez-Miranda
et al. algorithm or an integration into the public multiscape solver interface.

Prioritizr references:
[hard contiguity](https://prioritizr.net/reference/add_contiguity_constraints.html),
[source for the tested version](https://github.com/prioritizr/prioritizr/blob/v8.1.0/src/rcpp_apply_contiguity_constraints.cpp).

Measured on 2026-12-02 (dedicated sequential benchmark after regression checks):

| Grid | Connected optimum (all three) | Lazy median | Flow median | prioritizr median |
|---|---:|---:|---:|---:|
| 7x7 | 5.612 | 4 ms | 7 ms | 3 ms |
| 11x11 | 10.442 | 98 ms | 53 ms | 5 ms |
| 15x15 | 15.288 | 841 ms | 222 ms | 19 ms |

All three obtain the same connected selection in the mapped 7x7 case. The lazy
model starts with fewer variables (452 versus flow's 1,292 and prioritizr's 645
on 15x15) but this basic integer-only separator is slower as the grid grows:
it adds 1,126 cuts and rejects 1,104 candidate events in that case. These results
do not establish a lazy-constraint speed advantage. Fractional separation or
stronger initial valid inequalities are possible next experiments. The earlier
10-model MIPSOL recorder regression also passed with the extended native bridge.

## Strengthening and fractional separation

```sh
Rscript experiments/gurobi-rcpp/strengthened-connectivity.R
Rscript experiments/gurobi-rcpp/plot-strengthened.R
```

This six-way ablation reruns the same three grids using (1) basic lazy cuts,
(2) initial strengthening plus lazy cuts, (3) fractional separation plus lazy
cuts, (4) both enhancements plus lazy cuts, (5) flow and (6) prioritizr.
The original benchmark helpers can now be sourced without executing their tests
using `options(multiscape.connectivity.definitions_only = TRUE)`.

Initial strengthening adds necessary inequalities, without changing the integer
feasible set: every selected non-root vertex needs at least one selected neighbor;
and a root-to-terminal path must cross each intermediate unweighted BFS distance
layer. The layer inequality is conditional on terminal selection. These fixtures
have known mandatory terminal cells, making this strengthening particularly
effective. The implementation is for an undirected graph and a fixed selected root.

`connectivity$fractional = TRUE` enables MIPNODE separation. It reads the node
relaxation only when its status is optimal. A native Dinic max-flow/min-cut
algorithm splits each vertex into an in/out pair, assigns its relaxed selection
value as the split-arc capacity, and uses capacity `n+1` for adjacency arcs.
Root-out is the source, target-in the sink, excluding the two endpoints from
vertex separators. A minimum cut below the target's fractional value identifies
the violated globally valid connectivity inequality
`sum(x[j] for j in separator) >= x[target]`.
The callback adds it through `GRBcbcut`. These inequalities are valid for every
integer-feasible solution of the intended rooted-connected model, whose missing
constraints are always enforced by MIPSOL lazy separation. MIPSOL enforcement
is retained regardless of fractional separation, cut limits, or recording.

At most 10 violated cuts are sent per MIPNODE call; targets are examined in
decreasing relaxed selection order and violations must exceed 1e-6. Max flow
stops early when it proves no violation for a target. `PreCrush = 1` is used by
ALL six benchmark variants, and is also enforced by the native bridge whenever
fractional separation is enabled. Counters expose node callbacks, min-cut calls
and fractional cuts separately from lazy cuts.

Correctness tests compare six fractional vectors with all 128 possible terminal-
excluding vertex separators of a 3x3 grid. All initial strengthening rows and
a generated fractional cut are checked against every connected root-containing
selection among all 512 subsets. Three cost instances attain the exhaustive
optimal objective in each enhanced variant; disconnected graphs remain
infeasible. The original small connectivity and nine-model bridge tests also pass.

Measured on 2026-12-02, using one warmup, five timed repetitions and rotated
method order, the median Gurobi runtimes were:

| Variant | 7x7 | 11x11 | 15x15 |
|---|---:|---:|---:|
| Basic lazy | 3 ms | 95 ms | 1,033 ms |
| Initial strengthening + lazy | 1 ms | 2 ms | 3 ms |
| MIPNODE + lazy | 3 ms | 17 ms | 542 ms |
| Both enhancements + lazy | 1 ms | 2 ms | 2 ms |
| Flow | 7 ms | 52 ms | 278 ms |
| prioritizr 8.1.0 | 3 ms | 6 ms | 24 ms |

Every timed solve returns the same exact optimum as the shortest-path oracle.
On 15x15, basic lazy adds 1,126 cuts. Initial strengthening adds 235 rows and
reduces lazy cuts to four. Fractional separation without initial strengthening
adds 297 fractional cuts and 150 lazy cuts. With both enhancements, there are
four lazy cuts and **zero MIPNODE calls/cuts** on these fixtures: the measured
benefit comes from initial strengthening, not from combining fractional cuts
with it. Differences of 1–3 ms are too small to rank the enhanced variants.
These are structured two-terminal instances and do not establish superiority
on general conservation models.

`strengthened-results/` contains all repetitions, counters, medians, correctness
record, map selections and the comparison plot. Solver time is compared directly;
wall time retains the differing preparation scopes documented above.
[Gurobi user-cut guidance](https://docs.gurobi.com/projects/optimizer/en/12.0/reference/c/callback.html)
describes MIPNODE availability, valid-cut requirements and PreCrush.

## Larger grids with multiple terminals

```sh
Rscript experiments/gurobi-rcpp/multiterminal-connectivity.R
Rscript experiments/gurobi-rcpp/plot-multiterminal.R
```

This experiment uses 20x20 / 4-terminal, 30x30 / 6-terminal and 40x40 / 8-terminal
instances. Costs are reproducible nonuniform random values in [1,5], with no
artificial cheap corridor. Every terminal has its own feature and absolute target
one; all terminals are also locked in. The native root is the first terminal.
Initial strengthening now includes conditional distance-layer inequalities for
each terminal. The unchanged single-commodity flow formulation consumes one
unit at every selected non-root vertex, so it already supports any number of
required terminals. The native bridge additionally exposes solution count,
objective bound, node count and relative MIP gap.

The variants are strengthened lazy, strengthened lazy plus MIPNODE, flow and
prioritizr 8.1.0 hard contiguity. All use one thread, seed 1, PreCrush=1, zero
target gap and a 10-second limit. Each receives the same connected initial PU
selection per instance: the cheaper of two unions of monotone orthogonal paths
from the highest-ID terminal to the others. Anchoring this start at the highest
ID makes it compatible with prioritizr 8.1.0's oriented auxiliary connections;
this does not change the required root in the native formulations. One warmup
is discarded and three timed repeats use rotating method order. Preparation
scopes still differ, so solver runtime is the primary time metric. Every returned
selection is independently checked for terminal inclusion, integrality, a single
connected component and objective recomputation. Checkpoints retain every run.

### Important comparator limitation found by the experiment

A separate three-terminal 3x3 correctness instance has true connected optimum
6, established by exhaustive enumeration of all 512 subsets. Strengthened lazy,
strengthened lazy plus MIPNODE and flow all attain 6. Prioritizr 8.1.0's
`add_contiguity_constraints()` instead returns a proven optimum of 106 for its
compiled formulation. Fixing its PU decisions to the connected cost-6 optimum
makes its model infeasible. Removing just its contiguity constraints makes that
same fixed selection feasible at cost 6. PU column ordering is explicitly checked
against the returned solution. Thus this is a demonstrated difference in feasible
sets, not merely different optimal solutions or a timing fluctuation.

The source for that version orients auxiliary connections using the lower
triangle of the adjacency matrix and restricts their incoming counts. The
observed exclusion is consistent with that ordering-dependent restriction.
The result is specific to the tested version and should not be read as a claim
about every version of prioritizr.

Consequently, prioritizr's runtime, own-model optimality gap and objective bound
are NOT interchangeable with those of the full connected problem. Its solutions
are still checked for connectivity and can supply valid feasible upper bounds.
The common lower bound in the plots is pooled ONLY from the three unrestricted
rooted-connected formulations. The best feasible upper bound may use any of the
four methods. Runs hitting the time limit are reported with bounds and gaps;
they are never labeled as proven optima of the full problem.

`multiterminal-results/` contains the small counterexample and its fixed-selection
audit, all large-grid repetitions, solution maps, summaries and common bounds.
The larger problems are node-weighted multi-terminal connected-subgraph problems;
the two-terminal shortest-path oracle used previously no longer establishes their
optimum.

Measured on 2026-12-02: all **48 runs** (12 warmup + 36 timed) hit the 10-second
limit, with no proved optima. Median own-model gaps for the three full
rooted-connected formulations were:

| Grid / terminals | Strengthened lazy | Strengthened + MIPNODE | Flow |
|---|---:|---:|---:|
| 20x20 / 4 | 45.4% | 42.6% | 51.0% |
| 30x30 / 6 | 55.9% | 54.3% | 69.1% |
| 40x40 / 8 | 57.4% | 58.3% | 86.2% |

The two lazy variants retained their initial feasible plans within this budget.
Flow found cheaper plans, but had weaker bounds. Median plan costs for
strengthened lazy / strengthened+MIPNODE / flow / prioritizr respectively were
149.745 / 149.745 / 146.183 / 149.045 on 20x20;
266.069 / 266.069 / 257.836 / 260.857 on 30x30; and
372.552 / 372.552 / 362.334 / 372.552 on 40x40.
Prioritizr's own-model gaps (8.4%, 19.7%, 30.7%) are intentionally excluded
from the comparable-gap table because of the demonstrated feasible-set mismatch.
Its runs also reached the time limit.

The best pooled valid lower bounds and feasible costs leave certified full-
problem gaps of about 41.0%, 52.9% and 56.2%, respectively. Thus the previous
millisecond behavior on structured two-terminal grids does not carry over to
these random-cost multi-terminal instances. This limited-budget experiment
does not establish which formulation reaches a proven optimum fastest.

## Overnight study: steps 1-6 (2 December 2026)

The completed study is in [the illustrated PDF](../../output/pdf/multiscape-conectividad-callbacks-informe.pdf)
and [the HTML report](overnight-results/informe.html). It includes 193 main MIP
runs, 18 exploratory pilots, six fixed-node controls, 676 tabulated native
correctness checks, 30 additional exhaustive checks of an independent exact
oracle, and 36 fixed-oracle model/API checks. Timed solves were sequential,
one thread, with 60/300/900-second budgets. Nine fixtures cover two cost seeds
per 20/30/40 grid (4/6/8 terminals), holes, a bottleneck and a tree.

Important correctness findings supersede any apparent certification advantage
in the earlier timing tables:

* Both prioritizr 8.1.0 and GitHub 9.0.1.1 at commit
  `1461139cdca5b8f8808682d71f649578452c50db` are order dependent in the
  counterexample: 4/30 permutations give the correct optimum, 3 give higher
  optima and 23 falsely declare infeasibility. The isolated current-version
  installation did not replace the original library. See
  [the three-vertex reproducer](prioritizr-order-reproducer.R).
* Gurobi 12.0.2 reports `OPTIMAL 204.195` for `g30a` with default network cuts,
  although a connected plan of cost **203.083** is feasible in the same model.
  The official R interface, native recording callback, and native call without
  a callback reproduce this. Two main-bank certificates are invalidated; raw
  data are preserved in `invalid-certificates.csv`, while `all-results.csv`
  marks `INVALID_CERTIFICATE` and excludes their final bounds/gaps.
* With `NetworkCuts=0`, the observed false certification disappears within the
  180-second diagnostic budget. An isolated Gurobi 14.0.0 Python replay of the
  same MPS/start also returns a consistent time-limited bound. Version 14's
  official release notes describe a compatible network-cut bug fix; attribution
  to that exact vendor bug remains an inference. No global installation changed.
  The synthetic `g30a-reproducer.mps.gz` and JSON start/parameters are retained.
  Do not treat the original 12.0.2 configuration as a production recommendation.

Positive results:

* Reusing the split-network topology preserves cuts/bounds/counters at exactly
  100 nodes and reduces internal separation time by factors **6.29 / 6.04 /
  8.21** on the three grids. This is not a whole-solve speedup claim.
* BFS layers from **all mandatory terminals** improve the initial formulation
  much more than root-only layers; with selective fractional separation, the
  median non-tree 60-second gap drops from **40.1% to 27.9%**.
* Fast multistart/MST/local-reconnection starts reduce previous regular-grid
  start costs by **14.2% median**, with about **0.2 s median** construction cost.
* A separate subset DP for positive node-weighted Steiner solves these nine
  few-terminal instances exactly in well under a second of native computation
  in this environment. It is an independent oracle and a specialized option,
  not a replacement for general ecological targets, actions or epsilon models.
  Every reconstructed optimum extends to the actual compiled base and flow
  models in both R and Rcpp. See `exact-oracles.csv` and
  `oracle-model-feasibility.csv`.

The main validated best costs, MIP-only bounds, true optima, costs above the
oracle, times to 1%/5% reported gap, callback profiles and maps are all exported
under `overnight-results/`. Raw per-run RDS files remain local (ignored by Git).
`reported_status/bound/gap` preserve original observations; `certificate_valid`
records independent validation. Submitted cut counters include repeats and do
not count unique retained constraints. Sampling and single-run DP timings are
explicitly distinguished from statistical performance claims in the report.

### Reproduction

Use the R/toolchain/library environment described above. For exact replay of
the initial screen, set `MULTISCAPE_BRIDGE_SOURCE` to
`experiments/gurobi-rcpp/snapshots/bridge-screen.cpp`, whose SHA256 matches
`source-hashes.json`, then run `overnight-run.R correctness`, `pilot`, and
`screen` from the repository root. Remove that environment override before
the v2 experiments, which require the new repair/memory interfaces.

After the 108-job screen, `overnight-workflow.ps1 -ScreenProcessId 0` runs the
additional correctness gate, extra ablations, fixed-node controls, adaptive
300/900-second stages, stochastic-start sweep and report analysis. The original
workflow intentionally stopped when its exact oracle discovered the invalid
certificate; the final analysis now quarantines it rather than silently accepting
it. Benchmark job IDs checkpoint and skip on restart. The stored absolute
deadline must be reset to a suitable future deadline for another experiment;
do not use the historical deadline as a new budget.

`overnight-analyze.R` independently validates all completed plans, runs the
exact oracle and emits figures/tables. `overnight-report.py` builds PDF/HTML;
`overnight-qa.py` renders the PDF for visual review. The extra diagnosis scripts
replay the saved case, toggle network cuts, and test the newer isolated backend.
For new optimization work use a validated backend and explicitly consider
`params$NetworkCuts <- 0L` on the affected older version; the legacy scripts
retain the original parameters for scientific reproducibility.

All changes remain experimental; no new public multiscape connectivity API,
production default or GECOT experiment is introduced by this study.
