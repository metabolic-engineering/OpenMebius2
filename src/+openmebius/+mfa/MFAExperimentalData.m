classdef MFAExperimentalData
    % MFAEXPERIMENTALDATA
    % Immutable experimental MDV values and their fragment metadata.

    properties (SetAccess = private)
        ExperimentalMDV (:, :) double
        FragmentLabels (:, 1) string
        % One column when shared by all experiments, else one per experiment.
        FragmentMask (:, :) logical
        % Values belonging to fragments that failed the MDV quality check.
        InvalidMask (:, :) logical
        ExperimentNames (:, 1) string
        FragmentCount (1, 1) double
        ExperimentCount (1, 1) double
    end

    methods

        function obj = MFAExperimentalData(options)

            arguments
                options.ExperimentalMDV (:, :) double
                options.FragmentLabels
                options.FragmentMask
                options.InvalidMask (:, :) logical
                options.ExperimentNames (:, 1) string = strings(0, 1)
            end

            fragmentLabels = string(options.FragmentLabels(:));
            if ~isfield(options, "InvalidMask")
                options.InvalidMask = false(size(options.ExperimentalMDV));
            end

            [fragmentCount, experimentCount] = ...
                size(options.ExperimentalMDV);
            fragmentMask = openmebius.mfa.MFAExperimentalData ...
                .expandMask( ...
                logical(options.FragmentMask), ...
                fragmentCount, ...
                experimentCount);

            if numel(fragmentLabels) ~= fragmentCount || ...
                    ~isequal(size(fragmentMask), ...
                    size(options.ExperimentalMDV)) || ...
                    ~isequal(size(options.InvalidMask), ...
                    size(options.ExperimentalMDV))
                error( ...
                    "OpenMebius2:MFAExperimentalData:" + ...
                    "FragmentDimensionMismatch", ...
                    "Fragment labels and mask must match the " + ...
                    "experimental MDV row count.");
            end

            if experimentCount > 0 && ...
                    all(fragmentMask == fragmentMask(:, 1), "all")
                fragmentMask = fragmentMask(:, 1);
            end

            obj.ExperimentalMDV = options.ExperimentalMDV;
            obj.FragmentLabels = fragmentLabels;
            obj.FragmentMask = fragmentMask;
            obj.FragmentCount = fragmentCount;
            obj.ExperimentCount = experimentCount;
            obj.InvalidMask = options.InvalidMask;
            obj.ExperimentNames = options.ExperimentNames;

        end % constructor

        function arrangedMDV = arrangeMDV(obj, linearizedMDV, options)

            arguments
                obj (1, 1) openmebius.mfa.MFAExperimentalData
                linearizedMDV (:, :) double
                options.ExperimentCount (1, 1) double = ...
                    obj.ExperimentCount
            end

            experimentCount = options.ExperimentCount;

            if ~isfinite(experimentCount) || ...
                    experimentCount < 0 || ...
                    fix(experimentCount) ~= experimentCount
                error( ...
                    "OpenMebius2:MFAExperimentalData:" + ...
                    "InvalidExperimentCount", ...
                    "The experiment count must be a nonnegative " + ...
                    "integer.");
            end

            requiredValueCount = obj.FragmentCount * experimentCount;

            if numel(linearizedMDV) < requiredValueCount
                error( ...
                    "OpenMebius2:MFAExperimentalData:" + ...
                    "InsufficientMDVValues", ...
                    "The linearized MDV does not contain enough values " + ...
                    "for the requested experiments.");
            end

            arrangedMDV = reshape( ...
                linearizedMDV(1:requiredValueCount), ...
                obj.FragmentCount, ...
                experimentCount);

        end % arrangeMDV

        function mask = maskFor(obj, experimentCount)
            % MASKFOR Return one mask column per evaluated experiment.
            % Hypothetical experiments appended to the measured ones use
            % every fragment that is selected in at least one experiment.

            arguments
                obj (1, 1) openmebius.mfa.MFAExperimentalData
                experimentCount (1, 1) double ...
                    {mustBeInteger, mustBeNonnegative}
            end

            measured = openmebius.mfa.MFAExperimentalData.expandMask( ...
                obj.FragmentMask, ...
                obj.FragmentCount, ...
                obj.ExperimentCount);
            appendedCount = max(0, experimentCount - obj.ExperimentCount);
            mask = [ ...
                measured(:, 1:min(experimentCount, obj.ExperimentCount)), ...
                repmat(any(obj.FragmentMask, 2), 1, appendedCount)];

        end % maskFor

    end % methods

    methods (Static)

        function mask = expandMask(mask, fragmentCount, experimentCount)
            % EXPANDMASK Repeat a shared mask for every experiment. The
            % caller validates the size of an experiment-specific mask.

            if isvector(mask) && numel(mask) == fragmentCount
                mask = repmat(mask(:), 1, experimentCount);
            end

        end % expandMask

    end % methods (Static)

end % classdef
