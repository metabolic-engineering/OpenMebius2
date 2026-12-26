classdef JsonFileStoreTest < matlab.unittest.TestCase

    methods (Test)

        function writesAndReadsJson(testCase)

            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture()).Folder;
            pathFile = string(fullfile(folder, "data.json"));
            store = openmebius.infrastructure.filesystem.JsonFileStore();

            store.writeAtomically(pathFile, struct("Value", 1));
            store.writeAtomically(pathFile, struct("Value", 2));

            testCase.verifyEqual(store.read(pathFile).Value, 2);
            testCase.verifyEqual(JsonFileStoreTest.fileNames(folder), ...
                "data.json");

        end

        function retriesReplaceWhileTargetIsLocked(testCase)

            testCase.assumeTrue(ispc, ...
                "Open files block replacement only on Windows.");
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture()).Folder;
            pathFile = string(fullfile(folder, "manifest.json"));
            store = openmebius.infrastructure.filesystem.JsonFileStore( ...
                ReplaceAttemptCount = 20, ...
                ReplaceRetryDelaySeconds = 0.1);
            store.writeAtomically(pathFile, struct("Status", "running"));

            fid = fopen(pathFile, "r");
            testCase.assertGreaterThanOrEqual(fid, 0);
            releaseTimer = timer( ...
                StartDelay = 0.3, ...
                TimerFcn = @(~, ~) JsonFileStoreTest.closeIfOpen(fid));
            testCase.addTeardown(@() JsonFileStoreTest.deleteTimer( ...
                releaseTimer, fid));
            start(releaseTimer);

            store.writeAtomically(pathFile, struct("Status", "completed"));

            testCase.verifyEqual(store.read(pathFile).Status, 'completed');
            testCase.verifyEqual(JsonFileStoreTest.fileNames(folder), ...
                "manifest.json");

        end

        function reportsSingleLineErrorWhenTargetStaysLocked(testCase)

            testCase.assumeTrue(ispc, ...
                "Open files block replacement only on Windows.");
            folder = testCase.applyFixture( ...
                matlab.unittest.fixtures.TemporaryFolderFixture()).Folder;
            pathFile = string(fullfile(folder, "manifest.json"));
            store = openmebius.infrastructure.filesystem.JsonFileStore( ...
                ReplaceAttemptCount = 2, ...
                ReplaceRetryDelaySeconds = 0);
            store.writeAtomically(pathFile, struct("Status", "running"));

            fid = fopen(pathFile, "r");
            testCase.assertGreaterThanOrEqual(fid, 0);
            testCase.addTeardown(@() JsonFileStoreTest.closeIfOpen(fid));

            message = "";

            try
                store.writeAtomically( ...
                    pathFile, struct("Status", "completed"));
            catch exception
                testCase.verifyEqual(exception.identifier, ...
                    'OpenMebius2:JsonFileStore:ReplaceFileFailed');
                message = string(exception.message);
            end

            testCase.assertNotEqual(message, "", ...
                "Replacing a locked file should fail.");
            testCase.verifyFalse(contains(message, ...
                [string(newline), string(char(13))]));
            testCase.verifyTrue(endsWith(message, ")"));

            JsonFileStoreTest.closeIfOpen(fid);
            testCase.verifyEqual(store.read(pathFile).Status, 'running');
            testCase.verifyEqual(JsonFileStoreTest.fileNames(folder), ...
                "manifest.json");

        end

    end

    methods (Static, Access = private)

        function names = fileNames(folder)

            entries = dir(folder);
            entries = entries(~[entries.isdir]);
            names = string({entries.name});

        end

        function closeIfOpen(fid)

            try
                fclose(fid);
            catch
                % Already closed by the test or the release timer.
            end

        end

        function deleteTimer(releaseTimer, fid)

            if isvalid(releaseTimer)
                stop(releaseTimer);
                delete(releaseTimer);
            end

            JsonFileStoreTest.closeIfOpen(fid);

        end

    end

end
