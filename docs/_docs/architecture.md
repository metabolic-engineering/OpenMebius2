---
title: Architecture
author: Tatsumi Imada
date: 2026-07-19
category: Jekyll
layout: post
---

# Dependency direction

OpenMebius2 uses an inward dependency direction:

```text
App Designer views
        |
        v
Presentation (Presenter, Action, Context, ViewModel)
        |
        v
Application (Controller, UseCase, Session, Workflow)
        |
        +--------------------+
        v                    v
Domain values             MFA / EMU
        ^                    ^
        |                    |
Infrastructure repositories and adapters
```

`openmebius.bootstrap.ApplicationCompositionRoot` creates the shared repositories,
services, controllers, and session without presentation dependencies.
`MainAppCompositionRoot` supplies desktop notification routing and adds the
presenters used by the main App. The public `openmebius.api.ProjectClient` uses
the shared root directly, with explicit MDV correction and callback settings.
Infrastructure is selected at these outer boundaries and supplied to application
services. See [MATLAB API](matlab-api.md) for the noninteractive workflow.

`OpenMebius2CUI` constructs `presentation.cli.ConsoleApplication` and an injectable
text input/output adapter. The console coordinates only the public API; it does
not access application sessions or repositories. `ExperimentInputUpdateService`
validates input edits and restores experiment state after calculation failure.
`ReplayScriptRepository` snapshots inputs and serializes the public API calls
needed to create a fresh project and rerun the selected analyses. See
[Interactive CUI](cui.md) for usage.

# Enforced rules

- `+application`, `+domain`, and `+mfa` must not reference
  `openmebius.presentation`, `matlab.ui.*`, `uitable`, `uiaxes`, or dialogs.
- Domain and MFA code must not read or write project directories directly.
- Repositories own JSON, Excel, HDF5, hashing, atomic replacement, and migration.
- App callbacks collect input, invoke an application controller, and render a
  view model. They do not mutate model, experiment, batch, or result internals.
- Child Apps receive a typed Context, emit an Action or event result, and are
  attached and closed by `ChildAppHost`.
- Application notifications use `openmebius.core.notification.Message` and a
  function-handle port. Presentation may map that value to App Designer events.
- Expected command failures return an `OperationOutcome` subtype. Corrupt files
  and programming errors use identified `MException` values.

`LayerDependencyBoundaryTest`, `MainAppDomainBoundaryTest`, and the child-App
boundary tests enforce these rules in the fast test profile.

# Unified notification delivery

Every user-facing message and operational diagnostic is represented by
`openmebius.core.notification.Message`. Producers do not select UI, file,
console, or Slack destinations. Application services create the value through
`NotificationEmitter` and publish it once through an injected function-handle
port.

```mermaid
flowchart LR
    P["Application / presentation producer"] --> E["NotificationEmitter"]
    E --> M["core.notification.Message"]
    M --> D["NotificationDispatcher"]
    D --> R["RoutingPolicy"]
    R --> U["UI log sink"]
    R --> A["UI alert sink"]
    R --> F["Rotating file sink"]
    R --> C["stdout / stderr sink"]
    R --> S["Slack sink"]
```

The message carries a stable event ID, optional correlation ID, event code,
severity, user text, diagnostic text, source, structured context, audience,
attention requirement, and kind. `NotificationDispatcher` suppresses repeated
event IDs and isolates sink failures so a logging or remote-delivery failure
cannot fail the application operation.

| Sink | Default desktop policy |
|---|---|
| File | `debug` and above, including diagnostic text and full batch IDs |
| Console | `warning` and above, excluding developer-only messages, with failures on stderr |
| UI log | Selected `info` events and higher levels, excluding progress-bar events and developer diagnostics |
| UI alert | Action-required messages below `warning` |
| Slack | Allow-listed terminal batch event codes only |

Keep the original severity when choosing which events to display. Use
`Notification.summary` for an operation result or a requested report at
`info` level. Routine reloads, paths and settings stay in the file.
During a batch run, show each entry's start and outcome, analysis phases,
fit counts, RSS and confidence interval progress. The progress bar receives
its own updates without duplicating the analysis log. Batch IDs are shortened
only for display.
Keep the cause or next action in a warning or error. Put stack traces and
other technical details in `DiagnosticText` or a separate `debug` message.
The UI and the log file use `[yyyy-MM-dd HH:mm:ss]\t[STATUS]\tmessage`
on every line, with tabs between fields. The UI starts with a single
`[INFO]` welcome line even when routine `info` messages are hidden.

UI sinks are registered after the App Designer controls exist and removed when
the main App closes. `MainAppCompositionRoot` owns the long-lived dispatcher
and non-UI sinks. Test mode disables console delivery. The file sink replaces
MATLAB `diary`, so log ownership, rotation, and failure handling are explicit.

# Runtime ownership

`MainApplicationSession` is the runtime owner of the current `ProjectSession`
and its model, experiment, batch, and result artifacts. The main App keeps
presentation state and delegates artifact access through
`MainApplicationController`.

| Concern | Current boundary |
|---|---|
| Project metadata and paths | `ProjectSession`, `ProjectPaths` |
| Loaded model document | `ModelDocument`, `ModelAggregate`, `MetabolicModel` |
| Experiment collection | `ExperimentSet`, `ExperimentCollection` |
| Batch definitions and execution | `BatchCollection`, `BatchSession`, `BatchRunService` |
| Result queries and tables | `ResultCatalog`, `ResultQueryService`, `ResultTableBuilder` |
| One MFA execution | `MFAAnalysisRun`, `MFAAnalysisController`, `MFAResultSession` |
| Stoichiometric state | `StoichiometricNetwork`, `StoichiometricReactionIndex`, `StoichiometricConstraintModel` |
| EMU construction and evaluation | `EMUNetworkBuilder`, `EMUMatrixBuilder`, `EMUMDVCalculator` |

After initial-flux generation and scoring, `MFAInitialFluxApplicationWorkflow`
retains only the first `IterationCount` ranked candidates in its return value
and `MFAAnalysisRunContext`. Surplus fluxes, right-hand sides, and objective
values are released before checkpoint persistence and nonlinear optimization,
so parallel iteration callbacks do not capture unused initial candidates.
If fewer candidates are available, all are retained for the existing reduced
iteration run. Candidate generation and ranking are unchanged.

# Bounded steady-state solver (BRACE)

BRACE stands for BRanch-And-bound with Convex EMU relaxation. To use it,
select **BRACE** in **Config → Optimization → Calculation algorithm**.
The solver fits steady-state MDVs and measured net effluxes jointly. It uses
the same fragment mask, experiment columns, standard deviations and weighted
RSS as `SteadyStateObjective`. **Grid search** and **Monte Carlo**
intervals use the standard procedures, so the point count, interval mode
and parallel settings apply. Because the search is deterministic, each grid
point or Monte Carlo sample is refitted by one bounded search. Grid trials
and Monte Carlo multiple runs are not repeated, and parallel grid runs
distribute reactions. A refit without a feasible regular fit counts as
failed. The adjacent profile endpoint stays NaN, and Monte Carlo excludes
the sample. Tracer suggestions still require a generic solver. The
dedicated INST algorithms are described below.

* `BraceFluxDomain` converts the two signed half-intervals stored by FVA into
  constraints on the net rate. Both one-way rates are nonnegative. The
  forward cap is `fluxUB` and the reverse cap is `-fluxLB`. The search covers
  only this bounded model. The solver eliminates fixed flux equalities
  before branching and projects a deterministic initial point onto the
  remaining linear constraints.
* `BraceSolver` minimizes the weighted residual vector locally in a Fisher
  trust region. For independent Gaussian measurements with known standard
  deviations, the whitened Jacobian J gives the metric J'J. A step d must
  satisfy the flux constraints and `norm(J*d) <= radius`. The quadratic
  model includes scaled damping to stabilize unidentifiable directions.
  This penalty does not enter the metric or the RSS. A scalar multiplier
  search solves the active trust constraint by constrained least squares.
  The ratio of actual to predicted RSS reduction must reach 0.1 for a
  local step. Below 0.25 the radius shrinks by a factor of four. Above
  0.75 a step using at least 90% of the radius doubles it. The incumbent
  retains any better feasible evaluation, even from a rejected model step.
  `BraceEMUSensitivity` differentiates
  the unshifted equation `A X = B Y` as `A dX = dB Y + B dY - dA X`.
  Each DM block solves all reduced directions together. Products in the
  input and fragment convolutions use the product rule. Each upper bound
  comes from a feasible forward evaluation. Singular EMU blocks and invalid
  predicted MDVs are rejected. Local failure never prunes a region.
* `BraceLocalGeometry` separates directions that change measured net efflux
  from the null space of the efflux Jacobian. QR elimination gives a
  square-root Schur complement. A step that violates a bound is recomputed
  with all linear constraints. During the first twelve local iterations
  the solver also tries geodesic acceleration. It solves
  `A X'' = B Y'' + 2 (B' Y' - A' X')` along the proposed direction, including
  the cross terms in each convolution. The correction is tangent to binding
  constraints. The solver accepts it only when it improves the forward RSS
  over the current point and the uncorrected trial when available.
* `BraceEMUBounds` propagates midpoint and radius through DM blocks and
  convolutions using the same unshifted equations. If the
  interval residual check fails, the affected block contributes no range
  restriction. Measurements of identical EMU expressions share one prediction
  within each experiment. Their within-group variation contributes a fixed
  RSS. Distance to the remaining observation intervals bounds the rest.
* `BraceEMURelaxation` retains the linear EMU balances, with one auxiliary
  variable for each distinct product. It intersects interval enclosures
  with the range of measurements that can still improve the incumbent.
  The compiler checks each constant and flux coefficient for mass balance
  and signs. A regular mixing block with complete normalized inputs has
  nonnegative rows of unit sum. A single incoming distribution is copied
  exactly. For these rows the lifted products satisfy `sum_m v*x_m = v`.
  Complete convolutions retain both marginals of their outer product.
  Truncated convolutions and nonconservative rows receive no such assumption.
  McCormick inequalities enclose products with finite factor bounds.
  Interval propagation uses the whole model. The QP omits balances containing
  unbounded variables. Above 500 products it can also omit balances using
  unobserved intermediate states with width greater than 0.95. Removing rows
  weakens the bound and keeps the smaller QP a relaxation.
* `BraceConvexBounds` solves a convex quadratic program with `quadprog`.
  Fixed-factor products are substituted in the balances. Sparse pivots
  remove unpenalized variables in short equations and transport their
  bounds to the remaining columns. Measured factors, requested contrasts
  and square terms stay available. Square bounds propagate in both
  directions. At a violated relaxation point t the solver adds
  `w >= 2*t*x - t^2` for the square w of x. Large models separate these
  tangents at the root to limit work per branch.
  The base bound minimizes the Lagrangian over the scaled box. When both
  factors of a product are measured, the solver can recover some of the
  nonnegative dual slack at the exact product. It limits the resulting
  quadratic correction by the residual weights. Range tightening still
  uses the base bound alone. At the root, up to 24 `linprog` solves tighten
  the ranges of up to six observed variables using supporting planes of the
  RSS cutoff.
  These limits also use the dual multipliers. Failed solves leave the
  previous bounds in force. The solver requires Optimization Toolbox.
* If the gap is still open after the root relaxation, `BraceSolver` runs
  ranked local starts. Local searches from the start, the box midpoint and
  leaf centres can all stay in one basin of a large model. The best fit can
  lie on a face where several fluxes vanish. Candidates lie between random
  vertices of the feasible set and its Chebyshev centre. Each keeps its net
  rates and receives log-uniform exchange rates. The solver ranks the valid
  candidates by RSS and refines the best `localStarts` (default 8).
  Sampling stops after one eighth of the time limit and the phase after
  one half. A fixed random stream repeats the phase unless a time limit
  binds. Set `localStarts` to 0 to skip it.
* The search picks a region with the smallest lower bound. Four levels
  prefer measured factors of binding product constraints, splitting near
  the relaxed solution. Two levels are reserved for a sensitivity-weighted
  flux coordinate and the widest relative coordinate. Before reporting
  `gap met` the solver recomputes an RSS enclosure at the incumbent with
  zero flux radius. Its upper endpoint must be within
  `absoluteGap + relativeGap * max(1, abs(U))` of the global lower bound.
  An inconclusive check returns the numerical resolution limit.
  The resulting trace contains numerical estimates in double precision.
<<<<<<< HEAD
* After the base fit, `BetaFluxLimits` finds the reactions with a one-way
=======
* After the base fit, `BraceFluxLimits` finds the reactions with a one-way
>>>>>>> feature/beta-solver
  rate at `fluxUB` or `-fluxLB`. SQP applies these values only to FVA and
  its starts unless `fmincon.enforceFluxBounds` is set, so it can reach a
  lower RSS when an exchange is faster than the cap. Equal steps in both
  directions of a reaction keep every net rate. The slope of the RSS along
  such a step, extended to twice the cap, estimates the possible decrease.
  Fast exchange saturates, so the actual decrease is usually smaller.
  A warning names the reactions whose estimate exceeds the gap tolerance
  and those with a net rate at a cap. Other contacts give one information
  line. Rates fixed by measurements and balances are left out.
  Confidence-interval refits skip the check.

Select a batch in **Result → Overview** or **MDV**. **RSS bounds** shows
the best feasible RSS and the global lower bound over time. **RSS gap**
compares their difference with the tolerance. A limit label and exit flag
zero mean the saved fit has unresolved optimality. The gap measures
optimization progress independently of the chi-square goodness-of-fit test.

## Independent numerical verification

Set **Verification nodes** above zero to run `BraceCertificate` on the
original directional flux box. The default is zero. This second search
has its own node budget and uses the configured time limit again.
It checks the base fit only. Confidence-interval refits skip it.
It starts from the original balance and inequality rows. It inherits
no cuts, affine reduction or pruning decisions from the fast search.

`BraceInterval` encloses the real result of each binary64 addition,
multiplication and reciprocal using outward rounding. Exact copies,
zero products and sign changes can keep singleton intervals. Reductions
use explicit interval operations. The implementation assumes IEEE 754
binary64 arithmetic with gradual underflow and treats stored model
coefficients as exact inputs. The verification refers to the steady EMU
equations and the stated Gaussian residuals.

A checked linear solve encloses the flux at the supplied independent RHS.
The entire enclosure must satisfy the original bounds, including fixed
rates and net constraints. Each matrix solve checks a strict residual
inclusion with a positive radius. For an approximate inverse P, midpoint
solution X and interval data A and B, the test is
`abs(P*(B-A*X)) + abs(I-P*A)*r < r` componentwise, using upper bounds
on the left. The approximate inverse and trial radius need no accuracy
assumption. Unresolved blocks receive unrestricted intervals and cannot
establish a feasible upper bound. Repeated fragments give a separate
lower bound from pairwise squared differences within each experiment.

The certificate distinguishes a verified feasible witness from a verified
optimality gap. An infinite upper bound means feasibility or the forward
enclosure was inconclusive. No feasibility tolerance is added to fixed
fluxes. Failure to verify a candidate does not establish infeasibility.
The certificate does not address uniqueness, experimental uncertainty,
or the numerical profile endpoints.

## Reading the gap on WT_ecoli

The following traces are single runs of the tutorial model on MATLAB
R2026a Update 3. Each search allowed 255 nodes and 60 seconds. The
first run used saved inputs and the subsequent runs used fresh projects
with the BRACE algorithm. The measured free
efflux penalty was empty. The solver times exclude project setup and
storage. Other tests ran concurrently with the new fit.

| Search | Nodes | Best RSS | Lower bound | Gap | Solver time | Stop |
| --- | ---: | ---: | ---: | ---: | ---: | --- |
| Shifted balances | 255 | 20.214033 | 3.869159 | 16.344874 | 56.37 s | Node limit |
| Unshifted balances with conservation | 79 | 20.214030 | 4.343605 | 15.870425 | 60.31 s | Time limit |
| Sparse elimination and Fisher trust region | 167 | 20.214030 | 4.407135 | 15.806895 | 61.24 s | Time limit |

At 79 nodes the latest run reached 4.404485 in 29.67 seconds. The initial
QP on the same saved inputs shrank from 728 to 660 columns. These single
runs do not isolate any one change. The latest elapsed time includes
0.95 seconds for one independent verification node. The numerical gap
exceeded 0.0020224. Independent verification established a lower bound
of 2.507067 but could not verify the candidate against the fixed flux
and net bounds. The finite numerical RSS remains uncertified.

### Earlier experiments with shifted balances

These historical measurements predate the removal of the diagonal shift
and the addition of mass conservation constraints. The comparison used
the tutorial `WT_ecoli` inputs, a limit of 255 nodes and 60 seconds per
solve. Both versions used the same DM blocks,
flux bounds, weighted objective and initial data. Times are medians of
three runs per version in one MATLAB R2026b session after a one-node
warm-up. They exclude import, FVA, and result storage.

| Steady-state search | Best RSS | Lower bound | Gap | Forward evaluations | Time |
| --- | ---: | ---: | ---: | ---: | ---: |
| Interval bounds and finite differences | 20.2140 | 2.5071 | 17.7070 | 24,816 | 23.42 s |
| Interval and convex bounds with analytic derivatives | 20.2140 | 3.6287 | 16.5854 | 1,021 | 13.78 s |

At the root the first quadratic relaxation raised the lower bound to
3.1451. Auxiliary LPs and further propagation raised it to 3.1622.
Branching raised it to 3.6287. All six searches reached the node limit
with a gap above the requested tolerance of 0.0020224. A gap of 16.5854
is the distance to the current lower bound. The true minimum could
still be close to the best feasible RSS. Timing depends on the model
and machine.

In a separate run with a 1,023-node limit and 150 seconds available,
the lower bound reached 3.8692 at node 287 and stayed there to four
decimal places. The final gap was 16.3449. Raising the node budget alone
had diminishing returns for this example.

# EMU block decomposition

OpenMebius2 applies the Dulmage–Mendelsohn (DM) decomposition described by
[Young et al. (2008), Fig. 3](https://doi.org/10.1002/bit.21632) automatically.
For each EMU size, `EMUNetworkSnapshot` builds a sparse dependency matrix from
the fixed entries of `GlobalAn` and the nonzero coefficients in `GlobalAnList`.
The structural diagonal pairs each EMU with its own balance equation.
An edge remains in the graph when its fitted flux passes through zero.

`DMBlocks{k}` lists mutually dependent EMUs of size `k` in solve order.
`Rows` and `Upstream` use the original EMU indices. The model reuses this
order across flux evaluations and derives it again when loading a cache or
rebuilding the network. Existing MAT caches and MDV ordering are unchanged.

At steady state, `EMUMDVCalculator` moves the contributions from previously
solved blocks to the right-hand side and solves each diagonal block
without a diagonal shift. Zero scalar turnover and blocks with reciprocal
condition number below `1e-12` yield undefined distributions (NaN). BRACE
rejects such candidates, even if their affected pools are unmeasured.
This restricts the search to regular steady states. It does not assign a
label distribution to a disconnected pool. For generic INST-MFA fits, `ode15s` integrates only the
active mass channels of one block at a time. At each solver step, `deval`
samples upstream solutions for same-size inputs and for convolutions of
smaller EMUs. The returned MDV has one column per requested time point.

# Time-course fitting with fixed pools

Enable INST-MFA and select **INST Fisher**, **INST Adjoint** or
**INST Collocation** under **Config → Optimization → Calculation algorithm**.
Supply positive pool sizes, a constant input labeling and strictly increasing
measurement times. The initial EMU distribution applies at the first time.
These are local fits. Each start respects directional FVA bounds, including
constraints on reversible net rates. The first start is deterministic.
Additional starts use projected targets and sample feasible line segments.
Free-efflux seed windows apply only during initialization. The ranking uses
the masked time-course RSS and includes each efflux measurement once.

`InstationaryEMU` groups all EMUs of the same size and propagates every mass
channel with a shared operator. Each size solves
`dX/dt = diag(1/pool) (A X - B Y)` with input from smaller sizes.
`InstationaryExpression` records precursor and fragment convolutions.
The integrator interpolates the input on panels of four steps, bisects
panels and compares states at shared nodes. It caches augmented matrix
exponentials by size and step length for the current flux vector. This
formulation handles zero turnover without dividing by the turnover rate.
The difference between successive meshes estimates integration error.
The default limits are 24 levels and 16,384 steps. If the next mesh would
exceed the step limit, the error reports the required count. Adjust
`INSTMFA.maxIntegrationSteps` or `INSTMFA.maxRefinementLevels` under
**Optimization → Time integration**. The separate `constraintTolerance`
controls feasibility of the linear flux constraints during optimization.

* **INST Fisher** builds the weighted Jacobian using forward sensitivities.
  Matrix exponential derivatives use the upper right block of a doubled
  exponential. The trust region bounds the Fisher length `norm(J*step)`.
  The solver compares the actual RSS reduction with the local prediction.
* **INST Adjoint** applies the transpose of the same discrete sensitivity
  equations on the accepted grid. A Krylov basis starts with a projected
  descent direction and expands with `J'*(J*q)` for up to
  `INSTMFA.maxKrylovDirections` directions (default 20).
  The reduced trust problem retains the linear flux constraints. This
  limits the number of stored sensitivity columns for many free fluxes.
* **INST Collocation** solves simultaneously for fluxes and time-node
  states using trapezoidal constraints, sparse analytic derivatives and
  interior-point FMINCON with L-BFGS. It spends roughly half the iteration
  budget on transcription. Only a feasible flux that improves the integrated
  objective is used for the subsequent Fisher refinement.

The final prediction and RSS use a separate size-by-size `ode15s` integration
with default relative tolerance `1e-9` and absolute tolerance `1e-12`.
Both are configurable under **Reference check (ode15s)**. A maximum MDV
difference above `max(5*InstTolerance,1e-7)` clears the success flag.
The comparison checks integration accuracy. It provides neither an interval
enclosure nor a certificate of global optimality.

Grid search fixes one net reaction rate at a time and refits the remaining
rates with the selected INST solver. Each refit uses the original time
points, pool sizes, fragment mask and efflux measurements. The profile
uses the FVA limits on the net rate while the fit retains the bounds on
each direction. A refit that stops without converging, for example after
repeatedly rejected trust-region steps, restarts from its last point. It
restarts at most twice and only while the RSS decreases. Any feasible fit
bounds the profile minimum from above. A nonconverged RSS at or below the
threshold therefore still places the fixed rate inside the interval. A
nonconverged RSS above the threshold is omitted from the minimum. An
endpoint is `NaN` if such a refit prevents locating the crossing. The
warning names each affected reaction and side.

# Repository boundary

Result views use purpose-specific reads. The index reads ID, status, minimum
RSS, and the chi-square threshold; Overview, MDV, and comparison tables read
only the best iteration. Confidence-interval plots read a hyperslab for the
selected reaction. Full iteration histories remain available through
`loadResultFile` / `loadResultFiles` for exports and analysis. RSS histograms
do not request per-iteration exit flags.

Each `ResultQueryService` owns its cache for one result directory. Index
refreshes scan directory metadata once and read only new or changed files.
Detailed entries use an LRU cache with a default 64 MiB data budget. File size
and modification time detect external changes; `ResultCatalog.invalidateCache`
also handles writes that preserve that signature. Batch result notifications
invalidate the affected ID, including the final notification after the batch
checkpoint. Manual Reload clears the cache, and opening another project creates
a new query service. Missing or corrupt index entries do not hide valid results.

`ResultPlotRenderer` retains graphics while the plot kind is unchanged, and
`ResultTableRenderer` updates changed index rows and groups identical styles.
Changing plot kind, clearing axes, and closing the figure discard graphics
state. Range plots reuse their interval, marker, and grid objects and remove
unused objects when the number of displayed rows or series decreases.

`ModelLocation`, `ExperimentLocation`, and `ResultLocation` are immutable path
values. Repositories accept a Location and return validated application or
domain values. A failed project open constructs no new main session, so the
previous session remains usable.

Writes that replace JSON metadata use a temporary file followed by an atomic
replacement. Analysis checkpoints are coordinated by `AnalysisRunRepository`;
each HDF5 result has a corresponding manifest when produced by the current
version.
