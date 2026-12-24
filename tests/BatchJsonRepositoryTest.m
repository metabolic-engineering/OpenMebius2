classdef BatchJsonRepositoryTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            sourcePath = fullfile( ...
                fileparts(fileparts(mfilename('fullpath'))), ...
                'src');
            addpath(sourcePath);

        end % addSourcePath

    end % methods

    methods (Test)

        function instOptionsAndGridOverridesSurviveJsonRoundTrip(testCase)
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            cfg.isINSTMFA = true;
            cfg.isCalcCI = true;
            cfg.CIConf.algorithm = 'Grid search';
            cfg.algorithm = 'inst-collocation';
            cfg.inheritedFrom = 'bat_source';
            cfg.INSTMFA.integrationTolerance = 1e-9;
            cfg.INSTMFA.maxRefinementLevels = 27;
            cfg.INSTMFA.constraintTolerance = 1e-7;
            cfg.CIConf.grid.instOptions = struct('maxIntegrationSteps',65536,'collocationSteps',6);
            collection = openmebius.domain.batch.BatchCollection( ...
                openmebius.infrastructure.batch.BatchJsonMapper.emptyTable());
            collection.add('Inherited',{["exp-a","exp-b"]},'',cfg);
            json = openmebius.infrastructure.batch.BatchJsonMapper.toJsonData(collection.toTable());
            restored = openmebius.infrastructure.batch.BatchJsonMapper.toTable(jsondecode(jsonencode(json)));
            testCase.verifyEqual(restored.config.CIConf.grid.instOptions,cfg.CIConf.grid.instOptions);
            original = openmebius.application.analysis.SteadyStateOptionsMapper.fromBatchConfig(restored.config);
            grid = openmebius.application.analysis.MFAConfidenceIntervalRunSettingsMapper ...
                .fromBatchConfig(restored.config);
            refit = grid.IterationSettings.SolverOptions;
            testCase.verifyEqual(original.InstMaxIntegrationSteps,16384);
            testCase.verifyEqual(original.InstCollocationSteps,4);
            testCase.verifyEqual(refit.InstMaxIntegrationSteps,65536);
            testCase.verifyEqual(refit.InstMaxRefinementLevels,27);
            testCase.verifyEqual(refit.InstCollocationSteps,6);
            testCase.verifyEqual(refit.InstTolerance,1e-9);
            testCase.verifyEqual(refit.ConstraintTolerance,1e-7);
        end

        function inheritanceAndGridParallelismSurviveJsonRoundTrip(testCase)
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.inheritedFrom = 'bat_source';
            config.CIConf.grid.parallelIterations = true;
            collection = openmebius.domain.batch.BatchCollection( ...
                openmebius.infrastructure.batch.BatchJsonMapper.emptyTable());
            id = collection.add('Inherited', {"exp-a"}, '', config);
            json = openmebius.infrastructure.batch.BatchJsonMapper.toJsonData(collection.toTable());
            restored = openmebius.infrastructure.batch.BatchJsonMapper.toTable(jsondecode(jsonencode(json)));
            testCase.verifyEqual(restored.id, id);
            testCase.verifyEqual(string(restored.config.inheritedFrom), "bat_source");
            testCase.verifyTrue(restored.config.CIConf.grid.parallelIterations);
        end

        function migratesLegacyArrayToCurrentSchema(testCase)

            legacyData = testCase.legacyBatchData();

            document = ...
                openmebius.infrastructure.batch.BatchJsonMigration.toCurrentDocument( ...
                legacyData);

            testCase.verifyEqual( ...
                document.schemaVersion, ...
                openmebius.infrastructure.batch.BatchJsonMigration.currentSchemaVersion());
            testCase.verifyTrue(isfield(document, 'batches'));
            testCase.verifyEqual(numel(document.batches), 1);
            testCase.verifyEqual(document.batches.id, "batch-id-1");
            testCase.verifyTrue(isfield(document.batches, 'contentHash'));
            testCase.verifyEqual(string(document.batches.contentHash), "");

            batchTable = ...
                openmebius.infrastructure.batch.BatchJsonMapper.toTable( ...
                legacyData);

            testCase.verifyTrue(istable(batchTable));
            testCase.verifyEqual(height(batchTable), 1);
            testCase.verifyEqual(batchTable.id, "batch-id-1");
            testCase.verifyEqual(batchTable.name, "Δ batch 1");
            testCase.verifyEqual(batchTable.contentHash, "");
            testCase.verifyEqual(batchTable.config.iteration, 7);
            testCase.verifyTrue(isfield(batchTable.config, 'fmincon'));
            testCase.verifyTrue(isfield(batchTable.config, 'INSTMFA'));
            testCase.verifyFalse(isfield(batchTable.config, 'random'));

        end % migratesLegacyArrayToCurrentSchema

        function rejectsUnsupportedSchemaVersion(testCase)

            unsupportedDocument = struct( ...
                'schemaVersion', ...
                openmebius.infrastructure.batch.BatchJsonMigration.currentSchemaVersion() + 1, ...
                'batches', ...
                []);

            testCase.verifyError( ...
                @() openmebius.infrastructure.batch.BatchJsonMapper.toTable( ...
                unsupportedDocument), ...
                'OpenMebius2:BatchJsonMigration:UnsupportedSchemaVersion');

        end % rejectsUnsupportedSchemaVersion

        function savesSchemaVersionedDocumentAtomically(testCase)

            [experimentLocation, cleanupGuard] = ...
                testCase.createExperimentLocation();
            testCase.verifyClass(cleanupGuard, 'onCleanup');

            repository = openmebius.infrastructure.batch.BatchJsonRepository();
            batchTable = ...
                openmebius.infrastructure.batch.BatchJsonMapper.toTable( ...
                testCase.legacyBatchData());
            batchTable.contentHash = "sha256:test-content";
            batchTable.config.initialFlux.maxTime = 123.5;

            repository.save(experimentLocation, "batch.json", batchTable);

            batchFile = experimentLocation.batchFile("batch.json");
            savedDocument = jsondecode(fileread(batchFile));

            testCase.verifyTrue(isfield(savedDocument, 'schemaVersion'));
            testCase.verifyTrue(isfield(savedDocument, 'batches'));
            testCase.verifyTrue(isfield(savedDocument.batches, 'contentHash'));
            testCase.verifyEqual( ...
                savedDocument.schemaVersion, ...
                openmebius.infrastructure.batch.BatchJsonMigration.currentSchemaVersion());

            listing = dir(experimentLocation.Directory);
            fileNames = string({listing(~[listing.isdir]).name});
            testCase.verifyEqual(fileNames, "batch.json");

            [loadedTable, isError, msg] = repository.load( ...
                experimentLocation, ...
                "batch.json", ...
                batchTable.Properties.VariableNames);

            testCase.verifyFalse(isError, string(msg));
            testCase.verifyEqual(loadedTable.id, batchTable.id);
            testCase.verifyEqual(loadedTable.name, batchTable.name);
            testCase.verifyEqual( ...
                loadedTable.contentHash, ...
                batchTable.contentHash);
            testCase.verifyEqual( ...
                loadedTable.config.iteration, ...
                batchTable.config.iteration);
            testCase.verifyTrue(isfield(loadedTable.config, 'INSTMFA'));
            testCase.verifyEqual(loadedTable.config.initialFlux.maxTime, 123.5);

        end % savesSchemaVersionedDocumentAtomically

        function preservesSingleMSExperimentAcrossJsonRoundTrip(testCase)

            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.isSelectMSFragment = true;
            config.MS.fragment = 'custom';
            config.MS.fragmentList = ["fragment-a"; "fragment-b"];
            config.MS.expList = "WT_ecoli";
            config.MS.customFragment = [true; false];
            batchData = struct( ...
                'id', "batch-id-1", ...
                'name', "batch-name-1", ...
                'exp', "WT_ecoli", ...
                'description', "MS JSON round-trip test", ...
                'config', config);
            decoded = jsondecode(jsonencode(batchData));

            batchTable = ...
                openmebius.infrastructure.batch.BatchJsonMapper.toTable( ...
                decoded);
            actual = batchTable.config.MS;

            testCase.verifyEqual(actual.expList, "WT_ecoli");
            testCase.verifyEqual( ...
                actual.fragmentList, ["fragment-a"; "fragment-b"]);
            testCase.verifyEqual(actual.customFragment, [true; false]);

        end % preservesSingleMSExperimentAcrossJsonRoundTrip

        function returnsEmptyTableWhenBatchFileIsMissing(testCase)

            [experimentLocation, cleanupGuard] = ...
                testCase.createExperimentLocation();
            testCase.verifyClass(cleanupGuard, 'onCleanup');

            repository = openmebius.infrastructure.batch.BatchJsonRepository();

            [batchTable, isError, msg] = repository.load( ...
                experimentLocation, ...
                "missing_batch.json");

            testCase.verifyTrue(isError);
            testCase.verifyTrue(contains(msg, "does not exist"));
            testCase.verifyTrue(istable(batchTable));
            testCase.verifyEqual(height(batchTable), 0);
            testCase.verifyEqual( ...
                batchTable.Properties.VariableNames, ...
                openmebius.infrastructure.batch.BatchJsonMapper.defaultVariableNames());

        end % returnsEmptyTableWhenBatchFileIsMissing

        function returnsEmptyTableWhenBatchFileIsInvalidJson(testCase)

            [experimentLocation, cleanupGuard] = ...
                testCase.createExperimentLocation();
            testCase.verifyClass(cleanupGuard, 'onCleanup');

            batchFile = experimentLocation.batchFile("batch.json");
            testCase.writeText(batchFile, "{ invalid json");

            repository = openmebius.infrastructure.batch.BatchJsonRepository();

            [batchTable, isError, msg] = repository.load( ...
                experimentLocation, ...
                "batch.json");

            testCase.verifyTrue(isError);
            testCase.verifyTrue(contains(msg, "not a valid JSON file"));
            testCase.verifyTrue(istable(batchTable));
            testCase.verifyEqual(height(batchTable), 0);

        end % returnsEmptyTableWhenBatchFileIsInvalidJson

    end % methods

    methods (Static, Access = private)

        function batchData = legacyBatchData()

            batchData = struct( ...
                'id', "batch-id-1", ...
                'name', "Δ batch 1", ...
                'exp', "Δ exp 1", ...
                'description', "migration test", ...
                'config', struct('iteration', 7, 'random', 0.1234));

        end % legacyBatchData

        function [experimentLocation, cleanup] = createExperimentLocation()

            tempDirectory = string(tempname);
            mkdir(tempDirectory);
            cleanup = onCleanup(@() rmdir(tempDirectory, 's'));

            experimentLocation = ...
                openmebius.domain.experiment.ExperimentLocation.fromInput( ...
                tempDirectory);

        end % createExperimentLocation

        function writeText(pathFile, text)

            fid = fopen(pathFile, 'w');

            if fid < 0
                error("BatchJsonRepositoryTest:OpenFailed", ...
                    "Failed to open test file: %s", pathFile);
            end

            cleanup = onCleanup(@() fclose(fid));
            fwrite(fid, char(text));
            clear cleanup

        end % writeText

    end % methods

end % classdef
