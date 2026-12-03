classdef ExperimentInputUpdateServiceTest < matlab.unittest.TestCase
    methods (Test)
        function calculationFailureRestoresInputsAndDerivedState(testCase)
            root = string(fileparts(fileparts(mfilename('fullpath'))));
            addpath(fullfile(root,'src'),fullfile(root,'tests'));
            directory = string(tempname);
            mkdir(directory);
            testCase.addTeardown(@() rmdir(directory,'s'));
            calculator = helpers.FailingExperimentMDVCalculator();
            shared = openmebius.bootstrap.ApplicationCompositionRoot.create(MDVCalculator=calculator);
            controller = shared.ApplicationController;
            outcome = controller.createProject(ParentDirectory=directory,ProjectDirectoryName="project", ...
                TemplateModelDirectory=fullfile(root,'tutorial/ecoli/model'), ...
                Name="rollback",Author="",Organism="");
            testCase.assertTrue(outcome.Succeeded);
            paths = outcome.Result.Session.Paths;
            outcome = controller.importExperimentFiles(paths.ExperimentDirectory, ...
                fullfile(root,'tutorial/ecoli/experiments/WT_ecoli.xlsx'));
            testCase.assertTrue(outcome.Succeeded);
            experiments = controller.experiments();
            collection = experiments.getCollection();
            oldData = collection.Data;
            oldInfo = collection.InfoTable;
            oldUptake = collection.UptakeTableFull;
            oldTracer = collection.TracerTableFull;
            tables = struct('Information',experiments.getInfoTable(), ...
                'Uptake',experiments.getUptakeTable(),'Tracer',experiments.getTracerTable());
            tables.Information.mu(:) = 0.25;
            tables.Uptake.Subs_Glc(:) = 9;
            tables.Tracer.Subs_Glc(:) = "[U]Glc~1";
            service = openmebius.application.experiment.ExperimentInputUpdateService();
            outcome = service.apply(controller.model(),experiments,tables, ...
                @() controller.calculateExperiment(tables.Information,tables.Uptake,tables.Tracer));
            testCase.verifyFalse(outcome.Succeeded);
            testCase.verifyEqual(calculator.CallCount,1);
            testCase.verifyEqual(collection.Data,oldData);
            testCase.verifyEqual(collection.InfoTable,oldInfo);
            testCase.verifyEqual(collection.UptakeTableFull,oldUptake);
            testCase.verifyEqual(collection.TracerTableFull,oldTracer);
        end
    end
end
