classdef ConsoleApplicationTest < matlab.unittest.TestCase
    properties
        Root string
        TemporaryRoot string
    end
    methods (TestMethodSetup)
        function setup(testCase)
            testCase.Root = string(fileparts(fileparts(mfilename('fullpath'))));
            addpath(fullfile(testCase.Root,'src'),fullfile(testCase.Root,'tests'));
            testCase.TemporaryRoot = string(tempname);
            mkdir(testCase.TemporaryRoot);
            testCase.addTeardown(@() rmdir(testCase.TemporaryRoot,'s'));
        end
    end
    methods (Test)
        function startsAndCancelsWithoutCreatingProject(testCase)
            transcript = fixtures.ConsoleTranscript(["1",":back","0"]);
            p = OpenMebius2CUI(InputFcn=@(prompt) transcript.read(prompt), ...
                OutputFcn=@(text) transcript.write(text));
            testCase.verifyEmpty(p);
            testCase.verifyFalse(transcript.Exhausted);
            testCase.verifyEqual(transcript.Position,3);
        end
        function cancelledFormPreservesInputsAndReadyBatchEditingKeepsDefaults(testCase)
            directory = fullfile(testCase.TemporaryRoot,'project');
            p = openmebius.api.ProjectClient.create(directory, ...
                TemplateDirectory=fullfile(testCase.Root,'tutorial/ecoli/model'));
            p.importExperiments(fullfile(testCase.Root,'tutorial/ecoli/experiments/WT_ecoli.xlsx'));
            before = p.getExperimentTables();
            config = p.defaultBatchConfig();
            config.isCalcCI = true;
            config.CIConf.algorithm = 'Grid search';
            config.CIConf.grid.executionMode = 'serial';
            id = p.addBatch("original",Experiments="WT_ecoli",Config=config);
            reopened = openmebius.api.ProjectClient.open(directory);
            persisted = reopened.getBatches();
            config = persisted.config;
            transcript = fixtures.ConsoleTranscript([ ...
                "1"; ... % correction method when opening
                "2";"1";"0.8";":back"; ... % cancel partially entered information
                "6";"2";"edited";"";""; ... % select existing batch, name, description, experiments
                "";"";"";"";"";"";""; ... % starts, timeout, mode, bounds, enforce, steps
                "";"";"";"";"";"y"; ... % CI default, mode, points, iterations, seed, save
                "0"]);
            p = OpenMebius2CUI(directory,InputFcn=@(prompt) transcript.read(prompt), ...
                OutputFcn=@(text) transcript.write(text));
            testCase.verifyFalse(transcript.Exhausted,join(transcript.Output,newline));
            testCase.verifyEqual(transcript.Position,numel(transcript.Answers));
            testCase.verifyFalse(any(startsWith(transcript.Output,"Error")),join(transcript.Output,newline));
            testCase.verifyEqual(p.getExperimentTables(),before);
            batches = p.getBatches();
            testCase.verifyEqual(batches.id,id);
            testCase.verifyEqual(batches.name,"edited");
            testCase.verifyEqual(batches.config,config);
        end
    end
end
