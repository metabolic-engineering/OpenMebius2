classdef EMUMDVCalculator
    % EMUMDVCALCULATOR Evaluates a constructed EMU network.

    methods

        function [mdv, xn, yn, an, bn] = calculate(obj, snapshot, flux, substrateEMU)

            arguments
                obj
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                flux double
                substrateEMU double
            end

            [an, bn] = obj.substituteAnBn(snapshot, flux);
            [xn, yn] = obj.evaluateXnYn(snapshot, substrateEMU, an, bn, ...
                snapshot.GlobalXn, snapshot.DMBlocks);
            mdv = openmebius.mfa.EMUMDVCalculator ...
                .assembleMDV(snapshot, xn);

        end % calculate

        function mdv = calculateTimeCourse( ...
                obj, snapshot, flux, substrateEMU, poolSize, timeSpan)

            arguments
                obj
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                flux double
                substrateEMU double
                poolSize double
                timeSpan double
            end

            [an, bn] = obj.substituteAnBn(snapshot, flux);
            cn = obj.substituteCn(snapshot, poolSize);
            xnTimeCourse = obj.integrateBlocks( ...
                snapshot, substrateEMU, an, bn, cn, timeSpan);
            mdv = obj.assembleTimeCourse(snapshot, xnTimeCourse);

        end % calculateTimeCourse

        function derivative = calculateDerivative( ...
                obj, snapshot, xn, flux, substrateEMU, poolSize)

            arguments
                obj
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                xn double
                flux double
                substrateEMU double
                poolSize double
            end

            [an, bn] = obj.substituteAnBn(snapshot, flux);
            cn = obj.substituteCn(snapshot, poolSize);
            derivative = obj.calculateDerivativeFromMatrices( ...
                snapshot, xn, substrateEMU, an, bn, cn);

        end % calculateDerivative

        function mdv = assembleTimeCourse(~, snapshot, xnTimeCourse)

            arguments
                ~
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                xnTimeCourse double
            end

            numTimePoints = size(xnTimeCourse, 1);
            xn = reshape( ...
                xnTimeCourse, ...
                [numTimePoints, ...
                size(snapshot.GlobalXn, 1), ...
                size(snapshot.GlobalXn, 2), ...
                size(snapshot.GlobalXn, 3)]);
            mdvByTime = zeros(numTimePoints, snapshot.GlobalMDVSize);
            mdvList = snapshot.GlobalMDVList;
            sizeInfo = snapshot.TableEMUSizeInfo;

            for listIndex = 1:size(mdvList, 1)
                entry = mdvList(listIndex, :);
                emuSize = entry(1);
                sizeIndex = sizeInfo.EMUSize == emuSize;
                mdvStart = entry(4);
                source = reshape( ...
                    xn(:, entry(3), 1:emuSize + 1, sizeIndex), ...
                    numTimePoints, emuSize + 1);

                if entry(2) == 0
                    mdvByTime(:, mdvStart:mdvStart + emuSize) = source;
                    continue
                end

                productSize = entry(5);
                targetRange = mdvStart:mdvStart + productSize;

                for timeIndex = 1:numTimePoints
                    value = conv( ...
                        source(timeIndex, :), ...
                        mdvByTime(timeIndex, targetRange));
                    mdvByTime(timeIndex, targetRange) = ...
                        value(1:productSize + 1);
                end
            end

            mdv = mdvByTime.';

        end % assembleTimeCourse

        function [an, bn] = substituteAnBn(~, snapshot, flux)

            arguments
                ~
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                flux double
            end

            an = snapshot.GlobalAn;
            bn = snapshot.GlobalBn;

            for listIndex = 1:size(snapshot.GlobalAnList, 1)
                entry = snapshot.GlobalAnList(listIndex, :);
                reactionIndex = entry(2);
                an(entry(3), entry(4), entry(1)) = ...
                    an(entry(3), entry(4), entry(1)) + ...
                    flux(reactionIndex) * entry(5);
            end

            for listIndex = 1:size(snapshot.GlobalBnList, 1)
                entry = snapshot.GlobalBnList(listIndex, :);
                reactionIndex = entry(2);
                bn(entry(3), entry(4), entry(1)) = ...
                    bn(entry(3), entry(4), entry(1)) + ...
                    flux(reactionIndex) * entry(5);
            end

        end % substituteAnBn

        function cn = substituteCn(~, snapshot, poolSize)

            arguments
                ~
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                poolSize double
            end

            cnMask = snapshot.GlobalCn;
            cn = snapshot.GlobalCnDiag;
            poolSize = double(poolSize(:));
            numPoolMetabolites = numel(poolSize);
            numCnMetabolites = size(cnMask, 2);

            if numPoolMetabolites ~= numCnMetabolites
                error( ...
                    'OpenMebius2:MetabolicModel:PoolSizeDimensionMismatch', ...
                    ['The pool size vector length (%d) does not match the number of ' ...
                    'model metabolites in the EMU Cn matrix (%d). Check the INST-MFA ' ...
                    'pool-size table and rebuild the EMU model cache if necessary.'], ...
                    numPoolMetabolites, ...
                    numCnMetabolites);
            end

            if any(~isfinite(poolSize)) || any(poolSize <= 0)
                error( ...
                    'OpenMebius2:MetabolicModel:InvalidPoolSize', ...
                    'INST-MFA pool sizes must be finite positive values.');
            end

            sizeInfo = snapshot.TableEMUSizeInfo;

            for sizeRow = 1:height(sizeInfo)
                emuSize = sizeInfo.EMUSize(sizeRow);

                for metaboliteIndex = 1:numCnMetabolites
                    mask = cnMask(:, metaboliteIndex, emuSize);
                    cn(mask, emuSize) = 1 / poolSize(metaboliteIndex);
                end
            end

        end % substituteCn

        function [xn, yn] = substituteXnYn( ...
                obj, snapshot, substrateEMU, an, bn, currentXn)

            arguments
                obj
                snapshot (1, 1) openmebius.domain.model.EMUNetworkSnapshot
                substrateEMU double
                an double
                bn double
                currentXn double = []
            end

            if nargin < 6
                % A caller-supplied An may add couplings that are absent
                % from the network's structural pattern.
                blocks = snapshot.decomposeAn(an);
                currentXn = snapshot.GlobalXn;
            else
                blocks = {};
            end
            [xn, yn] = obj.evaluateXnYn( ...
                snapshot, substrateEMU, an, bn, currentXn, blocks);

        end % substituteXnYn

    end % methods

    methods (Static)
        function valid = isRegularBlock(matrix)
            % A scalar turnover may be arbitrarily small and still have
            % condition number one. Test conditioning relative to scale.
            if isscalar(matrix)
                valid = isfinite(matrix) && matrix ~= 0;
            else
                valid = all(isfinite(matrix), "all") && rcond(matrix) >= 1e-12;
            end
        end
    end

    methods (Access = private)

        function [xn, yn] = evaluateXnYn( ...
                obj, snapshot, substrateEMU, an, bn, xn, blocks)

            yn = snapshot.GlobalYn;
            sizeInfo = snapshot.TableEMUSizeInfo;

            for k = 1:height(sizeInfo)
                masses = 1:k + 1;
                inputs = 1:sizeInfo.Bn(k);
                if ~isempty(inputs)
                    entries = snapshot.GlobalYnList;
                    if ~isempty(entries)
                        entries = entries(entries(:, 1) == k, :);
                    end
                    yn(inputs, masses, k) = obj.evaluateYn( ...
                        yn(inputs, masses, k), entries, substrateEMU, xn);
                end

                if isempty(blocks) || sizeInfo.An(k) == 0
                    continue
                end

                % Aii Xi = Bi Y - Aij Xj. Shifting the diagonal changes
                % mass conservation, especially at low turnover.
                rhs = bn(1:sizeInfo.An(k), inputs, k) * yn(inputs, masses, k);
                for block = blocks{k}
                    rows = block.Rows;
                    upstream = block.Upstream;
                    localAn = an(rows, rows, k);
                    if ~openmebius.mfa.EMUMDVCalculator.isRegularBlock(localAn)
                        % A disconnected pool has no unique steady MDV.
                        xn(rows, masses, k) = NaN;
                        continue
                    end
                    localRhs = rhs(rows, :) - ...
                        an(rows, upstream, k) * xn(upstream, masses, k);
                    xn(rows, masses, k) = localAn \ localRhs;
                end
            end

        end % evaluateXnYn

        function yn = evaluateYn(~, yn, entries, substrateEMU, xn)

            masses = 1:size(yn, 2);
            for i = 1:size(entries, 1)
                entry = entries(i, :);
                row = entry(2);
                if entry(4) == 1
                    source = substrateEMU(entry(5), masses);
                else
                    source = xn(entry(6), masses, entry(5));
                end
                if entry(3) ~= 0
                    source = conv(source, yn(row, :));
                end
                yn(row, :) = source(masses);
            end

        end % evaluateYn

        function history = integrateBlocks( ...
                obj, snapshot, substrateEMU, an, bn, cn, timeSpan)

            initial = snapshot.GlobalXn;
            indices = reshape(1:numel(initial), size(initial));
            history = zeros(numel(timeSpan), numel(initial));
            % Map each (EMU row, size) to the solution that owns it.
            owner = zeros(size(initial, 1), size(initial, 3));
            numBlocks = sum(cellfun(@numel, snapshot.DMBlocks));
            solutions = repmat(struct("Indices", [], "Curve", []), 1, numBlocks);
            blockIndex = 0;
            for k = 1:numel(snapshot.DMBlocks)
                masses = 1:k + 1;
                for block = snapshot.DMBlocks{k}
                    rows = block.Rows;
                    upstream = block.Upstream;
                    state = indices(rows, masses, k);
                    rate = cn(rows, k);
                    localAn = rate .* an(rows, rows, k);
                    jacobian = kron(speye(k + 1), sparse(localAn));

                    inputs = find(any(bn(rows, :, k), 1));
                    [entries, dependencies] = obj.blockDependencies( ...
                        snapshot.GlobalYnList, k, inputs, upstream, owner);
                    forcing.Size = k;
                    forcing.Upstream = upstream;
                    forcing.An = rate .* an(rows, upstream, k);
                    forcing.Bn = rate .* bn(rows, inputs, k);
                    forcing.Yn = snapshot.GlobalYn(inputs, masses, k);
                    forcing.Entries = entries;
                    forcing.Solutions = solutions(dependencies);
                    atTime = @(t) obj.blockInput(t, forcing, substrateEMU, initial);
                    if isempty(dependencies)
                        constant = atTime(timeSpan(1));
                        ode = @(~, x) jacobian * x + constant;
                    else
                        ode = @(t, x) jacobian * x + atTime(t);
                    end

                    % All mass channels share the same linear operator.
                    % Control interpolation error passed to later blocks.
                    options = odeset("Jacobian", jacobian, ...
                        "RelTol", 1e-6, "AbsTol", 1e-9);
                    curve = ode15s(ode, timeSpan, initial(state(:)), options);
                    history(:, state(:)) = deval(curve, timeSpan).';
                    blockIndex = blockIndex + 1;
                    owner(rows, k) = blockIndex;
                    solutions(blockIndex).Indices = state;
                    solutions(blockIndex).Curve = curve;
                end
            end

        end % integrateBlocks

        function [entries, dependencies] = blockDependencies( ...
                ~, entries, k, inputs, upstream, owner)
            % Only interpolate direct inputs. Same-size EMUs enter via An,
            % smaller EMUs via the selected rows of Yn.
            dependencies = owner(upstream, k);
            if ~isempty(entries)
                entries = entries(entries(:, 1) == k, :);
                [keep, localRow] = ismember(entries(:, 2), inputs);
                entries = entries(keep, :);
                entries(:, 2) = localRow(keep);
                lower = entries(entries(:, 4) == 0, :);
                source = sub2ind(size(owner), lower(:, 6), lower(:, 5));
                lowerBlocks = owner(source);
                dependencies = [dependencies; lowerBlocks(:)];
            end
            dependencies = unique(dependencies);

        end % blockDependencies

        function value = blockInput(obj, t, forcing, substrateEMU, xn)

            for i = 1:numel(forcing.Solutions)
                source = forcing.Solutions(i);
                xn(source.Indices) = deval(source.Curve, t);
            end
            k = forcing.Size;
            yn = obj.evaluateYn(forcing.Yn, forcing.Entries, substrateEMU, xn);
            value = forcing.An * xn(forcing.Upstream, 1:k + 1, k) - ...
                forcing.Bn * yn;
            value = value(:);

        end % blockInput

        function derivative = calculateDerivativeFromMatrices( ...
                obj, snapshot, xn, substrateEMU, an, bn, cn)

            xn = reshape(xn, size(snapshot.GlobalXn));
            [~, yn] = obj.substituteXnYn( ...
                snapshot, substrateEMU, an, bn, xn);
            derivative = zeros(size(xn));
            sizeInfo = snapshot.TableEMUSizeInfo;

            for sizeRow = 1:height(sizeInfo)
                emuSize = sizeInfo.EMUSize(sizeRow);
                numAn = sizeInfo.An(sizeRow);
                numBn = sizeInfo.Bn(sizeRow);
                currentAn = an(1:numAn, 1:numAn, emuSize);
                currentBn = bn(1:numAn, 1:numBn, emuSize);
                currentCn = diag(cn(1:numAn, emuSize));
                currentXn = xn( ...
                    1:numAn, 1:emuSize + 1, emuSize);
                currentYn = yn( ...
                    1:numBn, 1:emuSize + 1, emuSize);
                derivative( ...
                    1:numAn, 1:emuSize + 1, emuSize) = ...
                    currentCn * ...
                    (currentAn * currentXn - currentBn * currentYn);
            end

            derivative = derivative(:);

        end % calculateDerivativeFromMatrices

    end % methods (Access = private)

    methods (Static, Access = private)

        function mdv = assembleMDV(snapshot, xn)

            mdv = zeros(snapshot.GlobalMDVSize, 1);
            mdvList = snapshot.GlobalMDVList;
            sizeInfo = snapshot.TableEMUSizeInfo;

            for listIndex = 1:size(mdvList, 1)
                entry = mdvList(listIndex, :);
                emuSize = entry(1);
                sizeIndex = sizeInfo.EMUSize == emuSize;
                mdvStart = entry(4);

                if entry(2) == 0
                    value = xn(entry(3), 1:emuSize + 1, sizeIndex)';
                    mdv(mdvStart:mdvStart + emuSize) = ...
                        value(1:emuSize + 1);
                else
                    productSize = entry(5);
                    current = mdv(mdvStart:mdvStart + productSize);
                    value = conv( ...
                        xn(entry(3), 1:emuSize + 1, sizeIndex)', ...
                        current);
                    mdv(mdvStart:mdvStart + productSize) = ...
                        value(1:productSize + 1);
                end
            end

        end % assembleMDV

    end % methods (Static, Access = private)

end % classdef
