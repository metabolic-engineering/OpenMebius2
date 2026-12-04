classdef ResultSankeyBuilder
    % Boundary flows from the best-fit result, with optional carbon scaling.
    methods (Static)
        function data = build(fluxTable, options)
            arguments
                fluxTable table
                options.Basis (1, 1) string {mustBeMember(options.Basis, ["flux", "carbon"])} = "flux"
                options.Metabolites table = table()
                options.Biomass table = table()
            end
            data = struct('Sources', zeros(0, 1), 'Targets', zeros(0, 1), ...
                'Values', zeros(0, 1), 'NodeNames', "Metabolism", ...
                'Direction', strings(0, 1), 'ReactionIDs', strings(0, 1), ...
                'Basis', options.Basis, 'EmptyMessage', "");
            if isempty(fluxTable) || ...
                    ~all(ismember(["Reaction", "Flux"], string(fluxTable.Properties.VariableNames)))
                data.EmptyMessage = "Best-fit fluxes are unavailable.";
                return
            end
            ids = string(fluxTable.Properties.RowNames);
            if numel(ids) ~= height(fluxTable) || ~isnumeric(fluxTable.Flux) || ...
                    ~isreal(fluxTable.Flux) || size(fluxTable.Flux, 2) ~= 1
                error('OpenMebius2:Sankey:InvalidFluxTable', 'A numeric flux column and reaction IDs are required.');
            end
            parser = openmebius.application.model.ModelReactionParser();
            for row = 1:height(fluxTable)
                flux = double(fluxTable.Flux(row));
                if ids(row) == "biomass"
                    if ~isfinite(flux)
                        error('OpenMebius2:Sankey:MissingFlux', 'Best-fit biomass flux is unavailable.');
                    end
                    if flux == 0
                        continue
                    end
                    value = flux;
                    if options.Basis == "carbon"
                        value = value * openmebius.application.result.ResultSankeyBuilder ...
                            .biomassCarbon(options.Biomass, options.Metabolites);
                    end
                    data = openmebius.application.result.ResultSankeyBuilder.addFlow( ...
                        data, "Biomass", ids(row), value);
                    continue
                end
                reaction = string(fluxTable.Reaction(row));
                if ~contains(reaction, "Subs_")
                    continue
                end
                if ~isfinite(flux)
                    error('OpenMebius2:Sankey:MissingFlux', ...
                        'Best-fit exchange flux is unavailable for %s.', ids(row));
                end
                if flux == 0
                    continue
                end
                parsed = parser.parse(reaction);
                if ~isempty(parsed.Errors)
                    error('OpenMebius2:Sankey:InvalidReaction', ...
                        'Cannot parse exchange reaction %s.', ids(row));
                end
                left = string(parsed.Reactants{1});
                right = string(parsed.Products{1});
                names = unique([left(:); right(:)], 'stable');
                names = names(startsWith(names, "Subs_"));
                for name = names'
                    % Positive boundary production leaves the metabolic system.
                    coefficient = sum(right == name) - sum(left == name);
                    value = coefficient * flux;
                    if value == 0
                        continue
                    end
                    if options.Basis == "carbon"
                        value = value * openmebius.application.result.ResultSankeyBuilder ...
                            .carbonCount(options.Metabolites, name);
                    end
                    label = extractAfter(name, "Subs_") + " [" + ids(row) + "]";
                    data = openmebius.application.result.ResultSankeyBuilder.addFlow( ...
                        data, label, ids(row), value);
                end
            end
            if isempty(data.Values)
                data.EmptyMessage = "No nonzero exchange or biomass flows to display.";
            end
        end
    end

    methods (Static, Access = private)
        function data = addFlow(data, name, reactionID, signedValue)
            if ~isfinite(signedValue)
                error('OpenMebius2:Sankey:InvalidFlow', 'The flow for %s is not finite.', reactionID);
            end
            if signedValue == 0
                return
            end
            direction = "out";
            if signedValue < 0
                direction = "in";
            end
            node = numel(data.NodeNames) + 1;
            data.NodeNames(node, 1) = name + " (" + direction + ")";
            if signedValue < 0
                data.Sources(end + 1, 1) = node;
                data.Targets(end + 1, 1) = 1;
            else
                data.Sources(end + 1, 1) = 1;
                data.Targets(end + 1, 1) = node;
            end
            data.Values(end + 1, 1) = abs(signedValue);
            data.Direction(end + 1, 1) = direction;
            data.ReactionIDs(end + 1, 1) = reactionID;
        end

        function value = carbonCount(metabolites, name)
            if ~all(ismember(["Metabolite", "Carbon"], string(metabolites.Properties.VariableNames)))
                error('OpenMebius2:Sankey:MissingCarbon', 'The model has no metabolite carbon counts.');
            end
            rows = find(string(metabolites.Metabolite) == name);
            if numel(rows) ~= 1
                error('OpenMebius2:Sankey:MissingCarbon', 'Carbon count is unavailable for %s.', name);
            end
            value = metabolites.Carbon(rows);
            if iscell(value)
                value = value{1};
            end
            value = double(value);
            if ~isscalar(value) || ~isfinite(value) || value < 0 || fix(value) ~= value
                error('OpenMebius2:Sankey:InvalidCarbon', 'Carbon count is invalid for %s.', name);
            end
        end

        function value = biomassCarbon(biomass, metabolites)
            if isempty(biomass) || ...
                    ~all(ismember(["Precursor", "Biomass"], string(biomass.Properties.VariableNames)))
                error('OpenMebius2:Sankey:MissingBiomass', 'Biomass composition is required for carbon conversion.');
            end
            coefficients = double(biomass.Biomass);
            if any(~isfinite(coefficients) | coefficients < 0) || ~isreal(coefficients)
                error('OpenMebius2:Sankey:InvalidBiomass', 'Biomass coefficients must be finite and nonnegative.');
            end
            value = 0;
            for row = find(coefficients > 0)'
                value = value + coefficients(row) * ...
                    openmebius.application.result.ResultSankeyBuilder.carbonCount( ...
                    metabolites, string(biomass.Precursor(row)));
            end
            if ~isfinite(value) || value <= 0
                error('OpenMebius2:Sankey:MissingBiomass', 'Biomass composition has no positive carbon content.');
            end
        end
    end
end
