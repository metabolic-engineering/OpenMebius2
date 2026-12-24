classdef InputPrompter
    % INPUTPROMPTER Text-only input with defaults, help, and cancel/exit signals.
    properties (Access = private)
        Reader function_handle
        Writer function_handle
    end
    methods
        function obj = InputPrompter(reader, writer)
            obj.Reader = reader;
            obj.Writer = writer;
        end

        function write(obj, value)
            if istable(value)
                value = formattedDisplayText(value);
            end
            obj.Writer(string(value));
        end

        function value = text(obj, title, default, help, options)
            arguments
                obj
                title (1,1) string
                default (1,1) string = ""
                help (1,1) string = ""
                options.Required (1,1) logical = true
            end
            while true
                suffix = "";
                if default ~= ""
                    suffix = " [" + default + "]";
                end
                value = obj.Reader(title + suffix + ": ");
                if isempty(value) && ~ischar(value) && ~isstring(value)
                    error("OpenMebius2:CUI:Quit", "End of input.");
                end
                value = strip(string(value));
                if ~isscalar(value) || ismissing(value) || value == ":quit"
                    error("OpenMebius2:CUI:Quit", "Session ended.");
                elseif value == ":back"
                    error("OpenMebius2:CUI:Back", "Form canceled.");
                elseif value == "?"
                    obj.write(help + newline + "Enter: default / :back: return to menu / :quit: save and exit");
                    continue
                elseif value == ""
                    value = default;
                end
                if options.Required && value == ""
                    obj.write("Please enter a value.");
                else
                    return
                end
            end
        end

        function value = number(obj, title, default, options)
            arguments
                obj
                title (1,1) string
                default double = []
                options.Min (1,1) double = -Inf
                options.Max (1,1) double = Inf
                options.Integer (1,1) logical = false
                options.StrictMin (1,1) logical = false
            end
            defaultText = "";
            if isscalar(default) && isfinite(default)
                defaultText = compose('%.17g', default);
            end
            while true
                value = str2double(obj.text(title, defaultText, ...
                    "Enter a finite number. Expressions are not evaluated. Range: " + ...
                    options.Min + " .. " + options.Max));
                if isscalar(value) && isreal(value) && isfinite(value) && ...
                        value >= options.Min && value <= options.Max && ...
                        (~options.StrictMin || value > options.Min) && ...
                        (~options.Integer || value == fix(value))
                    return
                end
                obj.write("Invalid input. Enter a number within the allowed range.");
            end
        end

        function choice = choose(obj, title, labels, options)
            arguments
                obj
                title (1,1) string
                labels string
                options.Default (1,1) double = 1
                options.ZeroLabel (1,1) string = "Back"
            end
            obj.write(title);
            for i = 1:numel(labels)
                obj.write(string(i) + ") " + labels(i));
            end
            obj.write("0) " + options.ZeroLabel);
            choice = obj.number("Selection number", options.Default, ...
                Min = 0, Max = numel(labels), Integer = true);
        end

        function indices = select(obj, title, labels, default)
            arguments
                obj
                title (1,1) string
                labels string
                default (1,1) string = "all"
            end
            obj.write(title);
            for i = 1:numel(labels)
                obj.write(string(i) + ") " + labels(i));
            end
            while true
                value = obj.text("Numbers (comma-separated / all)", default, ...
                    "Example: 1,3. all selects everything.");
                if value == "all"
                    indices = 1:numel(labels);
                else
                    indices = str2double(strip(split(value, ','))).';
                end
                if ~isempty(indices) && isreal(indices) && all(isfinite(indices)) && ...
                        all(indices >= 1 & indices <= numel(labels) & indices == fix(indices)) && ...
                        numel(unique(indices)) == numel(indices)
                    return
                end
                obj.write("Specify candidate numbers without duplicates.");
            end
        end

        function ratios = ratios(obj, count, defaults)
            while true
                text = obj.text("Ratios (in selection order, comma-separated, summing to 1)", ...
                    join(compose('%.17g', defaults(:)), ','), ...
                    "Each value is between 0 and 1 and the total is 1. No automatic normalization is applied.");
                ratios = str2double(strip(split(text, ',')));
                try
                    openmebius.domain.experiment.TracerInputValidator.validateRatios(ratios, count);
                    return
                catch exception
                    obj.write(string(exception.message));
                end
            end
        end

        function yes = confirm(obj, title, default)
            token = "n";
            if default
                token = "y";
            end
            while true
                answer = lower(obj.text(title + " (y/n)", token, "y: yes / n: no"));
                if ismember(answer, ["y","yes","n","no"])
                    yes = ismember(answer, ["y","yes"]);
                    return
                end
                obj.write("Enter y or n.");
            end
        end

        function path = path(obj, title, default)
            path = obj.text(title, default, "Paths containing spaces can be entered as is.");
            if startsWith(path, '"') && endsWith(path, '"') && strlength(path) >= 2
                path = extractBetween(path, 2, strlength(path)-1);
            end
            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath(path);
        end
    end
end
