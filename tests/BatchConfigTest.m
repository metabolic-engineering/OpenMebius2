classdef BatchConfigTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            sourcePath = fullfile( ...
                fileparts(fileparts(mfilename('fullpath'))), ...
                'src');
            addpath(sourcePath);

        end % addSourcePath

    end % methods

    methods (Test)

        function legacyInstSettingsMigrateWithoutOverridingNewValues(testCase)
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            cfg.algorithm = 'inst-fisher';
            cfg.isINSTMFA = true;
            cfg.INSTMFA = struct('integrationTolerance',1e-9,'collocationSteps',7);
            cfg.fmincon.constraintTolerance = 4e-7;
            cfg.fmincon.maxIterations = 83;
            old = openmebius.domain.batch.BatchConfig.normalize(cfg);
            testCase.verifyEqual(old.INSTMFA.maxIterations,83);
            testCase.verifyEqual(old.INSTMFA.constraintTolerance,4e-7);
            testCase.verifyEqual(old.INSTMFA.integrationTolerance,1e-9);
            testCase.verifyEqual(old.INSTMFA.maxIntegrationSteps,16384);
            old.fmincon.maxIterations = 20;
            old.INSTMFA.constraintTolerance = 5e-9;
            again = openmebius.domain.batch.BatchConfig.normalize(old);
            testCase.verifyEqual(again.INSTMFA.maxIterations,83);
            testCase.verifyEqual(again.INSTMFA.constraintTolerance,5e-9);
            testCase.verifyEqual(again.fmincon.constraintTolerance,4e-7);
        end

        function validatesInstIntegrationAndRefitSettings(testCase)
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            validate = @openmebius.domain.batch.BatchConfig.validate;
            for key = ["maxIntegrationSteps","maxKrylovDirections","maxStepAttempts","collocationSteps"]
                invalid = cfg;
                invalid.INSTMFA.(key) = 2.5;
                testCase.verifyError(@() validate(invalid),"OpenMebius2:BatchConfig:InvalidPositiveInteger");
            end
            cfg.CIConf.grid.instOptions = struct('maxRefinementLevels',1);
            testCase.verifyError(@() validate(cfg),"OpenMebius2:BatchConfig:InvalidRefinementLevels");
            cfg.CIConf.grid.instOptions = struct('poolSize',1);
            testCase.verifyError(@() validate(cfg),"OpenMebius2:BatchConfig:InvalidInstGridOption");
            cfg.CIConf.grid.instOptions = struct('integrationTolerance',0);
            testCase.verifyError(@() validate(cfg),"OpenMebius2:BatchConfig:InvalidPositiveNumber");
        end

        function braceLocalStartsAreOptionalNonnegativeIntegers(testCase)
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            validate = @openmebius.domain.batch.BatchConfig.validate;
            map = @openmebius.application.analysis.SteadyStateOptionsMapper.fromBatchConfig;
            testCase.verifyEqual(map(cfg).BraceLocalStarts, 8);
            cfg.brace.localStarts = 0;
            validate(cfg);
            testCase.verifyEqual(map(cfg).BraceLocalStarts, 0);
            for value = {-1, 2.5}
                cfg.brace.localStarts = value{1};
                testCase.verifyError(@() validate(cfg),"OpenMebius2:BatchConfig:InvalidNonnegativeInteger");
            end
        end

        function settingsSavedAsBetaBecomeBrace(testCase)
            normalize = @openmebius.domain.batch.BatchConfig.normalize;
            old = struct('algorithm', 'beta', 'beta', struct('maxNodes', 50, 'localStarts', 0));
            config = normalize(old);
            testCase.verifyEqual(config.algorithm, 'brace');
            testCase.verifyFalse(isfield(config, 'beta'));
            testCase.verifyEqual(config.brace.maxNodes, 50);
            testCase.verifyEqual(config.brace.localStarts, 0);
            testCase.verifyEqual(config.brace.maxSeconds, 60);
            testCase.verifyEqual(normalize(config), config);

            % An old script edits beta on top of the current defaults.
            script = openmebius.domain.batch.BatchConfig.defaultConfig();
            script.beta.maxNodes = 70;
            script.beta.verificationNodes = 5;
            expected = openmebius.domain.batch.BatchConfig.defaultConfig();
            expected.brace.maxNodes = 70;
            expected.brace.verificationNodes = 5;
            testCase.verifyEqual(normalize(script), normalize(expected));

            old.beta.maxNodes = -1;
            testCase.verifyError(@() normalize(old), "OpenMebius2:BatchConfig:InvalidPositiveInteger");
            old.beta = 3;
            testCase.verifyError(@() normalize(old), ?MException);
        end

        function oldConfigsUseReactionParallelismAndNoInheritance(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config = rmfield(config, 'inheritedFrom');
            config.CIConf.grid = rmfield(config.CIConf.grid, 'parallelIterations');
            actual = openmebius.domain.batch.BatchConfig.normalize(config);
            testCase.verifyFalse(actual.CIConf.grid.parallelIterations);
            testCase.verifyEmpty(actual.inheritedFrom);
        end

        function invalidIterationParallelismIsRejected(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.parallelIterations = 2;
            testCase.verifyError(@() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidLogical');
        end

        function identifiesFinishedAndFailedAsTerminal(testCase)

            testCase.verifyEqual( ...
                openmebius.domain.batch.BatchConfig.isTerminalStatus( ...
                ["ready", "finished", "error", "failed"]), ...
                [false, true, true, true]);

        end

        function normalizeFillsMissingFieldsAndValidates(testCase)

            config = openmebius.domain.batch.BatchConfig.normalize( ...
                struct('iteration', 7));

            testCase.verifyEqual(config.iteration, 7);
            testCase.verifyEqual(config.initialFlux.maxTime, 600);
            testCase.verifyTrue( ...
                config.initialFlux.restrictFreeEffluxSeeds);
            testCase.verifyEqual( ...
                config.initialFlux.freeEffluxSeedSigmaMultiplier, 3);
            testCase.verifyEqual(config.status, 'ready');
            testCase.verifyTrue(isfield(config, 'fmincon'));
            testCase.verifyFalse(config.fmincon.enforceFluxBounds);
            testCase.verifyTrue(isfield(config, 'GA'));
            testCase.verifyTrue(isfield(config, 'CIConf'));
            testCase.verifyTrue( ...
                isfield(config.CIConf.grid, 'reactions'));
            testCase.verifyEqual( ...
                config.CIConf.grid.intervalMode, 'automatic');
            testCase.verifyEqual( ...
                config.CIConf.grid.executionMode, 'parallel');
            testCase.verifyEqual(config.CIConf.grid.workerCount, 58);
            testCase.verifyEqual( ...
                config.CIConf.grid.maximumTrial, 15);
            testCase.verifyEqual( ...
                config.CIConf.grid.minimumFluxRange, 1e-6);
            testCase.verifyTrue(isfield(config, 'INSTMFA'));

        end % normalizeFillsMissingFieldsAndValidates

        function validateRejectsInvalidFluxBoundEnforcement(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.fmincon.enforceFluxBounds = 2;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidLogical');

        end

        function normalizeMigratesLegacyGridMode(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid = rmfield( ...
                config.CIConf.grid, ...
                {'intervalMode', 'executionMode'});
            config.CIConf.grid.isParallel = false;

            actual = openmebius.domain.batch.BatchConfig.normalize(config);

            testCase.verifyEqual( ...
                actual.CIConf.grid.intervalMode, 'fixed-delta');
            testCase.verifyEqual( ...
                actual.CIConf.grid.executionMode, 'parallel');
            testCase.verifyFalse( ...
                isfield(actual.CIConf.grid, 'isParallel'));

        end % normalizeMigratesLegacyGridMode

        function validateRejectsInvalidIteration(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.iteration = 0;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidPositiveInteger');

        end % validateRejectsInvalidIteration

        function validateRejectsInvalidInitialFluxRestriction(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.initialFlux.restrictFreeEffluxSeeds = 2;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidLogical');

        end

        function validatesInitialFluxTimeout(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            for value = [0, -1, Inf, NaN]
                config.initialFlux.maxTime = value;
                testCase.verifyError( ...
                    @() openmebius.domain.batch.BatchConfig.validate(config), ...
                    'OpenMebius2:BatchConfig:InvalidPositiveNumber');
            end

        end

        function validateRejectsInvalidInitialFluxSigma(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.initialFlux.freeEffluxSeedSigmaMultiplier = 0;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidPositiveNumber');

        end

        function validateRejectsUnknownAlgorithm(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.algorithm = 'not-an-algorithm';

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidMember');

        end % validateRejectsUnknownAlgorithm

        function validateRejectsInvalidStatus(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.status = 'running';

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidMember');

        end % validateRejectsInvalidStatus

        function validateRejectsInvalidFluxBounds(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.fluxLB = 10;
            config.fluxUB = 1;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidFluxBounds');

        end % validateRejectsInvalidFluxBounds

        function validateRejectsInvalidNestedCIConfig(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.MC.iteration = -1;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidPositiveInteger');

        end % validateRejectsInvalidNestedCIConfig

        function validateRejectsUnknownGridIntervalMode(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.intervalMode = 'adaptive';

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidMember');

        end % validateRejectsUnknownGridIntervalMode

        function validateRejectsUnknownGridExecutionMode(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.executionMode = 'distributed';

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidMember');

        end % validateRejectsUnknownGridExecutionMode

        function validateRejectsInvalidGridWorkerCount(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.workerCount = 0;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidPositiveInteger');

        end % validateRejectsInvalidGridWorkerCount

        function validateRejectsInvalidGridMaximumTrial(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.maximumTrial = 0;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidPositiveInteger');

        end % validateRejectsInvalidGridMaximumTrial

        function validateRejectsNegativeMinimumFluxRange(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.minimumFluxRange = -eps;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidNonnegativeNumber');

        end % validateRejectsNegativeMinimumFluxRange

        function validateRejectsOddAutomaticGridPointCount(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.points = 9;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:' + ...
                "AutomaticGridPointCountMustBeEven");

        end % validateRejectsOddAutomaticGridPointCount

        function validateRejectsMismatchedGridReactionValues(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.CIConf.grid.reactions.select = [true; false];
            config.CIConf.grid.reactions.id = "R1";
            config.CIConf.grid.reactions.reaction = ["A -> B"; "B -> C"];

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:GridReactionSizeMismatch');

        end % validateRejectsMismatchedGridReactionValues

        function validateRejectsInvalidLogical(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.isCalcCI = 2;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidLogical');

        end % validateRejectsInvalidLogical

        function validateAllowsUnsetEffluxStandardDeviation(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.efflux.selection = false;
            config.efflux.substrate = "A";
            config.efflux.substrateSD = NaN;

            testCase.verifyWarningFree( ...
                @() openmebius.domain.batch.BatchConfig.validate(config));

        end % validateAllowsUnsetEffluxStandardDeviation

        function validateRejectsInfiniteEffluxStandardDeviation(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.efflux.selection = true;
            config.efflux.substrate = "A";
            config.efflux.substrateSD = Inf;

            testCase.verifyError( ...
                @() openmebius.domain.batch.BatchConfig.validate(config), ...
                'OpenMebius2:BatchConfig:InvalidFiniteNumber');

        end % validateRejectsInfiniteEffluxStandardDeviation

        function normalizeRestoresJsonNullGrowthRateSD(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.efflux.muSD = [];

            normalized = openmebius.domain.batch.BatchConfig ...
                .normalize(config);

            testCase.verifyTrue(isnan(normalized.efflux.muSD));

        end % normalizeRestoresJsonNullGrowthRateSD

        function mapperRejectsInvalidBatchConfig(testCase)

            batchData = struct( ...
                'id', "batch-id-1", ...
                'name', "batch-name-1", ...
                'exp', "exp-1", ...
                'description', "invalid config test", ...
                'config', struct('iteration', 0));

            testCase.verifyError( ...
                @() openmebius.infrastructure.batch.BatchJsonMapper.toTable( ...
                batchData), ...
                'OpenMebius2:BatchConfig:InvalidPositiveInteger');

        end % mapperRejectsInvalidBatchConfig

    end % methods

end % classdef
