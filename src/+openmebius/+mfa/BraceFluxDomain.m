classdef BraceFluxDomain
    % BRACEFLUXDOMAIN Affine coordinates for a bounded steady MFA problem.
    % x = Origin + Basis*z, v = Offset + Map*z. No measurement, initial
    % value or numerical Jacobian rank is used to restrict the search.

    properties (SetAccess = private)
        Origin
        Basis
        Offset
        Map
        A
        B
        Lower
        Upper
        FluxLower
        FluxUpper
        Tolerance
        LeastSquaresOptions
    end

    methods (Static)
        function result = directionalProblem(problem, pairs, limits)
            % FluxVariabilitySolver stores half of each net interval on
            % the forward reaction and its negative on the reverse one.
            % EMU matrices instead require two nonnegative one-way rates.
            lo = problem.LowerBounds;
            hi = problem.UpperBounds;
            f = pairs(:, 1);
            r = pairs(:, 2);
            netLo = lo(f) - hi(r);
            netHi = hi(f) - lo(r);
            lo(f) = max(0, netLo);
            lo(r) = max(0, -netHi);
            hi(f) = max(0, limits(2));
            hi(r) = max(0, -limits(1));
            I = eye(numel(lo));
            N = I(f, :) - I(r, :);
            result = openmebius.mfa.MFAProblem( ...
                Stoichiometry = problem.Stoichiometry, RightHandSide = problem.RightHandSide, ...
                LowerBounds = max(0, lo), UpperBounds = hi, ...
                IndependentMask = problem.IndependentMask, ...
                BoundaryReactionMask = problem.BoundaryReactionMask, ...
                FluxInequalityMatrix = [problem.FluxInequalityMatrix; N; -N], ...
                FluxInequalityRightHandSide = [problem.FluxInequalityRightHandSide; netHi; -netLo]);
        end
    end

    methods
        function obj = BraceFluxDomain(problem, rhs, tol, eq, target)
            if nargin < 4
                eq = [];
                target = [];
            end
            if any(~isfinite([problem.LowerBounds; problem.UpperBounds]))
                error("OpenMebius2:BRACE:Unbounded", ...
                    "BRACE requires finite flux bounds. Check FVA bounds.");
            end
            if rcond(full(problem.Stoichiometry)) < 1e-13
                error("OpenMebius2:BRACE:SingularFluxSystem", ...
                    "The steady flux equations are singular or ill-conditioned.");
            end
            obj.Tolerance = max(tol, 1e-12);
            obj.FluxLower = problem.LowerBounds;
            obj.FluxUpper = problem.UpperBounds;
            n = nnz(problem.IndependentMask);
            [E, d] = problem.fluxBoundEqualities(BaseRightHandSide = rhs);
            if ~isempty(eq)
                E = [E; eq];
                d = [d; target];
            end
            % Constant rows occur for fixed uptake already imposed by S.
            active = vecnorm(E, 2, 2) > 100 * eps;
            if ~any(active)
                obj.Origin = zeros(n, 1);
                obj.Basis = eye(n);
            else
                obj.Origin = lsqminnorm(E(active, :), d(active));
                obj.Basis = null(E(active, :));
            end
            if any(abs(E * obj.Origin - d) > obj.Tolerance)
                error("OpenMebius2:BRACE:Infeasible", ...
                    "Fixed fluxes and equality constraints are inconsistent.");
            end
            selector = zeros(numel(rhs), n);
            selector(problem.IndependentMask, :) = eye(n);
            obj.Offset = problem.solveFlux(obj.Origin, BaseRightHandSide = rhs);
            obj.Map = problem.Stoichiometry \ (selector * obj.Basis);
            G = problem.FluxInequalityMatrix;
            obj.A = [obj.Map; -obj.Map; G * obj.Map];
            obj.B = [obj.FluxUpper - obj.Offset; obj.Offset - obj.FluxLower; ...
                problem.FluxInequalityRightHandSide - G * obj.Offset];
            constant = all(abs(obj.A) <= 100 * eps, 2);
            if any(obj.B(constant) < -obj.Tolerance)
                error("OpenMebius2:BRACE:Infeasible", ...
                    "Fixed fluxes violate the flux bounds.");
            end
            obj.A(constant, :) = [];
            obj.B(constant) = [];
            % Independent RHS entries need not be in reaction order.
            W = obj.Basis' * problem.Stoichiometry(problem.IndependentMask, :);
            mid = W * ((obj.FluxLower + obj.FluxUpper) / 2) - obj.Basis' * obj.Origin;
            rad = abs(W) * ((obj.FluxUpper - obj.FluxLower) / 2);
            [obj.Lower, obj.Upper, possible] = obj.contract(mid - rad, mid + rad);
            if ~possible
                error("OpenMebius2:BRACE:Infeasible", "Inconsistent flux bounds.");
            end
            obj.LeastSquaresOptions = optimoptions("lsqlin", ...
                Display = "off", ConstraintTolerance = min(obj.Tolerance, 1e-9), ...
                OptimalityTolerance = 1e-10);
        end

        function [lo, hi, possible] = contract(obj, lo, hi)
            % Bound each coordinate by minimizing the other terms in Az <= b.
            % Only interval contradictions may discard boxes.
            possible = true;
            A = obj.A;
            if isempty(A)
                return
            end
            for pass = 1:4
                terms = min(A .* lo', A .* hi');
                slack = obj.B - sum(terms, 2) + obj.Tolerance + ...
                    1e-12 * (1 + sum(abs(terms), 2) + abs(obj.B));
                if any(slack < 0)
                    possible = false;
                    return
                end
                limits = (slack + terms) ./ A;
                upper = limits;
                upper(A <= 0) = inf;
                limits(A >= 0) = -inf;
                lo = max(lo, max(limits, [], 1)');
                hi = min(hi, min(upper, [], 1)');
                if any(lo > hi)
                    possible = false;
                    return
                end
            end
        end

        function z = start(obj)
            % Large exchange caps can place the box midpoint orders of
            % magnitude above measured rates. Project a moderate target.
            scale = max(1, max(obj.FluxLower));
            target = min((obj.FluxLower + obj.FluxUpper) / 2, obj.FluxLower + scale / 4);
            z = obj.project(target);
            if isempty(z)
                z = obj.center(obj.Lower, obj.Upper);
            end
        end

        function z = project(obj, target)
            % Feasible coordinates nearest to a one-way flux target in the
            % least-squares sense. Empty if the projection fails.
            z = [];
            if isempty(obj.Lower)
                return
            end
            [candidate, ~, ~, flag] = lsqlin(obj.Map, target - obj.Offset, obj.A, obj.B, ...
                [], [], obj.Lower, obj.Upper, [], obj.LeastSquaresOptions);
            if flag > 0 && all(isfinite(candidate)) && ...
                    all(obj.A * candidate <= obj.B + obj.Tolerance)
                z = candidate;
            end
        end

        function z = center(obj, lo, hi)
            z = (lo + hi) / 2;
            if isempty(z) || all(obj.A * z <= obj.B)
                return
            end
            % A failed numerical projection is not an infeasibility proof.
            [candidate, ~, ~, flag] = lsqlin(eye(numel(z)), z, ...
                obj.A, obj.B, [], [], lo, hi, [], obj.LeastSquaresOptions);
            if flag > 0 && all(isfinite(candidate))
                z = candidate;
            end
        end

        function [mid, rad] = fluxBox(obj, lo, hi)
            mid = obj.Offset + obj.Map * ((lo + hi) / 2);
            rad = abs(obj.Map) * ((hi - lo) / 2);
            pad = 1e-12 * (1 + abs(mid) + rad);
            left = max(obj.FluxLower, mid - rad - pad);
            right = min(obj.FluxUpper, mid + rad + pad);
            mid = (left + right) / 2;
            rad = max(0, (right - left) / 2);
        end
    end
end
