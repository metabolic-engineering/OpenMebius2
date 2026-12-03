classdef NotificationMessageTest < matlab.unittest.TestCase

    methods (TestMethodSetup)

        function addSourcePath(~)

            root = fileparts(fileparts(mfilename("fullpath")));
            addpath(fullfile(root, "src"));

        end

    end

    methods (Test)

        function generatedIdsStayDistinctAcrossRandomSeedResets(testCase)

            originalState = rng;
            restoreState = onCleanup(@() rng(originalState));
            ids = strings(100, 1);

            for index = 1:numel(ids)
                rng(42);
                message = openmebius.core.notification.Message( ...
                    "Progress", "info");
                ids(index) = message.EventId;
            end

            testCase.verifyTrue(all(strlength(ids) > 0));
            testCase.verifyNumElements(unique(ids), numel(ids));

        end

        function generatingIdDoesNotChangeAnalysisRandomStream(testCase)

            before = rng;
            openmebius.core.notification.Message("Progress", "info");

            testCase.verifyEqual(rng, before);

        end

        function explicitIdIsPreservedAndTrimmed(testCase)

            message = openmebius.core.notification.Message( ...
                "Progress", "info", EventId = "  event-1  ");

            testCase.verifyEqual(message.EventId, "event-1");

        end

        function blankIdIsGenerated(testCase)

            message = openmebius.core.notification.Message( ...
                "Progress", "info", EventId = "   ");

            testCase.verifyGreaterThan(strlength(message.EventId), 0);

        end

        function emitterDeliversDistinctEventsAndDeduplicatesReplays(testCase)

            dispatcher = openmebius.infrastructure.notification ...
                .NotificationDispatcher();
            sink = helpers.NotificationSinkSpy("file");
            dispatcher.addSink(sink);
            emitter = openmebius.application.notification ...
                .NotificationEmitter(Publisher = dispatcher.reporter());

            first = emitter.report("info", "Progress");
            second = emitter.report("info", "Progress");
            emitter.publish(first);

            testCase.verifyNotEqual(first.EventId, second.EventId);
            testCase.verifyEqual(sink.count(), 2);

        end

    end

end
