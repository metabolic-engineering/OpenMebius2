classdef NotificationDispatcherTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addPaths(~)

            root = fileparts(fileparts(mfilename("fullpath")));
            addpath(fullfile(root, "src"));
            addpath(fullfile(root, "tests"));

        end

    end

    methods (Test)

        function routesOnceByCentralPolicy(testCase)

            policy = openmebius.infrastructure.notification ...
                .RoutingPolicy(Mode = "desktop");
            dispatcher = openmebius.infrastructure.notification ...
                .NotificationDispatcher(Policy = policy);
            names = ["file", "console", "ui-log", "ui-alert", "slack"];
            sinks = cell(size(names));

            for sinkIndex = 1:numel(names)
                sinks{sinkIndex} = helpers.NotificationSinkSpy( ...
                    names(sinkIndex));
                dispatcher.addSink(sinks{sinkIndex});
            end

            message = openmebius.core.notification.Message( ...
                "Batch failed.", ...
                "error", ...
                EventId = "event-1", ...
                Code = "batch.failed", ...
                Attention = "action-required");
            dispatcher.publish(message);
            dispatcher.publish(message);

            expectedCounts = [1, 1, 1, 0, 1];

            for sinkIndex = 1:numel(sinks)
                testCase.verifyEqual( ...
                    sinks{sinkIndex}.count(), ...
                    expectedCounts(sinkIndex), ...
                    names(sinkIndex));
            end

        end

        function warningsAndErrorsUseUiLogWithoutUiAlert(testCase)

            policy = openmebius.infrastructure.notification ...
                .RoutingPolicy(Mode = "desktop");

            for level = ["warning", "error", "fatal"]
                message = openmebius.core.notification.Message( ...
                    "Check the input.", ...
                    level, ...
                    EventId = "message-only-" + level, ...
                    Attention = "action-required");

                testCase.verifyTrue( ...
                    policy.shouldRoute(message, "ui-log"), level);
                testCase.verifyFalse( ...
                    policy.shouldRoute(message, "ui-alert"), level);
            end

        end

        function deployedDesktopAvoidsConsoleRouting(testCase)

            policy = openmebius.infrastructure.notification ...
                .RoutingPolicy( ...
                Mode = "desktop", ...
                ConsoleEnabled = false);
            warningMessage = openmebius.core.notification.Message( ...
                "Check the input.", ...
                "warning", ...
                EventId = "deployed-warning");

            testCase.verifyFalse( ...
                policy.shouldRoute(warningMessage, "console"));
            testCase.verifyTrue( ...
                policy.shouldRoute(warningMessage, "ui-log"));
            testCase.verifyTrue( ...
                policy.shouldRoute(warningMessage, "file"));

        end

        function passiveInfoOnlyGoesToFileByDefault(testCase)

            dispatcher = openmebius.infrastructure.notification ...
                .NotificationDispatcher();
            fileSink = helpers.NotificationSinkSpy("file");
            logSink = helpers.NotificationSinkSpy("ui-log");
            alertSink = helpers.NotificationSinkSpy("ui-alert");
            consoleSink = helpers.NotificationSinkSpy("console");
            slackSink = helpers.NotificationSinkSpy("slack");
            dispatcher.addSink(fileSink);
            dispatcher.addSink(logSink);
            dispatcher.addSink(alertSink);
            dispatcher.addSink(consoleSink);
            dispatcher.addSink(slackSink);

            dispatcher.publish(openmebius.core.notification.Message( ...
                "Loaded.", "info", EventId = "event-2"));

            testCase.verifyEqual(fileSink.count(), 1);
            testCase.verifyEqual(logSink.count(), 0);
            testCase.verifyEqual(alertSink.count(), 0);
            testCase.verifyEqual(consoleSink.count(), 0);
            testCase.verifyEqual(slackSink.count(), 0);

        end

        function desktopShowsOutcomesAndNoticesButSkipsProgress(testCase)

            import openmebius.core.notification.Message
            import openmebius.infrastructure.notification.RoutingPolicy

            policy = RoutingPolicy();
            for level = ["success", "notice", "warning", "error", "fatal"]
                testCase.verifyTrue(policy.shouldRoute( ...
                    Message("Outcome", level), "ui-log"), level);
            end

            progress = Message("1/5", "notice", Kind = "progress");
            testCase.verifyFalse(policy.shouldRoute(progress, "ui-log"));
            testCase.verifyTrue(policy.shouldRoute(progress, "file"));
            testCase.verifyFalse(policy.shouldRoute( ...
                Message("Details", "warning", Audience = "developer"), "ui-log"));

            verbose = RoutingPolicy(DeveloperMode = true);
            testCase.verifyTrue(verbose.shouldRoute( ...
                Message("Reloaded", "info"), "ui-log"));

        end

        function uiShowsBatchAndSummaryInfoWithoutChangingLevel(testCase)

            import openmebius.core.notification.Message
            import openmebius.infrastructure.notification.RoutingPolicy
            import openmebius.presentation.notification.Notification

            policy = RoutingPolicy();
            summary = Notification.summary("Project saved.");
            testCase.verifyEqual(summary.Level, "info");
            testCase.verifyTrue(policy.shouldRoute(summary.toMessage(), "ui-log"));
            for code = ["batch.status", "batch.completed", "batch.canceled", ...
                    "analysis.phase", "analysis.fit"]
                event = Message("Batch", "info", Code = code);
                testCase.verifyTrue(policy.shouldRoute(event, "ui-log"), code);
                testCase.verifyTrue(policy.shouldRoute(event, "file"), code);
            end
            directory = Message("Path", "info", Code = "analysis.directory");
            testCase.verifyFalse(policy.shouldRoute(directory, "ui-log"));
            testCase.verifyTrue(policy.shouldRoute(directory, "file"));
            policy.UiLogMinimumLevel = "warning";
            testCase.verifyFalse(policy.shouldRoute(summary.toMessage(), "ui-log"));

        end

        function developerDiagnosticsStayInFileOnDesktop(testCase)

            import openmebius.core.notification.Message
            import openmebius.infrastructure.notification.RoutingPolicy

            diagnostic = Message("Invalid row", "error", ...
                Audience = "developer", Kind = "diagnostic");
            policy = RoutingPolicy();
            testCase.verifyTrue(policy.shouldRoute(diagnostic, "file"));
            testCase.verifyFalse(policy.shouldRoute(diagnostic, "ui-log"));
            testCase.verifyFalse(policy.shouldRoute(diagnostic, "console"));
            testCase.verifyTrue(policy.shouldRoute( ...
                Message("Invalid row", "error"), "console"));

            policy.DeveloperMode = true;
            testCase.verifyTrue(policy.shouldRoute(diagnostic, "console"));
            testCase.verifyTrue(policy.shouldRoute(diagnostic, "ui-log"));
            cli = RoutingPolicy(Mode = "cli");
            testCase.verifyTrue(cli.shouldRoute(diagnostic, "console"));

        end

        function debugMessageIsHiddenFromNormalUiLog(testCase)

            dispatcher = openmebius.infrastructure.notification ...
                .NotificationDispatcher();
            fileSink = helpers.NotificationSinkSpy("file");
            logSink = helpers.NotificationSinkSpy("ui-log");
            dispatcher.addSink(fileSink);
            dispatcher.addSink(logSink);

            dispatcher.publish(openmebius.core.notification.Message( ...
                "Hit-and-Run: saved 10/3000", ...
                "debug", ...
                EventId = "hit-and-run-progress"));

            testCase.verifyEqual(fileSink.count(), 1);
            testCase.verifyEqual(logSink.count(), 0);

        end

        function sinkFailureIsIsolated(testCase)

            emergency = strings(0, 1);
            dispatcher = openmebius.infrastructure.notification ...
                .NotificationDispatcher( ...
                EmergencyWriter = @recordEmergency);
            failing = helpers.NotificationSinkSpy( ...
                "file", ThrowOnWrite = true);
            surviving = helpers.NotificationSinkSpy("ui-log");
            dispatcher.addSink(failing);
            dispatcher.addSink(surviving);

            dispatcher.publish(openmebius.core.notification.Message( ...
                "Message", "notice", EventId = "event-3"));
            dispatcher.publish(openmebius.core.notification.Message( ...
                "Second message", "notice", EventId = "event-4"));

            testCase.verifyEqual(failing.attemptCount(), 1);
            testCase.verifyEqual(surviving.count(), 2);
            testCase.verifyNumElements(emergency, 1);
            testCase.verifyTrue(contains(emergency, "sink failed"));

            function recordEmergency(text)
                emergency(end + 1, 1) = string(text);
            end

        end

        function emitterCreatesEnrichedTypedMessage(testCase)

            received = [];
            timestamp = datetime(2026, 7, 21, 10, 11, 12);
            emitter = openmebius.application.notification ...
                .NotificationEmitter( ...
                Publisher = @record, ...
                Clock = @() timestamp, ...
                Source = "UnitTest");

            message = emitter.report( ...
                "warn", ...
                "Check input.", ...
                Code = "input.invalid", ...
                Attention = "action-required", ...
                CorrelationId = "run-1");

            testCase.verifyClass( ...
                received, "openmebius.core.notification.Message");
            testCase.verifyEqual(received, message);
            testCase.verifyEqual(message.Level, "warning");
            testCase.verifyEqual(message.Code, "input.invalid");
            testCase.verifyEqual(message.Source, "UnitTest");
            testCase.verifyEqual(message.CorrelationId, "run-1");
            testCase.verifyEqual(message.Timestamp, timestamp);

            function record(value)
                received = value;
            end

        end

    end

end
