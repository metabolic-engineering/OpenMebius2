classdef TracerInputValidator
    % TRACERINPUTVALIDATOR Validate explicit tracer definitions and mixtures.
    methods (Static)
        function validateRatios(ratios, count)
            if ~isnumeric(ratios) || ~isreal(ratios) || numel(ratios) ~= count || ...
                    count == 0 || any(~isfinite(ratios(:))) || ...
                    any(ratios(:) < 0 | ratios(:) > 1) || abs(sum(ratios(:)) - 1) > 1e-9
                error("OpenMebius2:TracerInput:InvalidRatios", ...
                    "Ratios must be between 0 and 1, match the selected entries, and sum to 1.");
            end
        end

        function validateMixture(labels, ratios, available)
            labels = string(labels(:));
            if any(ismissing(labels)) || numel(unique(labels)) ~= numel(labels) || ...
                    any(~ismember(labels, string(available)))
                error("OpenMebius2:TracerInput:InvalidLabels", ...
                    "Select distinct tracers with the same atom count as the substrate.");
            end
            openmebius.domain.experiment.TracerInputValidator.validateRatios(ratios, numel(labels));
        end

        function validateDefinition(name, atomCount, patterns, ratios)
            if ismissing(name) || strlength(strtrim(name)) == 0 || ...
                    contains(name, ["~", ";", newline, char(13)])
                error("OpenMebius2:TracerInput:InvalidName", ...
                    "A tracer name must be nonempty and cannot contain '~', ';', or line breaks.");
            end
            validateattributes(atomCount, {'double'}, {'scalar','integer','positive','finite'});
            patterns = string(patterns(:));
            if isempty(patterns) || any(ismissing(patterns)) || ...
                    any(strlength(patterns) ~= atomCount + 1) || ...
                    any(cellfun(@isempty, regexp(cellstr(patterns), '^#[01]+$', 'once'))) || ...
                    numel(unique(patterns)) ~= numel(patterns)
                error("OpenMebius2:TracerInput:InvalidPatterns", ...
                    "Use distinct '#' patterns with exactly %d binary digits.", atomCount);
            end
            openmebius.domain.experiment.TracerInputValidator.validateRatios(ratios, numel(patterns));
        end
    end
end
