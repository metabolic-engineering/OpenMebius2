classdef ResultPlotPresenterTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addPaths(~)

            root = fileparts(fileparts(mfilename("fullpath")));
            addpath(fullfile(root, "src"));
            addpath(fullfile(root, "tests"));

        end

    end

    methods (Test)

        function selectsBraceBoundsAndGapFromSavedTrace(testCase)
            presenter = openmebius.presentation.result.ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            trace = [0.02 1 1 6 0 6 0.1 1 0; 0.1 5 8 4 2 2 0.1 2 2];
            result.OptimizationStateData = struct("RSS", 4, "threshold", 6, ...
                "ExitFlags", 0, "BraceTrace", trace);
            context = testCase.context();
            context.SelectionSource = "SubTable";
            vm = presenter.present(testCase.model(), result, context);
            testCase.verifyEqual(vm.SubPlot.Kind, "beta-bounds");
            testCase.verifyEqual(vm.SubPlot.BraceTrace, trace);
            context.SubPlotType = "exitflag-pie";
            vm = presenter.present(testCase.model(), result, context);
            testCase.verifyEqual(vm.SubPlot.Kind, "beta-gap");
            testCase.verifyEqual(vm.SubPlot.BraceTrace, trace);
        end

        function presentsSankeyForBatchAndReactionSelection(testCase)
            presenter = openmebius.presentation.result.ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.FluxOverviewData = table(["Subs_Glc --> A"; ""], [2; 0.5], ...
                'VariableNames', {'Reaction', 'Flux'}, 'RowNames', {'R1', 'biomass'});
            context = testCase.context(); context.SubPlotType = "sankey-flux";
            % The main table may contain relative or rounded values. The
            % Sankey diagram always uses the result's absolute best fit.
            context.MainTableData.Flux = [100; 25];
            for source = ["MainTable", "SubTable"]
                context.SelectionSource = source;
                viewModel = presenter.present(testCase.model(), result, context);
                testCase.verifyEqual(viewModel.SubPlot.Kind, "exchange-sankey");
                testCase.verifyEqual(viewModel.SubPlot.Values, [2; 0.5]);
                testCase.verifyEqual(result.BatchID, "batch-1");
                testCase.verifyFalse(result.OptimizationCalled || result.Called);
            end
        end

        function presentsCarbonSankeyAndRejectsMismatchedModel(testCase)
            presenter = openmebius.presentation.result.ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.FluxOverviewData = table(["Subs_Glc --> A"; ""], [2; 0.5], ...
                'VariableNames', {'Reaction', 'Flux'}, 'RowNames', {'R1', 'biomass'});
            model = testCase.model();
            model.ModelTable = result.FluxOverviewData(1, 'Reaction');
            model.MetaboliteTable = table(["Subs_Glc"; "A"], {6; 6}, ...
                'VariableNames', {'Metabolite', 'Carbon'});
            model.BiomassTable = table("A", 3, 'VariableNames', {'Precursor', 'Biomass'});
            context = testCase.context(); context.SubPlotType = "sankey-carbon";
            viewModel = presenter.present(model, result, context);
            testCase.verifyEqual(viewModel.SubPlot.Values, [12; 9]);
            testCase.verifyEmpty(viewModel.Notification);
            model.ModelTable.Reaction(1) = "Subs_Ace --> A";
            viewModel = presenter.present(model, result, context);
            testCase.verifyEmpty(viewModel.SubPlot.Values);
            testCase.verifyNotEmpty(viewModel.SubPlot.EmptyMessage);
            testCase.verifyEqual(viewModel.Notification.Level, "warning");
        end

        function presentsPathwayWithoutFluxSelection(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            model = testCase.model();
            result = helpers.ResultPlotWorkspaceStub();
            context = testCase.context();
            context.SelectedMainRows = zeros(0, 1);

            viewModel = presenter.present(model, result, context);

            testCase.verifyEqual( ...
                viewModel.Kind, ...
                openmebius.presentation.result.ResultPlotKind.OverviewFlux);
            testCase.verifyEqual( ...
                viewModel.MainPlot.Pathway.Labels, "1.25");
            testCase.verifyFalse(any( ...
                viewModel.MainPlot.Pathway.Highlight));
            testCase.verifyFalse(isfield(viewModel.MainPlot, "Model"));
            testCase.verifyEmpty(fieldnames(viewModel.SubPlot));
            testCase.verifyFalse(result.Called);

        end

        function presentsSelectedReactionConfidenceInterval(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            model = testCase.model();
            result = helpers.ResultPlotWorkspaceStub();
            result.ConfidenceIntervalData = testCase.ciData();
            context = testCase.context();

            viewModel = presenter.present(model, result, context);

            testCase.verifyTrue(result.Called);
            testCase.verifyEqual(result.BatchID, "batch-1");
            testCase.verifyEqual(result.ReactionID, "R1");
            testCase.verifyTrue( ...
                viewModel.MainPlot.Pathway.Highlight);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, "monte-carlo-ci");
            testCase.verifyEqual( ...
                viewModel.SubPlot.LowerBounds, [0.8 0.9]);
            testCase.verifyEqual( ...
                viewModel.SubPlot.UpperBounds, [1.6 1.5]);
            testCase.verifyEqual(viewModel.SubPlot.BestFit, 1.25);
            testCase.verifyEqual(viewModel.SubPlot.Title, "First reaction");
            testCase.verifyEmpty(viewModel.Notification);

        end

        function presentsSelectedResultOptimizationState(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [1, 2, 4, 8], ...
                "threshold", 6);
            context = testCase.context();
            context.SelectionSource = "SubTable";

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyTrue(result.OptimizationCalled);
            testCase.verifyFalse(result.Called);
            testCase.verifyEqual(result.BatchID, "batch-1");
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, ...
                "optimization-rss-histogram");
            testCase.verifyEqual(viewModel.SubPlot.RSS, [1; 2; 4; 8]);
            testCase.verifyEqual(viewModel.SubPlot.Threshold, 6);
            testCase.verifyFalse(viewModel.SubPlot.UseLogScale);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Title, ...
                "Optimization state: First");
            testCase.verifyEmpty(viewModel.Notification);

        end

        function usesOptimizationLogScaleOnlyWhenOptionEnabled(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [1, 2, 3], ...
                "threshold", 2.5);
            context = testCase.context();
            context.SelectionSource = "SubTable";

            defaultViewModel = presenter.present( ...
                testCase.model(), result, context);
            logViewModel = presenter.present( ...
                testCase.model(), ...
                result, ...
                context, ...
                UseLogScale = true);

            testCase.verifyFalse(defaultViewModel.SubPlot.UseLogScale);
            testCase.verifyFalse(result.IncludeExitFlags);
            testCase.verifyTrue(logViewModel.SubPlot.UseLogScale);

        end

        function presentsExitflagPieForSelectedResult(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [1, 2, 3, 4], ...
                "threshold", 3, ...
                "ExitFlags", [1; -2; 1; 0]);
            context = testCase.context();
            context.SelectionSource = "SubTable";
            context.SubPlotType = "exitflag-pie";

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyTrue(result.OptimizationCalled);
            testCase.verifyFalse(result.Called);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, ...
                "optimization-exitflag-pie");
            testCase.verifyEqual( ...
                viewModel.SubPlot.ExitFlags, [-2; 0; 1]);
            testCase.verifyEqual(viewModel.SubPlot.Counts, [1; 1; 2]);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Labels, ...
                [ ...
                "Exitflag -2: 1 (25.0%)"; ...
                "Exitflag 0: 1 (25.0%)"; ...
                "Exitflag 1: 2 (50.0%)"]);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Title, ...
                "Exitflag by iteration: First");
            testCase.verifyEmpty(viewModel.Notification);

        end

        function presentsExitflagPieForSelectedFlux(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [1, 2, 3], ...
                "threshold", 2.5, ...
                "ExitFlags", [1; 1; -1]);
            context = testCase.context();
            context.SubPlotType = "exitflag-pie";

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyTrue(result.OptimizationCalled);
            testCase.verifyFalse(result.Called);
            testCase.verifyTrue( ...
                viewModel.MainPlot.Pathway.Highlight);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, ...
                "optimization-exitflag-pie");
            testCase.verifyEqual( ...
                viewModel.SubPlot.ExitFlags, [-1; 1]);
            testCase.verifyEqual(viewModel.SubPlot.Counts, [1; 2]);

        end

        function presentsOptimizationStateInMDV(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            context = testCase.context();
            context.Mode = "MDV";
            context.SelectionSource = "SubTable";
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [1, 3, 9], ...
                "threshold", 5);

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyEqual( ...
                viewModel.Kind, ...
                openmebius.presentation.result ...
                .ResultPlotKind.OptimizationState);
            testCase.verifyTrue(result.OptimizationCalled);
            testCase.verifyFalse(result.Called);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, ...
                "optimization-rss-histogram");
            testCase.verifyEqual(viewModel.SubPlot.RSS, [1; 3; 9]);
            testCase.verifyEqual(viewModel.SubPlot.Threshold, 5);

        end

        function clearsMDVPlotForMainTableSelection(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            context = testCase.context();
            context.Mode = "MDV";
            context.SelectionSource = "MainTable";
            result = helpers.ResultPlotWorkspaceStub();

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyEqual( ...
                viewModel.Kind, ...
                openmebius.presentation.result.ResultPlotKind.None);
            testCase.verifyFalse(result.OptimizationCalled);

        end

        function presentsOptimizationStateInMDVSummary(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            context = testCase.context();
            context.Mode = "MDV (Summary)";
            context.SelectionSource = "SubTable";
            result = helpers.ResultPlotWorkspaceStub();
            result.OptimizationStateData = struct( ...
                "RSS", [2, 4, 8], ...
                "threshold", 6);

            viewModel = presenter.present( ...
                testCase.model(), result, context);

            testCase.verifyEqual( ...
                viewModel.Kind, ...
                openmebius.presentation.result ...
                .ResultPlotKind.OptimizationState);
            testCase.verifyTrue(result.OptimizationCalled);
            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, ...
                "optimization-rss-histogram");
            testCase.verifyEqual(viewModel.SubPlot.RSS, [2; 4; 8]);
            testCase.verifyEqual(viewModel.SubPlot.Threshold, 6);

        end

        function presentsGridSearchProfile(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            data = testCase.gridSearchData();
            result.ConfidenceIntervalData = data;

            viewModel = presenter.present( ...
                testCase.model(), result, testCase.context());

            testCase.verifyEqual( ...
                viewModel.SubPlot.Kind, "grid-search-profile");
            testCase.verifyEqual(viewModel.SubPlot.X, [0.5; 1; 1.5]);
            testCase.verifyEqual(viewModel.SubPlot.Y, [5; 2; 6]);
            testCase.verifyEqual( ...
                viewModel.SubPlot.ObjectiveThreshold, 5.5);
            testCase.verifyEqual(viewModel.SubPlot.BestObjective, 2);
            testCase.verifyEqual(viewModel.SubPlot.Alpha, 0.05);
            testCase.verifyEqual( ...
                viewModel.SubPlot.XLimits, [0.4, 1.6], ...
                AbsTol = 1e-12);
            testCase.verifyEqual( ...
                viewModel.SubPlot.YLimits, [1.95, 7.25]);
            testCase.verifyEqual(viewModel.SubPlot.FVALowerBound, 0);
            testCase.verifyEqual(viewModel.SubPlot.FVAUpperBound, 2);
            testCase.verifyEqual(viewModel.SubPlot.LowerBound, 0.6);
            testCase.verifyEqual(viewModel.SubPlot.UpperBound, 1.4);
            testCase.verifyEqual(viewModel.SubPlot.Title, "First reaction");
            testCase.verifyEmpty(viewModel.Notification);

        end

        function clearsGridSearchPlotWhenProfileValuesAreUnavailable( ...
                testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            data = testCase.gridSearchData();
            data.CI.gridSearch.fixedFlux(:) = NaN;
            data.CI.gridSearch.minimumRSS(:) = NaN;
            result.ConfidenceIntervalData = data;

            viewModel = presenter.present( ...
                testCase.model(), result, testCase.context());

            testCase.verifyEmpty(fieldnames(viewModel.SubPlot));
            testCase.verifyEqual(viewModel.Notification.Level, "warning");
            testCase.verifyEqual( ...
                viewModel.Notification.Message, ...
                "Grid-search profile values are unavailable.");

        end

        function warnsForUnsupportedConfidenceInterval(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            result = helpers.ResultPlotWorkspaceStub();
            data = testCase.ciData();
            data.CI.algorithm = "Unknown";
            result.ConfidenceIntervalData = data;

            viewModel = presenter.present( ...
                testCase.model(), result, testCase.context());

            testCase.verifyEmpty(fieldnames(viewModel.SubPlot));
            testCase.verifyEqual(viewModel.Notification.Level, "warning");
            testCase.verifyThat( ...
                viewModel.Notification.Message, ...
                matlab.unittest.constraints.ContainsSubstring( ...
                "Unsupported confidence interval"));

        end

        function rejectsInvalidResultSelection(testCase)

            presenter = openmebius.presentation.result ...
                .ResultPlotPresenter();
            context = testCase.context();
            context.SelectedSubRows = 3;

            viewModel = presenter.present( ...
                testCase.model(), ...
                helpers.ResultPlotWorkspaceStub(), ...
                context);

            testCase.verifyEqual( ...
                viewModel.Kind, ...
                openmebius.presentation.result.ResultPlotKind.None);

        end

    end % methods (Test)

    methods (Static, Access = private)

        function value = model()

            value = helpers.ResultPlotModelStub();
            value.PathwayData = openmebius.application.model ...
                .ModelPathwayData( ...
                Image = ones(2), ...
                ReactionIDs = "R1", ...
                X = 1, ...
                Y = 2);

        end

        function value = context()

            value = struct();
            value.Mode = "Overview";
            value.SelectedMainRows = 1;
            value.SelectedSubRows = 1;
            value.MainTableData = table( ...
                ["First reaction"; ""], ...
                [1.25; 0.5], ...
                'VariableNames', {'Reaction', 'Flux'}, ...
                'RowNames', {'R1', 'biomass'});
            value.SubTableData = table( ...
                "batch-1", "First", ...
                'VariableNames', {'ID', 'Name'});
            value.MainTableRowNames = ["R1"; "biomass"];
            value.SubTableRowNames = strings(0, 1);

        end

        function value = ciData()

            value = struct();
            value.CI.algorithm = "Monte Carlo";
            value.CI.fluxLB = [0.8 0.9];
            value.CI.fluxUB = [1.6 1.5];
            value.fluxFwd = 1.25;
            value.model.modelID = "R1";
            value.model.modelReaction = "First reaction";

        end

        function value = gridSearchData()

            value = struct();
            value.CI.algorithm = "Grid search";
            value.CI.gridSearch.fluxIndices = 1;
            value.CI.gridSearch.reactionIDs = "R1";
            value.CI.gridSearch.fixedFlux = [0.5, 1, 1, 1.5];
            value.CI.gridSearch.minimumRSS = [5, 3, 2, 6];
            value.CI.gridSearch.RSS = cat( ...
                3, ...
                [6, 4, 3, 7], ...
                [5, 3, 2, 6]);
            value.CI.gridSearch.bestObjective = 2;
            value.CI.gridSearch.objectiveThreshold = 5.5;
            value.CI.gridSearch.alpha = 0.05;
            value.fluxFwd = 1;
            value.fluxLB = 0.6;
            value.fluxUB = 1.4;
            value.fluxVariability.fluxLBFwd = 0;
            value.fluxVariability.fluxUBFwd = 2;
            value.model.modelID = "R1";
            value.model.modelReaction = "First reaction";

        end

    end % methods (Static, Access = private)

end % classdef
