classdef RunConfigMapperTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            sourcePath = fullfile( ...
                fileparts(fileparts(mfilename('fullpath'))), ...
                'src');
            addpath(sourcePath);

        end % addSourcePath

    end % methods

    methods (Test)

        function instationaryAlgorithmsRoundTrip(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.iteration = 3;
            config.isINSTMFA = true;
            config.INSTMFA.poolMetabolite = "x";
            config.INSTMFA.poolSize = 1;
            config.INSTMFA.timePoints = [0;1];
            config.INSTMFA.timePointsExpName = ["a";"b"];
            config.INSTMFA.integrationTolerance = 2e-7;
            config.INSTMFA.collocationSteps = 6;
            for name = ["inst-fisher","inst-adjoint","inst-collocation"]
                config.algorithm = char(name);
                vm = openmebius.presentation.batch.RunConfigMapper.toViewModel(config);
                saved = openmebius.presentation.batch.RunConfigMapper.fromViewModel(vm,config);
                testCase.verifyEqual(saved.algorithm,char(name));
                openmebius.domain.batch.BatchConfig.validate(saved);
                mapped = openmebius.application.analysis.MFAAnalysisSettingsMapper.tryFromBatchConfig(saved);
                settings = mapped.Settings;
                opt = settings.IterationSettings.SolverOptions;
                testCase.verifyEqual(settings.InitialFluxSettings.IterationCount,3);
                testCase.verifyEqual(opt.Algorithm,name);
                testCase.verifyTrue(opt.EnforceFluxBounds);
                testCase.verifyFalse(opt.StepSizeSearchEnabled);
                testCase.verifyEqual(opt.InstTolerance,2e-7);
                testCase.verifyEqual(opt.InstCollocationSteps,6);

                vm.CalculateCI = true;
                vm.CIAlgorithm = "Grid search";
                grid = openmebius.presentation.batch.RunConfigMapper.fromViewModel(vm,config);
                openmebius.domain.batch.BatchConfig.validate(grid);
                ci = openmebius.application.analysis.MFAConfidenceIntervalRunSettingsMapper ...
                    .fromBatchConfig(grid);
                testCase.verifyTrue(ci.ConfidenceIntervalSettings.Enabled);
                testCase.verifyEqual(ci.ConfidenceIntervalSettings.Method, ...
                    openmebius.mfa.ConfidenceIntervalMethod.GridSearch);
                testCase.verifyTrue(ci.IterationSettings.AnalysisMode.isInstationary());
                testCase.verifyEqual(ci.IterationSettings.SolverOptions.Algorithm,name);
                grid.CIConf.algorithm = 'Monte Carlo';
                testCase.verifyError(@() openmebius.domain.batch.BatchConfig.validate(grid), ...
                    "OpenMebius2:INST:UnsupportedMode");
                testCase.verifyError(@() openmebius.application.analysis ...
                    .MFAConfidenceIntervalRunSettingsMapper.fromBatchConfig(grid), ...
                    "OpenMebius2:INST:UnsupportedMode");
            end
            for key = ["isINSTMFA","isCalcCI","suggestNextFlux"]
                invalid = saved;
                invalid.(key) = ~invalid.(key);
                testCase.verifyError(@() openmebius.domain.batch.BatchConfig.validate(invalid), ...
                    "OpenMebius2:INST:UnsupportedMode");
            end
        end

        function betaRoundTripsAndUsesOneBoundedSearch(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            vm = openmebius.presentation.batch.RunConfigMapper.toViewModel(config);
            vm.Algorithm = "Beta version";
            vm.Beta.maxNodes = 123;
            vm.Beta.verificationNodes = 41;
            vm.Beta.absoluteGap = 0.02;
            saved = openmebius.presentation.batch.RunConfigMapper.fromViewModel(vm, config);
            testCase.verifyEqual(saved.algorithm, 'beta');
            restored = openmebius.presentation.batch.RunConfigMapper.toViewModel(saved);
            testCase.verifyEqual(restored.Algorithm, "Beta version");
            testCase.verifyEqual(restored.Beta, vm.Beta);
            mapped = openmebius.application.analysis.MFAAnalysisSettingsMapper.tryFromBatchConfig(saved);
            settings = mapped.Settings;
            testCase.verifyFalse(settings.UseParallel);
            testCase.verifyEqual(settings.InitialFluxSettings.IterationCount, 1);
            solver = settings.IterationSettings.SolverOptions;
            testCase.verifyTrue(solver.EnforceFluxBounds);
            testCase.verifyFalse(solver.StepSizeSearchEnabled);
            testCase.verifyEqual(solver.BetaMaxNodes, 123);
            testCase.verifyEqual(solver.BetaVerificationNodes,41);
            for method = ["Grid search", "Monte Carlo"]
                interval = saved;
                interval.CIConf.algorithm = char(method);
                interval.isCalcCI = true;
                openmebius.domain.batch.BatchConfig.validate(interval);
            end
            testCase.verifyEqual(solver.BetaAbsoluteGap, 0.02);
            for field = ["isINSTMFA", "suggestNextFlux"]
                invalid = saved;
                invalid.(field) = true;
                testCase.verifyError(@() openmebius.domain.batch.BatchConfig.validate(invalid), ...
                    "OpenMebius2:BatchConfig:UnsupportedBetaMode");
            end
        end

        function gridIterationParallelismRoundTripsAndDefaultsOff(testCase)
            config = openmebius.domain.batch.BatchConfig.normalize(struct());
            view = openmebius.presentation.batch.RunConfigMapper.toViewModel(config);
            testCase.verifyFalse(view.GridParallelIterations);
            view.GridParallelIterations = true;
            saved = openmebius.presentation.batch.RunConfigMapper.fromViewModel(view, config);
            testCase.verifyTrue(saved.CIConf.grid.parallelIterations);
            settings = openmebius.application.analysis.ConfidenceIntervalSettingsMapper.fromBatchConfig(saved);
            testCase.verifyTrue(settings.GridSearchSettings.ParallelIterations);
        end

        function inheritedSettingsKeepOptimizationButAcceptCIChanges(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.inheritedFrom = 'bat_original';
            view = openmebius.presentation.batch.RunConfigMapper.toViewModel(config);
            testCase.verifyTrue(view.InheritedOptimization);
            view.Iteration = 99;
            view.FluxUpperBound = 456;
            view.CalculateCI = true;
            view.MCIterations = 222;
            view.GridParallelIterations = true;
            saved = openmebius.presentation.batch.RunConfigMapper.fromViewModel(view, config);
            testCase.verifyEqual(saved.iteration, config.iteration);
            testCase.verifyEqual(saved.fluxUB, config.fluxUB);
            testCase.verifyEqual(saved.inheritedFrom, config.inheritedFrom);
            testCase.verifyTrue(saved.isCalcCI);
            testCase.verifyEqual(saved.CIConf.MC.iteration, 222);
            testCase.verifyTrue(saved.CIConf.grid.parallelIterations);
        end

        function mapsAlgorithmLabels(testCase)

            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.algorithmToView('interior-point'), ...
                'IPMs');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.algorithmToView('sqp'), ...
                'SQP');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.algorithmToConfig('IPMs'), ...
                'interior-point');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.algorithmToConfig('SQP'), ...
                'sqp');

        end % mapsAlgorithmLabels

        function mapsMonteCarloLabels(testCase)

            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.mcOptimizationProcedureToView('single'), ...
                'Single run');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.mcOptimizationProcedureToConfig('Multiple run'), ...
                'multiple');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.mcCalculationMethodToView('discarding'), ...
                'Discarding');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.mcCalculationMethodToConfig('Mean-varianced'), ...
                'mean-varianced');

        end % mapsMonteCarloLabels

        function mapsCIAndGridLabels(testCase)

            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.ciAlgorithmToView('grid search'), ...
                'Grid search');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.ciAlgorithmToConfig('Monte Carlo'), ...
                'Monte Carlo');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.gridThresholdToView('chi-sq'), ...
                'Chi-squared');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.gridThresholdToView('F-dist'), ...
                'F-distribution');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.gridThresholdToConfig('Chi-squared'), ...
                'chi-sq');
            testCase.verifyEqual( ...
                openmebius.presentation.batch.RunConfigMapper.gridThresholdToConfig('F-distribution'), ...
                'f-distribution');

        end % mapsCIAndGridLabels

        function mapsConfigToAndFromViewModel(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.algorithm = 'interior-point';
            config.CIConf.algorithm = 'Grid search';
            config.CIConf.grid.threshold = 'chi-sq';
            config.CIConf.grid.reactions.select = [true; false];
            config.CIConf.grid.reactions.id = ["R1"; "R2"];
            config.CIConf.grid.reactions.reaction = ...
                ["A -> B"; "B -> C"];
            config.CIConf.MC.optimizationProcedure = 'multiple';
            config.CIConf.MC.calculationMethod = 'discarding';
            config.CIConf.grid.intervalMode = 'fixed-delta';
            config.CIConf.grid.executionMode = 'serial';
            config.CIConf.grid.workerCount = 12;

            viewModel = ...
                openmebius.presentation.batch.RunConfigMapper.toViewModel( ...
                config);

            testCase.verifyClass( ...
                viewModel, ...
                'openmebius.presentation.batch.RunConfigViewModel');
            testCase.verifyEqual(viewModel.Algorithm, "IPMs");
            testCase.verifyEqual(viewModel.CIAlgorithm, "Grid search");
            testCase.verifyEqual(viewModel.GridThreshold, "Chi-squared");
            testCase.verifyFalse(viewModel.GridAutomaticInterval);
            testCase.verifyFalse(viewModel.GridParallelExecution);
            testCase.verifyEqual(viewModel.GridWorkers, 12);
            testCase.verifyEqual( ...
                viewModel.GridReactionTable.Properties.VariableNames, ...
                {'Select', 'ID', 'Reaction'});
            testCase.verifyEqual( ...
                viewModel.GridReactionTable.Select, [true; false]);
            testCase.verifyEqual( ...
                viewModel.MCOptimizationProcedure, ...
                "Multiple run");
            testCase.verifyEqual(viewModel.MCCalculationMethod, "Discarding");

            viewModel.Algorithm = "SQP";
            viewModel.CIAlgorithm = "Monte Carlo";
            viewModel.GridThreshold = "F-distribution";
            viewModel.GridAutomaticInterval = true;
            viewModel.GridParallelExecution = true;
            viewModel.MCOptimizationProcedure = "Single run";
            viewModel.MCCalculationMethod = "Mean-varianced";

            updatedConfig = ...
                openmebius.presentation.batch.RunConfigMapper.fromViewModel( ...
                viewModel, ...
                config);

            testCase.verifyEqual(updatedConfig.algorithm, 'sqp');
            testCase.verifyEqual(updatedConfig.CIConf.algorithm, 'Monte Carlo');
            testCase.verifyEqual( ...
                updatedConfig.CIConf.grid.threshold, ...
                'f-distribution');
            testCase.verifyEqual( ...
                updatedConfig.CIConf.grid.intervalMode, ...
                'automatic');
            testCase.verifyEqual( ...
                updatedConfig.CIConf.grid.executionMode, ...
                'parallel');
            testCase.verifyEqual( ...
                updatedConfig.CIConf.MC.optimizationProcedure, ...
                'single');
            testCase.verifyEqual( ...
                updatedConfig.CIConf.MC.calculationMethod, ...
                'mean-varianced');
            openmebius.domain.batch.BatchConfig.validate(updatedConfig);

        end % mapsConfigToAndFromViewModel

        function mapsAllEditableValuesRoundTrip(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.iteration = 47;
            config.algorithm = 'interior-point';
            config.largeScale = true;
            config.fluxLB = -250;
            config.fluxUB = 450;
            config.fmincon.maxFunctionEvaluations = 7654;
            config.fmincon.maxIterations = 987;
            config.fmincon.functionTolerance = 2e-6;
            config.fmincon.stepTolerance = 3e-10;
            config.fmincon.optimalityTolerance = 4e-8;
            config.fmincon.constraintTolerance = 5e-8;
            config.fmincon.finiteDifferenceType = 'forward';
            config.fmincon.finiteDifferenceStepSize = 6e-6;
            config.fmincon.finiteDifferenceStepSizeSearch.enabled = false;
            config.fmincon.enforceFluxBounds = true;
            config.initialFlux.freeEffluxSeedSigmaMultiplier = 4.5;
            config.suggestNextFlux = true;
            config.perturbateEfflux = true;
            config.efflux.selection = [true; false];
            config.efflux.substrate = ["A"; "B"];
            config.efflux.substrateSD = [0.1; 0.2];
            config.isCalcCI = true;
            config.CIConf.algorithm = 'Grid search';
            config.CIConf.MC.iteration = 321;
            config.CIConf.MC.fixMID = false;
            config.CIConf.MC.MIDSD = 0.07;
            config.CIConf.MC.optimizationProcedure = 'single';
            config.CIConf.MC.terminationTolerance = 0.02;
            config.CIConf.MC.proximityThreshold = 0.03;
            config.CIConf.MC.certainThreshold = 8;
            config.CIConf.MC.theNumberOfRuns = 19;
            config.CIConf.MC.calculationMethod = 'mean-varianced';
            config.CIConf.grid.intervalMode = 'fixed-delta';
            config.CIConf.grid.executionMode = 'serial';
            config.CIConf.grid.points = 23;
            config.CIConf.grid.delta = 0.5;
            config.CIConf.grid.iteration = 71;
            config.CIConf.grid.workerCount = 14;
            config.CIConf.grid.minimumFluxRange = 2e-5;
            config.CIConf.grid.threshold = 'f-distribution';
            config.CIConf.grid.reactions.select = [false; true];
            config.CIConf.grid.reactions.id = ["R1"; "R2"];
            config.CIConf.grid.reactions.reaction = ...
                ["A -> B"; "B -> C"];
            config.deleteResultFile = false;
            config.isINSTMFA = true;
            config.INSTMFA.poolMetabolite = ["M1"; "M2"];
            config.INSTMFA.poolSize = [1.5; 2.5];
            config.INSTMFA.timePointsExpName = ["E1"; "E2"];
            config.INSTMFA.timePoints = [0; 5];

            viewModel = openmebius.presentation.batch ...
                .RunConfigMapper.toViewModel(config);
            actual = openmebius.presentation.batch ...
                .RunConfigMapper.fromViewModel(viewModel, config);

            testCase.verifyEqual(actual.iteration, config.iteration);
            testCase.verifyEqual(actual.algorithm, config.algorithm);
            testCase.verifyEqual(actual.largeScale, config.largeScale);
            testCase.verifyEqual(actual.fluxLB, config.fluxLB);
            testCase.verifyEqual(actual.fluxUB, config.fluxUB);
            testCase.verifyEqual(actual.fmincon, config.fmincon);
            testCase.verifyEqual( ...
                actual.initialFlux, config.initialFlux);
            testCase.verifyEqual( ...
                actual.suggestNextFlux, config.suggestNextFlux);
            testCase.verifyEqual(actual.efflux, config.efflux);
            testCase.verifyEqual(actual.isCalcCI, config.isCalcCI);
            testCase.verifyEqual(actual.CIConf, config.CIConf);
            testCase.verifyEqual( ...
                actual.deleteResultFile, config.deleteResultFile);
            testCase.verifyEqual(actual.isINSTMFA, config.isINSTMFA);
            testCase.verifyEqual(actual.INSTMFA, config.INSTMFA);

        end % mapsAllEditableValuesRoundTrip

        function preservesDisabledTableSettings(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.efflux.selection = true;
            config.efflux.substrate = "A";
            config.efflux.substrateSD = 0.4;
            config.INSTMFA.poolMetabolite = "M";
            config.INSTMFA.poolSize = 2;
            config.INSTMFA.timePointsExpName = "E";
            config.INSTMFA.timePoints = 4;
            viewModel = openmebius.presentation.batch ...
                .RunConfigMapper.toViewModel(config);
            viewModel.PerturbateEfflux = false;
            viewModel.IsINSTMFA = false;

            actual = openmebius.presentation.batch ...
                .RunConfigMapper.fromViewModel(viewModel, config);

            testCase.verifyEqual(actual.efflux, config.efflux);
            testCase.verifyEqual(actual.INSTMFA, config.INSTMFA);

        end % preservesDisabledTableSettings

        function mapsGrowthRatePerturbationTableRow(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.perturbateEfflux = true;
            config.efflux.muSelection = true;
            config.efflux.muSD = 0.025;
            config.efflux.selection = true;
            config.efflux.substrate = "A";
            config.efflux.substrateSD = 0.4;

            viewModel = openmebius.presentation.batch ...
                .RunConfigMapper.toViewModel(config);

            testCase.verifyEqual( ...
                string(viewModel.EffluxTable.Properties.RowNames), ...
                ["mu (growth rate)"; "A"]);
            testCase.verifyEqual( ...
                viewModel.EffluxTable.Selection, [true; true]);
            testCase.verifyEqual( ...
                viewModel.EffluxTable.SD, [0.025; 0.4]);

            actual = openmebius.presentation.batch ...
                .RunConfigMapper.fromViewModel(viewModel, config);

            testCase.verifyTrue(actual.efflux.muSelection);
            testCase.verifyEqual(actual.efflux.muSD, 0.025);
            testCase.verifyEqual(actual.efflux.substrate, "A");

        end % mapsGrowthRatePerturbationTableRow

        function rejectsUnknownValue(testCase)

            testCase.verifyError( ...
                @() openmebius.presentation.batch.RunConfigMapper.algorithmToConfig('unknown'), ...
                'OpenMebius2:RunConfigMapper:UnsupportedValue');

        end % rejectsUnknownValue

    end % methods

end % classdef
