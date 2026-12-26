classdef BraceEMURelaxation
    % Compile the forward calculation into sparse balances and products.
    % Each distinct scalar product has one column, shared wherever it occurs.
    % Only fluxes are shared between experiments.

    properties (SetAccess = private)
        Balance
        RHS
        Products
        Lower
        Upper
        Flux
        StateIndices cell = {}
        Coordinates
        Weight
        Target
        FixedRSS
        NormalizedStates = 0
        TransferRows = 0
        ProductSums = 0
        Interior
        ProfileIndices = []
        BalanceRow
        BalanceColumn
        BalanceValue
    end

    methods
        function obj = BraceEMURelaxation(objective, domain, contrasts)
            net = objective.Model.getEMUNetworkSnapshot();
            lower = [];
            upper = [];
            terms = zeros(0, 3);
            factors = zeros(0, 2);
            distributionLength = [];
            internal = [];
            productSums = zeros(0, 2);
            convolutions = containers.Map('KeyType', 'char', 'ValueType', 'any');
            rhs = zeros(0, 1);
            zero = variables(0, 0);
            flux = variables(domain.FluxLower, domain.FluxUpper);
            z = variables(domain.Lower, domain.Upper);
            obj.Flux = flux;
            obj.Coordinates = z;
            if nargin == 3 && ~isempty(contrasts)
                % Keep each requested net rate as a single LP coordinate.
                a = contrasts .* domain.FluxLower';
                b = contrasts .* domain.FluxUpper';
                range = variables(sum(min(a, b), 2), sum(max(a, b), 2));
                eq = rows(zeros(size(range)));
                add(eq, range, -ones(size(range)));
                [i, j, values] = find(contrasts);
                add(eq(i), flux(j), values);
                obj.ProfileIndices = range;
            end

            % v = v0 + N*z, including the constraints on NET rates.
            equations = rows(domain.Offset);
            add(equations, flux, ones(size(flux)));
            [i, j, values] = find(domain.Map);
            add(equations(i), z(j), -values);
            G = objective.Problem.FluxInequalityMatrix;
            if ~isempty(G)
                left = sum(min(G .* domain.FluxLower', G .* domain.FluxUpper'), 2);
                g = variables(left - 1e-10 * (1 + abs(left)), ...
                    objective.Problem.FluxInequalityRightHandSide);
                equations = rows(zeros(size(g)));
                add(equations, g, -ones(size(g)));
                [i, j, values] = find(G);
                add(equations(i), flux(j), values);
            end

            measured = [];
            observed = [];
            weights = [];
            structure = cell(height(net.TableEMUSizeInfo), 1);
            for k = 1:numel(structure)
                if net.TableEMUSizeInfo.An(k) > 0
                    structure{k} = openmebius.mfa.BraceEMURelaxation.mixingRows( ...
                        net, k, domain.FluxLower);
                end
            end
            for experiment = 1:numel(objective.SubstrateEMUs)
                substrate = objective.SubstrateEMUs{experiment};
                % Rectangular substrate tables have unused NaN padding.
                padding = ~isfinite(substrate);
                substrate(padding) = -inf;
                inputUpper = substrate;
                inputUpper(padding) = inf;
                input = variables(substrate, inputUpper);
                xLo = net.GlobalXn;
                xHi = net.GlobalXn;
                for k = 1:height(net.TableEMUSizeInfo)
                    xLo(1:net.TableEMUSizeInfo.An(k), 1:k+1, k) = -inf;
                    xHi(1:net.TableEMUSizeInfo.An(k), 1:k+1, k) = inf;
                end
                x = variables(xLo, xHi);
                y = variables(net.GlobalYn, net.GlobalYn);
                for k = 1:height(net.TableEMUSizeInfo)
                    n = net.TableEMUSizeInfo.An(k);
                    nb = net.TableEMUSizeInfo.Bn(k);
                    masses = 1:k+1;
                    ids = x(1:n, masses, k);
                    entries = net.GlobalYnList;
                    if ~isempty(entries)
                        entries = entries(entries(:, 1) == k, :);
                    end
                    for entry = entries'
                        if entry(4) == 1
                            src = input(entry(5), masses);
                        else
                            src = x(entry(6), masses, entry(5));
                        end
                        if entry(3) ~= 0
                            src = convolve(src, y(entry(2), masses, k), k);
                        end
                        y(entry(2), masses, k) = src;
                    end
                    if n == 0
                        continue
                    end
                    ids = conserve(ids, y(1:nb, masses, k), structure{k}, net.DMBlocks{k});
                    x(1:n, masses, k) = ids;
                    eq = rows(zeros(n, k + 1));
                    matrixTerms(eq, ids, net.GlobalAn(1:n, 1:n, k), ...
                        net.GlobalAnList, k, 1);
                    matrixTerms(eq, y(1:nb, masses, k), net.GlobalBn(1:n, 1:nb, k), ...
                        net.GlobalBnList, k, -1);
                end
                obj.StateIndices{experiment} = x;
                internal = [internal; x(:); y(:)]; %#ok<AGROW>

                mdv = repmat(zero, net.GlobalMDVSize, 1);
                for entry = net.GlobalMDVList'
                    k = net.TableEMUSizeInfo.EMUSize == entry(1);
                    src = x(entry(3), 1:entry(1)+1, k);
                    if entry(2) == 0
                        mdv(entry(4):entry(4)+entry(1)) = src;
                    else
                        targetRange = entry(4):entry(4)+entry(5);
                        mdv(targetRange) = convolve(src, mdv(targetRange), entry(5));
                    end
                end
                % Exactly the validity guard used when accepting an incumbent.
                restrictPredictions(mdv, objective.MDVValidityTolerance);
                mask = objective.FragmentMask(:, experiment);
                measured = [measured; mdv(mask)]; %#ok<AGROW>
                observed = [observed; objective.ExperimentalMDV(mask, experiment)]; %#ok<AGROW>
                weights = [weights; repmat(1 / objective.MeasurementStandardDeviation^2, ...
                    nnz(mask), 1)]; %#ok<AGROW>
            end

            penalty = objective.EffluxPenalty;
            out = flux(penalty.ReactionIndices);
            opposite = penalty.Profile.CounterReactionIndices;
            paired = ~isnan(opposite);
            if any(paired)
                a = out(paired);
                b = flux(opposite(paired));
                netRate = variables(lower(a) - upper(b), upper(a) - lower(b));
                eq = rows(zeros(size(netRate)));
                add(eq, a, ones(size(a)));
                add(eq, b, -ones(size(b)));
                add(eq, netRate, -ones(size(netRate)));
                out(paired) = netRate;
            end
            measured = [measured; out(:)];
            observed = [observed; penalty.ExperimentalValues];
            weights = [weights; 1 ./ penalty.StandardDeviations.^2];

            % Negative column numbers are placeholders for bilinear terms.
            [pair, ~, group] = unique(sort(factors, 2), 'rows');
            product = variables(-inf(size(pair, 1), 1), inf(size(pair, 1), 1));
            pending = terms(:, 2) < 0;
            terms(pending, 2) = product(group(-terms(pending, 2)));
            obj.Products = [pair, product];
            count = numel(lower);
            obj.Balance = sparse(terms(:, 1), terms(:, 2), terms(:, 3), numel(rhs), count);
            [obj.BalanceRow, obj.BalanceColumn, obj.BalanceValue] = find(obj.Balance);
            obj.RHS = rhs;
            obj.Lower = lower(:);
            obj.Upper = upper(:);
            obj.Weight = accumarray(measured, weights, [count 1]);
            total = accumarray(measured, weights .* observed, [count 1]);
            obj.Target = total ./ max(realmin, obj.Weight);
            obj.FixedRSS = sum(weights .* (observed - obj.Target(measured)).^2);
            obj.ProductSums = size(productSums, 1);
            obj.Interior = false(count, 1);
            obj.Interior(internal) = true;
            obj.Interior(obj.Weight > 0) = false;

            function idx = variables(lo, hi)
                idx = reshape(numel(lower) + (1:numel(lo)), size(lo));
                lower = [lower; lo(:)];
                upper = [upper; hi(:)];
                distributionLength = [distributionLength; zeros(numel(lo), 1)];
            end

            function len = support(v)
                % Only a complete distribution can be normalized. A mass
                % vector padded with zeros can be used at a larger size.
                len = distributionLength(v(1));
                if len == 0
                    a = lower(v);
                    if all(a >= 0 & a == upper(v)) && sum(a) == 1
                        len = find(a > 0, 1, 'last');
                    end
                elseif len > numel(v) || any(lower(v(len+1:end)) ~= 0 | upper(v(len+1:end)) ~= 0)
                    len = 0;
                end
            end

            function normalize(v, len)
                lower(v) = 0;
                upper(v(1:len)) = 1;
                upper(v(len+1:end)) = 0;
                distributionLength(v(1)) = len;
                add(repmat(rows(1), 1, len), v(1:len), ones(1, len));
            end

            function state = conserve(state, inputs, info, blocks)
                % On a regular block each row is a weighted average of its
                % parents. Cycles inherit normalization together. A block
                % fed by a single distribution copies it at every turnover.
                nState = size(state, 1);
                sources = [state; inputs];
                for block = blocks
                    r = block.Rows;
                    if ~all(info.Mixing(r))
                        continue
                    end
                    external = any(info.Sources(r, :), 1);
                    external(r) = false;
                    parents = unique(sources(external, :), 'rows');
                    if isempty(parents) || any(arrayfun(@(t) support(parents(t, :)) == 0, ...
                            1:size(parents, 1)))
                        continue
                    end
                    obj.NormalizedStates = obj.NormalizedStates + numel(r);
                    if size(parents, 1) == 1
                        sources(r, :) = repmat(parents, numel(r), 1);
                        obj.TransferRows = obj.TransferRows + numel(r);
                        continue
                    end
                    % Substitute exact single-source transfers inside cycles
                    % before creating bilinear variables. Never divide by flux.
                    copy = r(sum(info.Sources(r, :), 2) == 1);
                    for pass = 1:numel(copy)
                        previous = sources(copy, :);
                        for t = copy(:)'
                            sources(t, :) = sources(info.Sources(t, :), :);
                        end
                        if isequal(previous, sources(copy, :))
                            break
                        end
                    end
                    obj.TransferRows = obj.TransferRows + numel(copy);
                    for t = setdiff(r, copy)
                        normalize(sources(t, :), size(state, 2));
                    end
                end
                state = sources(1:nState, :);
            end

            function restrictPredictions(ids, tolerance)
                lower(ids) = max(lower(ids), -tolerance);
                upper(ids) = min(upper(ids), 1 + tolerance);
            end

            function idx = rows(valuesToAdd)
                idx = reshape(numel(rhs) + (1:numel(valuesToAdd)), size(valuesToAdd));
                rhs = [rhs; valuesToAdd(:)];
            end

            function add(row, col, coefficient)
                terms = [terms; row(:), col(:), coefficient(:)];
            end

            function idx = multiply(first, second)
                idx = -reshape(size(factors, 1) + (1:numel(first)), size(first));
                factors = [factors; first(:), second(:)];
            end

            function matrixTerms(eqIds, state, constant, list, sizeIndex, sign)
                [ii, jj, val] = find(constant);
                add(eqIds(ii, :), state(jj, :), repmat(sign * val(:), 1, size(state, 2)));
                if isempty(list)
                    return
                end
                part = list(list(:, 1) == sizeIndex, :);
                f = repmat(reshape(flux(part(:, 2)), [], 1), 1, size(state, 2));
                idx = multiply(f, state(part(:, 4), :));
                add(eqIds(part(:, 3), :), idx, repmat(sign * part(:, 5), 1, size(state, 2)));
                % RLT: sum_m v*x_m = v. Reuse the existing products.
                keys = [f(:, 1), state(part(:, 4), 1)];
                [keys, take] = unique(keys, 'rows');
                use = distributionLength(keys(:, 2)) > 0 & ...
                    distributionLength(keys(:, 2)) <= size(state, 2) & ...
                    ~ismember(keys, productSums, 'rows');
                productSums = [productSums; keys(use, :)];
                picked = take(use);
                eqSum = rows(zeros(numel(picked), 1));
                add(eqSum, f(picked, 1), -ones(size(eqSum)));
                add(repmat(eqSum, 1, size(state, 2)), idx(picked, :), ones(size(idx(picked, :))));
                % If the total turnover is fixed by the affine flux system,
                % the weighted sum of products is linear in the distribution.
                % Keep the identity even if each rate separately varies.
                if sign == 1 && ~isempty(part)
                    diagonal = part(:, 3) == part(:, 4);
                    for row = unique(part(diagonal, 3))'
                        select = diagonal & part(:, 3) == row;
                        rates = part(select, 2);
                        coef = part(select, 5);
                        if numel(rates) < 2 || any(coef' * domain.Map(rates, :) ~= 0)
                            continue
                        end
                        fixed = coef' * domain.Offset(rates);
                        identity = rows(zeros(1, size(state, 2)));
                        add(identity, state(row, :), -fixed * ones(size(identity)));
                        add(repmat(identity, numel(coef), 1), idx(select, :), ...
                            repmat(coef, 1, size(state, 2)));
                    end
                end
            end

            function result = convolve(first, second, degree)
                % Truncated convolution in exactly the forward mass order.
                key = mat2str([degree, first(:)', 0, second(:)']);
                if isKey(convolutions, key)
                    result = convolutions(key);
                    return
                end
                result = variables(-inf(1, degree+1), inf(1, degree+1));
                convolutions(key) = result;
                eqIdx = rows(zeros(size(result)));
                add(eqIdx, result, -ones(size(result)));
                nx = support(first);
                ny = support(second);
                complete = nx > 0 && ny > 0 && nx + ny - 2 <= degree;
                if complete
                    normalize(result, nx + ny - 1);
                    first = first(1:nx);
                    second = second(1:ny);
                end
                [ii, jj] = ndgrid(1:numel(first), 1:numel(second));
                keep = ii + jj - 1 <= degree + 1;
                ii = ii(keep);
                jj = jj(keep);
                idx = multiply(first(ii), second(jj));
                add(eqIdx(ii + jj - 1), idx, ones(size(idx)));
                if complete
                    % Preserve both marginals of the outer product.
                    marginal(first, ii, idx);
                    if ~isequal(first(:), second(:))
                        marginal(second, jj, idx);
                    end
                end
            end

            function marginal(ids, bins, idx)
                eqMarginal = rows(zeros(numel(ids), 1));
                add(eqMarginal, ids, -ones(size(ids)));
                add(eqMarginal(bins), idx, ones(size(idx)));
            end
        end

        function [lo, hi] = initialBox(obj, incumbent, states)
            lo = obj.Lower;
            hi = obj.Upper;
            if nargin >= 3
                for e = 1:numel(states)
                    indices = obj.StateIndices{e};
                    x = states{e}.Center;
                    dx = states{e}.Radius;
                    % Multiple transfers can share one state column.
                    lo = max(lo, accumarray(indices(:), x(:)-dx(:), size(lo), @max, -inf));
                    hi = min(hi, accumarray(indices(:), x(:)+dx(:), size(hi), @min, inf));
                end
            end
            if ~isfinite(incumbent)
                return
            end
            % An improving point can spend at most the remaining RSS
            % on each group of observations with a common prediction.
            measured = obj.Weight > 0;
            allowance = max(0, incumbent - obj.FixedRSS) + 1e-9 * (1 + incumbent);
            radius = sqrt(allowance ./ obj.Weight(measured));
            lo(measured) = max(lo(measured), obj.Target(measured) - radius);
            hi(measured) = min(hi(measured), obj.Target(measured) + radius);
        end

        function [lo, hi, possible] = propagate(obj, lo, hi, passes)
            % Contract sparse balances. A single unknown term can still be
            % bounded from the intervals of the other terms in that row.
            ii = obj.BalanceRow;
            jj = obj.BalanceColumn;
            a = obj.BalanceValue;
            n = numel(lo);
            m = numel(obj.RHS);
            x = obj.Products(:, 1);
            y = obj.Products(:, 2);
            w = obj.Products(:, 3);
            possible = all(lo <= hi);
            for pass = 1:passes
                if ~possible
                    return
                end
                known = isfinite(lo) & isfinite(hi);
                use = known(x) & known(y);
                left = x(use);
                right = y(use);
                products = w(use);
                corners = [lo(left).*lo(right), lo(left).*hi(right), ...
                    hi(left).*lo(right), hi(left).*hi(right)];
                pad = 1e-12 * (1 + max(abs(corners), [], 2));
                lo(products) = max(lo(products), min(corners, [], 2) - pad);
                hi(products) = min(hi(products), max(corners, [], 2) + pad);
                % For a square the two factors cannot choose opposite
                % endpoints. Propagate its inverse on each sign branch.
                square = left == right;
                if any(square)
                    s = left(square);
                    t = products(square);
                    lo(t) = max(lo(t), 0);
                    outer = sqrt(max(0,hi(t))) + 1e-11 * (1 + sqrt(max(0,hi(t))));
                    inner = max(0, sqrt(lo(t)) - 1e-11 * (1 + sqrt(lo(t))));
                    lo(s) = max(lo(s), -outer);
                    hi(s) = min(hi(s), outer);
                    positive = lo(s) > -inner;
                    negative = hi(s) < inner;
                    lo(s(positive)) = max(lo(s(positive)), inner(positive));
                    hi(s(negative)) = min(hi(s(negative)), -inner(negative));
                end
                vanishes = (lo(x) == 0 & hi(x) == 0) | (lo(y) == 0 & hi(y) == 0);
                lo(w(vanishes)) = max(lo(w(vanishes)), 0);
                hi(w(vanishes)) = min(hi(w(vanishes)), 0);

                unknown = ~isfinite(lo(jj)) | ~isfinite(hi(jj));
                low = min(a .* lo(jj), a .* hi(jj));
                high = max(a .* lo(jj), a .* hi(jj));
                low(unknown) = 0;
                high(unknown) = 0;
                missing = accumarray(ii, double(unknown), [m 1]);
                sumLo = accumarray(ii, low, [m 1]);
                sumHi = accumarray(ii, high, [m 1]);
                slack = 1e-11 * (1 + abs(obj.RHS) + ...
                    accumarray(ii, max(abs(low), abs(high)), [m 1]));
                if any(missing == 0 & (sumLo > obj.RHS + slack | sumHi < obj.RHS - slack))
                    possible = false;
                    return
                end
                take = missing(ii) == double(unknown);
                i = ii(take);
                j = jj(take);
                lowLimit = (obj.RHS(i) - sumHi(i) + high(take) - slack(i)) ./ a(take);
                highLimit = (obj.RHS(i) - sumLo(i) + low(take) + slack(i)) ./ a(take);
                lo = max(lo, accumarray(j, min(lowLimit, highLimit), [n 1], @max, -inf));
                hi = min(hi, accumarray(j, max(lowLimit, highLimit), [n 1], @min, inf));
                % Divide only by intervals strictly separated from zero.
                denominator = [x; y];
                numerator = [w; w];
                other = [y; x];
                use = (lo(denominator) > 0 | hi(denominator) < 0) & ...
                    isfinite(lo(numerator)) & isfinite(hi(numerator));
                num = numerator(use);
                den = denominator(use);
                ratios = [lo(num)./lo(den), lo(num)./hi(den), ...
                    hi(num)./lo(den), hi(num)./hi(den)];
                pad = 1e-11 * (1 + max(abs(ratios), [], 2));
                lo = max(lo, accumarray(other(use), min(ratios, [], 2) - pad, [n 1], @max, -inf));
                hi = min(hi, accumarray(other(use), max(ratios, [], 2) + pad, [n 1], @min, inf));
                possible = all(lo <= hi);
            end
        end

        function [A, b, E, d] = matrices(obj, lo, hi)
            % Unbounded products have no finite McCormick envelopes.
            % Retain only balances with finite terms.
            finite = isfinite(lo) & isfinite(hi);
            if size(obj.Products, 1) > 500
                % Keep propagation on the entire network. For large QPs,
                % drop rows depending on almost unrestricted interior pools.
                % This only enlarges the relaxation. A pool re-enters once
                % propagation or branching has narrowed its bounds.
                finite(obj.Interior & hi-lo > 0.95) = false;
                missing = ~finite(obj.Products(:, 1)) | ~finite(obj.Products(:, 2));
                finite(obj.Products(missing, 3)) = false;
            end
            keep = ~any(obj.Balance(:, ~finite), 2);
            E = obj.Balance(keep, :);
            d = obj.RHS(keep);
            used = any(E(:, obj.Products(:, 3)), 1)';
            p = obj.Products(used & all(reshape(finite(obj.Products), size(obj.Products)), 2), :);
            % Substitute fixed-factor products in every retained balance.
            % Preserve any tighter product bound after the substitution.
            exact = lo(p(:,1)) == hi(p(:,1)) | lo(p(:,2)) == hi(p(:,2));
            q = p(exact,:);
            p = p(~exact,:);
            first = lo(q(:,1)) == hi(q(:,1));
            q(~first,1:2) = q(~first,[2 1]);
            coeff = lo(q(:,1));
            n = numel(lo);
            T = sparse((1:size(q,1))', q(:,2), coeff, size(q,1), n);
            E = E + E(:,q(:,3))*T;
            E(:,q(:,3)) = 0;
            l = coeff.*lo(q(:,2));
            h = coeff.*hi(q(:,2));
            above = max(l,h) > hi(q(:,3));
            below = min(l,h) < lo(q(:,3));
            x = p(:, 1);
            y = p(:, 2);
            w = p(:, 3);
            m = numel(w);
            index = (1:m)';
            xLo = sparse(index, x, lo(y), m, n);
            xHi = sparse(index, x, hi(y), m, n);
            yLo = sparse(index, y, lo(x), m, n);
            yHi = sparse(index, y, hi(x), m, n);
            W = sparse(index, w, 1, m, n);
            % w = x*y: two lower planes and two upper planes.
            A = [xLo + yLo - W; xHi + yHi - W; W - xLo - yHi; W - xHi - yLo];
            b = [lo(y).*lo(x); hi(y).*hi(x); -lo(y).*hi(x); -hi(y).*lo(x)];
            A = [A; T(above,:); -T(below,:)];
            b = [b; hi(q(above,3)); -lo(q(below,3))];
            square = x == y;
            mid = (lo(x(square)) + hi(x(square))) / 2;
            A = [A; xLo(square, :) + xHi(square, :) - W(square, :)];
            b = [b; mid.^2];
        end

        function [bound, split, rootLo, rootHi, statistics] = bound(obj, ...
                lo, hi, incumbent, isRoot, stop)
            % A result from the cutoff domain is capped at the incumbent.
            % Points outside the cutoff cannot improve that incumbent.
            bound = obj.FixedRSS;
            split = [];
            rootLo = lo;
            rootHi = hi;
            statistics = zeros(1,6);
            if ~isfinite(incumbent) || stop()
                return
            end
            [lo, hi, possible] = obj.propagate(lo, hi, 3 + 7 * isRoot);
            if ~possible
                if ~isRoot
                    bound = incumbent;
                end
                return
            end
            if stop()
                return
            end
            for pass = 1:(1 + isRoot)
                convex = openmebius.mfa.BraceConvexBounds(obj, lo, hi);
                [estimate, point, minimizer, impact, gain, cuts] = ...
                    convex.lowerBound(2 * isRoot + double(numel(convex.Indices) < 250));
                statistics(4:6) = [numel(convex.Indices), convex.RemovedColumns, statistics(6)+cuts];
                strengthened = estimate + gain;
                if ~isfinite(strengthened) || (isRoot && strengthened > incumbent + 1e-7 * (1 + incumbent))
                    return
                end
                bound = min(incumbent, max(bound, strengthened));
                if isempty(point)
                    return
                end
                statistics(pass) = strengthened;
                % Strong convexity of each weighted term in the separable
                % Lagrangian gives a simultaneous RSS cutoff about its minimum.
                ids = convex.Indices;
                selected = convex.Weight > 0;
                available = max(0, incumbent - estimate) + 1e-8 * (1 + incumbent);
                radius = sqrt(available ./ convex.Weight(selected));
                center = convex.Center(selected);
                scale = convex.Radius(selected);
                j = ids(selected);
                lo(j) = max(lo(j), center + scale .* (minimizer(selected) - radius));
                hi(j) = min(hi(j), center + scale .* (minimizer(selected) + radius));
                if any(lo > hi)
                    return
                end
                if isRoot && pass == 1 && ~stop() && available > 1e-6
                    [lo, hi, statistics(3)] = convex.tighten(lo, hi, incumbent, point, 6, stop);
                    [lo, hi, possible] = obj.propagate(lo, hi, 4);
                    if ~possible || stop()
                        return
                    end
                    rootLo = lo;
                    rootHi = hi;
                else
                    span = hi(ids) - lo(ids);
                    impact(span <= 1e-7) = 0;
                    [score, index] = max(impact);
                    if score > 1e-6
                        id = ids(index);
                        candidate = convex.Center(index) + convex.Radius(index) * point(index);
                        padding = 0.2 * span(index);
                        split = [id, min(hi(id)-padding, max(lo(id)+padding, candidate))];
                    end
                    return
                end
            end
        end
    end

    methods (Static, Access = private)
        function info = mixingRows(net, k, fluxLower)
            % For every constant or flux coefficient separately, check
            % A*1 = B*1 and consistent signs of -A_off and B. This also
            % handles the opposite sign convention. No test at one fitted
            % point is sufficient to impose a global identity.
            n = net.TableEMUSizeInfo.An(k);
            nb = net.TableEMUSizeInfo.Bn(k);
            [i, j, c] = find([-net.GlobalAn(1:n, 1:n, k), net.GlobalBn(1:n, 1:nb, k)]);
            entries = [zeros(numel(i), 1), i(:), j(:), c(:)];
            a = net.GlobalAnList;
            b = net.GlobalBnList;
            if ~isempty(a)
                a = a(a(:, 1) == k, 2:5);
                a(:, 4) = -a(:, 4);
                entries = [entries; a];
            end
            if ~isempty(b)
                b = b(b(:, 1) == k, 2:5);
                b(:, 3) = b(:, 3) + n;
                entries = [entries; b];
            end
            rate = entries(:, 1) + 1;
            i = entries(:, 2);
            j = entries(:, 3);
            c = entries(:, 4);
            sums = sparse(i, rate, c, n, numel(fluxLower)+1);
            limits = [1; fluxLower];
            invalid = accumarray(i, double(limits(rate) < 0), [n, 1]) > 0;
            off = i ~= j & c ~= 0;
            positive = accumarray(i, double(off & c > 0), [n, 1]) > 0;
            negative = accumarray(i, double(off & c < 0), [n, 1]) > 0;
            info.Mixing = ~invalid & xor(positive, negative) & ~any(sums, 2);
            info.Sources = full(sparse(i(off), j(off), 1, n, n+nb) ~= 0);
        end
    end
end
