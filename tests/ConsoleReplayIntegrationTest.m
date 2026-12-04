classdef ConsoleReplayIntegrationTest < matlab.unittest.TestCase
    methods (Test)
        function tutorialConsoleAndIndependentReplayAgree(testCase)
            root = string(fileparts(fileparts(mfilename('fullpath'))));
            addpath(fullfile(root,'src'),fullfile(root,'tests'));
            directory = string(tempname) + " space 'quote'";
            mkdir(directory);
            testCase.addTeardown(@() rmdir(directory,'s'));
            source = fullfile(root,'tutorial/ecoli/experiments/WT_ecoli.xlsx');
            beforeHash = openmebius.infrastructure.filesystem.FileHasher.hashFile(source);
            output = fixtures.runCuiTutorial(directory);
            transcript = output.Transcript;
            testCase.assertFalse(transcript.Exhausted,join(transcript.Output,newline));
            testCase.assertEqual(transcript.Position,numel(transcript.Answers));
            testCase.assertFalse(any(startsWith(transcript.Output,"Error")),join(transcript.Output,newline));
            p = output.Project;
            id = p.getResultIDs();
            testCase.assertNumElements(id,1);
            flux = p.getFluxTable(id);
            fit = p.getFitTable(id);
            result = p.getResult(id);
            testCase.verifyTrue(isfinite(result.RSS));
            testCase.verifyTrue(any(contains(transcript.Output,"RSS =")));
            testCase.verifyTrue(isfile(output.ScriptFile));
            testCase.verifyEqual(openmebius.infrastructure.filesystem.FileHasher.hashFile(source),beforeHash);

            % Replay must work even after the originating project is moved.
            originalDirectory = p.Paths.RootDirectory;
            movefile(originalDirectory,fullfile(directory,'archived project'));
            replay = fixtures.executeReplay(output.ScriptFile);
            testCase.verifyNotEqual(replay.Project.Paths.RootDirectory,originalDirectory);
            testCase.verifyEqual(replay.RSS,result.RSS,AbsTol=1e-8);
            testCase.verifyEqual(replay.FluxTables{1}.Flux,flux.Flux,AbsTol=1e-8);
            testCase.verifyEqual(replay.FitTables{1}.Estimated,fit.Estimated,AbsTol=1e-10);
            testCase.verifyEqual(replay.Project.getMDVTable("WT_ecoli"),p.getMDVTable("WT_ecoli"));
            labels = replay.Project.getLabelDefinitions("Subs_Glc");
            testCase.verifyEqual(labels.Ratios{labels.Name=="CUI [1]Glc"},[0.99;0.01]);
            reopened = openmebius.api.ProjectClient.open(replay.Project.Paths.RootDirectory);
            testCase.verifyEqual(reopened.getFluxTable(replay.BatchIDs),replay.FluxTables{1});
            testCase.verifyTrue(isfile(fullfile(reopened.Paths.ResultDirectory,replay.BatchIDs+"-flux.csv")));
            testCase.verifyTrue(isfile(fullfile(reopened.Paths.ResultDirectory,replay.BatchIDs+".manifest.json")));
        end
    end
end
