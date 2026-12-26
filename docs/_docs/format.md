---
title: Data format
author: Tatsumi Imada
date: 2025-10-03
category: Jekyll
layout: post
---

# Model data format

Metabolic model consists of an Excel file defining the metabolic network, ```metabolic_network.xlsx```, a ```label.json``` file defining labeling information, and an image file of the metabolic map, ```metabolic_pathway.tiff```.
Each file is described below.

## Metabolic model Excel file

The metabolic model Excel file consists of these sheets, ```info```, ```model```, ```MS```, ```atom```, ```biomass```, and ```position```.

| Sheet name     | Description                                             |
| -------------- | ------------------------------------------------------- |
| ```info```     | General information about the model                     |
| ```model```    | Definition of reactions in the metabolic model          |
| ```MS```       | Observed mass fragments for metabolites                 |
| ```atom```     | The number of atoms for each element in the metabolites |
| ```biomass```  | The biomass coefficients for the biomass equation       |
| ```position``` | Positions of reactions in the metabolic map image       |

### info sheet
The ```info``` sheet contains general information about the model, such as the model name, author, date, and description.

{: align="center"}
![info_sheet](../../assets/images_dataformat/model_info.png)

### model sheet
The ```model``` sheet defines the reactions in the metabolic model. Each row represents a reaction, with columns for reaction ID, reaction, and atom mapping information.
Each reaction is represented in the format "A + B --> C + D", where A, B, C, and D are metabolite IDs.

#### Reaction format

| Symbol    | Meaning                               |
| --------- | ------------------------------------- |
| (space)   | Separates each metabolite and symbol. |
| ```+```   | Indicates multiple metabolites.       |
| ```-->``` | Indicates the irreversible reaction.  |
| ```<=>``` | Indicates the reversible reaction.    |

| Metabolite name | Meaning                                                                             |
| --------------- | ----------------------------------------------------------------------------------- |
| ```A```         | Indicates metabolite A.                                                             |
| ```Subs_A```    | Indicates substrate A and this metabolite will become efflux reaction in the model. |
| ```Sym_A```     | Indicates symbiotic metabolite A such as a succinate.                               |

| Column name       | Description                                                                                                                                                                         |
| ----------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ```ID```          | Reaction ID, that must be unique in the model.                                                                                                                                      |
| ```Reaction```    | Reaction formula as described above.                                                                                                                                                |
| ```Transition```  | Atom mapping information for the reaction. The number of parts must match that of the reaction. Each part describes the mapping from substrate to product.                          |
| ```Independent``` | Boolean value indicating whether the reaction sets as independent (TRUE) or dependent (FALSE) in the model. If TRUE, the reaction flux will be enforced to be independent variable. |

{: align="center"}
![model_sheet](../../assets/images_dataformat/model_model.png)

### MS sheet
The ```MS``` sheet lists the observed mass fragments for metabolites. Each row corresponds to a metabolite, with columns for metabolite ID, name, and the mass fragments observed in the experiment.

| Column name      | Description                                                                                                                                                |
| ---------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------- |
| ```ID```         | Metabolite ID, that must not be duplicated in the model (including model shhet).                                                                           |
| ```Reaction```   | Reaction formula for producing the metabolite to be measured.                                                                                              |
| ```Transition``` | Atom mapping information for the reaction. The number of parts must match that of the reaction. Each part describes the mapping from substrate to product. |
| ```Used```       | Boolean value indicating whether the mass fragment is used (TRUE) or not (FALSE) in the model fitting.                                                     |

{: align="center"}
![ms_sheet](../../assets/images_dataformat/model_ms.png)

### biomass sheet
The ```biomass``` sheet defines the biomass coefficients for the biomass equation. Each row represents a metabolite and its coefficient in the biomass equation.

| Column name     | Description                                                                            |
| --------------- | -------------------------------------------------------------------------------------- |
| ```Precursor``` | Metabolite name in the biomass equation (must match the metabolite name in the model). |
| ```Biomass```   | Coefficient of the metabolite in the biomass equation in ```mmol gDCW^-1```.           |

{: align="center"}
![biomass_sheet](../../assets/images_dataformat/model_biomass.png)

### position sheet
The ```position``` sheet specifies the positions of reactions in the metabolic map image.

| Column name | Description                                                                   |
| ----------- | ----------------------------------------------------------------------------- |
| ```ID```    | Reaction ID, that must match the reaction ID in the model sheet.              |
| ```x```     | X-coordinate of the reaction position in the metabolic map image (in pixels). |
| ```y```     | Y-coordinate of the reaction position in the metabolic map image (in pixels). |

{: align="center"}
![position_sheet](../../assets/images_dataformat/model_position.png)

## ```label.json``` file
The ```label.json``` file defines the tracer labeling information for each substrate metabolite.
In general, the file is automatically generated when the user inputs tracer information through the GUI.
Each metabolite is represented as a JSON object, with the following structure:

```json
{
    "x_1_Glc": {
        "name": "[1]Glc",
        "num": 6,
        "label": [
            "#100000",
            "#000000"
        ],
        "ratio": [
            0.99,
            0.01
        ]
    },
    "x_12_Glc": {
        "name": "[12]Glc",
        "num": 6,
        "label": [
            "#110000",
            "#100000",
            "#010000",
            "#000000"
        ],
        "ratio": [
            0.98,
            0.01,
            0.01,
            0
        ]
    },
    ...
}
```

| Key         | Description                                                                                                      |
| ----------- | ---------------------------------------------------------------------------------------------------------------- |
| Tracer key  | Tracer key generated from a tracer name automatically (e.g., ```x_1_Glc```). Edited manually is not recommended. |
| ```name```  | Tracer name (e.g., ```[1]Glc``` for glucose labeled at carbon 1). ```name``` was defined by the user.            |
| ```num```   | Number of labeled atoms in the metabolite (e.g., 6 for glucose).                                                 |
| ```label``` | List of labeling patterns represented as binary strings (e.g., ```#100000``` for glucose labeled at carbon 1).   |
| ```ratio``` | List of fractions corresponding to each labeling pattern. The sum of the ratios must be 1.                       |

# Experiment workbook

Each experiment is stored as an `.xlsx` workbook in `experiments/`. The workbook
name, without its extension, is the experiment name used by Batch definitions.

| Sheet | Required | Content |
|---|---|---|
| `info` | Yes | `mu`, `ODi`, and `ODf` numeric values |
| `substrate` | Yes | Row-named substrate table with `Uptake` and `Label` |
| `MS` | Yes for measured data | Raw mass-isotopomer measurements |
| `MS (Normalized)` | Derived | Normalized MS values |
| `MDV` | Derived | Corrected mass distribution vectors |
| `MDV (biomass)` | Derived | Biomass-corrected MDVs |
| `MDV optimization` | Derived | Optimal objective and biomass carryover fraction for each fragment |
| `Enrichment` | Derived | Calculated enrichment values |

The repository can reconstruct missing derived sheets from available inputs.
Derived sheets are persisted when the experiment is saved. Older aliases for
derived sheet names are resolved by `ExperimentWorkbookStore`.

If enrichment cannot be calculated for only some experiments, comparison views
retain the available experiments and show the unavailable experiment columns as
missing values. The Console identifies those experiments and suggests checking
`ODi`, `ODf`, and the biomass-corrected MDV data.

`Enforce enrichment calculation` in Preferences includes fragments whose
biomass-corrected MDV contains values below the configured MDV tolerance, as
long as the MDV total remains valid. Forced enrichment values retain an error
flag so that comparison views can distinguish them from validated values.

When `Least squares with fraction` is selected in Preferences, natural-isotope
and biomass carryover correction are solved jointly. In this mode `MDV` and
`MDV (biomass)` intentionally contain the same optimized values. The
`MDV optimization` sheet stores the final `Objective` and optimized `Fraction`
for each measured fragment.

# Project directory

A project uses the following canonical layout:

```text
project/
|-- setting.om2
|-- setting.json
|-- model/
|-- experiments/
|   `-- batch.json
`-- results/
    |-- <batch-id>.h5
    `-- <batch-id>.manifest.json
```

`setting.om2` is the current metadata file. `setting.json` is maintained as a
compatibility copy. Both contain `Name`, `Author`, and `Organism`.

# Batch JSON

The current Batch schema is version 2:

```json
{
  "schemaVersion": 2,
  "batches": [
    {
      "id": "bat_0123456789abcdef",
      "name": "baseline",
      "exp": ["WT"],
      "description": "",
      "config": {},
      "contentHash": "sha256:..."
    }
  ]
}
```

`config` is normalized and validated by `BatchConfig`. `id` is stable identity.
`contentHash` is not shown in the GUI and represents semantic analysis inputs;
it excludes random state and transient runtime fields.

`MS.fragment` is `all` for the model selection (`Used` in the MS sheet) or
`custom` for a batch-specific selection. For `custom`, `MS.customFragment` has
one row per entry of `MS.fragmentList` and one column per entry of `MS.expList`,
so parallel labeling experiments and time points can use different fragments.
Columns are matched to the batch experiments by name; a run stops if an
experiment has no column. A run also stops, naming the fragments and
experiments, if a selected biomass-corrected MDV is missing or failed the
quality check (its total is not one, or a value is below the MDV tolerance).
In the result file `/MDVFragMask` has one column if all experiments share the
selection, otherwise one column per experiment.

`optimizationExecutionMode` selects `serial` or `parallel` execution of nonlinear
optimization starts. Missing values default to `parallel`, preserving existing
projects. The public MATLAB API supplies `serial` in its default configuration.
This setting is distinct from `isParallel`, which describes experiment grouping.

For a time course set `isINSTMFA=true` and
`suggestNextFlux=false`. Choose `algorithm="inst-fisher"`, `"inst-adjoint"`
or `"inst-collocation"`. To estimate confidence intervals with any of these
solvers, set `isCalcCI=true` and `CIConf.algorithm="Grid search"`.
Monte Carlo intervals are unavailable for these solvers.
The `INSTMFA` object stores `poolMetabolite` and
`poolSize` in matching order, and `timePointsExpName` and `timePoints` in
experiment order. Pool sizes must be positive. Supply at least two strictly
increasing times. Directional flux constraints are always active. These
algorithms skip the finite-difference step search and write the usual flux,
MDV, RSS and exit flag datasets.

Set the following options in `INSTMFA` for the three INST solvers. Older
batches inherit missing optimization budgets, stopping tolerances and RSS
checks from the corresponding `fmincon` fields. Explicit INST values take
precedence.

| Fields | Defaults | Purpose |
|---|---|---|
| `maxFunctionEvaluations`, `maxIterations` | 1000000, 2000 | Budgets per start |
| `functionTolerance`, `stepTolerance`, `optimalityTolerance` | 1e-6, 1e-10, 1e-8 | RSS decrease, step size and gradient stopping tests |
| `constraintTolerance` | 1e-8 | Feasibility of linear flux constraints |
| `rejectWorseThanInitial`, `objectiveIncreaseTolerance` | true, 1e-6 | Check the final RSS against the initial point |
| `integrationTolerance` | 1e-6 | Absolute change in states between successive time meshes |
| `maxIntegrationSteps`, `maxRefinementLevels` | 16384, 24 | Step limit across the time course and level limit including the initial mesh |
| `referenceRelativeTolerance`, `referenceAbsoluteTolerance` | 1e-9, 1e-12 | Independent final check with `ode15s` |
| `maxStepAttempts` | 12 | Trust-region step attempts per iteration |
| `maxKrylovDirections` | 20 | Maximum number of directions for Adjoint |
| `collocationSteps` | 4 | Subintervals per measurement interval for Collocation |

Counts must be positive integers. Mesh comparison needs at least two
levels. Integration and reference tolerances must be positive.

With `algorithm = "brace"`, a single serial search uses the optional `brace`
settings `maxNodes` (255), `maxSeconds` (60), `absoluteGap` (1e-6),
`relativeGap` (1e-4), `localStarts` (8) and `verificationNodes` (0).
`localStarts` is a nonnegative integer. It sets how many ranked local
starts are refined while the gap is open; 0 skips them. These starts may
use up to half of `maxSeconds`. Time checks occur between solver
operations. The limit applies separately to fitting, optional
verification, and each confidence-interval refit. It excludes model
preparation, FVA and saving the result.

The optional HDF5 dataset `/fluxResult/0001/braceTrace` has nine columns
in MATLAB order. They store elapsed seconds, nodes visited, forward
evaluations, best feasible RSS, lower bound, absolute gap, current gap
tolerance, open regions and stop code. Code 0 marks intermediate rows.
The last row uses 1 for gap met, 2 for node limit, 3 for time limit,
4 for evaluation limit, 5 for numerical resolution and 6 for cancellation.
Code 5 also covers a nominal gap within tolerance when the independent
point enclosure fails to confirm the gap. The evaluation count includes
the forward passes used for analytic Jacobians and directional curvature.
Interval checks and auxiliary linear and quadratic programs count toward
elapsed time only.

When `verificationNodes` is positive, the optional row
`/fluxResult/0001/braceCertificate` contains eight values in order.

| Column | Meaning |
| --- | --- |
| 1–2 | Independently enclosed RSS lower and upper bounds |
| 3–4 | Outward gap and conservative gap tolerance |
| 5–6 | Verification nodes and elapsed seconds |
| 7 | Feasible witness verified (1 or 0) |
| 8 | Optimality gap verified (1 or 0) |

An infinite upper endpoint records an unverified candidate. The fast
search trace retains its own numerical estimates. The final trace time
includes verification. Code 5 also applies if verification was requested
and an otherwise successful numerical fit fails the independent check.

Batch files and results written before the solver was named BRACE use
`beta`, `betaTrace` and `betaCertificate`. OpenMebius2 still reads these
names. Saving a batch writes the current ones.

BRACE accepts both `CIConf.algorithm` values and stores the usual
confidence-interval datasets. Each grid point or Monte Carlo sample is
refitted by one bounded search without verification. The saved settings
are unchanged, but BRACE runs with `CIConf.grid.iteration=1`,
`CIConf.grid.parallelIterations=false` and
`CIConf.MC.optimizationProcedure='single'`. An endpoint whose neighboring
grid refit found no feasible fit is NaN in `/CI/fluxLB` or `/CI/fluxUB`.
Monte Carlo samples without a fit are excluded from the bounds.

`initialFlux.maxTime` is the initial-flux search timeout in seconds. It must
be a positive finite number and defaults to `600`, including when loading
older configurations without this field. The General tab exposes it as
**Timeout (s)** directly below **Parallel workers**. It controls the existing
sampling/retry time checks; candidate scoring and solver calls can finish
after that interval. Inherited batches retain the source value because
they reuse initial fluxes and optimization results.

`CIConf.grid.parallelIterations` defaults to `false`. When grid parallel
execution is enabled, `false` distributes reactions across workers; `true`
processes reactions and grid points sequentially and distributes the
optimization iterations at each point across workers. With grid parallel
execution disabled, both choices run serially. `workerCount` limits the chosen
parallel level; parallel loops are never nested.

`inheritedFrom` is empty for ordinary batches. **Inherit this batch**, below
**Duplicate this batch**, creates a ready batch with a new ID and records its
source ID here. The original optimization settings and results are copied from
the selected result into `results/.inheritance/<new-batch-id>.mat`. This file
contains an independent snapshot, so the original batch can later be removed.
Include the `.inheritance` directory when moving or backing up a project.

Inherited batches allow confidence-interval settings (including grid reaction
selection) and tracer-suggestion options to change. Initial optimization,
fragment, efflux, and INST-MFA settings remain fixed. For an inherited INST
batch, `CIConf.grid.instOptions` can override any solver option in the table
above for Grid search refits. Unspecified fields retain the original values.
Execution restores the saved fluxes, initial candidates, FVA bounds, iteration
results, and RSS values, and recalculates the chi-square threshold. It then runs
the selected optional calculations without repeating the original optimization.
Saved reaction definitions, atom transitions, independent-variable flags,
measurements, fragment selections, and experiment names are compared before
reuse. Workbook byte hashes remain provenance metadata: Excel can rewrite an
unchanged workbook with different bytes during the automatic pre-run save.
New optional results use the new batch ID.
Rerunning an inherited batch keeps its snapshot, while removing that batch
deletes it. **Duplicate this batch** creates an ordinary batch that optimizes
again, including when the source is inherited.

# Result manifest

Each current HDF5 result is accompanied by a version 1 JSON manifest. Its
top-level sections are:

| Section | Content |
|---|---|
| `batch` | Stable ID, display name, description, content hash, and hash algorithm version |
| `result` | HDF5 filename, SHA-256, byte size, and completion status |
| `software` | OpenMebius2 version, MATLAB release/version, and Toolboxes |
| `model` | Model filename and SHA-256 |
| `experiments` | Ordered experiment names, filenames, and SHA-256 values |
| `analysis` | Metadata schema version and canonical analysis config |
| `random` | Generator type, seed, and state used for execution |
| `run` | UTC start/end timestamps and error/cancellation flags |

The manifest filename is `<batch-id>.manifest.json`. Older `.h5` files without a
manifest remain readable but cannot provide complete provenance. See
[Migration](migration.md) for compatibility rules.

Current HDF5 metadata also stores the Batch name and description. When a Result
file has no corresponding row in `batch.json`, opening the project restores the
row and persists it. For older Result files without these fields, the display
name is derived from the stored experiment names; legacy files without either
field use `Recovered result` while retaining the filename stem in the Batch ID.
