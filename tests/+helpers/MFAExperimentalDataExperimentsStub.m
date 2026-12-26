classdef MFAExperimentalDataExperimentsStub

    properties
        ExperimentNames (:, 1) string
        MDVTables (:, 1) cell
        MDVErrors (:, 1) cell
    end

    methods

        function obj = MFAExperimentalDataExperimentsStub( ...
                experimentNames, mdvTables)

            obj.ExperimentNames = string(experimentNames(:));
            obj.MDVTables = mdvTables(:);
            obj.MDVErrors = cellfun( ...
                @(value) false(1, width(value)), ...
                obj.MDVTables, UniformOutput = false);

        end

        function [value, errors] = getMDVBiomassTable(obj, experimentName)

            index = find( ...
                obj.ExperimentNames == string(experimentName), ...
                1, ...
                "first");

            if isempty(index)
                error("Unknown experiment.");
            end

            value = obj.MDVTables{index};
            errors = obj.MDVErrors{index};

        end

    end

end
