classdef BraceFluxLimits
    % BRACEFLUXLIMITS Reports flux bounds that hold back a BRACE fit.
    % BRACE caps every one-way rate at fluxUB or -fluxLB. By default SQP
    % uses these values only for FVA and its starts, so it can reach a
    % lower RSS when an exchange is faster than the cap.

    methods (Static)

        function reached = report(objective, map, flux, limits, tolerance, reporter)
            % Warn if wider bounds may lower the RSS by more than the gap
            % tolerance, or if a bound sets a net rate.
            reached = openmebius.mfa.BraceFluxLimits.reached( ...
                objective, map, flux, limits);
            if isempty(reached.effect)
                return
            end
            text = "BRACE reached the FVA flux bounds " + ...
                compose("[%g, %g]", limits) + " at ";
            relevant = ~(reached.effect <= tolerance);  % True for NaN
            if ~any(relevant)
                reporter("info", text + strjoin(reached.reactions, ", ") + ...
                    ". The effect on the RSS is below the gap tolerance.");
                return
            end
            text = text + strjoin(reached.reactions(relevant), ", ") + ".";
            decrease = sum(reached.effect(relevant));
            if ~isnan(decrease)  % NaN if one of the effects is unknown
                decrease = min(decrease, objective.evaluateFlux(flux));
                text = text + compose( ...
                    " Wider bounds may lower the RSS by up to about %.3g.", decrease);
            end
            reporter("warning", text + " Widen both bounds and refit.");
        end

        function reached = reached(objective, map, flux, limits)
            % Reactions at a cap, largest effect first. The effect extends
            % the slope of the RSS along the exchange rate to twice the
            % cap. Fast exchange saturates, so the actual decrease is
            % usually smaller. NaN marks a cap that sets the net rate.
            % Zero rows of map mark rates fixed by measurements and
            % balances. A cap does not hold them back.
            arguments
                objective (1, 1) openmebius.mfa.SteadyStateObjective
                map double
                flux (:, 1) double
                limits (1, 2) double {mustBeFinite}
            end
            count = numel(flux);
            pairs = zeros(0, 2);
            ids = "flux " + (1:count)';
            if ismethod(objective.Model, "getIdxRev")
                pairs = objective.Model.getIdxRev();
                rows = string(objective.Model.getModelTableRev().Properties.RowNames);
                ids(1:numel(rows)) = rows;
            end
            caps = repmat(max(0, limits(2)), count, 1);
            caps(pairs(:, 2)) = max(0, -limits(1));
            margin = 1e-6 * max(1, caps);
            partner = zeros(count, 1);
            partner(pairs) = fliplr(pairs);
            owner = (1:count)';
            owner(pairs(:, 2)) = pairs(:, 1);

            free = @(rows) vecnorm(rows, 2, 2) > 1e-9;
            index = find(flux >= caps - margin & free(map));
            [~, first] = unique(owner(index), "stable");
            index = index(first);
            reached = struct("reactions", strings(0, 1), "effect", zeros(0, 1));
            if isempty(index)
                return
            end
            paired = partner(index) > 0;
            other = partner(index(paired));
            opposite = zeros(numel(index), 1);
            opposite(paired) = flux(other);
            net = map(index, :);
            net(paired, :) = net(paired, :) - map(other, :);
            isNet = free(net) & ...
                (~paired | (caps(index) > 0 & opposite <= margin(index)));

            % Equal steps in both directions keep every net rate.
            exchange = zeros(count, numel(index));
            for k = find(~isNet)'
                exchange([index(k), partner(index(k))], k) = 1;
            end
            sensitivity = openmebius.mfa.BraceEMUSensitivity(objective, exchange);
            [J, residual] = sensitivity.evaluate(objective, flux);
            effect = max(0, -2 * J' * residual) .* max(1, caps(index));
            effect(isNet) = NaN;

            % A zero cap excludes the reverse rate, which counts only if
            % the fit would use it.
            keep = find(caps(index) > 0 | effect > 0);
            [effect, order] = sort(effect(keep), "descend");
            reached.reactions = ids(owner(index(keep(order))));
            reached.effect = effect;
        end

    end
end
