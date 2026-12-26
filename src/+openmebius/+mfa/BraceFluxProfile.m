classdef BraceFluxProfile
    % Profile likelihood for linear flux contrasts with free effluxes.
    % enclose supplies numerical outer limits. interval refits each target.
    methods (Static)

        function [ranges, info] = interval(objective, reference, C, options)
            % Extremes of the profile likelihood support set. A feasible
            % fixed-contrast fit moves the inner endpoint. Reject an entire
            % tail only after bounding its minimum, including disconnected
            % components. Report unresolved brackets instead of interpolating.
            arguments
                objective (1,1) openmebius.mfa.SteadyStateObjective
                reference (:,1) double {mustBeFinite}
                C (:,:) double {mustBeFinite}
                options.Alpha (1,1) double {mustBePositive,mustBeLessThan(options.Alpha,1)} = 0.05
                options.DeltaRSS (1,1) double {mustBeFinite,mustBeNonnegative}
                options.Tolerance (1,1) double {mustBeFinite,mustBePositive} = 1e-5
                options.MaxSteps (1,1) double {mustBeInteger,mustBePositive,mustBeFinite} = 32
                options.Settings (1,1) openmebius.mfa.SteadyStateOptions = ...
                    openmebius.mfa.SteadyStateOptions(Algorithm="brace")
                options.LinearEqualityMatrix double {mustBeFinite} = []
                options.LinearEqualityRightHandSide (:,1) double {mustBeFinite} = []
                options.CancellationRequested (1,1) function_handle = @() false
                options.ProgressReporter (1,1) function_handle = @(~,~) []
            end
            import openmebius.mfa.BraceFluxProfile
            if ~isfield(options,"DeltaRSS")
                options.DeltaRSS = 2*erfcinv(options.Alpha)^2;
            end
            p = objective.Problem;
            base = objective.RightHandSide;
            S = p.Stoichiometry;
            if numel(reference)~=size(S,2) || size(C,2)~=numel(reference) || isempty(C)
                error("OpenMebius2:BRACE:ProfileDimensions","Expected one column per directional flux.");
            end
            free = p.IndependentMask;
            seed = p.extractIndependentValues(S*reference);
            base(free) = 0;
            T = eye(numel(base));
            % Express C*v in independent RHS coordinates, including nonzero
            % constants and arbitrary ordering of independent reactions.
            map = S \ T(:,free);
            offset = S \ base;
            eq = options.LinearEqualityMatrix;
            rhs = options.LinearEqualityRightHandSide;
            stop = options.CancellationRequested;
            [ranges,info] = BraceFluxProfile.enclose(objective,reference,options.DeltaRSS,C, ...
                LinearEqualityMatrix=eq,LinearEqualityRightHandSide=rhs,CancellationRequested=stop);
            cutoff = info.rssCutoff;
            best = objective.evaluateFlux(reference);
            outer = [ranges.OuterLower ranges.OuterUpper];
            inner = [ranges.Reference ranges.Reference];
            count = size(C,1);
            status = repmat("step limit",count,2);
            history = cell(count,1);
            witnesses = repmat(reference,1,count,2);
            info.referenceImproved = false;
            info.tailSolves = 0;
            options.ProgressReporter(0,count);
            for row = 1:count
                c = C(row,:);
                curve = [ranges.Reference(row) best NaN];
                for side = 1:2
                    signOut = 2*side-3;
                    start = seed;
                    for iteration = 1:options.MaxSteps
                        if stop()
                            status(row,side) = "canceled";
                            break
                        end
                        a = inner(row,side);
                        b = outer(row,side);
                        if abs(a-b) <= options.Tolerance
                            break
                        end
                        % Try the relaxed limit first, just inside the box.
                        if iteration == 1
                            target = b-signOut*options.Tolerance/2;
                        else
                            target = (a+b)/2;
                        end
                        trial = fit(objective,[eq;c*map],[rhs;target-c*offset],start,NaN);
                        if ~isempty(trial)
                            value = c*trial.Flux;
                            curve(end+1,:) = [value trial.ObjectiveValue trial.Output.lowerBound]; %#ok<AGROW>
                            if trial.ObjectiveValue <= cutoff && signOut*(value-a)>0
                                inner(row,side) = value;
                                witnesses(:,row,side) = trial.Flux;
                                start = trial.IndependentValues;
                                continue
                            end
                        end
                        if stop()
                            status(row,side) = "canceled";
                            break
                        end
                        tail = objective.withFluxInequality(-signOut*c,-signOut*target);
                        info.tailSolves = info.tailSolves + 1;
                        trial = fit(tail,eq,rhs,start,cutoff);
                        if ~isempty(trial) && trial.Output.lowerBound > cutoff
                            outer(row,side) = target;
                        elseif ~isempty(trial) && trial.ObjectiveValue <= cutoff && ...
                                signOut*(c*trial.Flux-a)>0
                            inner(row,side) = c*trial.Flux;
                            witnesses(:,row,side) = trial.Flux;
                            start = trial.IndependentValues;
                        else
                            status(row,side) = "unresolved";
                            break
                        end
                    end
                    if abs(inner(row,side)-outer(row,side)) <= options.Tolerance && ~stop()
                        status(row,side) = "converged";
                    end
                end
                history{row} = sortrows(curve,1);
                if stop()
                    status(row:end,:) = "canceled";
                    break
                end
                options.ProgressReporter(row,count);
            end
            endpoints = inner;
            endpoints(status~="converged") = NaN;
            ranges.OuterLower = outer(:,1);
            ranges.OuterUpper = outer(:,2);
            ranges.Lower = endpoints(:,1);
            ranges.Upper = endpoints(:,2);
            ranges.LowerStatus = status(:,1);
            ranges.UpperStatus = status(:,2);
            info.inner = inner;
            info.witnessFlux = witnesses;
            info.curves = history;
            info.converged = all(status=="converged","all");
            info.canceled = any(status=="canceled","all");

            function result = fit(obj,Aeq,beq,initial,threshold)
                arg = struct("LinearEqualityMatrix",Aeq,"LinearEqualityRightHandSide",beq, ...
                    "InitialIndependentValues",initial,"MessageReporter",@(~,~) [], ...
                    "CancellationRequested",stop,"ProfileThreshold",threshold);
                result = [];
                try
                    result = openmebius.mfa.BraceSolver.solve(obj,options.Settings,arg);
                    if result.ObjectiveValue < best - max(1e-8,options.Settings.FunctionTolerance)
                        info.referenceImproved = true;
                    end
                catch exception
                    if ~ismember(string(exception.identifier), ...
                            ["OpenMebius2:BRACE:Infeasible","OpenMebius2:BRACE:NoRegularFit"])
                        rethrow(exception)
                    end
                    % Projection failure alone cannot exclude a tail.
                end
            end
        end

        function [ranges, info] = enclose(objective, reference, deltaRSS, C, options)
            arguments
                objective (1,1) openmebius.mfa.SteadyStateObjective
                reference (:,1) double {mustBeFinite}
                deltaRSS (1,1) double {mustBeFinite, mustBeNonnegative}
                C (:,:) double {mustBeFinite}
                options.Passes (1,1) double {mustBeInteger, mustBePositive} = 8
                options.LinearEqualityMatrix double = []
                options.LinearEqualityRightHandSide (:,1) double = []
                options.CancellationRequested (1,1) function_handle = @() false
            end
            problem = objective.Problem;
            domain = openmebius.mfa.BraceFluxDomain(problem, objective.RightHandSide, ...
                1e-8, options.LinearEqualityMatrix, options.LinearEqualityRightHandSide);
            if numel(reference) ~= numel(domain.Offset) || isempty(C) || size(C,2) ~= numel(reference)
                error("OpenMebius2:BRACE:ProfileDimensions", ...
                    "Supply one column per directional flux and one row per requested rate.");
            end
            bounds = openmebius.mfa.BraceEMUBounds(objective);
            rhs = problem.Stoichiometry * reference;
            z = domain.Basis' * (problem.extractIndependentValues(rhs) - domain.Origin);
            if norm(domain.Offset + domain.Map*z - reference, inf) > domain.Tolerance || ...
                    any(domain.A*z > domain.B + domain.Tolerance) || ~bounds.regular(reference)
                error("OpenMebius2:BRACE:InvalidReference", "Supply a regular feasible fit.");
            end
            [residual, mdv] = objective.residuals(reference);
            cutoff = sum(residual.^2) + deltaRSS;
            if ~isfinite(cutoff) || any(~isfinite(mdv) | mdv <= -objective.MDVValidityTolerance | ...
                    mdv >= 1 + objective.MDVValidityTolerance, 'all')
                error("OpenMebius2:BRACE:InvalidReference", "Invalid reference prediction.");
            end
            m = openmebius.mfa.BraceEMURelaxation(objective, domain, C);
            [f, radius] = domain.fluxBox(domain.Lower, domain.Upper);
            [~, states] = bounds.lowerBound(f, radius);
            [lo, hi] = m.initialBox(cutoff, states);
            [lo, hi, possible] = m.propagate(lo, hi, 10);
            if ~possible
                error("OpenMebius2:BRACE:InconsistentBounds", "The reference was excluded by propagation.");
            end
            ids = m.ProfileIndices;
            convex = openmebius.mfa.BraceConvexBounds(m, lo, hi);
            [~, point] = convex.lowerBound();
            [lo, hi, solved] = convex.tighten(lo, hi, cutoff, point, ...
                options.Passes, options.CancellationRequested, ids);
            value = C*reference;
            if any(lo(ids) > value + domain.Tolerance | hi(ids) < value - domain.Tolerance)
                error("OpenMebius2:BRACE:InconsistentBounds", "Profile bounds exclude the reference.");
            end
            ranges = table(min(value, lo(ids)), value, max(value, hi(ids)), ...
                VariableNames = ["OuterLower", "Reference", "OuterUpper"]);
            % Rank is local to the reference. No direction is discarded
            % by this diagnostic when computing the outer intervals.
            s = openmebius.mfa.BraceEMUSensitivity(objective, domain.Map);
            J = s.evaluate(objective, reference);
            info = struct("rssCutoff", cutoff, "auxiliaryLPs", solved, ...
                "singularValues", svd(J), "localNullity", size(J,2)-rank(J));
        end
    end
end
