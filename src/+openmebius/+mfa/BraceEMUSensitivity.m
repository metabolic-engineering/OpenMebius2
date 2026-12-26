classdef BraceEMUSensitivity
    % Differentiate A X = B Y in reduced flux coordinates. All directions
    % and mass bins share a single backslash per DM diagonal block.
    properties (SetAccess = private)
        Network
        Derivatives
        Efflux
        Count
    end

    methods
        function obj = BraceEMUSensitivity(objective, map)
            net = objective.Model.getEMUNetworkSnapshot();
            obj.Network = net;
            obj.Count = size(map, 2);
            obj.Derivatives = cell(height(net.TableEMUSizeInfo), 1);
            for k = 1:numel(obj.Derivatives)
                n = net.TableEMUSizeInfo.An(k);
                a = net.GlobalAnList;
                b = net.GlobalBnList;
                if isempty(a)
                    a = zeros(0, 5);
                end
                if isempty(b)
                    b = zeros(0, 5);
                end
                a = a(a(:, 1) == k, :);
                b = b(b(:, 1) == k, :);
                b(:, 4) = b(:, 4) + n;
                list = [a; b];
                % One sparse scatter for dB*Y - dA*X at each mass.
                scatter = sparse(list(:, 3), (1:size(list, 1))', ...
                    [-a(:, 5); b(:, 5)], n, size(list, 1));
                entries = net.GlobalYnList;
                if ~isempty(entries)
                    entries = entries(entries(:, 1) == k, :);
                end
                obj.Derivatives{k} = struct('Rows', list(:, 4), 'Scatter', scatter, ...
                    'Map', map(list(:, 2), :), 'Inputs', entries);
            end
            obj.Efflux = objective.EffluxPenalty.jacobian(map);
        end

        function [J, residual, curvature] = evaluate(obj, objective, flux, direction)
            % With a direction, carry the first and second derivatives of
            % that line instead of forming a Hessian for each measured bin.
            directional = nargin == 4;
            net = obj.Network;
            calc = openmebius.mfa.EMUMDVCalculator();
            n = obj.Count;
            if directional
                n = 2;
            end
            experiments = numel(objective.SubstrateEMUs);
            measured = nnz(objective.FragmentMask);
            last = 0;
            J = zeros(measured, n);
            residual = zeros(measured, 1);
            for e = 1:experiments
                u = objective.SubstrateEMUs{e};
                [predicted, x, y, a, b] = calc.calculate(net, flux, u);
                dx = zeros(size(x, 1), size(x, 2), n, size(x, 3));
                for k = 1:numel(obj.Derivatives)
                    na = net.TableEMUSizeInfo.An(k);
                    nb = net.TableEMUSizeInfo.Bn(k);
                    if na == 0
                        continue
                    end
                    bins = 1:k+1;
                    terms = obj.Derivatives{k};
                    dy = zeros(nb, k+1, n);
                    previous = net.GlobalYn(1:nb, bins, k);
                    for t = terms.Inputs'
                        row = t(2);
                        if t(4) == 1
                            val = u(t(5), bins)';
                            dv = zeros(k+1, n);
                        else
                            val = x(t(6), bins, t(5))';
                            dv = reshape(dx(t(6), bins, :, t(5)), k+1, n);
                        end
                        if t(3) ~= 0
                            [val, dv] = obj.product(val, dv, previous(row, :)', ...
                                reshape(dy(row, :, :), k+1, n), directional);
                        end
                        previous(row, :) = val';
                        dy(row, :, :) = reshape(dv, 1, k+1, n);
                    end
                    values = [x(1:na, bins, k); y(1:nb, bins, k)];
                    r = b(1:na, 1:nb, k) * reshape(dy, nb, (k+1)*n);
                    map = terms.Map;
                    if directional
                        velocity = map * direction;
                        map = [velocity, zeros(size(velocity))];
                    end
                    for j = bins
                        cols = j:k+1:(k+1)*n;
                        r(:, cols) = r(:, cols) + terms.Scatter * ...
                            (values(terms.Rows, j) .* map);
                    end
                    A = a(1:na, 1:na, k);
                    blocks = net.DMBlocks{k};
                    if directional
                        % A X'' = B Y'' + 2 (B' Y' - A' X').
                        tangent = obj.solve(A, blocks, r(:, bins));
                        first = [tangent; dy(:, :, 1)];
                        cross = terms.Scatter * (first(terms.Rows, :) .* velocity);
                        second = obj.solve(A, blocks, r(:, bins + k+1) + 2 * cross);
                        local = [tangent, second];
                    else
                        local = obj.solve(A, blocks, r);
                    end
                    dx(1:na, bins, :, k) = reshape(local, na, k+1, n);
                end

                mdv = zeros(net.GlobalMDVSize, 1);
                dmdv = zeros(net.GlobalMDVSize, n);
                for t = net.GlobalMDVList'
                    k = net.TableEMUSizeInfo.EMUSize == t(1);
                    bins = 1:t(1)+1;
                    val = x(t(3), bins, k)';
                    dv = reshape(dx(t(3), bins, :, k), t(1)+1, n);
                    target = t(4):t(4)+t(1);
                    if t(2) ~= 0
                        target = t(4):t(4)+t(5);
                        [val, dv] = obj.product(val, dv, mdv(target), dmdv(target, :), directional);
                    end
                    mdv(target) = val;
                    dmdv(target, :) = dv;
                end
                mask = objective.FragmentMask(:, e);
                idx = last + (1:nnz(mask));
                last = last + nnz(mask);
                J(idx, :) = dmdv(mask, :) / objective.MeasurementStandardDeviation;
                residual(idx) = (predicted(mask) - objective.ExperimentalMDV(mask, e)) ...
                    / objective.MeasurementStandardDeviation;
            end
            curvature = [];
            if directional
                curvature = [J(:, 2); zeros(size(obj.Efflux, 1), 1)];
                J = [J(:, 1); obj.Efflux * direction];
            else
                J = [J; obj.Efflux];
            end
            residual = [residual; objective.EffluxPenalty.residuals(flux)];
        end
    end

    methods (Static, Access = private)
        function state = solve(A, blocks, rhs)
            state = zeros(size(rhs));
            for block = blocks
                rows = block.Rows;
                up = block.Upstream;
                state(rows, :) = A(rows, rows) \ ...
                    (rhs(rows, :) - A(rows, up) * state(up, :));
            end
        end

        function [value, derivative] = product(x, dx, y, dy, directional)
            % Convolve in mass only, independently for each tangent column.
            value = conv(x, y);
            derivative = conv2(x, dy) + conv2(y, dx);
            if directional
                derivative(:, 2) = derivative(:, 2) + 2 * conv(dx(:, 1), dy(:, 1));
            end
            value = value(1:numel(y));
            derivative = derivative(1:numel(y), :);
        end
    end
end
