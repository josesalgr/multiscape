# Common exact connectivity engine and spatial validation

Experimental implementation of the four agreed steps. It does not replace
the public solver in multiscape. Source, results and report remain on the
callback experiment branch.

## Observed results, 2 December 2026

All 312 comparative plans passed validation from original data and again by
reconstruction from published decisions. The 84 small oracle checks passed.
There were 43 native OPTIMAL statuses and 53 plans certified by pooled valid
bounds; the remaining solver runs reached their nominal limits. No call
exceeded its nominal budget by more than one second.

Development selected `flow_plain` (reuse on, external local improvement off).
Its mean cost rank, 1.479, was only slightly better than `flow_heur`, 1.521.
The other frozen choices were `lazy_heur` and `root_plain`. In reserved regions,
the selected policy matched or beat both alternatives in 47/48 paired tasks.
Its sole loss was 1.6554% versus MIPSOL with local improvement at 15 s.
This compares three frozen policies, not every possible preprocessing policy
or the unknown global optimum of all tasks.

Median cost at epsilon zero, 60 s per call, two solver seeds:

| Reserved case | Flow | MIPSOL + local improvement | Root-only cuts |
| --- | ---: | ---: | ---: |
| R3 / 1500 PUs | 1858.55 | 2243.90 | 2196.65 |
| R4 / 1500 PUs | 1534.70 | 2018.35 | 1952.55 |

In development, root-only cuts plus local improvement beat root-only without
it in 13/24 paired tasks and lost in 11/24. Transfer with the local improvement
active improved 11/16 post-first-epsilon pairs, tied one and worsened four.
These are trajectory comparisons under time limits, not guarantees that a
better initial plan always produces a better final plan.

For these scenarios, keep flow as the operational reference and retain the
callback alternatives for further controlled comparisons. The experiment is
not a new prioritizr benchmark and does not establish a universal winner.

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
Root separation keeps the original 32-target fractional ordering and reusable
mincut network, without spatial spreading or duplicate-cut caching.

To apply the policy frozen by this experiment, read its explicit flags rather
than relying on function defaults:

```r
policies <- read.csv("experiments/gurobi-rcpp/connectivity-validation-results/frozen-selection.csv")
choice <- policies[policies$selected_backend, ]
engine <- connectivity_prepare(z, choice$backend)
results <- connectivity_sweep(engine, epsilon, seconds = 30,
                             heuristic = choice$heuristic, reuse = choice$reuse)
```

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
R initialization and native bridge load/compilation at process startup are
shared and excluded; these are not cold-session startup measurements.
Post-solve validation and checkpoint writes are also excluded. The reported
sweep time sums measured calls, not every operation of the experiment driver.
Different budgets start separate sweeps with their own previous-plan history;
they are not time snapshots of the same optimization.

This is not another prioritizr benchmark. It neither extrapolates the earlier
function-specific contiguity findings to all prioritizr uses nor assumes
callbacks are universally faster.

## Reproduce

Use the native Gurobi 14, R library and compiler configuration from the earlier
multiobjective experiments. For a fresh measurement, choose a new result
directory inside the repository, preserving the published results:

```powershell
$env:R_LIBS_USER = (Resolve-Path ../gurobi-rcpp-library).Path
$env:GUROBI_HOME = (Resolve-Path ../gurobi14-native).Path
$env:PATH = 'C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin;' + $env:PATH
$env:R_MAKEVARS_USER = Join-Path $PWD 'experiments/gurobi-rcpp/Makevars.local'
$rscript = 'C:/Program Files/R/R-4.4.1/bin/Rscript.exe'
$env:MULTISCAPE_CONNECTIVITY_RESULTS = 'tmp/connectivity-validation-new'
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
To regenerate the committed analysis without solver calls, leave
`MULTISCAPE_CONNECTIVITY_RESULTS` unset and run only `build.R` and `analyse.R`,
then the Python report and QA. Do not run `run.R` against committed CSV with
missing local RDS checkpoints; that script resumes measured solver runs.

Run `report.py`, `qa.py`, inspect all rendered pages, then `verify.py`.
Python requires ReportLab, Pillow, pypdf and Poppler. Hashes normalize text
CRLF to LF for portable Git checkouts.
All stages honor `MULTISCAPE_CONNECTIVITY_RESULTS`. A custom directory puts
its PDF at `informe.pdf` inside that directory; `MULTISCAPE_CONNECTIVITY_PDF`
can override this. With defaults, the PDF uses the output path below.

Outputs: `../connectivity-validation-results/informe.html`, CSV and figures;
`../../../output/pdf/multiscape-motor-conectividad-validacion.pdf`.
