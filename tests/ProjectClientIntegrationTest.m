classdef ProjectClientIntegrationTest < matlab.unittest.TestCase
    % Real ecoli calculations, without App Designer or numerical stubs.
    methods (TestMethodSetup)
        function addPaths(~)
            root = fileparts(fileparts(mfilename('fullpath')));
            addpath(fullfile(root, 'src'));
        end
    end

    methods (Test)
        function tutorialMatchesSharedApplicationWorkflow(testCase)
            root = string(fileparts(fileparts(mfilename('fullpath'))));
            temporaryRoot = string(tempname);
            mkdir(temporaryRoot);
            testCase.addTeardown(@() rmdir(temporaryRoot, 's'));
            previousRng = rng;
            testCase.addTeardown(@() rng(previousRng));

            project = openmebius.api.ProjectClient.create( ...
                fullfile(temporaryRoot, 'api'), ...
                TemplateDirectory = fullfile(root, 'tutorial', 'ecoli', 'model'));
            project.importExperiments(fullfile(root, 'tutorial', 'ecoli', ...
                'experiments', 'WT_ecoli.xlsx'));
            project.calculateMDV();
            config = project.defaultBatchConfig();
            config.iteration = 2;
            config.initialFlux.maxTime = 60;
            config.fmincon.finiteDifferenceStepSizeSearch.enabled = false;
            config.optimizationExecutionMode = 'serial';
            id = project.addBatch("API", Experiments = "WT_ecoli", Config = config);
            rngBeforeRun = rng;
            outcome = project.run(Seed = 42);
            testCase.verifyTrue(outcome.Succeeded);
            testCase.verifyEqual(rng, rngBeforeRun);
            flux = project.getFluxTable(id);
            fit = project.getFitTable(id);
            result = project.getResult(id);
            history = project.getResult(id, FullHistory = true);
            testCase.verifyNotEmpty(flux);
            testCase.verifyTrue(all(isfinite(flux.Flux)));
            testCase.verifyNotEmpty(fit);
            testCase.verifyTrue(isfinite(result.RSS));
            testCase.verifyNumElements(history.RSS, config.iteration);
            testCase.verifyEqual(result.RSS, min(history.RSS));
            testCase.verifyTrue(all(logical(result.status(1:2))));

            manifestPath = fullfile(project.Paths.ResultDirectory, id + ".manifest.json");
            testCase.verifyTrue(isfile(manifestPath));
            manifest = jsondecode(fileread(manifestPath));
            testCase.verifyEqual(string(manifest.batch.id), id);
            testCase.verifyFalse(logical(manifest.run.isError));
            testCase.verifyFalse(logical(manifest.run.isCanceled));
            resultPath = fullfile(project.Paths.ResultDirectory, id + ".h5");
            hashBefore = openmebius.infrastructure.filesystem.FileHasher.hashFile(resultPath);

            reopened = openmebius.api.ProjectClient.open(project.Paths.SettingFile);
            testCase.verifyEqual(reopened.getFluxTable(id), flux);
            testCase.verifyEqual(reopened.getFitTable(id), fit);
            reopened.run();
            testCase.verifyEqual( ...
                openmebius.infrastructure.filesystem.FileHasher.hashFile(resultPath), hashBefore);

            % Start both workflows from the same original workbooks. Reloading
            % derived Excel sheets can renormalize MDVs at floating precision,
            % which is a different numerical input for finite differences.
            calculator = openmebius.domain.experiment.ExperimentMDVCalculator( ...
                NaturalIsotopeCorrectionMethod = "skew");
            shared = openmebius.bootstrap.ApplicationCompositionRoot.create( ...
                MDVCalculator = calculator);
            controller = shared.ApplicationController;
            created = controller.createProject(ParentDirectory = temporaryRoot, ...
                ProjectDirectoryName = "application", ...
                TemplateModelDirectory = fullfile(root, 'tutorial', 'ecoli', 'model'), ...
                Name = "Application", Author = "", Organism = "");
            testCase.assertTrue(created.Succeeded, created.ErrorMessage);
            directPaths = created.Result.Session.Paths;
            imported = controller.importExperimentFiles(directPaths.ExperimentDirectory, ...
                fullfile(root, 'tutorial', 'ecoli', 'experiments', 'WT_ecoli.xlsx'));
            testCase.assertTrue(imported.Succeeded, imported.ErrorMessage);
            experiments = controller.experiments();
            calculated = controller.calculateExperiment(experiments.getInfoTable(), ...
                experiments.getUptakeTable(), experiments.getTracerTable());
            testCase.assertTrue(calculated.Succeeded, calculated.ErrorMessage);
            testCase.assertEqual(experiments.getMDVBiomassTable("WT_ecoli"), ...
                project.getMDVTable("WT_ecoli"));
            saved = experiments.saveExpData();
            testCase.assertTrue(saved.IsValid, saved.ErrorMessage);
            batch = controller.batch();
            directID = batch.addBatch("Application", {{'WT_ecoli'}}, "", config);
            batch.saveBatchFile();
            rng(42, 'twister');
            directOutcome = controller.runBatch(directPaths.ResultDirectory);
            testCase.assertTrue(directOutcome.Succeeded, directOutcome.ErrorMessage);
            direct = openmebius.api.ProjectClient.open(directPaths.RootDirectory);
            directResult = direct.getResult(directID);
            directFlux = direct.getFluxTable(directID);
            directFit = direct.getFitTable(directID);
            testCase.verifyEqual(directFlux.Flux, flux.Flux, AbsTol = 1e-8);
            testCase.verifyEqual(directResult.RSS, result.RSS, AbsTol = 1e-8);
            testCase.verifyEqual(directFit.Estimated, fit.Estimated, AbsTol = 1e-10);
        end
    end
end
