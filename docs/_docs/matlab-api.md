---
title: MATLAB API
author: Tatsumi Imada
date: 2026-11-25
category: Jekyll
layout: post
---

# Run a project without the GUI

`openmebius.api.ProjectClient` provides a noninteractive MATLAB interface for
project creation, experiment import, MDV correction, steady-state MFA, and result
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
| `addBatch(name, Experiments=names, Config=config)` | Creates and persists a ready batch with a stable returned ID. `Description` is optional. Experiment count is derived from the selection. INST-MFA and inherited batches are outside this first API entry point. |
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
