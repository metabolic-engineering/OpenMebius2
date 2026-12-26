classdef ProjectClientTest < matlab.unittest.TestCase
    properties
        Root string
        TemporaryRoot string
    end

    methods (TestMethodSetup)
        function setup(testCase)
            testCase.Root = string(fileparts(fileparts(mfilename('fullpath'))));
            addpath(fullfile(testCase.Root, 'src'));
            testCase.TemporaryRoot = string(tempname);
            mkdir(testCase.TemporaryRoot);
            testCase.addTeardown(@() rmdir(testCase.TemporaryRoot, 's'));
        end
    end

    methods (Test)
        function instationaryBatchChecksExperimentOrder(testCase)
            root = fullfile(testCase.Root,'tutorial','TCA (INST-MFA)');
            project = openmebius.api.ProjectClient.create(fullfile(testCase.TemporaryRoot,'project'), ...
                TemplateDirectory=fullfile(root,'model'),Name="Time course");
            source = fullfile(root,'experiments');
            names = ["00 sec";"05 sec"];
            project.importExperiments(fullfile(source,names+".xlsx"));
            config = project.defaultBatchConfig();
            config.algorithm = 'inst-fisher';
            config.isINSTMFA = true;
            config.INSTMFA.poolSize = 1;
            config.INSTMFA.timePoints = [0;5];
            config.INSTMFA.timePointsExpName = flip(names);
            testCase.verifyError(@() project.addBatch("invalid",Experiments=names,Config=config), ...
                'OpenMebius2:API:TimeOrder');
            config.INSTMFA.timePointsExpName = [];
            id = project.addBatch("fit",Experiments=names,Config=config);
            config.algorithm = 'inst-adjoint';
            project.updateBatch(id,"adjoint",Experiments=names,Config=config);
            batches = project.getBatches();
            testCase.verifyEqual(string(batches.config.algorithm),"inst-adjoint");
            testCase.verifyEqual(string(batches.config.INSTMFA.timePointsExpName(:)),names);
        end

        function createsAndReopensEmptyProject(testCase)
            project = testCase.createProject();
            testCase.verifyTrue(isfile(project.Paths.SettingFile));
            project.save();
            reopened = openmebius.api.ProjectClient.open(project.Paths.RootDirectory);
            testCase.verifyEmpty(reopened.getExperimentNames());
            testCase.verifyEqual(reopened.Paths.RootDirectory, project.Paths.RootDirectory);
            testCase.verifyError(@() project.calculateMDV(), 'OpenMebius2:API:NoExperiments');
            testCase.verifyError(@() project.run(), 'OpenMebius2:API:InvalidProject');
        end

        function refusesExistingProjectWithoutChangingMetadata(testCase)
            project = testCase.createProject();
            original = fileread(project.Paths.SettingFile);
            testCase.verifyError(@() testCase.createProject(), ...
                'OpenMebius2:ProjectCreate:DirectoryAlreadyExists');
            testCase.verifyEqual(fileread(project.Paths.SettingFile), original);
        end

        function importsUnicodeNamesAndReportsDuplicates(testCase)
            project = testCase.createProject();
            files = dir(fullfile(testCase.tutorial(), 'experiments', '*.xlsx'));
            paths = string(fullfile({files.folder}, {files.name}));
            report = project.importExperiments(paths);
            testCase.verifyNumElements(report.ImportedFiles, 3);
            testCase.verifyEqual(sort(project.getExperimentNames()), ...
                sort(["WT_ecoli"; "Δpgi_ecoli"; "Δzwf_ecoli"]));
            report = project.importExperiments(paths);
            testCase.verifyEmpty(report.ImportedFiles);
            testCase.verifyNumElements(report.SkippedFiles, 3);
            reopened = openmebius.api.ProjectClient.open(project.Paths.SettingFile);
            testCase.verifyEqual(reopened.getExperimentNames(), project.getExperimentNames());
        end

        function checksAllImportPathsBeforeCopying(testCase)
            project = testCase.createProject();
            testCase.verifyError(@() project.importExperiments( ...
                [testCase.workbook(), fullfile(testCase.TemporaryRoot, 'missing.xlsx')]), ...
                'OpenMebius2:API:InvalidWorkbook');
            testCase.verifyEmpty(dir(fullfile(project.Paths.ExperimentDirectory, '*.xlsx')));
        end

        function recalculatesAndPersistsMDVAndBatchIdentity(testCase)
            source = testCase.workbook();
            beforeHash = openmebius.infrastructure.filesystem.FileHasher.hashFile(source);
            project = testCase.createProject();
            project.importExperiments(source);
            report = project.calculateMDV();
            testCase.verifyTrue(report.HasCalculatedMDV);
            testCase.verifyEqual(report.CorrectionMethod, "skew");
            mdv = project.getMDVTable("WT_ecoli");
            testCase.verifyNotEmpty(mdv);
            config = project.defaultBatchConfig();
            config.iteration = 2;
            id = project.addBatch("baseline", Experiments = "WT_ecoli", Config = config);
            report = project.validate();
            testCase.verifyTrue(report.IsValid, strjoin(report.Errors, newline));
            testCase.verifyEqual(report.ReadyBatchIDs, id);
            reopened = openmebius.api.ProjectClient.open(project.Paths.RootDirectory);
            restored = reopened.getMDVTable("WT_ecoli");
            testCase.verifyEqual(restored.Properties.VariableNames, mdv.Properties.VariableNames);
            testCase.verifyEqual(restored.Properties.RowNames, mdv.Properties.RowNames);
            testCase.verifyEqual(restored{:,:}, mdv{:,:}, AbsTol = 1e-12);
            batches = reopened.getBatches();
            testCase.verifyEqual(batches.id, id);
            testCase.verifyEqual(batches.config.iteration, 2);
            testCase.verifyEqual(string(batches.config.optimizationExecutionMode), "serial");
            testCase.verifyEqual( ...
                openmebius.infrastructure.filesystem.FileHasher.hashFile(source), beforeHash);
        end

        function rejectsUnknownInputsAndMissingResults(testCase)
            project = testCase.createProject();
            project.importExperiments(testCase.workbook());
            testCase.verifyError(@() project.addBatch("bad", Experiments = "missing"), ...
                'OpenMebius2:API:UnknownExperiment');
            testCase.verifyError(@() project.addBatch("bad", Experiments = ["WT_ecoli", "WT_ecoli"]), ...
                'OpenMebius2:API:InvalidExperimentSelection');
            config = project.defaultBatchConfig();
            config.isINSTMFA = true;
            testCase.verifyError(@() project.addBatch("bad", ...
                Experiments = "WT_ecoli", Config = config), ...
                'OpenMebius2:API:UnsupportedAnalysis');
            testCase.verifyError(@() project.getResult("missing"), ...
                'OpenMebius2:API:ResultNotFound');
            testCase.verifyEmpty(project.getBatches());
        end
    end

    methods (Access = private)
        function project = createProject(testCase)
            project = openmebius.api.ProjectClient.create( ...
                fullfile(testCase.TemporaryRoot, 'project'), ...
                TemplateDirectory = fullfile(testCase.tutorial(), 'model'), ...
                Name = "Public API test", Author = "test");
        end

        function directory = tutorial(testCase)
            directory = fullfile(testCase.Root, 'tutorial', 'ecoli');
        end

        function path = workbook(testCase)
            path = fullfile(testCase.tutorial(), 'experiments', 'WT_ecoli.xlsx');
        end
    end
end
