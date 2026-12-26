classdef BraceSolver
    % BRACESOLVER Spatial branch and bound for bounded steady-state 13C-MFA.
    % The local metric uses weighted MDV and efflux residuals. Branches
    % are pruned with interval enclosures and dual bounds on EMU balances.

    methods (Static)
        function result = solve(objective, settings, options)
            started = tic;
            threshold = NaN;
            if isfield(options,'ProfileThreshold')
                threshold = options.ProfileThreshold;
            end
            problem = objective.Problem;
            rhs = objective.RightHandSide;
            domain = openmebius.mfa.BraceFluxDomain(problem, rhs, ...
                settings.ConstraintTolerance, options.LinearEqualityMatrix, ...
                options.LinearEqualityRightHandSide);
            bounds = openmebius.mfa.BraceEMUBounds(objective);
            derivative = openmebius.mfa.BraceEMUSensitivity(objective, domain.Map);
            geometry = openmebius.mfa.BraceLocalGeometry(derivative.Efflux);
            correctionCount = 0;
            schurCount = 0;
            rejectedBlocks = 0;
            curvatureCalls = 0;
            trustHistory = zeros(0, 6);
            upper = inf;
            bestX = [];
            bestFlux = [];
            bestViolation = inf;
            evaluations = 0;
            localIterations = 0;
            nodes = 1;
            trace = zeros(0, 9);
            widths = max(domain.Upper - domain.Lower, eps);
            sensitivity = zeros(size(widths));
            relaxation = [];
            rootLo = [];
            rootHi = [];
            rootStats = zeros(1,6);
            startStats = [0 0];
            measuredSplits = 0;
            [queue, rootStates] = makeNode(domain.Lower, domain.Upper, 0, zeros(0, 3), 0);
            lower = queue.bound;
            report = options.MessageReporter;
            lastReport = -inf;

            % A start is an optional incumbent only. The root encloses the
            % entire feasible set, even for an invalid or out-of-box seed.
            z0 = domain.start();
            r0 = evaluate(z0);
            record();
            seed = options.InitialIndependentValues;
            if isempty(seed)
                seed = problem.extractIndependentValues(rhs);
            end
            if numel(seed) == numel(domain.Origin) && all(isfinite(seed(:)))
                z = domain.Basis' * (seed(:) - domain.Origin);
                if norm(z - z0, inf) > settings.StepTolerance && ~stopped()
                    rs = evaluate(z);
                    if ~isempty(rs) && (isempty(r0) || norm(rs) < norm(r0))
                        z0 = z;
                        r0 = rs;
                    end
                end
            end
            refine(z0, r0);
            if ~stopped() && (~isfinite(upper) || upper - lower > tolerance()) && ~isempty(z0)
                % Cover both moderate and high reversible exchange rates
                % independently of the first branch chosen by the relaxation.
                midpoint = domain.center(domain.Lower, domain.Upper);
                if norm(midpoint - z0, inf) > settings.StepTolerance
                    refine(midpoint, evaluate(midpoint));
                end
            end
            record();
            intervalBound = lower;
            if isfinite(upper) && upper - lower > tolerance() && ~stopped()
                relaxation = openmebius.mfa.BraceEMURelaxation(objective, domain);
                [rootLo, rootHi] = relaxation.initialBox(upper, rootStates);
                [rootBound, queue.split, rootLo, rootHi, rootStats] = ...
                    relaxation.bound(rootLo, rootHi, upper, true, @stopped);
                lower = max(lower, rootBound);
                queue.bound = lower;
                report("info", compose("BRACE root RSS lower bound %.6g, %d auxiliary LPs.", ...
                    lower, rootStats(3)));
                record();
            end
            if isfinite(upper) && upper - lower > tolerance() && ~stopped()
                diversify();
                record();
            end

            while true
                if isfinite(threshold) && isfinite(upper) && (upper <= threshold || lower > threshold)
                    status = 7;
                    break
                end
                if isfinite(upper) && upper - lower <= tolerance()
                    status = 1;
                    break
                end
                status = stopped();
                if status ~= 0
                    break
                end
                if nodes + 2 > settings.BraceMaxNodes
                    status = 2;
                    break
                end
                [~, index] = min([queue.bound]);
                parent = queue(index);
                % Prefer measured factors for four levels. Reserve two
                % levels for a sensitivity-weighted and a widest flux.
                splitMDV = ~isempty(parent.split) && mod(parent.depth, 6) < 4;
                if splitMDV
                    measuredSplits = measuredSplits + 1;
                else
                    score = (parent.hi - parent.lo) ./ widths;
                    if mod(parent.depth, 2) == 0 && any(sensitivity > 0)
                        score = score .* (1 + log1p(sensitivity .* widths));
                    end
                    [~, dim] = max(score);
                    cut = (parent.hi(dim) + parent.lo(dim)) / 2;
                    if isempty(dim) || cut <= parent.lo(dim) || cut >= parent.hi(dim)
                        status = 5;
                        break
                    end
                end
                % Process siblings atomically so even a time-limited trace
                % accounts for the part that has not yet been explored.
                queue(index) = [];
                for side = 1:2
                    lo = parent.lo;
                    hi = parent.hi;
                    cuts = parent.cuts;
                    if splitMDV
                        limit = [-inf inf];
                        limit(3 - side) = parent.split(2);
                        cuts(end + 1, :) = [parent.split(1), limit]; %#ok<AGROW>
                    elseif side == 1
                        hi(dim) = cut;
                    else
                        lo(dim) = cut;
                    end
                    nodes = nodes + 1;
                    [lo, hi, possible] = domain.contract(lo, hi);
                    if ~possible
                        continue
                    end
                    child = makeNode(lo, hi, parent.bound, cuts, parent.depth + 1);
                    if child.bound < upper
                        queue(end + 1) = child; %#ok<AGROW>
                    end
                end
                queue([queue.bound] >= upper) = [];
                if isempty(queue)
                    if ~isfinite(upper)
                        error("OpenMebius2:BRACE:Infeasible", ...
                            "No region satisfies the linear flux constraints.");
                    end
                    lower = upper;
                else
                    [lower, next] = min([queue.bound]);
                    leaf = queue(next);
                    if ~stopped() && ~splitMDV
                        z = domain.center(leaf.lo, leaf.hi);
                        previous = upper;
                        r = evaluate(z);
                        if upper < previous || mod(nodes, 16) == 1
                            refine(z, r);
                        end
                    end
                end
                record();
            end

            if ~isfinite(upper)
                error("OpenMebius2:BRACE:NoRegularFit", ...
                    "No feasible regular EMU solution was found. " + ...
                    "Check zero turnover, singular blocks and the search limits.");
            end
            % Recheck a prospective gap exit with a separate enclosure at
            % the incumbent. The numerical test cannot certify an ill-
            % conditioned solve just because its nominal residual is small.
            pointRSS = [NaN NaN];
            if status == 1
                [floorRSS, ~, ceilingRSS] = bounds.lowerBound(bestFlux, zeros(size(bestFlux)));
                pointRSS = [floorRSS ceilingRSS];
                if ~all(isfinite(pointRSS)) || upper < floorRSS || upper > ceilingRSS || ...
                        ceilingRSS - lower > tolerance()
                    status = 5;
                end
            end
            certificate = [];
            if settings.BraceVerificationNodes > 0 && ~isfield(options,'ProfileThreshold') && ~options.CancellationRequested()
                certificate = openmebius.mfa.BraceCertificate.verify(objective,bestX, ...
                    LinearEqualityMatrix=options.LinearEqualityMatrix, ...
                    LinearEqualityRightHandSide=options.LinearEqualityRightHandSide, ...
                    MaxNodes=settings.BraceVerificationNodes, MaxSeconds=settings.BraceMaxSeconds, ...
                    AbsoluteGap=settings.BraceAbsoluteGap, RelativeGap=settings.BraceRelativeGap, ...
                    CancellationRequested=options.CancellationRequested);
                report("info",compose("BRACE verification %s. RSS interval [%.8g, %.8g].", ...
                    certificate.status,certificate.lowerBound,certificate.upperBound));
                if certificate.status=="canceled"
                    status = 6;
                elseif ~certificate.verified && status == 1
                    status = 5;
                end
            end
            record();
            trace(end, 9) = status;
            reason = openmebius.mfa.BraceSolver.statusText(status);
            report("info", compose("BRACE %s. RSS %.8g, lower %.8g, gap %.4g, %d nodes.", ...
                reason, upper, lower, upper - lower, nodes));
            output = struct("braceTrace", trace, "status", reason, ...
                "upperBound", upper, "lowerBound", lower, "gap", upper - lower, ...
                "gapTolerance", tolerance(), "nodes", nodes, "funcCount", evaluations, ...
                "iterations", localIterations, "constrviolation", bestViolation);
            output.pointRSS = pointRSS;
            output.certificate = certificate;
            output.relaxation = struct("intervalBound", intervalBound, ...
                "firstQP", rootStats(1), "tightenedQP", rootStats(2), ...
                "auxiliaryLPs", rootStats(3), "measurementSplits", measuredSplits, ...
                "columns", rootStats(4), "substitutions", rootStats(5), ...
                "squareCuts", rootStats(6));
            if ~isempty(relaxation)
                output.relaxation.normalizedStates = relaxation.NormalizedStates;
                output.relaxation.transferRows = relaxation.TransferRows;
                output.relaxation.productSums = relaxation.ProductSums;
            end
            output.local = struct("schurSteps", schurCount, "curvatureCalls", curvatureCalls, ...
                "acceleratedSteps", correctionCount, "singularCandidates", rejectedBlocks, ...
                "rankedStarts", startStats(1), "refinedStarts", startStats(2));
            output.local.trustHistory = trustHistory;
<<<<<<< HEAD:src/+openmebius/+mfa/BetaSolver.m
            if ~isempty(settings.BetaFluxLimits) && status ~= 6
                output.fluxLimits = openmebius.mfa.BetaFluxLimits.report( ...
                    objective, domain.Map, bestFlux, settings.BetaFluxLimits, ...
=======
            if ~isempty(settings.BraceFluxLimits) && status ~= 6
                output.fluxLimits = openmebius.mfa.BraceFluxLimits.report( ...
                    objective, domain.Map, bestFlux, settings.BraceFluxLimits, ...
>>>>>>> feature/beta-solver:src/+openmebius/+mfa/BraceSolver.m
                    tolerance(), report);
            end
            result = openmebius.mfa.SteadyStateResult(IndependentValues = bestX, ...
                Flux = bestFlux, ObjectiveValue = upper, ExitFlag = double(status == 1), ...
                Output = output);

            function [node, states] = makeNode(left, right, inherited, restrictions, level)
                [f, df] = domain.fluxBox(left, right);
                [lb, states] = bounds.lowerBound(f, df);
                node = struct("lo", left, "hi", right, "bound", max(inherited, lb), ...
                    "cuts", restrictions, "depth", level, "split", []);
                if isempty(relaxation) || node.bound >= upper || stopped()
                    return
                end
                [low, high] = relaxation.initialBox(upper, states);
                low = max(low, rootLo);
                high = min(high, rootHi);
                coords = relaxation.Coordinates;
                low(coords) = max(low(coords), left);
                high(coords) = min(high(coords), right);
                rates = relaxation.Flux;
                low(rates) = max(low(rates), f - df);
                high(rates) = min(high(rates), f + df);
                for rule = restrictions'
                    id = rule(1);
                    low(id) = max(low(id), rule(2));
                    high(id) = min(high(id), rule(3));
                end
                [estimate, node.split] = relaxation.bound(low, high, upper, false, @stopped);
                node.bound = max(node.bound, estimate);
            end

            function diversify()
                % Local searches from the start, the box midpoint and leaf
                % centres can all stay in one basin of a large model. The
                % best fit can lie on a face where several fluxes vanish.
                % Candidates lie between random vertices and the centre of
                % the feasible set. Each keeps its net rates and draws new
                % exchange rates. Rank them by RSS and refine the best
                % within half of the time limit. Sampling stops after an
                % eighth of it. The fixed stream repeats the result unless
                % a time limit binds.
                wanted = settings.BraceLocalStarts;
                if wanted <= 0 || isempty(domain.Lower)
                    return
                end
                phase = toc(started);
                sampling = phase + settings.BraceMaxSeconds / 8;
                deadline = phase + settings.BraceMaxSeconds / 2;
                stream = RandStream("mt19937ar", "Seed", 1);
                count = numel(domain.Lower);
                faceRows = [domain.A; eye(count); -eye(count)];
                faceLimits = [domain.B; domain.Upper; -domain.Lower];
                lpOptions = optimoptions("linprog", Display = "off");
                [chebyshev, ~, lpFlag] = linprog([zeros(count, 1); -1], ...
                    [faceRows vecnorm(faceRows, 2, 2)], faceLimits, [], [], [], [], lpOptions);
                if lpFlag <= 0
                    return
                end
                centre = chebyshev(1:count);
                pairs = zeros(0, 2);
                if ismethod(objective.Model, "getIdxRev")
                    pairs = objective.Model.getIdxRev();
                end
                exchangeScale = max(1, max(domain.FluxLower));
                pool = zeros(count, 0);
                poolResiduals = {};
                poolScores = zeros(1, 0);
                % A larger domain needs more candidates for the same cover.
                for candidate = 1:wanted * min(64, 4 * count)
                    if stopped() || toc(started) > sampling || upper - lower <= tolerance()
                        break
                    end
                    [vertex, ~, lpFlag] = linprog(randn(stream, count, 1), faceRows, faceLimits, ...
                        [], [], [], [], lpOptions);
                    if lpFlag <= 0
                        continue
                    end
                    candidateZ = vertex + 10 ^ (-2 + 2 * rand(stream)) * (centre - vertex);
                    target = domain.Offset + domain.Map * candidateZ;
                    for pair = 1:size(pairs, 1)
                        forward = pairs(pair, 1);
                        backward = pairs(pair, 2);
                        netRate = target(forward) - target(backward);
                        room = min(domain.FluxUpper(forward) - max(netRate, 0), ...
                            domain.FluxUpper(backward) - max(-netRate, 0));
                        exchange = max(0, min(room, exchangeScale * 10 ^ (-2 + 4 * rand(stream))));
                        target(forward) = max(netRate, 0) + exchange;
                        target(backward) = max(-netRate, 0) + exchange;
                    end
                    candidateZ = domain.project(target);
                    if isempty(candidateZ)
                        continue
                    end
                    candidateResidual = evaluate(candidateZ);
                    if ~isempty(candidateResidual)
                        pool(:, end + 1) = candidateZ; %#ok<AGROW>
                        poolResiduals{end + 1} = candidateResidual; %#ok<AGROW>
                        poolScores(end + 1) = sum(candidateResidual .^ 2); %#ok<AGROW>
                    end
                end
                startStats(1) = numel(poolScores);
                [~, rankOrder] = sort(poolScores);
                for pick = rankOrder(1:min(wanted, end))
                    if stopped() || toc(started) > deadline || upper - lower <= tolerance()
                        break
                    end
                    refine(pool(:, pick), poolResiduals{pick});
                    startStats(2) = startStats(2) + 1;
                end
                report("info", compose("BRACE refined %d of %d ranked starts. RSS %.8g.", ...
                    startStats(2), startStats(1), upper));
            end

            function value = tolerance()
                value = settings.BraceAbsoluteGap + settings.BraceRelativeGap * max(1, abs(upper));
            end

            function code = stopped()
                code = 0;
                if options.CancellationRequested()
                    code = 6;
                elseif isfinite(threshold) && isfinite(upper) && (upper <= threshold || lower > threshold)
                    code = 7;
                elseif toc(started) >= settings.BraceMaxSeconds
                    code = 3;
                elseif evaluations >= settings.MaxFunctionEvaluations
                    code = 4;
                end
            end

            function record()
                if ~isfinite(upper)
                    return
                end
                if lower > upper + 1e-8 * (1 + upper)
                    error("OpenMebius2:BRACE:InconsistentBounds", ...
                        "Numerical lower bound exceeds the feasible RSS.");
                end
                lower = min(lower, upper);
                elapsed = toc(started);
                % seconds, nodes, evaluations, U, L, gap, tolerance, live boxes, stop code
                row = [elapsed nodes evaluations upper lower upper-lower tolerance() numel(queue) 0];
                if isempty(trace) || ~isequal(trace(end, 2:8), row(2:8))
                    trace(end + 1, :) = row;
                else
                    trace(end, 1) = elapsed;
                end
                if elapsed - lastReport >= 5
                    report("info", compose("BRACE  %d nodes  |  RSS %.6g  |  gap %.4g", ...
                        nodes, upper, upper - lower));
                    lastReport = elapsed;
                end
            end

            function residual = evaluate(point)
                residual = [];
                if any(~isfinite(point)) || any(domain.A * point > domain.B + domain.Tolerance)
                    return
                end
                x = domain.Origin + domain.Basis * point;
                f = problem.solveFlux(x, BaseRightHandSide = rhs);
                violation = max([0; domain.FluxLower - f; f - domain.FluxUpper; ...
                    problem.FluxInequalityMatrix * f - problem.FluxInequalityRightHandSide; ...
                    abs(problem.Stoichiometry * f - problem.composeRightHandSide(x, ...
                    BaseRightHandSide = rhs))]);
                if ~isempty(options.LinearEqualityMatrix)
                    violation = max([violation; abs(options.LinearEqualityMatrix * x - ...
                        options.LinearEqualityRightHandSide)]);
                end
                if violation > domain.Tolerance || any(~isfinite(f))
                    return
                end
                if ~bounds.regular(f)
                    rejectedBlocks = rejectedBlocks + 1;
                    return
                end
                [residual, mdv] = objective.residuals(f);
                evaluations = evaluations + 1;
                % Match the initial-flux validity check for a physical MDV.
                if ~all(isfinite(residual)) || any(~isfinite(mdv) | ...
                        mdv <= -objective.MDVValidityTolerance | ...
                        mdv >= 1 + objective.MDVValidityTolerance, "all")
                    residual = [];
                    return
                end
                rss = sum(residual .^ 2);
                if rss < upper
                    upper = rss;
                    bestFlux = f;
                    bestX = x;
                    bestViolation = violation;
                end
            end

            function refine(point, residual)
                % Fisher trust region in equality-reduced coordinates.
                if isempty(residual) || isempty(point)
                    return
                end
                radius = max(1, norm(residual));
                damping = 1e-3;
                for iteration = 1:min(50, settings.MaxIterations - localIterations)
                    if stopped() || upper - lower <= tolerance()
                        return
                    end
                    localIterations = localIterations + 1;
                    f0 = domain.Offset + domain.Map * point;
                    [J, check] = derivative.evaluate(objective, f0);
                    evaluations = evaluations + 1;
                    if any(~isfinite(J), "all") || any(~isfinite(check)) || ...
                            norm(check - residual, inf) > 1e-6 * (1 + norm(residual, inf)) || ...
                            norm(J' * residual, inf) <= settings.OptimalityTolerance
                        return
                    end
                    if ~any(sensitivity) || sum(residual.^2) <= upper
                        sensitivity = vecnorm(J)';
                    end
                    slack = domain.B - domain.A * point;
                    accepted = false;
                    for attempt = 1:12
                        if stopped()
                            return
                        end
                        [H, deficient] = geometry.fisherFactor(J, damping);
                        [step, ok, eliminated] = geometry.trustStep(H, ...
                            residual, domain.A, slack, radius, ...
                            domain.LeastSquaresOptions);
                        schurCount = schurCount + eliminated;
                        if ~ok || norm(step, inf) <= settings.StepTolerance
                            return
                        end
                        % Keep some distance to a binding face early in the
                        % root solve. This avoids cancellation in sensitivities
                        % as the turnover of an EMU approaches machine zero.
                        if nodes == 1 && iteration <= 12 && ...
                                any(slack - domain.A*step <= domain.Tolerance)
                            step = (1-1e-4) * step;
                        end
                        trial = evaluate(point + step);
                        % A full step can land exactly on a zero-turnover
                        % face. Approach that face through regular feasible
                        % points without imposing a lower bound on flux.
                        if isempty(trial) && ~stopped()
                            step = (1 - 1e-6) * step;
                            trial = evaluate(point + step);
                        end
                        % Spend curvature evaluations only on the first
                        % local search. The uncorrected point remains a
                        % candidate, even if the curved step is invalid.
                        if localIterations <= 12 && attempt == 1 && ~stopped() && ...
                                upper - lower > tolerance() && norm(J*step) > 1e-5
                            [~, ~, curvature] = derivative.evaluate(objective, f0, step);
                            evaluations = evaluations + 1;
                            curvatureCalls = curvatureCalls + 1;
                            delta = geometry.acceleration(H, curvature, step, ...
                                domain.A, slack, domain.Tolerance);
                            if ~stopped() && norm(delta, inf) > settings.StepTolerance && ...
                                    norm(J*(step+delta)) <= radius && ...
                                    norm(residual + J*(step+delta)) < norm(residual)
                                curved = evaluate(point + step + delta);
                                if ~isempty(curved) && norm(curved) < norm(residual) && ...
                                        (isempty(trial) || norm(curved) < norm(trial))
                                    trial = curved;
                                    step = step + delta;
                                    correctionCount = correctionCount + 1;
                                end
                            end
                        end
                        reduction = -inf;
                        if ~isempty(trial)
                            reduction = (residual-trial)' * (residual+trial);
                        end
                        change = J*step;
                        predicted = -change' * (2*residual + change);
                        distance = norm(change);
                        [next, accepted, rho] = geometry.updateRadius( ...
                            radius, reduction, predicted, distance);
                        trustHistory(end+1,:) = [radius distance rho next accepted deficient];
                        radius = next;
                        if accepted
                            damping = max(1e-12, damping / 3);
                            point = point + step;
                            residual = trial;
                            record();
                            if reduction <= settings.FunctionTolerance
                                return
                            end
                            break
                        end
                        damping = min(1e12, damping * 10);
                    end
                    if ~accepted
                        return
                    end
                end
            end
        end

        function label = statusText(code)
            labels = ["gap met", "node limit", "time limit", "evaluation limit", ...
                "resolution limit", "canceled", "profile decision"];
            label = labels(code);
        end
    end
end
