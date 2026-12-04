classdef InputPrompterTest < matlab.unittest.TestCase
    methods (TestMethodSetup)
        function setup(~)
            root = fileparts(fileparts(mfilename('fullpath')));
            addpath(fullfile(root,'src'), fullfile(root,'tests'));
        end
    end
    methods (Test)
        function numericInputRejectsExpressionsAndInvalidRanges(testCase)
            transcript = fixtures.ConsoleTranscript(["?","1+2","NaN","Inf","2i","0","2.5","3"]);
            io = transcript.prompter();
            testCase.verifyEqual(io.number("count", 1, Min=1, Integer=true), 3);
            testCase.verifyEqual(transcript.Position, 8);
            testCase.verifyTrue(any(contains(transcript.Output,"Expressions are not evaluated")));
        end
        function defaultsAndDistinctSelections(testCase)
            transcript = fixtures.ConsoleTranscript(["","1,1","5","1i","2,1","all"]);
            io = transcript.prompter();
            testCase.verifyEqual(io.text("name","default"), "default");
            testCase.verifyEqual(io.select("experiments",["A","B"]), [2,1]);
            testCase.verifyEqual(io.select("experiments",["A","B"]), [1,2]);
        end
        function ratiosRequireMatchingCountAndUnitSum(testCase)
            transcript = fixtures.ConsoleTranscript(["0.8,0.8","NaN,1","-1,2","1","0.75,0.25"]);
            io = transcript.prompter();
            testCase.verifyEqual(io.ratios(2,[0.5,0.5]), [0.75;0.25]);
            testCase.verifyEqual(transcript.Position,5);
        end
        function cancelExitAndEndOfInputHaveSeparateSignals(testCase)
            transcript = fixtures.ConsoleTranscript([":back",":quit"]);
            io = transcript.prompter();
            testCase.verifyError(@() io.text("name"), 'OpenMebius2:CUI:Back');
            testCase.verifyError(@() io.text("name"), 'OpenMebius2:CUI:Quit');
            testCase.verifyError(@() io.text("name"), 'OpenMebius2:CUI:Quit');
            testCase.verifyTrue(transcript.Exhausted);
        end
    end
end
