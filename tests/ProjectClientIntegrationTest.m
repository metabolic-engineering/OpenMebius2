classdef ProjectClientIntegrationTest < matlab.unittest.TestCase
    % Real project calculations, without App Designer or numerical stubs.
    methods (TestMethodSetup)
        function addPaths(~)
            root = fileparts(fileparts(mfilename('fullpath')));
            addpath(fullfile(root, 'src'));
        end
    end

    methods (Test)
        function allInstSolversPersistGridSearchProfiles(testCase)
            root = string(fileparts(fileparts(mfilename("fullpath"))));
            tutorial = fullfile(root,"tutorial","TCA (INST-MFA)");
            batch = jsondecode(fileread(fullfile(tutorial,"experiments","batch.json")));
            names = string(batch.batches(1).exp);
            folder = string(tempname);
            project = openmebius.api.ProjectClient.create(folder, ...
                TemplateDirectory=fullfile(tutorial,"model"),Name="Time course profiles");
            testCase.addTeardown(@() rmdir(folder,'s'));
            project.importExperiments(fullfile(tutorial,"experiments",names+".xlsx"));
            project.calculateMDV();
            cfg = batch.batches(1).config;
            cfg.iteration = 1;
            cfg.optimizationExecutionMode = 'serial';
            cfg.isCalcCI = true;
            cfg.CIConf.algorithm = 'Grid search';
            grid = cfg.CIConf.grid;
            grid.executionMode = 'serial';
            grid.intervalMode = 'fixed-delta';
            grid.delta = 0.05;
            grid.points = 3;
            grid.iteration = 1;
            grid.reactions.select = string(grid.reactions.id) == "r8";
            cfg.CIConf.grid = grid;
            algorithms = ["inst-fisher","inst-adjoint","inst-collocation"];
            ids = strings(size(algorithms));
            for k = 1:numel(algorithms)
                cfg.algorithm = char(algorithms(k));
                ids(k) = project.addBatch(algorithms(k),Experiments=names,Config=cfg);
            end
            outcome = project.run(Seed=42);
            testCase.assertTrue(outcome.Succeeded,outcome.ErrorMessage);
            saved = openmebius.api.ProjectClient.open(folder);
            for k = 1:numel(ids)
                data = saved.getResult(ids(k),FullHistory=true);
                testCase.assertEqual(data.CI.algorithm,"Grid search");
                profile = data.CI.gridSearch;
                testCase.verifyEqual(profile.reactionIDs,"r8");
                testCase.verifyEqual(profile.bestObjective,min(data.RSS),AbsTol=1e-8);
                testCase.verifyEqual(profile.objectiveThreshold, ...
                    min(data.RSS)+chi2inv(0.95,1),AbsTol=1e-8);
                testCase.verifyEqual(min(profile.minimumRSS),min(data.RSS),AbsTol=1e-4);
                fit = data.fluxResult0001.fluxFwd(8);
                testCase.verifyLessThan(data.fluxLB(8),fit,algorithms(k));
                testCase.verifyGreaterThan(data.fluxUB(8),fit,algorithms(k));
                testCase.verifyTrue(isnan(data.fluxLB(2)) && isnan(data.fluxUB(2)));
            end
        end

        function instationaryTimeCourseSurvivesReopening(testCase)
            root = string(fileparts(fileparts(mfilename("fullpath"))));
            tutorial = fullfile(root,"tutorial","TCA (INST-MFA)");
            batch = jsondecode(fileread(fullfile(tutorial,"experiments","batch.json")));
            names = string(batch.batches(1).exp);
            folder = string(tempname);
            project = openmebius.api.ProjectClient.create(folder, ...
                TemplateDirectory=fullfile(tutorial,"model"),Name="Time course");
            testCase.addTeardown(@() rmdir(folder,'s'));
            project.importExperiments(fullfile(tutorial,"experiments",names+".xlsx"));
            project.calculateMDV();
            cfg = batch.batches(1).config;
            cfg.algorithm = 'inst-fisher';
            cfg.iteration = 2;
            cfg.optimizationExecutionMode = 'serial';
            cfg.INSTMFA.maxIterations = 45;
            cfg.INSTMFA.maxFunctionEvaluations = 200;
            id = project.addBatch("TCA",Experiments=names,Config=cfg);
            reopened = openmebius.api.ProjectClient.open(folder);
            outcome = reopened.run(Seed=42);
            testCase.assertTrue(outcome.Succeeded,outcome.ErrorMessage);
            saved = openmebius.api.ProjectClient.open(folder);
            history = saved.getResult(id,FullHistory=true);
            best = saved.getResult(id);
            testCase.verifyNumElements(history.RSS,2);
            testCase.verifyEqual(best.RSS,min(history.RSS));
            testCase.verifyLessThan(best.RSS,min(history.initialFlux.RSS));
            fit = saved.getFitTable(id);
            testCase.verifyEqual(width(fit),2+3*numel(names));
            testCase.verifyEqual(sum(fit{:,5:3:end},'all','omitnan'),best.RSS,RelTol=1e-9);
            testCase.verifyNotEmpty(saved.getFluxTable(id));
        end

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
