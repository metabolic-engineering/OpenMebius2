classdef TextFileSinkTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            root = fileparts(fileparts(mfilename("fullpath")));
            addpath(fullfile(root, "src"));

        end

    end

    methods (Test)

        function appendsExplicitlyFormattedNotification(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink( ...
                Path = path);
            message = openmebius.core.notification.Message( ...
                "hello", ...
                "warning", ...
                EventId = "file-event", ...
                Timestamp = datetime(2026, 7, 21, 1, 2, 3));

            sink.write(message);

            actual = string(fileread(path));
            testCase.verifyTrue(contains( ...
                actual, ...
                "[2026-07-21 01:02:03]" + char(9) + ...
                "[WARNING]" + char(9) + "hello"));

        end

        function onlyFileIncludesDiagnosticDetails(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink(Path = path);
            message = openmebius.core.notification.Message( ...
                "Import failed.", "error", ...
                Timestamp = datetime(2026, 7, 21, 1, 2, 3), ...
                DiagnosticText = "readWorkbook, line 42" + newline + "Details");

            sink.write(message);
            fileText = string(fileread(path));
            testCase.verifySubstring(fileText, "Import failed.");
            testCase.verifySubstring(fileText, "readWorkbook, line 42");
            testCase.verifySubstring(fileText, "[ERROR]" + char(9) + "Details");
            testCase.verifyEqual( ...
                openmebius.presentation.notification.UiLogSink.formatLines(message), ...
                "[2026-07-21 01:02:03]" + char(9) + ...
                "[ERROR]" + char(9) + "Import failed.");

        end

        function batchIDIsAbbreviatedOnlyInUi(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink(Path = path);
            message = openmebius.core.notification.Message( ...
                "RSS 4 (00:01:02)", "info", ...
                Timestamp = datetime(2026, 7, 21, 1, 2, 3), ...
                Context = struct(BatchID = "bat_123456789abcdef"));
            sink.write(message);

            testCase.verifySubstring(string(fileread(path)), "bat_123456789abcdef");
            testCase.verifyEqual( ...
                openmebius.presentation.notification.UiLogSink.formatLines(message), ...
                "[2026-07-21 01:02:03]" + char(9) + ...
                "[INFO]" + char(9) + "bat_123456  RSS 4 (00:01:02)");

        end

        function uiAndFileUseTheSamePrefixOnEveryLine(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink(Path = path);
            message = openmebius.core.notification.Message( ...
                "Settings" + newline + "  Iterations: 30", "info", ...
                Timestamp = datetime(2026, 7, 21, 1, 2, 3));
            sink.write(message);

            prefix = "[2026-07-21 01:02:03]" + char(9) + "[INFO]" + char(9);
            lines = openmebius.presentation.notification.UiLogSink.formatLines(message);
            testCase.verifyEqual(lines, prefix + ["Settings"; "  Iterations: 30"]);
            testCase.verifyEqual(string(fileread(path)), join(lines, newline) + newline);

        end

        function avoidsRepeatingInlineDiagnostics(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink(Path = path);
            sink.write(openmebius.core.notification.Message( ...
                "Import failed. Invalid file.", "error", ...
                DiagnosticText = "Invalid file."));
            testCase.verifyEqual(count(string(fileread(path)), "Invalid file."), 1);

        end

        function rotatesOversizedLog(testCase)

            path = string(tempname) + ".log";
            cleanup = onCleanup(@() TextFileSinkTest.deleteIfExists(path));
            sink = openmebius.infrastructure.notification.TextFileSink( ...
                Path = path, ...
                MaxBytes = 1, ...
                BackupCount = 1);

            sink.write(openmebius.core.notification.Message( ...
                "first", "info", EventId = "rotation-first"));
            sink.write(openmebius.core.notification.Message( ...
                "second", "info", EventId = "rotation-second"));

            testCase.verifyTrue(isfile(path + ".1"));
            testCase.verifyTrue(contains( ...
                string(fileread(path + ".1")), "first"));
            testCase.verifyTrue(contains( ...
                string(fileread(path)), "second"));

        end

    end

    methods (Static, Access = private)

        function deleteIfExists(path)

            paths = [path; path + ".1"; path + ".2"; path + ".3"];

            for item = paths'
                if isfile(item)
                    delete(item);
                end
            end

        end

    end

end
