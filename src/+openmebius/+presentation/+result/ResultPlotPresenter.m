classdef ResultPlotPresenter < handle
    % RESULTPLOTPRESENTER
    % Converts result table selection context into plot ViewModel.
    %
    % This class must not access UIAxes or UITable.

    properties (Access = private)
        PathwayPresenter
    end

    methods

        function obj = ResultPlotPresenter(options)

            arguments
                options.PathwayPresenter = ...
                    openmebius.presentation.model.ModelPresenter()
            end

            obj.PathwayPresenter = options.PathwayPresenter;

        end % constructor

        function viewModel = present(obj, model, result, context, options)

            arguments
                obj
                model
                result
                context struct
                options.IsDarkTheme (1, 1) logical = false
                options.UseLogScale (1, 1) logical = false
            end

            mode = ...
                openmebius.presentation.result.ResultViewMode.normalize( ...
                context.Mode);

            switch mode

                case "Overview"
                    viewModel = obj.presentOverview( ...
                        model, ...
                        result, ...
                        context, ...
                        IsDarkTheme = options.IsDarkTheme, ...
                        UseLogScale = options.UseLogScale);

                case {"MDV", "MDV (Summary)"}
                    viewModel = obj.presentMDVOptimizationState( ...
                        result, ...
                        context, ...
                        UseLogScale = options.UseLogScale);

                case "Comparison"
                    viewModel = ...
                        openmebius.presentation.result.ResultPlotViewModel.none();

                otherwise
                    viewModel = ...
                        openmebius.presentation.result.ResultPlotViewModel.none();
            end

        end

    end

    methods (Access = private)

        function viewModel = presentMDVOptimizationState( ...
                obj, result, context, options)

            arguments
                obj
                result
                context struct
                options.UseLogScale (1, 1) logical = false
            end

            selectionSource = "";

            if isfield(context, "SelectionSource") && ...
                    isscalar(context.SelectionSource)
                selectionSource = string(context.SelectionSource);
            end

            if obj.isInvalidHandle(result) || ...
                    selectionSource ~= "SubTable" || ...
                    isempty(context.SelectedSubRows) || ...
                    isempty(context.SubTableData) || ...
                    ~istable(context.SubTableData) || ...
                    ~any(string( ...
                    context.SubTableData.Properties.VariableNames) == "ID")
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            selectedResultRow = context.SelectedSubRows(1);
            batchIDs = string(context.SubTableData.ID);

            if ~obj.isValidRow(selectedResultRow, numel(batchIDs))
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            batchName = batchIDs(selectedResultRow);

            if any(string( ...
                    context.SubTableData.Properties.VariableNames) == "Name")
                batchNames = string(context.SubTableData.Name);
                batchName = batchNames(selectedResultRow);
            end

            subPlotType = obj.selectedSubPlotType( ...
                context, "rss-histogram");

            if subPlotType == "exitflag-pie"
                [subPlot, notification] = ...
                    obj.presentOptimizationExitFlags( ...
                    result, ...
                    batchIDs(selectedResultRow), ...
                    batchName);
            else
                [subPlot, notification] = obj.presentOptimizationState( ...
                    result, ...
                    batchIDs(selectedResultRow), ...
                    batchName, ...
                    options.UseLogScale);
            end

            if isempty(fieldnames(subPlot))
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none( ...
                    Notification = notification);
                return
            end

            viewModel = ...
                openmebius.presentation.result.ResultPlotViewModel( ...
                Kind = openmebius.presentation.result ...
                .ResultPlotKind.OptimizationState, ...
                SubPlot = subPlot, ...
                Notification = notification);

        end % presentMDVOptimizationState

        function viewModel = presentOverview(obj, model, result, context, options)

            arguments
                obj
                model
                result
                context struct
                options.IsDarkTheme (1, 1) logical = false
                options.UseLogScale (1, 1) logical = false
            end

            if obj.isInvalidHandle(result)
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            if isempty(context.SelectedSubRows)
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            if isempty(context.MainTableData) || ...
                    ~istable(context.MainTableData)
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            if isempty(context.SubTableData) || ...
                    ~istable(context.SubTableData)
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            if ~any(string( ...
                    context.MainTableData.Properties.VariableNames) == "Flux")
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            selectedResultRow = context.SelectedSubRows(1);

            if ~any(string( ...
                    context.SubTableData.Properties.VariableNames) == "ID")
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            batchIDs = string(context.SubTableData.ID);

            if ~obj.isValidRow(selectedResultRow, numel(batchIDs))
                viewModel = ...
                    openmebius.presentation.result.ResultPlotViewModel.none();
                return
            end

            fluxColumn = context.MainTableData.Flux;
            highlightReactionIDs = strings(0, 1);
            subPlot = struct();
            notification = [];
            rxnIDs = string(context.MainTableRowNames);
            rxnIDs = rxnIDs(:);
            selectionSource = "";

            if isfield(context, "SelectionSource") && ...
                    isscalar(context.SelectionSource)
                selectionSource = string(context.SelectionSource);
            end

            defaultSubPlotType = "confidence-interval";

            if selectionSource == "SubTable"
                defaultSubPlotType = "rss-histogram";
            end

            subPlotType = obj.selectedSubPlotType( ...
                context, defaultSubPlotType);

            if any(subPlotType == ["sankey-flux", "sankey-carbon"])
                batchName = batchIDs(selectedResultRow);
                if any(string(context.SubTableData.Properties.VariableNames) == "Name")
                    batchName = string(context.SubTableData.Name(selectedResultRow));
                end
                [subPlot, notification] = obj.presentSankey( ...
                    model, result, batchIDs(selectedResultRow), batchName, ...
                    erase(subPlotType, "sankey-"), options.IsDarkTheme);
                if ~isempty(context.SelectedMainRows) && ...
                        obj.isValidRow(context.SelectedMainRows(1), numel(rxnIDs))
                    highlightReactionIDs = rxnIDs(context.SelectedMainRows(1));
                end
            elseif selectionSource == "SubTable"
                batchName = batchIDs(selectedResultRow);

                if any(string( ...
                        context.SubTableData.Properties.VariableNames) == "Name")
                    batchNames = string(context.SubTableData.Name);
                    batchName = batchNames(selectedResultRow);
                end

                if subPlotType == "exitflag-pie"
                    [subPlot, notification] = ...
                        obj.presentOptimizationExitFlags( ...
                        result, ...
                        batchIDs(selectedResultRow), ...
                        batchName);
                else
                    [subPlot, notification] = ...
                        obj.presentOptimizationState( ...
                        result, ...
                        batchIDs(selectedResultRow), ...
                        batchName, ...
                        options.UseLogScale);
                end

            elseif ~isempty(context.SelectedMainRows)
                selectedFluxRow = context.SelectedMainRows(1);

                if obj.isValidRow(selectedFluxRow, numel(rxnIDs))
                    rxnID = rxnIDs(selectedFluxRow);
                    highlightReactionIDs = rxnID;

                    if subPlotType == "exitflag-pie"
                        batchName = batchIDs(selectedResultRow);

                        if any(string( ...
                                context.SubTableData.Properties ...
                                .VariableNames) == "Name")
                            batchNames = string( ...
                                context.SubTableData.Name);
                            batchName = batchNames(selectedResultRow);
                        end

                        [subPlot, notification] = ...
                            obj.presentOptimizationExitFlags( ...
                            result, ...
                            batchIDs(selectedResultRow), ...
                            batchName);
                    else
                        ciData = getCIReaction( ...
                            result, batchIDs(selectedResultRow), rxnID);
                        [subPlot, notification] = ...
                            obj.presentConfidenceInterval(ciData, rxnID);
                    end
                end

            end

            pathwayViewModel = obj.PathwayPresenter.presentPathway( ...
                model, ...
                Labels = fluxColumn, ...
                HighlightReactionIDs = highlightReactionIDs, ...
                IsDarkTheme = options.IsDarkTheme);

            if isempty(notification) && ...
                    ~isempty(pathwayViewModel.Notification)
                notification = pathwayViewModel.Notification;
            end

            mainPlot = struct();
            mainPlot.Kind = "pathway";
            mainPlot.Pathway = pathwayViewModel;

            viewModel = ...
                openmebius.presentation.result.ResultPlotViewModel( ...
                Kind = openmebius.presentation.result.ResultPlotKind.OverviewFlux, ...
                MainPlot = mainPlot, ...
                SubPlot = subPlot, ...
                Notification = notification);

        end

        function [plotData, notification] = presentSankey(obj, model, result, batchID, batchName, basis, isDark)
            notification = [];
            plotData = struct('Kind', "exchange-sankey", 'Title', "Exchange flows: " + batchName, ...
                'Caption', "Flux: mmol gDCW^-1 h^-1; biomass: h^-1 (mixed units)", ...
                'IsDarkTheme', isDark, 'Values', zeros(0, 1), 'EmptyMessage', "");
            if basis == "carbon"
                plotData.Caption = "Carbon: mmol C gDCW^-1 h^-1 (current model composition)";
            end
            try
                % Always use absolute best-fit values, independent of the
                % table's relative display setting or rounded cell strings.
                fluxTable = result.getFluxOverView(batchID);
                metabolites = table(); biomass = table();
                if basis == "carbon" && ~isempty(fluxTable)
                    if obj.isInvalidHandle(model)
                        error('OpenMebius2:Sankey:MissingModel', 'Load the model to convert flows to carbon.');
                    end
                    modelTable = model.getModelTable();
                    ids = string(fluxTable.Properties.RowNames);
                    reactionRows = ids ~= "biomass";
                    [found, rows] = ismember(ids(reactionRows), string(modelTable.Properties.RowNames));
                    if ~all(found) || ~isequal(strtrim(string(fluxTable.Reaction(reactionRows))), ...
                            strtrim(string(modelTable.Reaction(rows))))
                        error('OpenMebius2:Sankey:ModelMismatch', ...
                            'The loaded model reactions differ from this result; carbon conversion is unavailable.');
                    end
                    metabolites = model.getMetaboliteTable();
                    biomass = model.getBiomassTable();
                end
                flows = openmebius.application.result.ResultSankeyBuilder.build( ...
                    fluxTable, Basis = basis, Metabolites = metabolites, Biomass = biomass);
                for name = string(fieldnames(flows))'
                    plotData.(name) = flows.(name);
                end
            catch exception
                if ~startsWith(string(exception.identifier), "OpenMebius2:Sankey:")
                    rethrow(exception)
                end
                plotData.EmptyMessage = string(exception.message);
                notification = openmebius.presentation.notification.Notification.warning(exception.message);
            end
        end

        function [plotData, notification] = ...
                presentConfidenceInterval(obj, data, reactionID)

            plotData = struct();
            notification = [];

            if isempty(data)
                return
            end

            if ~isstruct(data) || ~isscalar(data) || ...
                    ~isfield(data, "CI") || ...
                    ~isstruct(data.CI) || ...
                    ~isfield(data.CI, "algorithm")
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Confidence interval data is invalid.");
                return
            end

            algorithm = string(data.CI.algorithm);

            if ~isscalar(algorithm)
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Unsupported confidence interval algorithm: " + ...
                    join(algorithm, ", "));
                return
            end

            switch lower(algorithm)

                case "monte carlo"
                    [plotData, notification] = ...
                        obj.presentMonteCarloConfidenceInterval( ...
                        data, reactionID);

                case "grid search"
                    [plotData, notification] = ...
                        obj.presentGridSearchConfidenceInterval( ...
                        data, reactionID);

                otherwise
                    notification = openmebius.presentation.notification ...
                        .Notification.warning( ...
                        "Unsupported confidence interval algorithm: " + ...
                        algorithm);
            end

        end % presentConfidenceInterval

        function [plotData, notification] = presentOptimizationState( ...
                ~, result, batchID, batchName, useLogScale)

            plotData = struct();
            notification = [];

            try
                data = getOptimizationState(result, batchID, IncludeExitFlags = false);
            catch
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Optimization state data could not be loaded.");
                return
            end

            if isempty(data) || ~isstruct(data) || ~isscalar(data) || ...
                    ~isfield(data, "RSS") || ~isfield(data, "threshold")
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Optimization state data is unavailable.");
                return
            end

            if isfield(data, "BraceTrace")
                plotData = struct("Kind", "beta-bounds", ...
                    "BraceTrace", data.BraceTrace, "Title", batchName, ...
                    "UseLogScale", useLogScale);
                return
            end

            rss = double(data.RSS(:));
            rss = rss(isfinite(rss) & rss >= 0);
            threshold = double(data.threshold);

            if isempty(rss) || ~isscalar(threshold) || ...
                    ~isfinite(threshold) || threshold < 0
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Optimization state values are unavailable.");
                return
            end

            plotData.Kind = "optimization-rss-histogram";
            plotData.RSS = rss;
            plotData.Threshold = threshold;
            plotData.UseLogScale = useLogScale;
            plotData.Title = "Optimization state: " + batchName;

        end % presentOptimizationState

        function [plotData, notification] = ...
                presentOptimizationExitFlags( ...
                ~, result, batchID, batchName)

            plotData = struct();
            notification = [];

            try
                data = getOptimizationState(result, batchID);
            catch
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Exitflag data could not be loaded.");
                return
            end

            if isempty(data) || ~isstruct(data) || ~isscalar(data) || ...
                    ~isfield(data, "ExitFlags")
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Exitflag data is unavailable.");
                return
            end

            if isfield(data, "BraceTrace")
                plotData = struct("Kind", "beta-gap", ...
                    "BraceTrace", data.BraceTrace, "Title", batchName);
                return
            end

            exitFlags = double(data.ExitFlags(:));
            exitFlags = exitFlags(isfinite(exitFlags));

            if isempty(exitFlags)
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Exitflag data is unavailable.");
                return
            end

            [flags, ~, groups] = unique(exitFlags, "sorted");
            counts = accumarray(groups, 1);
            percentages = 100 .* counts ./ sum(counts);
            labels = "Exitflag " + compose("%g", flags) + ...
                ": " + string(counts) + " (" + ...
                compose("%.1f", percentages) + "%)";
            plotData.Kind = "optimization-exitflag-pie";
            plotData.ExitFlags = flags;
            plotData.Counts = counts;
            plotData.Labels = labels;
            plotData.Title = "Exitflag by iteration: " + batchName;

        end % presentOptimizationExitFlags

        function [plotData, notification] = ...
                presentMonteCarloConfidenceInterval( ...
                obj, data, reactionID)

            plotData = struct();
            notification = [];

            try
                [modelIDs, reactionNames] = ...
                    obj.resultReactionMetadata(data);
                reactionIndex = find(modelIDs == reactionID, 1);

                if isempty(reactionIndex)
                    notification = openmebius.presentation.notification ...
                        .Notification.warning( ...
                        "Reaction ID is not available in confidence " + ...
                        "interval data: " + reactionID);
                    return
                end

                boundsRow = reactionIndex;
                if isfield(data.CI, "reactionIndex")
                    if data.CI.reactionIndex ~= reactionIndex
                        error("OpenMebius2:Result:ReactionMismatch", "CI reaction does not match selection.");
                    end
                    boundsRow = 1;
                end
                lowerBounds = double(data.CI.fluxLB(boundsRow, :));
                upperBounds = double(data.CI.fluxUB(boundsRow, :));
                bestFit = double(data.fluxFwd(reactionIndex));
                plotTitle = reactionID;

                if reactionIndex <= numel(reactionNames) && ...
                        strlength(reactionNames(reactionIndex)) > 0
                    plotTitle = reactionNames(reactionIndex);
                end

            catch
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Confidence interval data is incomplete.");
                return
            end

            if isempty(lowerBounds) || ...
                    numel(lowerBounds) ~= numel(upperBounds) || ...
                    ~any(isfinite(lowerBounds)) || ...
                    ~any(isfinite(upperBounds)) || ...
                    ~isscalar(bestFit) || ~isfinite(bestFit)
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Confidence interval values are unavailable.");
                return
            end

            plotData.Kind = "monte-carlo-ci";
            plotData.LowerBounds = lowerBounds(:)';
            plotData.UpperBounds = upperBounds(:)';
            plotData.BestFit = bestFit;
            plotData.Title = plotTitle;

        end % presentMonteCarloConfidenceInterval

        function [plotData, notification] = ...
                presentGridSearchConfidenceInterval( ...
                obj, data, reactionID)

            plotData = struct();
            notification = [];

            try
                [modelIDs, reactionNames] = ...
                    obj.resultReactionMetadata(data);
                reactionIndex = find(modelIDs == reactionID, 1);

                if isempty(reactionIndex)
                    notification = openmebius.presentation.notification ...
                        .Notification.warning( ...
                        "Reaction ID is not available in confidence " + ...
                        "interval data: " + reactionID);
                    return
                end

                gridSearch = data.CI.gridSearch;
                fluxIndices = double(gridSearch.fluxIndices(:));
                profileIndex = find( ...
                    fluxIndices == reactionIndex, 1);

                if isempty(profileIndex) && ...
                        isfield(gridSearch, "reactionIDs")
                    profileIDs = string(gridSearch.reactionIDs(:));
                    profileIndex = find( ...
                        profileIDs == reactionID, 1);
                end

                if isempty(profileIndex)
                    notification = openmebius.presentation.notification ...
                        .Notification.warning( ...
                        "A grid-search profile is not available for " + ...
                        "reaction: " + reactionID);
                    return
                end

                rawX = double( ...
                    gridSearch.fixedFlux(profileIndex, :));
                rawY = double( ...
                    gridSearch.minimumRSS(profileIndex, :));
                trialRSS = reshape( ...
                    double(gridSearch.RSS(profileIndex, :, :)), ...
                    numel(rawX), []);
                objectiveThreshold = double( ...
                    gridSearch.objectiveThreshold);
                bestObjective = double(gridSearch.bestObjective);
                alpha = double(gridSearch.alpha);
                bestFit = double(data.fluxFwd(reactionIndex));
                fvaLowerBound = double( ...
                    data.fluxVariability.fluxLBFwd(reactionIndex));
                fvaUpperBound = double( ...
                    data.fluxVariability.fluxUBFwd(reactionIndex));
                lowerBound = NaN;
                upperBound = NaN;

                if numel(data.fluxLB) >= reactionIndex
                    lowerBound = double(data.fluxLB(reactionIndex));
                end

                if numel(data.fluxUB) >= reactionIndex
                    upperBound = double(data.fluxUB(reactionIndex));
                end

                plotTitle = reactionID;

                if reactionIndex <= numel(reactionNames) && ...
                        strlength(reactionNames(reactionIndex)) > 0
                    plotTitle = reactionNames(reactionIndex);
                end

            catch
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Grid-search confidence interval data is incomplete.");
                return
            end

            valid = isfinite(rawX) & isfinite(rawY);

            objectiveDelta = objectiveThreshold - bestObjective;
            yLimits = [ ...
                bestObjective - alpha, ...
                objectiveThreshold + 0.5 * objectiveDelta];

            if ~any(valid) || ...
                    ~isscalar(bestObjective) || ...
                    ~isfinite(bestObjective) || ...
                    ~isscalar(objectiveThreshold) || ...
                    ~isfinite(objectiveThreshold) || ...
                    ~isscalar(alpha) || ~isfinite(alpha) || alpha < 0 || ...
                    ~isscalar(fvaLowerBound) || ...
                    ~isfinite(fvaLowerBound) || ...
                    ~isscalar(fvaUpperBound) || ...
                    ~isfinite(fvaUpperBound) || ...
                    fvaLowerBound > fvaUpperBound || ...
                    yLimits(1) >= yLimits(2)
                notification = openmebius.presentation.notification ...
                    .Notification.warning( ...
                    "Grid-search profile values are unavailable.");
                return
            end

            validX = rawX(valid);
            validY = rawY(valid);
            [profileX, ~, groups] = unique( ...
                validX(:), "sorted");
            profileRSS = accumarray( ...
                groups, validY(:), [], @min);
            xMargin = 0.1 * abs(max(profileX) - min(profileX));
            xLimits = [min(profileX) - xMargin, max(profileX) + xMargin];

            if xLimits(1) == xLimits(2)
                xMargin = 0.05 * max(abs(xLimits(1)), 1);
                xLimits = xLimits + [-xMargin, xMargin];
            end

            plotData.Kind = "grid-search-profile";
            plotData.X = profileX;
            plotData.Y = profileRSS;
            plotData.TrialX = repmat(rawX(:), 1, size(trialRSS, 2));
            plotData.TrialRSS = trialRSS;
            plotData.BestObjective = bestObjective;
            plotData.ObjectiveThreshold = objectiveThreshold;
            plotData.Alpha = alpha;
            plotData.XLimits = xLimits;
            plotData.YLimits = yLimits;
            plotData.FVALowerBound = fvaLowerBound;
            plotData.FVAUpperBound = fvaUpperBound;
            plotData.LowerBound = lowerBound;
            plotData.UpperBound = upperBound;
            plotData.BestFit = bestFit;
            plotData.Title = plotTitle;

        end % presentGridSearchConfidenceInterval

        function [reactionIDs, reactionNames] = ...
                resultReactionMetadata(~, data)

            reactionIDs = string(data.model.modelID(:));
            reactionNames = string(data.model.modelReaction(:));
            reactionIDs(end + 1, 1) = "biomass";
            reactionNames(end + 1, 1) = "biomass";

        end % resultReactionMetadata

        function tf = isValidRow(~, row, rowCount)

            tf = isscalar(row) && isfinite(row) && ...
                row == fix(row) && row >= 1 && row <= rowCount;

        end % isValidRow

        function subPlotType = selectedSubPlotType( ...
                ~, context, defaultType)

            subPlotType = string(defaultType);

            if ~isfield(context, "SubPlotType") || ...
                    ~isscalar(context.SubPlotType)
                return
            end

            requestedType = string(context.SubPlotType);

            if ismissing(requestedType) || requestedType == ""
                return
            end

            subPlotType = requestedType;

        end % selectedSubPlotType

        function tf = isInvalidHandle(~, value)

            tf = isempty(value);

            if tf
                return
            end

            try
                tf = ~isvalid(value);
            catch
                tf = false;
            end

        end

    end

end
