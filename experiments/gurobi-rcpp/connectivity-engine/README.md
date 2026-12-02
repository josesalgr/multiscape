# Common exact connectivity engine and spatial validation

Experimental implementation of the four agreed steps. It does not replace
the public solver in multiscape. Source, results and report remain on the
callback experiment branch.

## Interface

```r
source("experiments/gurobi-rcpp/connectivity-engine/setup.R")
engine <- connectivity_prepare(z, backend = "root")  # flow, lazy, root
results <- connectivity_sweep(
  engine, epsilon = c(250, 225, 0), seconds = 30, seed = 1,
  heuristic = TRUE, reuse = TRUE
)
```

`z` is the compiled experimental case object constructed by `build_case()`:
cost model, physical graph, root, selection/action columns, action credits,
targets, budget and feasible seed. The implemented contract uses exclusive
actions, the same full action catalog at every PU, nonnegative costs and a
fixed root. The seed must be feasible for every requested epsilon. Invalid
seeds fail before optimization. This is not yet a general public API for
arbitrary multiscape models or concurrent actions.

- `connectivity_prepare()` prepares one formulation for an epsilon sweep.
- `connectivity_solve()` handles start selection, optional local improvement,
  one native solve and feasibility checks.
- `connectivity_sweep()` transfers only that policy's own plan when requested.

Flow uses an exact single-commodity formulation with a complete tree-flow
start. Lazy uses mandatory MIPSOL separation. Root additionally separates
fractional solutions at MIPNODE only in the root node; MIPSOL remains active
throughout the tree. The native bridge is shared and unchanged. Each epsilon
creates a new native Gurobi model, not a persistent search tree.

If preparation exhausts the time budget, the engine returns its validated
start with PREPARATION_LIMIT and a trivial lower bound of zero under the
nonnegative-cost contract. It does not claim optimality. Native TimeLimit is
nominal; all timing overruns are retained.

## Design fixed before validation

`protocol.json` defines the selection rule and 312 comparative calls:

1. Two development regions, each with nested 500/1500-PU crops and 30 local
   species: three backends, heuristic on/off, two seeds, three epsilon values,
   30 s per call (144 calls).
2. No-transfer controls for flow/root with heuristic in the two 1500-PU
   development cases (24 calls). Both still receive the common feasible seed.
3. Choose heuristic on/off separately per backend using mean development cost
   ranks, then one global backend. Tie rules are declared in the protocol.
   Write the frozen choice after call 168, before any reserved solve.
4. Two reserved regions, each at 500/1500 PUs, three frozen backend policies,
   two seeds, three epsilon values, and 15/60 s per call (144 calls).

The four 1500-PU regions are spatially disjoint. Both reserved regions also
exclude all 3000 PUs of the previous scaling study. Roots are selected
deterministically by spatial separation and data availability, not solver
performance. Crops use connected BFS on allowed PUs. Each region selects the
first 30 sorted eligible species present under BAU in its 250-PU seed; the
catalog is fixed between the two sizes within that region. Catalogs may
differ across regions.

The adapted packaged Meseta data provide four actions, original selection
penalties and binary CARBON credits. Outside-action baseline is zero.
Targets are `min(.4 * BAU_crop, .8 * BAU_seed)` and budget is 105% of seed
cost. The common start is BAU on the first half of each connected BFS crop.
Epsilon values are seed CARBON, ceiling(90% seed CARBON) and zero, descending.
This is a sampled feasible interval, not a complete Pareto frontier.

The same local heuristic is allowed up to 2 s at each call and its time is
deducted from the nominal budget. It changes to cheaper actions and removes
units while preserving all targets and connectivity. It does not use DP or
another solver. Internal Gurobi heuristics remain active for all methods.

Selection optimizes observed cost at a fixed budget. It is not a learned
size-dependent selector and does not explicitly optimize certification time.
Validation outcomes cannot change it. Two solver seeds on a region are
repeated searches, not independent landscape replicates.

## Correctness, timing and artifacts

`test-engine.R` compares all 84 combinations of three backends, heuristic
on/off, transfer on/off and seven thresholds against exhaustive enumeration
on six PUs. It also checks immutable base models and invalid-seed rejection.

`analyse.R` rechecks every plan against the original external-ID graph,
outcome credits, action costs, targets and budget, and audits valid bounds
against all known feasible plans. `decisions.csv` publishes PU/action choices
for every result. RDS checkpoints and native build logs remain local.

Per-call timing includes epsilon/start preparation, optional heuristic and
native model creation/optimization. Formulation preparation is measured
separately and also reported amortized once per three-epsilon sweep. Verified
common compilation of cost and carbon models is recorded separately per
case. Reported solver memory is not inferred from these timings.

This is not another prioritizr benchmark. It neither extrapolates the earlier
function-specific contiguity findings to all prioritizr uses nor assumes
callbacks are universally faster.

## Reproduce

Use the native Gurobi 14, R library and compiler configuration from the earlier
multiobjective experiments. From the repository root:

```powershell
$env:R_LIBS_USER = (Resolve-Path ../gurobi-rcpp-library).Path
$env:GUROBI_HOME = (Resolve-Path ../gurobi14-native).Path
$env:PATH = 'C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;' + $env:PATH
$env:R_MAKEVARS_USER = Join-Path $PWD 'experiments/gurobi-rcpp/Makevars.local'
$rscript = 'C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
foreach ($script in @('test-engine.R','build.R','run.R','analyse.R')) {
  & $rscript --vanilla (Join-Path 'experiments/gurobi-rcpp/connectivity-engine' $script)
  if ($LASTEXITCODE -ne 0) { throw "Failed: $script" }
}
```

`run.R` resumes checkpoints. To start a new measurement, use a separate result
directory; do not combine calls from different protocols or compiled cases.
`analyse.R` can reconstruct plans from published `decisions.csv` if individual
RDS files are absent, after rebuilding the case inputs with `build.R`.
Set `options(connectivity.use_published_plans = TRUE)` to force that path.

Run `report.py`, `qa.py`, inspect all rendered pages, then `verify.py`.
Python requires ReportLab, Pillow, pypdf and Poppler. Hashes normalize text
CRLF to LF for portable Git checkouts.

Outputs: `../connectivity-validation-results/informe.html`, CSV and figures;
`../../../output/pdf/multiscape-motor-conectividad-validacion.pdf`.
