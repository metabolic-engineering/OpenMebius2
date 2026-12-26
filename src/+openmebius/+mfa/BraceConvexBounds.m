classdef BraceConvexBounds
    % Scaled convex relaxation on a finite box. A solver's primal
    % objective is never used for pruning or bound tightening.
    properties (SetAccess = private)
        A
        B
        E
        D
        Indices
        Center
        Radius
        Weight
        Target
        Constant
        MeasuredProducts
        Squares
        RemovedColumns = 0
    end

    methods
        function obj = BraceConvexBounds(model, lo, hi)
            [A, b, E, d] = model.matrices(lo, hi);
            % Eliminate constants, unused padding and unbounded variables.
            active = (any(A, 1)' | any(E, 1)' | model.Weight > 0) & ...
                isfinite(lo) & isfinite(hi) & hi > lo;
            fixed = ~active & model.Weight > 0;
            obj.Constant = model.FixedRSS + sum(model.Weight(fixed) .* ...
                (lo(fixed) - model.Target(fixed)).^2);
            obj.Indices = find(active);
            triples = model.Products;
            measured = model.Weight > 0 & active;
            take = measured(triples(:, 1)) & measured(triples(:, 2)) & active(triples(:, 3));
            squares = triples(:,1)==triples(:,2) & active(triples(:,1)) & active(triples(:,3));
            center = (hi + lo) / 2;
            center(~isfinite(center)) = 0;
            obj.Center = center(active);
            obj.Radius = (hi(active) - lo(active)) / 2;
            obj.Weight = model.Weight(active) .* obj.Radius.^2;
            obj.Target = (model.Target(active) - obj.Center) ./ obj.Radius;
            obj.Target(obj.Weight == 0) = 0;
            [obj.A, obj.B] = scale(A, b);
            [obj.E, obj.D] = scale(E, d);
            protected = measured;
            protected(model.ProfileIndices) = true;
            protected(triples(take | squares,:)) = true;
            obj = obj.substitute(protected);
            positions = zeros(size(active));
            positions(obj.Indices) = 1:numel(obj.Indices);
            obj.MeasuredProducts = reshape(positions(triples(take, :)), nnz(take), 3);
            obj.Squares = reshape(positions(triples(squares,[1 3])), nnz(squares), 2);
            % Normalization and product sums can be linearly dependent
            % with the original balances. Remove redundant rows in small
            % dense subproblems before passing them to the QP and LP.
            if ~isempty(obj.E) && max(size(obj.E)) <= 180
                [~, R, pivots] = qr(full(obj.E'), "econ", "vector");
                order = min(size(R));
                keep = pivots(abs(diag(R(1:order, 1:order))) > 1e-11);
                obj.E = obj.E(keep, :);
                obj.D = obj.D(keep);
            end

            function [C, rhs] = scale(C, rhs)
                rhs = rhs - C * center;
                C = C(:, active) * spdiags(obj.Radius, 0, nnz(active), nnz(active));
                if isempty(C)
                    C = sparse(0, nnz(active));
                    rhs = zeros(0, 1);
                    return
                end
                s = full(max(abs(C), [], 2));
                nonzero = s > 1e-12;
                C = spdiags(1 ./ s(nonzero), 0, nnz(nonzero), nnz(nonzero)) * C(nonzero, :);
                rhs = rhs(nonzero) ./ s(nonzero);
            end
        end

        function [value, point, minimizer, impact, gain, cuts] = lowerBound(obj, rounds)
            % Minimize the Lagrangian analytically over [-1,1]^n. Residual
            % dual infeasibility is charged even for unpenalized variables.
            n = numel(obj.Indices);
            point = [];
            minimizer = [];
            impact = [];
            gain = 0;
            cuts = 0;
            if nargin < 2
                rounds = 0;
            end
            value = obj.Constant;
            if n == 0
                return
            end
            H = spdiags(2 * obj.Weight, 0, n, n);
            c = -2 * obj.Weight .* obj.Target;
            options = optimoptions('quadprog', Display = 'off', ...
                Algorithm = 'interior-point-convex', MaxIterations = 80);
            for pass = 0:rounds
                [x, ~, flag, ~, lambda] = quadprog(H, c, obj.A, obj.B, obj.E, ...
                    obj.D, -ones(n, 1), ones(n, 1), [], options);
                if flag <= 0 || any(~isfinite(x))
                    return
                end
                if pass == rounds || isempty(obj.Squares)
                    break
                end
                % Separate violated w >= x^2 by its supporting plane.
                % Cuts are in the same scaled coordinates as the QP.
                i = obj.Squares(:,1);
                w = obj.Squares(:,2);
                physical = obj.Center + obj.Radius .* x;
                violated = physical(i).^2 - physical(w) > 1e-8 .* (1+abs(physical(w)));
                if ~any(violated)
                    break
                end
                i = i(violated);
                w = w(violated);
                t = physical(i);
                m = numel(i);
                idx = (1:m)';
                C = sparse(idx,i,2*t.*obj.Radius(i),m,n) - sparse(idx,w,obj.Radius(w),m,n);
                obj.A = [obj.A; C];
                obj.B = [obj.B; t.^2 - 2*t.*obj.Center(i) + obj.Center(w)];
                cuts = cuts + m;
            end
            [linear, offset, margin] = obj.dual(lambda);
            if ~isfinite(offset) || ~isfinite(margin) || any(~isfinite(linear))
                return
            end
            weighted = obj.Weight > 0;
            minimizer = -sign(linear);
            minimizer(weighted) = obj.Target(weighted) - ...
                linear(weighted) ./ (2 * obj.Weight(weighted));
            minimizer = max(-1, min(1, minimizer));
            terms = obj.Weight .* (minimizer - obj.Target).^2 + linear .* minimizer;
            % Keep the raw dual value for the distance to the minimizer.
            % Clipping it to a different bound could exclude valid points.
            value = obj.Constant + sum(terms) + offset - margin;
            point = x;
            % Prioritize measured factors on binding McCormick planes.
            impact = abs(obj.A)' * max(0, lambda.ineqlin(:));
            impact(obj.Weight == 0) = 0;
            gain = obj.productSlack(minimizer, max(0, lambda.ineqlin(:)));
        end

        function [lo, hi, solved] = tighten(obj, lo, hi, incumbent, point, count, stop, targets)
            % Optimization-based bound tightening (OBBT) on influential
            % measured coordinates. Tangent half-spaces to the RSS ball
            % are valid for every point capable of beating the incumbent.
            solved = 0;
            if isempty(point)
                return
            end
            n = numel(point);
            if nargin < 8
                active = obj.Weight > 0;
                influence = abs(point - obj.Target) .* sqrt(obj.Weight);
                [~, order] = sort(influence, 'descend');
                order = order(active(order));
                order = order(1:min(count, numel(order)));
                passes = 2;
            else
                order = find(ismember(obj.Indices, targets));
                passes = count;
            end
            options = optimoptions('linprog', Display = 'off');
            unit = ones(n, 1);
            % Each LP extremum contributes another supporting plane.
            A = obj.A;
            b = obj.B;
            for j = reshape(order, 1, [])
                for direction = [1, -1]
                    if stop()
                        return
                    end
                    c = zeros(n, 1);
                    c(j) = direction;
                    for pass = 1:passes
                        if stop()
                            return
                        end
                        gradient = 2 * obj.Weight .* (point - obj.Target);
                        rss = obj.Constant + sum(obj.Weight .* (point - obj.Target).^2);
                        A = [A; sparse(gradient')]; %#ok<AGROW>
                        b = [b; incumbent - rss + gradient' * point + ...
                            1e-9 * (1 + incumbent)]; %#ok<AGROW>
                        [candidate, ~, flag, ~, multipliers] = linprog(c, A, b, ...
                            obj.E, obj.D, -unit, unit, options);
                        if flag <= 0 || any(~isfinite(candidate))
                            break
                        end
                        point = candidate;
                        [linear, offset, margin] = obj.dual(multipliers, A, b);
                        limit = offset - norm(linear + c, 1) - margin;
                        if ~isfinite(limit) || limit > 1
                            break
                        end
                        solved = solved + 1;
                        id = obj.Indices(j);
                        if direction > 0
                            lo(id) = max(lo(id), obj.Center(j) + obj.Radius(j) * limit);
                        else
                            hi(id) = min(hi(id), obj.Center(j) - obj.Radius(j) * limit);
                        end
                    end
                end
            end
        end
    end

    methods (Access = private)
        function obj = substitute(obj, protected)
            % Pivot independent short equality rows in parallel. Only
            % eliminate unpenalized columns. Keep their box inequalities
            % unless implied by the remaining box. Never invert a dense
            % block or lose the coordinates needed by OBBT or separation.
            for pass = 1:4
                E = obj.E;
                n = size(E,2);
                if isempty(E)
                    break
                end
                eligible = ~protected(obj.Indices) & ...
                    full(sum(spones(E),1) + sum(spones(obj.A),1))' <= 7;
                rows = find(sum(spones(E(:,eligible)),2)==1 & sum(spones(E),2)<=4);
                if isempty(rows)
                    break
                end
                [r,j,v] = find(E(rows,:));
                r = r(:);
                j = j(:);
                v = v(:);
                take = eligible(j) & abs(v) >= 0.1;
                [p,first] = unique(j(take));
                if isempty(p)
                    break
                end
                pivots = rows(r(take));
                pivots = pivots(first);
                values = v(take);
                keep = true(n,1);
                keep(p) = false;
                invPivot = spdiags(1./values(first),0,numel(p),numel(p));
                T = -invPivot * E(pivots,keep);
                h = invPivot * obj.D(pivots);
                E(pivots,:) = [];
                obj.D(pivots) = [];
                obj.D = obj.D - E(:,p)*h;
                obj.E = E(:,keep) + E(:,p)*T;
                span = full(sum(abs(T),2));
                up = h+span > 1;
                down = h-span < -1;
                obj.B = [obj.B - obj.A(:,p)*h; 1-h(up); 1+h(down)];
                obj.A = [obj.A(:,keep)+obj.A(:,p)*T; T(up,:); -T(down,:)];
                obj.Indices = obj.Indices(keep);
                obj.Center = obj.Center(keep);
                obj.Radius = obj.Radius(keep);
                obj.Weight = obj.Weight(keep);
                obj.Target = obj.Target(keep);
                obj.RemovedColumns = obj.RemovedColumns + numel(p);
            end
            % Includes constant rows and redundant scaled envelopes.
            use = full(sum(abs(obj.A),2)) > obj.B & any(obj.A,2);
            obj.A = obj.A(use,:);
            obj.B = obj.B(use);
            use = any(obj.E,2);
            obj.E = obj.E(use,:);
            obj.D = obj.D(use);
        end

        function gain = productSlack(obj, m, mu)
            % At a true product w=xy, every McCormick multiplier times
            % its slack is nonnegative. Recover part of that slack instead
            % of assuming all binding relaxation planes can be attained.
            gain = 0;
            p = obj.MeasuredProducts;
            if isempty(p)
                return
            end
            i = p(:, 1);
            j = p(:, 2);
            w = p(:, 3);
            take = any(obj.A(:, w), 2) & mu > 0;
            if ~any(take)
                return
            end
            % Each selected plane contains exactly one product and its
            % measured factors. Substitute the exact product at m.
            A = obj.A(take, :);
            mu = mu(take);
            x = obj.Center + obj.Radius .* m;
            z = m;
            z(w) = (x(i).*x(j) - obj.Center(w)) ./ obj.Radius(w);
            slack = obj.B(take) - A*z;
            constant = mu' * slack;
            g = -A' * mu;
            coeff = g(w) ./ obj.Radius(w);
            g(w) = 0;
            g = g + accumarray([i;j], [coeff.*x(j);coeff.*x(i)], size(m)) .* obj.Radius;
            % For d=z-m the base Lagrangian grows by at least sum W*d^2.
            % Bound each cross term below by -|c|*(di^2+dj^2)/2.
            cost = abs(coeff .* obj.Radius(i) .* obj.Radius(j)) / 2;
            budget = accumarray([i;j], [cost;cost], size(m));
            limited = budget > 0;
            alpha = min([1; obj.Weight(limited) ./ (2 * budget(limited))]);
            weighted = obj.Weight > 0;
            penalty = sum(g(weighted).^2 ./ (2 * obj.Weight(weighted)));
            if penalty > 0
                alpha = min(alpha, max(0, constant / (2 * penalty)));
            end
            margin = 1e-9 * (1 + mu' * (abs(obj.B(take)) + abs(A)*abs(z)));
            extra = alpha * (constant - alpha*penalty) - margin;
            if isfinite(extra) && all(g(~weighted) == 0)
                gain = max(0, extra);
            end
        end

        function [q, offset, margin] = dual(obj, lambda, A, b)
            if nargin < 3
                A = obj.A;
                b = obj.B;
            end
            mu = max(0, lambda.ineqlin(:));
            nu = lambda.eqlin(:);
            q = A' * mu + obj.E' * nu;
            offset = -b' * mu - obj.D' * nu;
            % Double-precision safety margin for cancellation in the sums.
            magnitude = (abs(b) + sum(abs(A), 2))' * mu + ...
                (abs(obj.D) + sum(abs(obj.E), 2))' * abs(nu);
            margin = 1e-10 * (1 + magnitude);
        end
    end
end
