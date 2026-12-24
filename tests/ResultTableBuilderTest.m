classdef ResultTableBuilderTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)
            root = fileparts(fileparts(mfilename("fullpath")));
            addpath(fullfile(root, "src"));
        end

    end

    methods (Test)
        function timeCourseUsesOneFragmentMaskAcrossTimes(testCase)
            data.RSSIdx = 1;
            data.MDVExp = [0.25 0.4;0.75 0.6];
            data.MDVExpName = ["f";"f"];
            data.MDVFragMask = [true;false];
            data.fluxResult0001.MDV = [0.2 0.5;0.8 0.5];
            [result,message] = openmebius.application.result.ResultTableBuilder().fluxDetailed(data);
            testCase.verifyEqual(message,"");
            testCase.verifyEqual(result.Estimated_2,[0.5;0.5]);
            testCase.verifyEqual(result{1,[5 8]},[25 100],AbsTol=1e-10);
            testCase.verifyTrue(all(isnan(result{2,[5 8]})));
        end


        function buildsOverviewAndRelativeValues(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);

            [value, message] = builder.fluxOverview(data);
            [relative, relativeMessage] = builder.fluxOverview( ...
                data, Relative = true, RelativeTo = "R1");

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(relativeMessage, "");
            testCase.verifyEqual(value.Properties.RowNames, {'R1'; 'biomass'});
            testCase.verifyEqual(value.Flux, [10; 20]);
            testCase.verifyEqual(value.LB, [8; 18]);
            testCase.verifyEqual(value.UB, [12; 22]);
            testCase.verifyEqual(relative.Flux, [100; 200]);
        end

        function buildsDetailedMdvTable(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.MDVExp = [0.25; 0.75];
            data.MDVExpName = ["fragment-a"; "fragment-a"];
            data.MDVFragMask = [true; true];
            data.fluxResult0001.MDV = [0.2; 0.8];

            [value, message] = builder.fluxDetailed(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(value.Fragment, ["fragment-a"; ""]);
            testCase.verifyEqual(value.("M+i"), ["M + 0"; "M + 1"]);
            testCase.verifyEqual(value.Measured, [0.25; 0.75]);
            testCase.verifyEqual(value.Estimated, [0.2; 0.8]);
            testCase.verifyEqual(value.("Chi^2"), [25; 25], ...
                AbsTol = 1e-12);
        end

        function acceptsNumericFragmentMaskFromHdf5(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.MDVExp = [0.25; 0.75];
            data.MDVExpName = ["fragment-a"; "fragment-a"];
            data.MDVFragMask = [1; 0];
            data.fluxResult0001.MDV = [0.2; 0.8];

            [value, message] = builder.fluxDetailed(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(value.("Chi^2")(1), 25, ...
                AbsTol = 1e-12);
            testCase.verifyTrue(isnan(value.("Chi^2")(2)));

        end

        function buildsMdvSummary(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.MDVExp = [0.25; 0.75];
            data.MDVExpName = ["Ala57"; "Ala57"];
            data.MDVFragMask = [true; true];
            data.fluxResult0001.MDV = [0.2; 0.8];

            [value, message] = builder.mdvSummary(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual( ...
                string(value.Properties.VariableNames), ...
                [ ...
                "Metabolite", ...
                "E[MDV_e] - E[MDV_s]", ...
                "W_1(MDV_e, MDV_s)", ...
                "χ^2"]);
            testCase.verifyEqual(value.Metabolite, "Ala57");
            testCase.verifyEqual( ...
                value.("E[MDV_e] - E[MDV_s]"), -0.05, ...
                AbsTol = 1e-12);
            testCase.verifyEqual( ...
                value.("W_1(MDV_e, MDV_s)"), 0.05, ...
                AbsTol = 1e-12);
            testCase.verifyEqual( ...
                value.("χ^2"), 50, ...
                AbsTol = 1e-12);

        end

        function sumsMdvSummaryAcrossParallelLabeling(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.MDVExp = [0.25, 0.4; 0.75, 0.6];
            data.MDVExpName = ["Ala57"; "Ala57"];
            data.MDVFragMask = true(2, 2);
            data.fluxResult0001.MDV = [0.2, 0.5; 0.8, 0.5];

            [value, message] = builder.mdvSummary(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(value.Metabolite, "Ala57");
            testCase.verifyEqual( ...
                value.("E[MDV_e] - E[MDV_s]"), 0.05, ...
                AbsTol = 1e-12);
            testCase.verifyEqual( ...
                value.("W_1(MDV_e, MDV_s)"), 0.15, ...
                AbsTol = 1e-12);
            testCase.verifyEqual( ...
                value.("χ^2"), 250, ...
                AbsTol = 1e-12);

        end

        function excludesUnobservedFragmentsFromMdvSummary(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.MDVExp = [0.25; 0.75; 0.4; 0.6];
            data.MDVExpName = ["Ala57"; "Ala57"; "Gly57"; "Gly57"];
            data.MDVFragMask = [true; true; false; false];
            data.fluxResult0001.MDV = [0.2; 0.8; 0.5; 0.5];

            [value, message] = builder.mdvSummary(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(value.Metabolite, "Ala57");

        end

        function buildsComparisonWithUniqueSeriesNames(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            first = ResultTableBuilderTest.resultData([10; 20]);
            second = ResultTableBuilderTest.resultData([30; 40]);

            [value, message] = builder.fluxComparison( ...
                {first, second}, ["sample", "sample"]);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual( ...
                string(value.Properties.VariableNames), ...
                ["Reaction", "sample_1", "sample_2"]);
            testCase.verifyEqual(value.sample_1, [10; 20]);
            testCase.verifyEqual(value.sample_2, [30; 40]);
        end

        function rejectsComparisonWithDifferentModelSizes(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            first = ResultTableBuilderTest.resultData([10; 20]);
            second = ResultTableBuilderTest.resultData([30; 40; 50]);
            second.model.modelID = ["R1"; "R2"];
            second.model.modelReaction = ["A -> B"; "B -> C"];

            [value, message] = builder.fluxComparison( ...
                {first, second}, ["first", "second"]);

            testCase.verifyEmpty(value);
            testCase.verifyEqual( ...
                message, ...
                "The selected results use different models and " + ...
                "cannot be compared.");
        end

        function rejectsComparisonWithDifferentModelDefinitions(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            first = ResultTableBuilderTest.resultData([10; 20]);
            second = ResultTableBuilderTest.resultData([30; 40]);
            second.model.modelReaction = "A -> C";

            [value, message] = builder.fluxComparison( ...
                {first, second}, ["first", "second"]);

            testCase.verifyEmpty(value);
            testCase.verifyEqual( ...
                message, ...
                "The selected results use different models and " + ...
                "cannot be compared.");
        end

        function rejectsComparisonWithIncompleteResultData(testCase)
            builder = openmebius.application.result.ResultTableBuilder();
            first = ResultTableBuilderTest.resultData([10; 20]);
            second = ResultTableBuilderTest.resultData([30; 40]);
            second.RSSIdx = [];

            [value, message] = builder.fluxComparison( ...
                {first, second}, ["first", "second"]);

            testCase.verifyEmpty(value);
            testCase.verifyEqual( ...
                message, ...
                "Result data required for comparison is incomplete.");
        end

        function buildsGridSearchLongTable(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.CI.algorithm = "Grid search";
            data.CI.gridSearch = struct( ...
                fluxIndices = 1, ...
                reactionIDs = "R1", ...
                fixedFlux = [0.5, 1.0], ...
                RSS = cat(3, [6, 4], [5, 3]), ...
                minimumRSS = [5, 3], ...
                bestObjective = 2, ...
                objectiveThreshold = 5.5);

            [value, message] = builder.gridSearch(data);

            testCase.verifyEqual(message, "");
            testCase.verifyEqual(height(value), 4);
            testCase.verifyEqual(value.ReactionID, repmat("R1", 4, 1));
            testCase.verifyEqual(value.GridPoint, [1; 1; 2; 2]);
            testCase.verifyEqual(value.Trial, [1; 2; 1; 2]);
            testCase.verifyEqual(value.FixedFlux, [0.5; 0.5; 1; 1]);
            testCase.verifyEqual(value.RSS, [6; 5; 4; 3]);
            testCase.verifyEqual(value.MinimumRSS, [5; 5; 3; 3]);
            testCase.verifyEqual(value.BestObjective, 2 * ones(4, 1));
            testCase.verifyEqual( ...
                value.ObjectiveThreshold, 5.5 * ones(4, 1));

            profiles = builder.gridSearchProfiles(value);
            testCase.verifyNumElements(profiles, 1);
            testCase.verifyEqual(profiles.ReactionID, "R1");
            testCase.verifyEqual(profiles.FluxIndex, 1);
            testCase.verifyEqual( ...
                string(profiles.Data.Properties.VariableNames), ...
                ["FixedFlux", "RSS"]);
            testCase.verifyEqual(profiles.Data.FixedFlux, [0.5; 1]);
            testCase.verifyEqual(profiles.Data.RSS, [5; 3]);

        end

        function gridSearchProfilesCollapseDuplicateFixedFlux(testCase)

            builder = openmebius.application.result.ResultTableBuilder();
            data = ResultTableBuilderTest.resultData([10; 20]);
            data.CI.algorithm = "Grid search";
            data.CI.gridSearch = struct( ...
                fluxIndices = 1, ...
                reactionIDs = "R1", ...
                fixedFlux = [0.5, 1.0, 1.0], ...
                RSS = cat(3, [6, 5, 4], [5, 4, 3]), ...
                minimumRSS = [5, 4, 3], ...
                bestObjective = 2, ...
                objectiveThreshold = 5.5);

            [longTable, message] = builder.gridSearch(data);
            profiles = builder.gridSearchProfiles(longTable);

            testCase.verifyEqual(message, "");
            testCase.verifyNumElements(profiles, 1);
            testCase.verifyEqual( ...
                profiles.Data.FixedFlux, [0.5; 1]);
            testCase.verifyEqual(profiles.Data.RSS, [5; 3]);

        end

    end

    methods (Static, Access = private)

        function data = resultData(flux)
            data = struct();
            data.status = [true, true, true, false];
            data.fluxVariability = struct( ...
                'fluxUBFwd', [15; 25], ...
                'fluxLBFwd', [5; 15]);
            data.model = struct( ...
                'modelID', "R1", ...
                'modelReaction', "A -> B");
            data.RSSIdx = 1;
            data.fluxResult0001 = struct('fluxFwd', flux);
            data.fluxLB = [8; 18];
            data.fluxUB = [12; 22];
        end

    end

end
