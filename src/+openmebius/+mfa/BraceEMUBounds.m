classdef BraceEMUBounds
    % BRACEEMUBOUNDS Interval relaxation of the steady DM block equations.
    % The distance to the resulting observation box bounds the weighted
    % RSS from below. The convex relaxation independently checks which
    % blocks preserve normalized nonnegative distributions.

    properties (SetAccess = private)
        Network
        Objective
        Targets
        ReplicateRSS
    end

    methods
        function obj = BraceEMUBounds(objective)
            obj.Objective = objective;
            obj.Network = objective.Model.getEMUNetworkSnapshot();
            [obj.Targets, obj.ReplicateRSS] = obj.groupMeasurements();
        end

        function [lower, states, rssCeiling] = lowerBound(obj, flux, radius)
            states = {};
            penalty = obj.Objective.EffluxPenalty;
            er = radius(penalty.ReactionIndices);
            opposite = penalty.Profile.CounterReactionIndices;
            paired = ~isnan(opposite);
            er(paired) = er(paired) + radius(opposite(paired));
            dist = max(0, abs(penalty.residuals(flux)) - er ./ penalty.StandardDeviations);
            lower = sum(dist .^ 2) + obj.ReplicateRSS;
            if nargout > 2
                far = abs(penalty.residuals(flux)) + er ./ penalty.StandardDeviations;
                rssCeiling = sum(far.^2) + obj.ReplicateRSS;
            end
            if any(obj.Objective.FragmentMask, "all")
                net = obj.Network;
                calc = openmebius.mfa.EMUMDVCalculator();
                [a, b] = calc.substituteAnBn(net, flux);
                da = obj.matrixRadius(a, net.GlobalAnList, radius);
                db = obj.matrixRadius(b, net.GlobalBnList, radius);
                for e = 1:numel(obj.Objective.SubstrateEMUs)
                    [m, r, x, dx] = obj.enclose(a, da, b, db, obj.Objective.SubstrateEMUs{e});
                    if nargout > 1
                        states{e} = struct("Center", x, "Radius", dx); %#ok<AGROW>
                    end
                    mask = obj.Objective.FragmentMask(:, e);
                    dist = max(0, abs(m(mask) - obj.Targets(mask, e)) ...
                        - r(mask)) / obj.Objective.MeasurementStandardDeviation;
                    lower = lower + sum(dist .^ 2);
                    if nargout > 2
                        far = (abs(m(mask)-obj.Targets(mask, e)) + r(mask)) / ...
                            obj.Objective.MeasurementStandardDeviation;
                        rssCeiling = rssCeiling + sum(far.^2);
                    end
                end
            end
            if ~isfinite(lower)
                lower = 0;
            end
            lower = max(0, lower - 1e-10 * (1 + lower));
            if nargout > 2
                rssCeiling = rssCeiling + 1e-10 * (1 + rssCeiling);
            end
        end

        function valid = regular(obj, flux)
            % Check every block, including pools omitted by the fragment mask.
            calc = openmebius.mfa.EMUMDVCalculator();
            a = calc.substituteAnBn(obj.Network, flux);
            valid = true;
            for k = 1:numel(obj.Network.DMBlocks)
                for block = obj.Network.DMBlocks{k}
                    M = a(block.Rows, block.Rows, k);
                    if ~calc.isRegularBlock(M)
                        valid = false;
                        return
                    end
                end
            end
        end
    end

    methods (Access = private)
        function [targets, fixedRSS] = groupMeasurements(obj)
            % Repeated fragments sharing the exact same EMU expression
            % must have the same prediction, even in an unbounded block.
            % Sum (p-y_i)^2 = sum (y_i-mean(y))^2 + n (p-mean(y))^2.
            list = obj.Network.GlobalMDVList;
            keys = "unassigned-" + string((1:obj.Network.GlobalMDVSize)');
            if isempty(list)
                list = zeros(0, 5);
            end
            for start = unique(list(:, 4))'
                rows = list(list(:, 4) == start, :);
                if rows(1, 2) ~= 0 || any(rows(2:end, 2) == 0)
                    continue
                end
                count = rows(1, 1);
                if size(rows, 1) > 1
                    count = rows(end, 5);
                end
                key = string(mat2str(rows(:, [1:3, 5])));
                keys(start:start + count) = key + "/" + string((0:count)');
            end
            targets = obj.Objective.ExperimentalMDV;
            fixedRSS = 0;
            for e = 1:size(targets, 2)
                rows = find(obj.Objective.FragmentMask(:, e));
                [~, ~, groups] = unique(keys(rows));
                for g = unique(groups)'
                    selected = rows(groups == g);
                    if numel(selected) > 1
                        observations = targets(selected, e);
                        avg = mean(observations);
                        fixedRSS = fixedRSS + sum(((observations - avg) / ...
                            obj.Objective.MeasurementStandardDeviation) .^ 2);
                        targets(selected, e) = avg;
                    end
                end
            end
        end

        function [mdv, radius, x, dx] = enclose(obj, a, da, b, db, substrate)
            net = obj.Network;
            x = net.GlobalXn;
            y = net.GlobalYn;
            dx = zeros(size(x));
            dy = zeros(size(y));
            for k = 1:height(net.TableEMUSizeInfo)
                masses = 1:k + 1;
                inputs = 1:net.TableEMUSizeInfo.Bn(k);
                entries = net.GlobalYnList;
                if ~isempty(entries)
                    entries = entries(entries(:, 1) == k, :);
                end
                for t = entries'
                    row = t(2);
                    if t(4) == 1
                        v = substrate(t(5), masses);
                        dv = zeros(size(v));
                    else
                        v = x(t(6), masses, t(5));
                        dv = dx(t(6), masses, t(5));
                    end
                    if t(3) ~= 0
                        [v, dv] = obj.convolve(v, dv, y(row, masses, k), dy(row, masses, k));
                    end
                    y(row, masses, k) = v(masses);
                    dy(row, masses, k) = dv(masses);
                end
                for block = net.DMBlocks{k}
                    rows = block.Rows;
                    up = block.Upstream;
                    C = [b(rows, inputs, k), -a(rows, up, k)];
                    dC = [db(rows, inputs, k), da(rows, up, k)];
                    Y = [y(inputs, masses, k); x(up, masses, k)];
                    dY = [dy(inputs, masses, k); dx(up, masses, k)];
                    used = any(C ~= 0 | dC ~= 0, 1);
                    C = C(:, used);
                    dC = dC(:, used);
                    Y = Y(used, :);
                    dY = dY(used, :);
                    M = a(rows, rows, k);
                    [x(rows, masses, k), dx(rows, masses, k)] = obj.solveBlock( ...
                        M, da(rows, rows, k), C * Y, abs(C) * dY + dC * (abs(Y) + dY));
                end
            end
            mdv = zeros(net.GlobalMDVSize, 1);
            radius = mdv;
            for t = net.GlobalMDVList'
                k = net.TableEMUSizeInfo.EMUSize == t(1);
                m = x(t(3), 1:t(1)+1, k)';
                r = dx(t(3), 1:t(1)+1, k)';
                idx = t(4):t(4)+t(1);
                if t(2) ~= 0
                    idx = t(4):t(4)+t(5);
                    [m, r] = obj.convolve(m, r, mdv(idx), radius(idx));
                end
                mdv(idx) = m(1:numel(idx));
                radius(idx) = r(1:numel(idx));
            end
        end
    end

    methods (Static, Access = private)
        function r = matrixRadius(template, entries, radius)
            r = zeros(size(template));
            for t = entries'
                r(t(3), t(4), t(1)) = r(t(3), t(4), t(1)) + abs(t(5)) * radius(t(2));
            end
        end

        function [m, r] = convolve(x, dx, y, dy)
            m = conv(x, y);
            r = conv(abs(x), dy) + conv(dx, abs(y) + dy);
            r(~isfinite(r)) = inf;
        end

        function [x, r] = solveBlock(M, dM, b, db)
            % A preconditioned interval residual gives |error| <= c + E|error|.
            % Accept only a checked positive supersolution. Otherwise leave
            % this block unconstrained so the node cannot be pruned on it.
            x = zeros(size(b));
            r = inf(size(b));
            if any(~isfinite(db), "all") || rcond(M) < 1e-12
                return
            end
            I = eye(size(M));
            P = M \ I;
            x0 = P * b;
            E = abs(I - P * M) + abs(P) * dM;
            if any(diag(E) >= 1) || rcond(I - E) < 1e-12
                return
            end
            c = abs(P) * (abs(b - M * x0) + db + dM * abs(x0));
            cushion = 1e-11 * (1 + abs(x0) + c);
            trial = (I - E) \ (c + cushion);
            if all(isfinite(trial) & trial > 0 & trial >= c + E * trial, "all")
                x = x0;
                r = trial;
            end
        end
    end
end
