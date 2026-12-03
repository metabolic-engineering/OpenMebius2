classdef MatlabLiteralTest < matlab.unittest.TestCase
    methods (TestMethodSetup)
        function setup(~)
            addpath(fullfile(fileparts(fileparts(mfilename('fullpath'))),'src'));
        end
    end
    methods (Test)
        function textIsDataEvenWithQuotesAndLineBreaks(testCase)
            original = ["日本語 'quoted' C:\data path"; ...
                "'); error('Injected'); %"; string(newline)+"line"; string(missing)];
            encoded = openmebius.infrastructure.project.MatlabLiteral.encode(original);
            restored = eval(encoded);
            testCase.verifyEqual(restored, original);
            original = char([65,10,39,66]);
            encoded = openmebius.infrastructure.project.MatlabLiteral.encode(original);
            testCase.verifyEqual(eval(encoded),original);
        end
        function completeConfigurationRoundTripsWithShapesAndTypes(testCase)
            original = openmebius.api.ProjectClient.defaultBatchConfig();
            encoded = openmebius.infrastructure.project.MatlabLiteral.encode(original);
            testCase.verifyEqual(eval(encoded), original);
            lines = openmebius.infrastructure.project.MatlabLiteral.assignments("restored", original);
            eval(join(lines,newline));
            testCase.verifyEqual(restored, original);
        end
        function tablesRetainRowNamesAndExactNumbers(testCase)
            original = table([pi;eps], ["[1]Glc~1";"Δ"], {"x";"y"}, ...
                RowNames=["test 'quote'","日本語"], VariableNames=["Mu","Label","Cell"]);
            encoded = openmebius.infrastructure.project.MatlabLiteral.encode(original);
            testCase.verifyEqual(eval(encoded), original);
        end
    end
end
