# Overnight connectivity study — 2 December 2026

## FINAL RESULT — experiments, analysis and visual QA complete (06:45 UTC)

Steps 1-6 completed within the eight-hour limit. Main bank:193 runs,18 pilots,
six identical-work controls;676 tabulated native oracle checks plus30 independent
subset-DP/exhaustive checks and36 fixed-model R/Rcpp checks. PDF20 pages and HTML
are generated, all pages visually reviewed, figure accents normalized for the C
graphics locale, zero replacement glyphs/short orphan pages in final render.

Critical correction to earlier chronological notes below: the apparent OPTIMAL
204.195 for g30a was FALSE. Independent exact DP gives203.083, feasible in the
same model. Official R, native logging and native plain reproduce the bad12.0.2
certificate. Both main-bank occurrences are quarantined. NetworkCuts=0 and an
isolated14.0.0 replay avoid the observed false claim in180s; vendor14.0 notes
document a compatible network-cut fix, attribution not vendor-confirmed.

All nine exact optima independently reconstructed in~0.15s native DP total
(few fixed terminals ONLY). Best observed MIP+stochastic plans within0.98% of
these optima, while valid reported MIP gaps remain large in most cases. Native
network reuse is6-8x faster internally at identical100-node work, not whole-solve.

Final deliverables: output/pdf/multiscape-conectividad-callbacks-informe.pdf and
experiments/gurobi-rcpp/overnight-results/informe.html; CSVs/maps/source included.
No new public production API or GECOT experiment. Remaining housekeeping at this
checkpoint: final git commit/push and goal completion. Chronology follows.

User authorized steps 1–6, autonomously, no questions, at most eight hours.
Work began around 00:18 UTC / 01:18 Europe/Madrid. Hard stop 08:18 UTC;
reserve the last hour for analysis/report/verification. Do not edit running R sources.

## Protocol and checkpoints

1. Correctness: original fractional-separator oracle, 30 permutations of a 3x3
   counterexample, seven equivalent native variants, 15 random 3x3 graphs
   (including disconnected cases), four 12x12 tree path-union oracles.
   Completed successfully on installed prioritizr 8.1.0 and GitHub 9.0.1.1;
   293 native result rows per version, plus 30 direct reused-mincut checks each.
   Both prioritizr versions: 4/30 correct, 3/30 wrong finite, 23/30 false infeasible.
2. Audit latest prioritizr GitHub main 1461139cdca5b8f8808682d71f649578452c50db
   (DESCRIPTION 9.0.1.1); source cloned to sibling prioritizr-overnight-audit;
   isolated source install COMPLETE in prioritizr-overnight-library. Minimal
   3-vertex reproducer also confirmed on current version (path 2-1-3 versus 1-2-3).
3. Constructive multistart and terminal-metric MST starts, leaf pruning and local
   reconnections; share identical start across equivalent formulations per instance.
4. Preprocessing: components, mandatory separating articulations, positive-cost
   leaf elimination, incumbent cost constraint; K obtained by mandatory costs plus
   cheapest optional costs, tighten single-commodity flow capacity to K-1.
   Leaf removal and cost cutoff preserve optima, not every higher-cost feasible plan.
5. Native callback profiling, root-only and 32-sink variants, reuse split-network
   topology within each separation call; MIPSOL lazy enforcement always enabled.
6. Phases: pilot COMPLETE (18 jobs, 10s), screen (60s, nine cases x 12 methods), long (300s,
   five cases x four methods), extended (900s, two cases x three methods).
   Cases include 20/30/40 grids with 4/6/8 terminals, a second cost seed, holes,
   bottleneck and tree. Adapt phases to results and remaining budget.

## Active run / next actions (00:36 UTC)

- Screen is RUNNING, exec session 5532. Log overnight-screen.local.log, checkpoint
  overnight-results/screen.csv. First g20a methods in progress. Do NOT edit
  overnight-run.R or overnight-functions.R while this process runs.
- After screen: remove assertion mipsol_dropped==0 for long runs (recording can
  truncate safely; connectivity enforcement never truncates). Add MaxMemUsed
  diagnostic from Gurobi 12.0.2 header; long-stage memory comparison is sufficient.
- Consider the prepared all_anchor_strength() in overnight-extra-functions.R:
  valid BFS-layer cuts rooted at EVERY mandatory terminal, not only one root.
  Test against all legal 3x3 subsets/exhaustive optima before benchmarking.
  Add multi_static/multi_frac methods in screen append-only, then select longer
  runs adaptively. Need add plotting labels/colors if used.
- Optional fixed-node comparison frac_all/frac_reuse with Heuristics=0 and
  NodeLimit~100 for a cleaner speed comparison at matching search work.
- Optional overnight-heuristic-sweep.R: 1/5/30 s stochastic route perturbations;
  run sequentially after main solver phases. Use only primal plans, never a
  restricted-problem bound as a global certificate. Integrate actual results in report.
- Analysis script overnight-analyze.R and report generator overnight-report.py
  already written but NOT yet executed. Must run after benchmarks and visually
  verify generated PDF. Report text needs actual final findings/recommendations.
- Python bundled runtime has reportlab/pypdf/pdfplumber/pypdfium2/PIL; no fitz.
  Poppler pdftoppm/pdfinfo are available via PATH. Final PDF output/pdf/.
- solve deadline.rds explicitly set to 2026-12-02 07:10 UTC (leave >1 h report
  before hard stop 08:18 UTC). Planned experiments should finish much earlier.
- source-hashes.json and manifest.json record machine, versions and frozen sources.
- Native bridge run.R regression PASS (9 models + validation/error checks).

## Prepared additions (00:58 UTC, NOT yet tested)

- Initial screen session 5532 still running (g30a). Its R sources remain untouched.
  The monitoring exec g7:234 was terminated only to free orchestration; this did
  NOT stop R. Continue polling session 5532 <=60 s and read overnight-screen.local.log.
- bridge.cpp was extended AFTER sourceCpp loaded in the existing screen process;
  therefore screen uses its ORIGINAL compiled DLL (SHA in source-hashes.json).
  New source adds MaxMemUsed and OPTIONAL native primal repair via GRBcbsolution;
  repair-heuristic.h greedily joins candidate components with weighted shortest
  paths, prunes nonmandatory leaves, sends PU values and GRB_UNDEFINED auxiliaries.
  Gurobi validates/completes proposals; default repair=false. MUST compile/test.
- overnight-extra-checks.R: 15 exhaustive 3x3 graphs x four extra variants,
  all-anchor static-row preservation for every legal subset, and a 12x12 repair
  test requiring proposals>0 and valid final solution; memory attribute>0.
- overnight-run-v2.R is a COPY of the original frozen runner plus extra modes.
  DO NOT run concurrently with screen. After initial screen completes, run:
    extra-checks.R, run.R regression, then v2 extra, v2 fixed, v2 long, v2 extended.
  extra = all-anchor static/cuts + repair static/cuts, 60s all nine cases.
  fixed = original vs reused separator, Heuristics=0, NodeLimit=100, three grids.
  long = 300s five cases, pre_static/tight_flow/frac_select + best multi variant
  + best repair variant (chosen by mean 60s non-tree gap; choice recorded CSV).
  extended = 900s g30a/g40a, tight_flow plus two best remaining long methods.
  This should fit before solve deadline with time for report.
- Must update overnight-analyze.R to union differing CSV columns, include extra,
  exclude fixed from main perf counts, include extra correctness count and memory/
  repair profiling; add multi_static/multi_frac/repair_static/repair_frac labels.
  Current plots/progress/maps hardcode older method subsets: generalize to selected
  long methods and choose four map methods (baseline + flow + multi + repair).
- Report generator needs new labels, actual findings, injected-repair/all-anchor
  results, and optionally stochastic heuristic sweep outputs (run sequentially).

## Autonomous queue configured (01:11 UTC)

- Sequential PowerShell workflow RUNNING in exec session 96565, currently waiting
  for screen PID 37780 to exit. Initial screen session 5532 remains active; latest
  g30b (~halfway through grids). Workflow then requires exactly 108 screen rows,
  runs extra-checks and fresh 9-case bridge regression, extra/fixed/long/extended,
  stochastic heuristic sweep, analysis and PDF generation. Failures stop the queue.
- Workflow script overnight-workflow.ps1; phase checkpoint workflow-state.json.
  Native stderr pipeline behavior tested successfully; locale warnings do not stop it.
- Long/extended selection improved: best FLOW variant chosen from the 60s screen
  by mean non-tree gap (not hardcoded tight_flow); best selective fraction variant,
  plus best multi-anchor and repair variants; pre_static baseline retained. Five
  methods x five cases at 300s. At 900s use selected flow + two best remaining
  methods on g30a/g40a. Selection CSVs record choices. No significance claims.
- Analysis now unions schemas, includes extra but excludes fixed/pilot in main
  counts, validates stochastic plans, adds memory/repair accounting and new plots.
  Report handles new labels, native repair, work-control/memory and sweep tables.
  All prepared R/Python sources parse. Actual plotting/PDF QA still pending.
- Need final data-driven findings/recommendations in report; current prose is
  primarily protocol plus computed tables and diagnostic findings. Inspect actual
  winners, certification gaps, cut/runtime metrics and compare 60/300/900.
- Need final git commit/push if appropriate, targeted README update, ignore large
  RDS/checkpoints; do not merge. User expects final PDF/HTML + visible graphs.

## Last preparation update (01:32 UTC)

- Added multi_flow (SCF + layers from all terminals) to extra stage: now FIVE
  variants x nine cases; extra exhaustive checks now 15 x five = 75 rows. It is
  eligible for best-flow selection at 300/900 s. R sources parse after additions.
- Updated plot/report labels and schema handling. Need verify real plots/PDF later.
- Exact initial-screen C++ source recovered under snapshots/bridge-screen.cpp;
  SHA256 matches source-hashes.json (1021275643B08A1DED9C8DF65CFC6C972D4D538DC1C9691DCB88C948AB82ED7A).
  load-bridge.R now permits MULTISCAPE_BRIDGE_SOURCE for replaying this snapshot;
  default remains the new bridge.cpp. Initial running screen already loaded old
  DLL so is unaffected. No original screen R source changed.
- Initial screen still running (40b), workflow 96565 waiting. No monitor exec
  cell currently active; resume <=60s polling. Goal active, deadline unchanged.
- Useful final-report additions to consider from actual data: compare historical
  prioritizr bounds for the same 9020/9030 instances with new valid heuristic costs
  (may directly exceed feasible UB, reinforcing comparator warning); distinguish
  model compilation in R from one-time Rcpp compilation (already clarified).

## FINAL scope addition (01:46 UTC) — stop expanding after this

- Added mandatory_static: same pre_static model, but a lazy component cut uses a
  bound-fixed mandatory representative when present, preserving RHS=1. The old
  first-vertex representative can become optional later, weakening its LP cut.
  This isolates a cheap, mathematically valid lazy-cut strengthening.
- Extra stage now SIX variants x nine cases; exhaustive extra checks 15 x six=90.
  Eligible for best dynamic-method choice in long stage along with fractional
  reuse/select/root. Five long methods remain. No further experiment expansion;
  expected finish ~06:40 UTC plus QA before hard stop 08:18 UTC.
- Current 60s initial screen running holes20. Workflow 96565 still waits for PID
  37780; original screen unchanged. No monitor exec cell currently active.
- Exact frozen C++ snapshot reverified after additions; reconstruction helper
  updated and SHA matches. New C++ features still await compile/extra-check gate.

## Milestone update (02:29 UTC)

- Initial screen COMPLETE, 108 jobs (03:08:42 Europe/Madrid). Session 5532 ended.
- All new C++ compiled and extra gate PASS: 314 connected subsets preserve all
  all-anchor static rows; 90 native solves match 15 exhaustive graph oracles.
  12x12 repair submits 120 proposals / 15s, final cost 73.781 equals valid initial.
  MaxMemUsed works (0.040852748 GB). New 9-model R/C bridge regression PASS.
- Sequential workflow exec session 96565 RUNNING extra stage, currently g30b
  (~18 of 54 jobs). Monitor cell g7:263 terminated only to make these updates;
  no solver stopped. Resume monitoring session 96565 at <=60s intervals.
- New results: g20a multi_frac LB96.923 gap26.3% versus original frac_select
  LB88.041 gap33.1%; g20b multi_frac LB100.730 gap25.9% versus old88.0/35.2%.
  g30a multi_flow UB204.195 LB145.702 gap28.6%, multi_frac UB205.833 LB145.256
  gap29.4%, much better bounds than original flow_static128.725. Native repair
  has not improved costs on first three cases; do not claim submissions accepted.
- No further expansion. Workflow will run fixed -> long -> extended -> sweep ->
  analysis -> PDF automatically; manual final QA and actual findings remain.
- Added experiment .gitattributes to preserve source LF checksums; ignored bulky
  raw RDS runs/input/sweep/deadline/state/QA. Source-hash manifests paths sanitized
  to repo-relative; machine hostname removed. Do not upload transient logs or
  personal absolute paths. Manifests otherwise preserve original hashes.
- PDF generation code has detailed protocol/calculated tables but still needs
  data-driven executive findings/recommendations after actual results finish.

## Analysis preparation update (02:53 UTC)

- Workflow 96565 still running, extra stage bottle20 (last non-tree case). No
  monitor exec cell currently active. It will proceed automatically through fixed,
  long, extended, sweep, analysis and PDF. All benchmark sources remain frozen.
- Extra observed: all-anchor strengthening robustly improves bounds; combo MIPNODE
  competitive with all-anchor flow. g40a: multi_static198.371, multi_frac200.488,
  multi_flow201.432 (all UB324.201) versus old flow_static185.677 / old frac163.500.
  g40b repair_frac finds UB347.991 versus initial355.565; repair_static348.955.
  g40b multi_flow LB218.658. This is the first primal improvement with repair.
  bottle20 multi_frac LB112.342 gap16.65% vs old frac92.023 gap31.73%.
- Analysis now exports time-to-gap.csv (first observed own gap≤5% / ≤1%, NA
  censored), unifies heatmap scale and green-good/red-bad colors. Heuristic prep
  times use median per case across recorded runs. All sources parsed successfully.
- Report clarifies submitted cuts are NOT unique/retained cuts (some user-cut
  submissions exceed 100k), deferred GRBcbsolution work not in inner repair timer,
  compilation/serialization timing exclusions, Gurobi memory kept in raw GB to
  avoid ambiguous GB→MiB conversion.
- Still required: run final analysis/PDF (queued), inspect actual findings,
  add executive recommendations using actual winners, render PDF with Poppler and
  inspect all pages/contact sheets; fix layout, README, provenance and git commit.

## Long phase started (02:58 UTC)

- extra COMPLETE: 54 jobs. fixed COMPLETE: six runs at exactly 100 nodes,
  Heuristics=0. Same UB/LB, node counts, lazy/user cut and mincut-call counts.
  Original/reused fractional time ratios: ~6.29 (20), ~6.04 (30), ~8.21 (40).
- long RUNNING in workflow exec session 96565. Selected: pre_static, multi_flow,
  frac_select, multi_frac, repair_frac. 300s, five cases, 25 jobs. All checkpointed.
  Afterward automatically extended 900s (g30a/g40a, flow + top two others),
  sweep, analysis and PDF. No monitor exec currently active; resume <=60s polling.
- Source/audit metadata sanitized; ignored large transient RDS; LF attributes added.
- Report now includes calculated executive comparison at 60/300 s and historical
  prioritizr contradiction: previous 20/30 bounds 136.571/209.501 exceed currently
  validated connected plans 131.503/205.833. Actual source CSV read/verified.
- Need final executive recommendations, full final analysis and visual QA, README,
  commit and final Spanish response with PDF/HTML and a visible figure.
- Timing: goal started ~00:17 UTC; hard deadline ~08:17 UTC. Solver deadline
  07:10 UTC. Workflow projected end ~06:35 UTC, leaving report/QA buffer.

## Important long-stage findings (04:11 UTC)

- Workflow exec 96565 still RUNNING long, 15/25 jobs completed; remaining holes20
  and bottle20. No monitor exec active currently. Resume <=60s polling.
- g30a multi_flow CERTIFIED OPTIMAL 204.195 in ~157 s (budget300); its 60s own
  gap was ~29%. repair_frac reaches the same optimal cost at300s but own LB126.13
  remains weak. Other callbacks still205.833, only0.8% above true optimum.
- g20a: increasing60→300 barely improves bounds; strong multi_frac60 LB96.923
  exceeds both old frac_select300 LB89.224 and multi_flow300 LB93.337.
- g40a remains difficult at300: multi_frac LB203.083, multi_flow LB201.534,
  both UB324.201; old frac_select LB164.489. 900s stage needed for comparison.
- Added separate vertical axes for incumbent/bound plots (caption explicit), and
  family-map figure09 (holes/bottleneck/tree) with actual adjacency drawn.
- Need final source parse/analysis runtime, report actual conclusions, PDF visual
  QA and git/README. No more benchmark expansion; queued sequence unchanged.

## Independent exact-reference addition (04:34 UTC)

- Workflow96565 still long; all holes20 runs complete, bottle20 last case. No
  monitor exec active. Resume. Benchmarks unchanged; this addition runs ONLY in
  analysis after all timed solves, so no CPU benchmark interference.
- Added steiner-oracle.cpp + overnight-oracle.R: exact positive node-weighted
  Steiner subset DP (Dreyfus-Wagner), appropriate for just4/6/8 mandatory terminals.
  D[S,v] merge subtracts cost[v], then multi-source Dijkstra. Reconstructs plan.
  Native state guard k≤12 and cells≤30million. Nine max8-terminal cases tiny enough.
- Oracle is sourced at start of overnight-analyze.R (queued after all solver
  phases/sweep); validates30 random3x3 graphs against all512 subsets, then all nine
  large plans, compares EVERY MIP bound/objective against exact optimum. NOT YET
  COMPILED/RUN. If reconstruction/test fails, stop and fix before reporting.
- Algorithm source verified from Buchanan/Wang/Butenko2017, author-hosted PDF
  https://austinlbuchanan.github.io/files/nwst-mwcs.pdf, algorithm1 pp5-6 matches
  merge/Dijkstra recurrence. Report cites it and sharply limits DP applicability:
  few fixed terminals + positive node costs, NOT general multiscape targets/actions.
- Analysis adds exact_optimum/true_excess_percent, exact-oracles.csv,30 oracle
  checks, native times. MIP-only pooled certificates kept separate from DP exact
  reference. Progress dashed line now DP optimum; tables report both certificates.
- New report section9a describes exact oracle and table, with computed cover note
  if it succeeds. Needs actual results/visual QA. Oracle RDS ignored. R/Python
  sources parse; C++ runtime validation pending after timed experiments.
- No further expansion. Goal hard stop08:17UTC; solver deadline07:10UTC. Current
  projection final benchmarks~06:20-06:35UTC, leaving QA buffer.

## Extended stage / QA preparation (05:05 UTC)

- long COMPLETE25 jobs. extended RUNNING, exec session96565. First g30a flow
  OPTIMAL204.195 again158.197s. Remaining g30a multi_frac/repair_frac900each;
  then g40a multi_frac/repair_frac/multi_flow900each. Project finish~06:18UTC.
  Afterward queued sweep -> analysis (including NEW exact DP reference) -> PDF.
  No monitor exec active currently; resume <=60s polling.
- Queued oracle NOT YET run; if any failure, inspect logs before trusting report.
- Added overnight-qa.py to render PDF with Poppler (fallback pdfium), save all
  pages/contact sheets and text QA under tmp/pdfs (ignored). Run with bundled
  Python after report generation, view ALL contact sheets and dense full pages.
- Remaining final work: actual executive recommendations, README protocol/results,
  final hashes/manifest counts, complete PDF layout review/fixes, git commit/push
  if appropriate. No questions. Hardstop08:17UTC. Plenty buffer if projected end.

Scripts: overnight-functions.R and overnight-run.R. Phase CLI argument:
correctness/pilot/screen/long/extended. Each solve checkpoints CSV and full
native output/progress/selection under overnight-results/runs. Completed IDs
are skipped on restart. Deadline stored in overnight-results/deadline.rds.
OVERNIGHT_OUTPUT can isolate diagnostic results. All work on
codex/gurobi-callback-tests. No merge into main requested.

R setup: R_LIBS_USER sibling gurobi-rcpp-library, GUROBI_HOME C:/gurobi1202/win64,
PATH prepend C:/Msys64/ucrt64/bin;C:/Msys64/usr/bin, R_MAKEVARS_USER
experiments/gurobi-rcpp/Makevars.local. Rscript C:/Program Files/R/R-4.4.1/bin.

Deliver report with graphs, maps, exact correctness counts, shared valid bounds,
primal/dual progress, callback costs, preprocessing overhead and limitations.
Do not treat prioritizr restricted-model bounds as bounds for the full problem.
