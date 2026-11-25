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
                    obj.write(help + newline + "Enter: 既定値 / :back: メニューへ / :quit: 保存して終了");
                    continue
                elseif value == ""
                    value = default;
                end
                if options.Required && value == ""
                    obj.write("値を入力してください。");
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
                    "有限の数値を入力してください。式は実行されません。範囲: " + ...
                    options.Min + " .. " + options.Max));
                if isscalar(value) && isreal(value) && isfinite(value) && ...
                        value >= options.Min && value <= options.Max && ...
                        (~options.StrictMin || value > options.Min) && ...
                        (~options.Integer || value == fix(value))
                    return
                end
                obj.write("入力が不正です。指定範囲の数値を入力してください。");
            end
        end

        function choice = choose(obj, title, labels, options)
            arguments
                obj
                title (1,1) string
                labels string
                options.Default (1,1) double = 1
                options.ZeroLabel (1,1) string = "戻る"
            end
            obj.write(title);
            for i = 1:numel(labels)
                obj.write(string(i) + ") " + labels(i));
            end
            obj.write("0) " + options.ZeroLabel);
            choice = obj.number("選択番号", options.Default, ...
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
                value = obj.text("番号（カンマ区切り / all）", default, ...
                    "例: 1,3。all はすべて選択します。");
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
                obj.write("重複のない候補番号を指定してください。");
            end
        end

        function ratios = ratios(obj, count, defaults)
            while true
                text = obj.text("割合（選択順、カンマ区切り、合計1）", ...
                    join(compose('%.17g', defaults(:)), ','), ...
                    "各値は0〜1、合計は1です。自動的な正規化は行いません。");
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
                answer = lower(obj.text(title + " (y/n)", token, "y: はい / n: いいえ"));
                if ismember(answer, ["y","yes","n","no"])
                    yes = ismember(answer, ["y","yes"]);
                    return
                end
                obj.write("y または n を入力してください。");
            end
        end

        function path = path(obj, title, default)
            path = obj.text(title, default, "パスは空白を含んでもそのまま入力できます。");
            if startsWith(path, '"') && endsWith(path, '"') && strlength(path) >= 2
                path = extractBetween(path, 2, strlength(path)-1);
            end
            path = string(java.io.File(char(path)).getCanonicalPath());
        end
    end
end
