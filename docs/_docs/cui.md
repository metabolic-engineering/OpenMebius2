---
title: Interactive CUI
author: Tatsumi Imada
date: 2026-11-25
category: Jekyll
layout: post
---

# Starting the CUI

In the MATLAB Command Window, make the repository the current folder and run the commands below.
The CUI needs the same MATLAB release and toolboxes as the [MATLAB API](matlab-api.md).
It does not launch App Designer.

```matlab
addpath("src");
p = OpenMebius2CUI();

% Resume an existing project
p = OpenMebius2CUI("C:\analyses\ecoli");
```

On exit, the CUI returns the `ProjectClient` of the open project.
If you exit before creating or opening a project, it returns an empty array. After the CUI exits,
you can keep using the public API, for example `p.getBatches()`. The CUI targets steady-state MFA
and uses the same project format as the existing GUI.

# Basic operation

Select an action by its number, and press Enter to accept the value shown in square brackets.
Paths that contain spaces can be entered as is. Surrounding double quotes are also accepted.

| Input | Effect |
|---|---|
| `?` | Show help for the current field |
| Enter | Accept the default value shown |
| `:back` | Cancel the current form and return to the menu |
| `:quit` | Exit, keeping all completed operations. The form in progress is discarded |
| `1,3` / `all` | Numbers for a multiple selection / all items |
| `y` / `n` | Answer a confirmation |

Numeric fields accept numeric notation such as `1e-6`. MATLAB expressions such as `1/3` are not evaluated.
Invalid numbers, out-of-range values and invalid ratios are asked for again. If the API returns an
input or calculation error, the CUI shows the error and returns to the menu. Entering `:back` later
does not undo other operations that were already completed.

# Projects and inputs

At startup, choose whether to create a new project or open an existing one.
A new project copies a template under `model`, or a model directory you specify directly.
The parent folder of the destination must already exist, and the project directory name must not be in use.
You then set the project name, author, organism, and the MDV natural isotope correction method.

The correction method is one of `skew`, `matrix`, `least-squares` and `least-squares-with-fraction`.
It is used in the CUI session and in exported scripts. You also choose it when reopening an existing project.

| Menu | Input help and processing |
|---|---|
| 1 Import experimental data | Specify an XLSX file or directory. Select multiple files by number. Files are copied into the project; files with the same name are skipped |
| 2 Experiment information | Select an experiment and enter `mu > 0`, `ODi >= 0`, `ODf > ODi`. Current values are shown |
| 3 Substrate uptake rates | Select an experiment and a substrate or exchange metabolite, then set the rate. Use the sign and unit of the model |
| 4 Label definitions and tracer mixtures | Add or update tracer definitions and purity, or set the mixture ratios per experiment and substrate |
| 5 Calculate and review MDVs | Correct and save the MDVs of all experiments, and show the MDVs of the selected experiment |
| 10 Show current inputs and batches | Show experiment information, uptake rates, tracer mixtures and batches |

Raw MS intensities are imported from experiment XLSX files in the existing format. The CUI does not
edit MS peak cells. See [Data format](format.md) for the workbook layout.
When you confirm experiment information, rates or tracer mixtures, the inputs are validated, the MDVs
are recalculated, and the result is saved. A change that fails validation or MDV calculation is not
applied to the in-memory experiment data either.

Tracer mixture candidates are limited to definitions whose substrate and atom count match.
Enter the ratios in the order of selection, for example `0.8,0.2`. Each ratio is between 0 and 1, and the total is 1.
For definition purity, for example for `[1]Glc` with 6 carbons, enter the patterns `#100000,#000000`
and the ratios `0.99,0.01`. A uniquely named definition can be updated under the same name.
To change the atom count, or when a name is duplicated in the existing model, use a new name.

# Calculations and results

Menu 6 adds a batch or edits a batch that is ready to run.
Selecting a finished batch creates a new batch that inherits its settings.

The settings are: experiment selection, number of initial points, time limit for the initial point
search, serial or parallel execution, number of workers, FVA lower and upper bounds, flux bound
constraints during optimization, finite-difference step size search, confidence interval method and
number of trials, and random seed. Selecting multiple experiments fits them simultaneously.
Other solver settings keep their existing values and can also be changed in the exported script.

Menu 7 validates the inputs and, after confirmation, runs the batches that are ready.
Menu 8 shows the RSS, the chi-square threshold, the flux table, and the measured and estimated MDVs of a saved result.
Do not judge the fit only by the calculation finishing; check the RSS and the MDV agreement.
Results reflect the inputs at calculation time. Inputs edited later are not reflected until you recalculate.

Execution is serial by default. The random seed starts at 42 and resets to 42 when the CUI is reopened.
Serial or parallel execution of the grid search can be chosen separately from the optimization.
Parallel optimization and Monte Carlo confidence intervals require Parallel Computing Toolbox.
The seed does not control the random streams of parallel workers. When comparing numbers, use serial
execution and the same MATLAB release, toolboxes and source version.

# Replay script

In menu 9, specify the batches, the output `.m` file name and the seed.
You can export before calculating. The output consists of the following two items.

```text
replay_analysis.m
replay_analysis_inputs/
    model/          # current model, including label definitions and purity
    experiments/    # imported experiment workbooks
```

Keep both together. Existing scripts and input directories with the same name are not overwritten.
Output into the model or experiment directories is refused. The script name must be a valid MATLAB identifier.

```matlab
run("C:\analyses\replay_analysis.m");
```

The script states explicitly the experiment information, uptake rates, tracer mixtures, correction
method, all batch settings and seed as of export. Label purity in the model is stored in the attached
`label.json`. The script recalculates from the **inputs at export time**, not from the inputs embedded
in past results. It runs even if the original project is moved. If OpenMebius2 is installed in a
different location, change `sourceDirectory` at the top of the script.

Each run creates a new project in the same folder as the script, calculates MDVs and MFA, and saves
HDF5 files, a manifest, and CSV files of the flux and MDV comparisons.
After the run, the workspace contains `p`, `projectDirectory`, `batchIDs`, `fluxTables`,
`fitTables` and `RSS`.

# Checking with the ecoli tutorial

When creating a new project, specify the model path `tutorial/ecoli/model`, and import
`tutorial/ecoli/experiments/WT_ecoli.xlsx`.
Accept the existing experiment information, rates and tracer mixtures, and calculate the MDVs.
For a quick check, use 2 initial points, a 60-second initial point search, serial execution, no
finite-difference step size search, no confidence intervals, and seed 42. This checks the workflow
only; it is not a convergence assessment.

The automated tests reproduce the same interactive session through input callbacks and run the real solver.
They move the original project, run the exported script, and check that the fluxes, RSS and estimated MDVs agree.

```matlab
addpath("src", "tests");
results = runtests(["tests/InputPrompterTest.m", "tests/MatlabLiteralTest.m", ...
    "tests/ProjectClientInputTest.m", "tests/ConsoleApplicationTest.m", ...
    "tests/ConsoleApplicationBoundaryTest.m", "tests/ConsoleReplayIntegrationTest.m"]);
assertSuccess(results);
```

`InputFcn` receives a prompt and returns a string, and `OutputFcn` receives the text to display.
The automated tests replace these two. You do not need to specify them in normal use.
