classdef ProjectClientInputTest < matlab.unittest.TestCase
    properties
        Root string
        TemporaryRoot string
        Project
    end
    methods (TestMethodSetup)
        function setup(testCase)
            testCase.Root = string(fileparts(fileparts(mfilename('fullpath'))));
            addpath(fullfile(testCase.Root,'src'));
            testCase.TemporaryRoot = string(tempname);
            mkdir(testCase.TemporaryRoot);
            testCase.addTeardown(@() rmdir(testCase.TemporaryRoot,'s'));
            testCase.Project = openmebius.api.ProjectClient.create( ...
                fullfile(testCase.TemporaryRoot,'project'), ...
                TemplateDirectory=fullfile(testCase.Root,'tutorial/ecoli/model'), ...
                Name="日本語 'quoted' project");
            testCase.Project.importExperiments( ...
                fullfile(testCase.Root,'tutorial/ecoli/experiments/WT_ecoli.xlsx'));
        end
    end
    methods (Test)
        function editsInputsAndPurityThenReopens(testCase)
            p = testCase.Project;
            p.setExperimentInfo("WT_ecoli", Mu=0.25, ODi=0.01, ODf=1.2);
            p.setUptake("WT_ecoli","Subs_Glc",10);
            p.setLabelDefinition("CUI [1]Glc",6,["#100000","#000000"],[0.98,0.02]);
            p.setTracer("WT_ecoli","Subs_Glc",["CUI [1]Glc","[U]Glc"],[0.8,0.2]);
            reopened = openmebius.api.ProjectClient.open(p.Paths.RootDirectory);
            tables = reopened.getExperimentTables();
            testCase.verifyEqual(tables.Information{"WT_ecoli",:},[0.25,0.01,1.2]);
            testCase.verifyEqual(tables.Uptake{"WT_ecoli","Subs_Glc"},10);
            parts = split(split(string(tables.Tracer{"WT_ecoli","Subs_Glc"}),';'),'~',2);
            testCase.verifyEqual(parts(:,1),["CUI [1]Glc";"[U]Glc"]);
            testCase.verifyEqual(str2double(parts(:,2)),[0.8;0.2]);
            definitions = reopened.getLabelDefinitions("Subs_Glc");
            testCase.verifyEqual(definitions.Ratios{definitions.Name=="CUI [1]Glc"},[0.98;0.02]);
            testCase.verifyNotEmpty(reopened.getMDVTable("WT_ecoli"));
        end
        function rejectsBadInputsWithoutChangingMemoryOrWorkbook(testCase)
            p = testCase.Project;
            p.calculateMDV();
            before = p.getExperimentTables();
            file = fullfile(p.Paths.ExperimentDirectory,'WT_ecoli.xlsx');
            hash = openmebius.infrastructure.filesystem.FileHasher.hashFile(file);
            testCase.verifyError(@() p.setExperimentInfo("WT_ecoli",ODi=2,ODf=1), ...
                'OpenMebius2:ExperimentInput:InvalidInformation');
            testCase.verifyError(@() p.setTracer("WT_ecoli","Subs_Glc",["[1]Glc","[U]Glc"],[0.8,0.8]), ...
                'OpenMebius2:TracerInput:InvalidRatios');
            testCase.verifyError(@() p.setTracer("WT_ecoli","Subs_Glc","12C1",1), ...
                'OpenMebius2:TracerInput:InvalidLabels');
            testCase.verifyError(@() p.setLabelDefinition("bad",6,"#10",1), ...
                'OpenMebius2:TracerInput:InvalidPatterns');
            testCase.verifyError(@() p.setLabelDefinition("bad;name",2,"#10",1), ...
                'OpenMebius2:TracerInput:InvalidName');
            malformed = before;
            malformed.Tracer.Subs_Glc(:) = "[1]Glc~0.2";
            testCase.verifyError(@() p.setExperimentTables(malformed), ...
                'OpenMebius2:TracerInput:InvalidRatios');
            testCase.verifyEqual(p.getExperimentTables(),before);
            testCase.verifyEqual(openmebius.infrastructure.filesystem.FileHasher.hashFile(file),hash);
        end
        function updatesReadyBatchWithoutChangingIdentity(testCase)
            p = testCase.Project;
            id = p.addBatch("original",Experiments="WT_ecoli");
            config = p.defaultBatchConfig();
            config.iteration = 5;
            p.updateBatch(id,"edited",Experiments="WT_ecoli",Config=config,Description="note");
            reopened = openmebius.api.ProjectClient.open(p.Paths.RootDirectory);
            batches = reopened.getBatches();
            testCase.verifyEqual(batches.id,id);
            testCase.verifyEqual(batches.name,"edited");
            testCase.verifyEqual(batches.config.iteration,5);
            testCase.verifyError(@() p.updateBatch("missing","bad",Experiments="WT_ecoli",Config=config), ...
                'OpenMebius2:API:BatchNotEditable');
        end
        function exportsSnapshotAndRefusesOverwriteOrRecursiveDestination(testCase)
            p = testCase.Project;
            id = p.addBatch("analysis 'quote'",Experiments="WT_ecoli");
            script = fullfile(testCase.TemporaryRoot,'replay_test.m');
            artifact = p.exportScript(script,BatchIDs=id,Seed=17);
            testCase.verifyTrue(isfile(script));
            testCase.verifyTrue(isfile(fullfile(artifact.InputDirectory,'model','label.json')));
            testCase.verifyTrue(isfile(fullfile(artifact.InputDirectory,'experiments','WT_ecoli.xlsx')));
            code = string(fileread(script));
            testCase.verifySubstring(code,"analysis ''quote''");
            testCase.verifySubstring(code,"seed = reshape(17");
            testCase.verifySubstring(code,"config.fmincon.maxIterations");
            before = fileread(script);
            testCase.verifyError(@() p.exportScript(script), 'OpenMebius2:Replay:DestinationExists');
            testCase.verifyEqual(fileread(script),before);
            testCase.verifyError(@() p.exportScript(fullfile(p.Paths.ModelDirectory,'recursive.m')), ...
                'OpenMebius2:Replay:RecursiveDestination');
        end
    end
end
