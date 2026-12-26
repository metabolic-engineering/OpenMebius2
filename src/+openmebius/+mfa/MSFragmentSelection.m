classdef MSFragmentSelection
    % MSFRAGMENTSELECTION
    % Typed model-default or custom MS fragment selection.

    properties (SetAccess = private)
        Mode (1, 1) openmebius.mfa.MSFragmentSelectionMode
        Fragments (:, 1) string
        % One column per experiment, or one column shared by all of them.
        SelectedMask (:, :) logical
        ExperimentNames (:, 1) string
    end

    methods

        function obj = MSFragmentSelection(options)

            arguments
                options.Mode (1, 1) openmebius.mfa ...
                    .MSFragmentSelectionMode = openmebius.mfa ...
                    .MSFragmentSelectionMode.ModelSelection
                options.Fragments (:, 1) string = strings(0, 1)
                options.SelectedMask (:, :) logical = false(0, 1)
                options.ExperimentNames (:, 1) string = strings(0, 1)
            end

            obj.Mode = options.Mode;
            obj.Fragments = options.Fragments;
            obj.SelectedMask = options.SelectedMask;
            obj.ExperimentNames = options.ExperimentNames;

        end

    end

end
