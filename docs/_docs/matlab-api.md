---
title: MATLAB API
author: Tatsumi Imada
date: 2026-11-25
category: Jekyll
layout: post
---

# Run a project without the GUI

`openmebius.api.ProjectClient` provides a noninteractive MATLAB interface for
project creation, experiment import, MDV correction, steady-state MFA, INST-MFA and result
retrieval. Add `src` to the MATLAB path. The MATLAB and Toolbox requirements are
the same as those in [For developers](developer.md). App Designer is not started.

From the repository directory:

```matlab
addpath("src");

% The parent directory must exist, and the project directory must be new.
projectDirectory = fullfile(tempdir, "my-ecoli-analysis");
p = openmebius.api.ProjectClient.create(projectDirectory, ...
    TemplateDirectory = fullfile(pwd, "tutorial", "ecoli", "model"), ...
    Name = "Ecoli analysis", Author = "Researcher", ...
    Organism = "Escherichia coli");

p.importExperiments(fullfile(pwd, "tutorial", "ecoli", ...
    "experiments", "WT_ecoli.xlsx"));
mdvReport = p.calculateMDV();
experimentalMDV = p.getMDVTable("WT_ecoli");

config = p.defaultBatchConfig();
config.iteration = 30;
config.optimizationExecutionMode = 'serial';
batchID = p.addBatch("baseline", Experiments = "WT_ecoli", Config = config);

report = p.validate();
assert(report.IsValid, "%s", strjoin(report.Errors, newline));
outcome = p.run(Seed = 42);
flux = p.getFluxTable(batchID);
fit = p.getFitTable(batchID);
result = p.getResult(batchID);
disp(result.RSS);

% Reopen the same files in another MATLAB session, or in the GUI.
p = openmebius.api.ProjectClient.open(projectDirectory);
flux = p.getFluxTable(batchID);
```

# Public operations

| Operation | Contract |
|---|---|
| `ProjectClient.create(directory, TemplateDirectory=...)` | Copies a model template and creates the canonical project layout. Existing directories are rejected. Optional metadata: `Name`, `Author`, `Organism`. |
| `ProjectClient.open(path)` | Accepts a directory or project settings file. Empty projects can be reopened. Existing format migration and result-to-batch recovery apply. |
| `importExperiments(files)` | Accepts a string array of XLSX paths. Checks every path before copying. Returns `ImportedFiles`, `SkippedFiles`, and `Messages`. Existing destination names are skipped, never overwritten. Workbook content errors propagate from the existing repository; an import is not an all-or-nothing transaction. |
| `getExperimentNames()` | Returns experiment names as a column string array. Names are workbook basenames, including Unicode names. |
| `getExperimentTables()` | Returns value copies in `Information`, `Uptake`, and `Tracer`; changing these copies does not change the project. |
| `getProjectInfo()` | Returns project name, author, and organism as a value struct. |
| `setExperimentInfo(name, Mu=..., ODi=..., ODf=...)` | Updates supplied information fields; requires finite positive growth rate and `ODf > ODi >= 0`. |
| `setUptake(name, substrate, value)` | Sets a finite uptake value with the model's sign convention and units. |
| `getLabelDefinitions(substrate)` | Lists tracer names, atom counts, patterns, and purity ratios. Omit the substrate to list all definitions. |
| `setLabelDefinition(name, atomCount, patterns, ratios)` | Adds or updates a unique named definition and saves `label.json`. Binary patterns start with `#`; ratios must sum to one. |
| `setTracer(name, substrate, labels, ratios)` | Sets a mixture of distinct tracers matching the substrate atom count; ratios must sum to one. |
| `setExperimentTables(tables)` | Sets all three input tables together. Numerical information and uptake columns are required (`NaN` uptake means unset). Validates all tables and recalculates MDVs before saving. Validation or calculation failure restores the previous in-memory experiment state. The individual input setters use the same operation. |
| `calculateMDV()` | Recalculates every imported experiment using the existing correction pipeline, then saves the derived sheets. Returns `HasCalculatedMDV`, `CorrectionMethod`, and `Warnings`. |
| `getMDVTable(name)` | Returns the experimental biomass-corrected MDV table. |
| `defaultBatchConfig()` | Returns the GUI's numerical defaults with `optimizationExecutionMode='serial'` for noninteractive use. |
| `addBatch(name, Experiments=names, Config=config)` | Creates and persists a ready batch with a stable returned ID. `Description` is optional. Experiment count is derived from the selection. For INST-MFA use one of the three time-course algorithms below. Inherited batches are excluded. |
| `getBatches()` | Returns a value copy of the canonical batch table. |
| `updateBatch(id, name, Experiments=names, Config=config)` | Edits an ordinary ready batch without changing its ID. Finished and inherited batches are rejected. |
| `exportScript(path, BatchIDs=ids, Seed=42)` | Writes a rerunnable `.m` script plus a sibling `_inputs` directory containing the current model and experiment workbooks. Omit IDs to include all ordinary steady-state batches. Refuses existing destinations. Each replay creates a new project, recalculates MDVs/MFA, and writes result CSVs. |
| `validate()` | Returns `IsValid`, `Errors`, `Warnings`, and `ReadyBatchIDs`. Checks model rows, MDV presence, pending configuration, and experiment references. Numerical feasibility and detailed measurement validity are checked by the MFA workflow during `run`. |
| `save()` | Persists metadata, experimental inputs and derived sheets, and batch definitions. Creation, import, MDV calculation, and batch registration already persist their changes. |
| `run(Seed=42)` | Saves inputs and executes all ready batches. Returns `BatchRunOutcome` on success. Finished batches are skipped; create a new batch to run another analysis. Errors and cancellation throw identified exceptions, even if no return value is requested. |
| `getResultIDs()` | Lists saved HDF5 result IDs. |
| `getFluxTable(id)` | Returns reactions, best-fit fluxes, and available CI/FVA bounds. Uncalculated CI bounds are `NaN`. |
| `getFitTable(id)` | Returns measured and estimated MDVs and chi-square contributions. |
| `getResult(id)` | Returns a struct containing the best iteration, scalar minimum `RSS`, `threshold`, and calculation-stage `status`. `RSSIdx` identifies the iteration field (`fluxResultNNNN`). |
| `getResult(id, FullHistory=true)` | Explicitly loads the existing full result representation, including per-iteration `RSS`. This may require substantially more memory. |

The project retains the [existing file formats](format.md), including HDF5 and
the result manifest. A result file can also contain an incomplete calculation;
`getFluxTable` rejects a result with no fitted iteration. `status` describes
completed calculation stages, not a statistical acceptance judgment. Successful
execution does not imply a good fit: inspect RSS, the chi-square threshold, and
the measured/estimated MDVs.

# Reproducibility and callbacks

The [interactive CUI](cui.md) guides these same public operations. For example,
inputs and replay can also be configured directly:

```matlab
p.setLabelDefinition("custom [1]Glc", 6, ["#100000", "#000000"], [0.99, 0.01]);
p.setTracer("WT_ecoli", "Subs_Glc", ["custom [1]Glc", "[U]Glc"], [0.8, 0.2]);
p.exportScript(fullfile(p.Paths.RootDirectory, "replay_analysis.m"), Seed=42);
```

Export uses current inputs and batch definitions, including for finished batches;
it does not recover historical inputs from a previous result. Keep the script
and its input directory together. Update its `sourceDirectory` if the installation
moves. The script explicitly serializes all calculation settings and editable
experiment values; label purity is retained in the copied model's `label.json`.

`create` and `open` accept `MDVCorrectionMethod`, defaulting explicitly to
`"skew"`. Other choices are `"matrix"`, `"least-squares"`, and
`"least-squares-with-fraction"`. The API does not read the desktop correction
preference. Specify the same option when reopening a project if you intend to
recalculate MDVs. This option belongs to the client instance; it is not added to
project metadata. Saved derived workbooks and their hashes remain part of the
existing provenance mechanism.

`run(Seed=...)` sets a Twister stream for the run and restores the caller's RNG
state on success or failure. Omit `Seed` to use the current stream. Reproducible
comparisons should use serial execution, identical settings, inputs, MATLAB and
Toolbox versions. Parallel worker streams are not controlled by this option.

`config.optimizationExecutionMode` selects `"serial"` or `"parallel"` for the
nonlinear optimization starts. The public API defaults to serial. The GUI and
older configurations retain parallel execution by default. `config.isParallel`
describes experiment grouping and does not control process workers. Optional
confidence-interval calculations have their own execution settings; the example
leaves them disabled.

`create` and `open` accept a `MessageReporter` callback receiving an
`openmebius.core.notification.Message`. `run` accepts a `ProgressReporter`
callback receiving a struct with `id`, `status`, and overall `rate` (0 to 1).
Callbacks should return promptly and not throw. By default both callbacks do
nothing; no interactive input or dialogs are requested. The existing numerical
libraries may still emit MATLAB warnings.

# Fit an INST-MFA time course

This example reads the tutorial and runs a single start in a new project.
Use the same input labeling for each workbook. Experiment order determines
the column order of the MDV matrix. Use consistent time and rate units.

```matlab
addpath("src");
source = fullfile(pwd,"tutorial","TCA (INST-MFA)");
batch = jsondecode(fileread(fullfile(source,"experiments","batch.json")));
names = string(batch.batches(1).exp);
project = openmebius.api.ProjectClient.create(tempname, ...
    TemplateDirectory=fullfile(source,"model"),Name="Time course");
project.importExperiments(fullfile(source,"experiments",names+".xlsx"));
project.calculateMDV();
cfg = batch.batches(1).config;
cfg.algorithm = 'inst-fisher';
cfg.isINSTMFA = true;
cfg.isCalcCI = false;
cfg.suggestNextFlux = false;
cfg.iteration = 1;
cfg.optimizationExecutionMode = 'serial';
cfg.INSTMFA.integrationTolerance = 1e-6;
cfg.INSTMFA.maxIntegrationSteps = 16384;
cfg.INSTMFA.maxRefinementLevels = 24;
cfg.INSTMFA.constraintTolerance = 1e-8;
cfg.INSTMFA.collocationSteps = 4;
id = project.addBatch("Time course",Experiments=names,Config=cfg);
project.run(Seed=42);
result = project.getResult(id);
disp(result.RSS)
fit = project.getFitTable(id);
```

For multiple time points the table includes `Measured_1`, `Estimated_1`,
`Chi^2_1` and subsequent groups in experiment order. Masked rows have
NaN in the corresponding chi-square columns.

Start with `inst-fisher`. For many free variables, try `inst-adjoint`.
Use `inst-collocation` to fit states and fluxes jointly before Fisher
refinement. Script export remains limited to steady-state batches.
Each solver finds a local solution and assumes fixed positive pool sizes.
Set the INST solver options in `cfg.INSTMFA`. For example, increase
`cfg.INSTMFA.maxIntegrationSteps` to `65536` if a fine time mesh requires
more steps. This keeps the requested integration accuracy unchanged and
can increase memory use and runtime.

All three INST solvers support Grid search intervals. To profile a single
reaction in the example above, insert these settings before `project.addBatch`.

```matlab
cfg.isCalcCI = true;
cfg.CIConf.algorithm = 'Grid search';
cfg.CIConf.grid.executionMode = 'serial';
cfg.CIConf.grid.iteration = 1;
cfg.CIConf.grid.reactions.select = string(cfg.CIConf.grid.reactions.id) == "r8";
```

After the run, read the profile with `history = project.getResult(id,FullHistory=true)`.
The fixed rates and minimum RSS values are in `history.CI.gridSearch.fixedFlux`
and `history.CI.gridSearch.minimumRSS`. Use `history.fluxLB` and
`history.fluxUB` for the reaction limits. Unselected reactions have `NaN` limits.

For an existing `InstationaryObjective` with a directional `MFAProblem`,
use `MFAIterationRunner` to inspect the local fit and its diagnostics.

```matlab
opts = openmebius.mfa.SteadyStateOptions(Algorithm="inst-fisher", ...
    InstTolerance=1e-6,MaxIterations=45,MaxFunctionEvaluations=200);
runner = openmebius.mfa.MFAIterationRunner();
fit = runner.run(objective.Problem,objective.RightHandSide,objective,opts);
disp(fit.Output)
```

`fit.Output` includes the stop reason, the initial RSS, the maximum linear
constraint violation, tangent and adjoint counts, and the final difference
against a stiff ODE integration. The function count includes collocation
loss evaluations and forward trials. It excludes derivatives and final
reference checks. Each row of `trustHistory` stores iteration, previous RSS,
radius, Fisher step length, reduction ratio and acceptance.

To compare solvers on the *saved* TCA measurements, run the following
from the repository root. The benchmark reads the existing HDF5
observations and FVA bounds. Recalculating MDVs from the workbooks may
change the measured values and the resulting RSS.

```matlab
addpath("tools");
[fits,checks] = benchmarkInstationary( ...
    ["inst-fisher","inst-adjoint","inst-collocation","interior-point"]);
```

The comparison uses one common deterministic start, 45 iterations and 200
function evaluations per method. The central-difference control uses a
single width of `1e-6`. Check exit flags and reference RSS before comparing
elapsed times. Timing covers the fit including its final prediction.
`Seconds` measures wall time and `CPUSeconds` measures MATLAB process
CPU time, which can include work on multiple threads.

# Generate synthetic TCA measurements

The precomputed project is in `tutorial/TCA (INST-MFA2)`. To regenerate
both batches, use a new directory and run from the repository root.

```matlab
addpath("src","examples");
output = runInstationaryTutorial(tempname,Iterations=3,Seed=42);
disp(output.ProjectDirectory)
disp(output.Summary)
disp(output.Fluxes)
disp(output.DirectionalFluxes)
```

The example solves the stoichiometric balances using four known independent
rates, then simulates the MDVs by size using a high-accuracy ODE solution.
It checks these against the blockwise ODE solver. It takes the times, pools,
input labeling and workbook layout from the original TCA tutorial. No saved
flux estimate or measured spectrum enters the simulation.

The second series perturbs each MDV after time zero by a Gaussian draw
with standard deviation 0.01 per component, then projects the vector onto
the probability simplex. The projection enforces nonnegativity and unit
sum. It also changes the error distribution near zero. Use the reported
chi-square threshold as a diagnostic. The program generates synthetic
MS intensities using the forward skew matrix and verifies the recovered
MDVs after normal correction and a project reload. CSV files under
`reference` record the generating values alongside the two fits.

# Generate synthetic E. coli measurements

The precomputed project is in `tutorial/ecoli (INST-MFA)`. To regenerate
it, use a new directory and run from the repository root. Fitting both
series takes about 20 minutes. Add `Fit=false` to write only the project.

```matlab
addpath("src","examples");
output = runEcoliInstationaryTutorial(tempname,Iterations=3,Seed=42);
disp(output.PoolSizes)
disp(output.Summary)
disp(output.Fluxes)
```

The example reads the first steady-state `WT_ecoli` result listed in
`tutorial/ecoli/experiments/batch.json`. It caps each exchange rate, the
smaller of the forward and reverse rates, at `ExchangeCap` and solves the
balances again. Net rates, growth and uptake stay unchanged. `PoolSizes`
takes amounts in µmol/gDCW for all 24 metabolites. Fluxes are in
mmol/gDCW/h and times in seconds, so the stored pool size is the amount
divided by 1000 and multiplied by 3600. The default amounts are
illustrative, not measured. `Experiment` selects another strain,
`GlucoseTracer` replaces the glucose label, and `TimePoints` sets integer
sampling times in seconds starting at 0.

Simulation, noise, MS synthesis and verification follow the TCA example.
All model fragments are written, and the fit uses those marked `Used` in
the model MS sheet. The `reference` folder also records the pool sizes
and their turnover times.

# Bounded steady-state fitting (BRACE)

After importing the experiment and calculating its MDVs, run one bounded
search. BRACE (branch and bound with convex EMU relaxation) uses the FVA
bounds and a deterministic start.
While the gap is open, it also refines `localStarts` ranked starts from a
fixed random stream. BRACE uses an analytic EMU Jacobian. The iteration
count for random starts, parallel start mode and finite-difference
settings are ignored. Keep INST-MFA and tracer suggestions disabled. BRACE
supports Grid search and Monte Carlo confidence intervals.

```matlab
config = project.defaultBatchConfig();
config.algorithm = 'brace';
config.brace.maxNodes = 255;
config.brace.maxSeconds = 60;
config.brace.absoluteGap = 1e-6;
config.brace.relativeGap = 1e-4;
config.brace.localStarts = 8;        % Set 0 to skip the ranked local starts.
config.brace.verificationNodes = 0;  % Set a positive budget to verify the fit.
id = project.addBatch("BRACE fit", Experiments="WT_ecoli", Config=config);
outcome = project.run();
assert(outcome.Succeeded);
history = project.getResult(id, FullHistory=true);
t = history.fluxResult0001.braceTrace;
disp(array2table(t(end,:), VariableNames=["seconds","nodes","evaluations", ...
    "RSS","lowerBound","gap","tolerance","openBoxes","stopCode"]));
```

Check the final stop code even when the batch succeeded. Code 1 means the
numerical gap criterion was met and the final point check passed. All
other final codes leave optimality unresolved.
See [the solver description](architecture.md#bounded-steady-state-solver-brace)
for limits and interpretation.

<<<<<<< HEAD
Beta keeps every one-way rate at or below `config.fluxUB` in the forward
=======
BRACE keeps every one-way rate at or below `config.fluxUB` in the forward
>>>>>>> feature/beta-solver
and `-config.fluxLB` in the reverse direction. If these bounds may hold
the RSS up, a warning in the log and the `MessageReporter` names the
reactions. Widen both bounds and refit, for example with
`config.fluxLB = -1000` and `config.fluxUB = 1000`.

## Independent gap verification

Enable verification with `config.brace.verificationNodes = 511` before
adding a batch, or enter the budget in **Verification nodes**. Read the
eight values from `history.fluxResult0001.braceCertificate` as described
in the [result format](format.md). The numerical trace remains available.
To verify an existing low-level fit, supply the independent RHS values.

```matlab
proof = openmebius.mfa.BraceCertificate.verify( ...
    objective, fit.IndependentValues, MaxNodes=511, MaxSeconds=60, ...
    AbsoluteGap=1e-6, RelativeGap=1e-4);
disp([proof.lowerBound proof.upperBound])
disp(proof.status)
```

Pass any additional linear equalities from the fit. Only
`proof.verified` indicates that the gap was proved within tolerance.
`proof.witnessVerified` concerns feasibility and the upper bound alone.
Fixed rates with rounded endpoints can prevent a feasibility proof.

## Confidence intervals in batches

Set `config.isCalcCI = true` and `config.CIConf.algorithm` to
`'Grid search'` or `'Monte Carlo'`. BRACE uses the standard procedures and
refits each grid point or perturbed sample with one bounded search. Select
reactions in the usual Grid search controls. The interval mode, point
count, threshold, alpha and worker count apply. Grid trials and Monte
Carlo multiple runs are not repeated. Each refit has the node and time
limits of a fit and skips verification. A grid endpoint next to a refit
without a feasible fit is NaN. Monte Carlo excludes such samples.

## Profile likelihood intervals

`BraceFluxProfile` computes adaptive profiles for a low-level fit. Each
fixed-value or tail solve can consume a separate fit budget. For arbitrary
linear combinations, including directional and net rates, use one row of
C per requested quantity. The example assumes the first two directional
rates form a reversible pair.

```matlab
C = zeros(2, numel(fit.Flux));
C(1,1) = 1;
C(2,1:2) = [1 -1];
[ci, details] = openmebius.mfa.BraceFluxProfile.interval( ...
    objective, fit.Flux, C, Alpha=0.05, Tolerance=1e-5, MaxSteps=32);
disp(ci)
disp(details.curves{1})  % contrast, fitted RSS, numerical lower bound
```

By default, the cutoff adds the one-degree-of-freedom chi-square quantile
to the reference RSS. This is an asymptotic likelihood-ratio interval for
Gaussian errors with known standard deviations under regularity assumptions.
Use `DeltaRSS` for a chosen increment. Reuse any fit equalities. At each
target the remaining fluxes are refitted, including free effluxes.
Excluding a tail requires a numerical bound on the entire tail. The two
endpoints span all retained components and can enclose gaps.

`Lower` and `Upper` are feasible endpoints within the requested tolerance
of the corresponding outer bounds. A NaN endpoint indicates an unresolved
or canceled search. Inspect `LowerStatus`, `UpperStatus`, `details.inner`
and `details.witnessFlux`. If `details.referenceImproved` is true, refit
the reference before interpreting the interval. These intervals are
conditional on the supplied fit. The independent gap verifier applies to
the base fit only.

## Flux ranges at a fixed RSS cutoff

For a low-level `SteadyStateObjective` with the directional BRACE problem
and a regular fit returned by `MFAIterationRunner`, request one row of
`C` per flux or linear combination. The example assumes reactions 1 and
2 form a reversible pair.

```matlab
C = zeros(2, numel(fit.Flux));
C(1,1) = 1;
C(2,1:2) = [1 -1];
[ranges, info] = openmebius.mfa.BraceFluxProfile.enclose( ...
    objective, fit.Flux, 1.0, C, Passes=8);
disp(ranges)
disp(info.rssCutoff)
```

The cutoff is the recomputed reference RSS plus the supplied increment
(here 1.0). Supply the same `LinearEqualityMatrix` and
`LinearEqualityRightHandSide` options used for fitting. The solver varies
free effluxes jointly. It propagates intervals and solves auxiliary LPs on
the convex relaxation. The numerical outer bounds can include unattainable
values. They have no assigned statistical confidence level. The singular
values and local nullity describe the weighted Jacobian at the reference
in equality-reduced coordinates, before imposing active inequality bounds.

# Executable tutorial and verification

```matlab
addpath("src", "examples");
output = runSteadyStateTutorial(fullfile(tempdir, "ecoli-api-demo"));

% Three separate fits, using all existing ecoli experiment workbooks:
output = runSteadyStateTutorial(fullfile(tempdir, "ecoli-api-all"), ...
    Experiments = ["WT_ecoli", "Δpgi_ecoli", "Δzwf_ecoli"], Iterations = 3);
```

The example uses three optimization starts and disables finite-difference
step-size search for a short workflow demonstration, not a convergence study.
Use `StepSizeSearch=true` to enable that search. It writes HDF5/manifest files and flux/fit CSVs
under the new project's results directory. It does not modify tutorial sources.

```matlab
addpath("tests");
runFastTests();
results = runtests(["tests/ProjectClientTest.m", ...
    "tests/ProjectClientIntegrationTest.m"]);
assertSuccess(results);
```

The integration test runs real ecoli MFA with a fixed seed, verifies saved results
and reopening, and compares flux, RSS, and predicted MDVs against a direct run
through the application controller shared with the GUI. Its two starts and
disabled finite-difference step-size search keep it bounded; it is not a claim
to reproduce the optimum of the tutorial's saved thirty-start analysis.
