classdef MFAIterationReporter
    % MFAITERATIONREPORTER Reports settings and results for one MFA fit.

    properties (SetAccess = private)
        MessageReporter (1, 1) function_handle = @(~, ~) []
    end

    methods

        function obj = MFAIterationReporter(options)

            arguments
                options.MessageReporter (1, 1) function_handle = ...
                    @(~, ~) []
            end

            obj.MessageReporter = options.MessageReporter;

        end % constructor

        function callback = callback(obj)

            callback = @(level, message) obj.report(level, message);

        end % callback

        function report(obj, level, message)

            obj.MessageReporter(level, message);

        end % report

        function reportSettings(obj, settings)

            arguments
                obj (1, 1) openmebius.mfa.MFAIterationReporter
                settings (1, 1) openmebius.mfa.MFAIterationSettings
            end

            if settings.OptimizationMethod.usesHybridGA() && ...
                    settings.SolverOptions.Algorithm ~= "brace" && ~startsWith(settings.SolverOptions.Algorithm,"inst-")
                obj.report( ...
                    "info", ...
                    "Hybrid GA disabled. Using FMINCON.");
            end

            for iWarning = 1:numel(settings.OptionWarnings)
                obj.report("warning", settings.OptionWarnings(iWarning));
            end

        end % reportSettings

        function reportResult(obj, iterationResult, analysisMode, options)

            arguments
                obj (1, 1) openmebius.mfa.MFAIterationReporter
                iterationResult (1, 1) ...
                    openmebius.mfa.MFAIterationResult
                analysisMode (1, 1) openmebius.mfa.MFAAnalysisMode
                options.ElapsedSeconds (1, 1) double = NaN
            end

            subject = "MFA fit";

            if analysisMode.isInstationary()
                subject = "INST-MFA fit";
            end

            fval = iterationResult.ObjectiveValue;

            if iterationResult.IsError || ~isfinite(fval)
                message = subject + " failed.";

                if strlength(iterationResult.ErrorMessage) > 0
                    message = message + " " + ...
                        iterationResult.ErrorMessage;
                end

                obj.report("error", message);
                return
            end

            message = subject + " RSS " + compose("%.8g", fval);
            if isfinite(options.ElapsedSeconds)
                message = message + compose(" (%.2f s)", options.ElapsedSeconds);
            end

            obj.report("info", message);

        end % reportResult

    end % methods

end % classdef
