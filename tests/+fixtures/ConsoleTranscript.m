classdef ConsoleTranscript < handle
    % CONSOLETRANSCRIPT Deterministic text input and captured console output.
    properties (SetAccess = private)
        Answers string
        Position = 0
        Output string = strings(0,1)
        Prompts string = strings(0,1)
        Exhausted = false
    end
    methods
        function obj = ConsoleTranscript(answers)
            obj.Answers = answers(:);
        end
        function answer = read(obj, prompt)
            obj.Prompts(end+1,1) = prompt;
            if obj.Position == numel(obj.Answers)
                obj.Exhausted = true;
                answer = string(missing);
                return
            end
            obj.Position = obj.Position + 1;
            answer = obj.Answers(obj.Position);
        end
        function write(obj, text)
            obj.Output(end+1,1) = text;
        end
        function io = prompter(obj)
            io = openmebius.presentation.cli.InputPrompter( ...
                @(prompt) obj.read(prompt), @(text) obj.write(text));
        end
    end
end
