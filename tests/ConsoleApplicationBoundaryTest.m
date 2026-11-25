classdef ConsoleApplicationBoundaryTest < matlab.unittest.TestCase
    methods (Test)
        function consoleCoordinatesOnlyPublicApi(testCase)
            root = fileparts(fileparts(mfilename('fullpath')));
            source = string(fileread(fullfile(root,'src/+openmebius/+presentation/+cli/ConsoleApplication.m')));
            forbidden = ["openmebius.application","openmebius.bootstrap", ...
                "openmebius.infrastructure","uifigure(","uigetfile(","uiputfile(","eval("];
            for token = forbidden
                testCase.verifyFalse(contains(source,token),token);
            end
            testCase.verifySubstring(source,"openmebius.api.ProjectClient");
        end
    end
end
