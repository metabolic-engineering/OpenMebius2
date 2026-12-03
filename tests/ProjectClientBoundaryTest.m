classdef ProjectClientBoundaryTest < matlab.unittest.TestCase
    methods (Test)
        function publicApiAndSharedCompositionDoNotDependOnViews(testCase)
            root = fileparts(fileparts(mfilename('fullpath')));
            files = dir(fullfile(root, 'src', '+openmebius', '+api', '*.m'));
            paths = string(fullfile({files.folder}, {files.name}));
            paths(end + 1) = fullfile(root, 'src', '+openmebius', ...
                '+bootstrap', 'ApplicationCompositionRoot.m');
            forbidden = ["openmebius.presentation", "MainAppCompositionRoot", ...
                "uifigure(", "uigetfile(", "uiputfile(", "input("];
            for path = paths
                source = string(fileread(path));
                for token = forbidden
                    testCase.verifyFalse(contains(source, token), path + ": " + token);
                end
            end
        end
    end
end
