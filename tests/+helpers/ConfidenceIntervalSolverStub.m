classdef ConfidenceIntervalSolverStub < handle

    properties (SetAccess = private)
        CallCount (1, 1) double = 0
        TrialIterationFunction = []
        LastSettings = []
    end

    methods

        function result = solve( ...
                obj, experimentalMDV, fluxCount, settings, ...
                iterationFunction, ~, varargin)

            obj.CallCount = obj.CallCount + 1;
            obj.LastSettings = settings;
            sample = iterationFunction(experimentalMDV);
            fluxes = zeros(fluxCount, 1);

            if isa(sample, 'openmebius.mfa.MFAIterationResult') && ...
                    numel(sample.Flux) == fluxCount
                % A failed sample keeps its NaN flux, as in the solver.
                fluxes = sample.Flux(:);
            end

            for index = 1:numel(varargin) - 1
                name = varargin{index};

                if (ischar(name) || isstring(name)) && ...
                        isscalar(string(name))
                    switch string(name)
                        case "TrialIterationFunction"
                            obj.TrialIterationFunction = ...
                                varargin{index + 1};
                        case "ProgressReporter"
                            varargin{index + 1}(1, 1);
                    end
                end

            end

            result = ...
                openmebius.mfa.MonteCarloConfidenceIntervalResult( ...
                LowerBounds = zeros(fluxCount, 1), ...
                UpperBounds = ones(fluxCount, 1), ...
                PerturbedMDVs = reshape( ...
                experimentalMDV, ...
                size(experimentalMDV, 1), ...
                size(experimentalMDV, 2), ...
                1), ...
                Fluxes = fluxes, ...
                IterationCount = 1, ...
                ElapsedTime = 2);

        end

        function result = invokeTrialIteration( ...
                obj, mdv, sampleIndex, trialIndex)

            if isempty(obj.TrialIterationFunction)
                error("TrialIterationFunction was not supplied.");
            end

            result = obj.TrialIterationFunction( ...
                mdv, sampleIndex, trialIndex);

        end

    end

end
