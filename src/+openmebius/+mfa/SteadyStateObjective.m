classdef SteadyStateObjective
    % STEADYSTATEOBJECTIVE
    % Evaluates steady-state MDV and free-efflux residuals.

    properties (Constant)
        MDVValidityTolerance = 1e-3
    end

    properties (SetAccess = private)
        Problem
        RightHandSide (:, 1) double
        Model
        SubstrateEMUs cell
        ExperimentalMDV (:, :) double
        FragmentMask (:, :) logical % fragment rows x experiments
        EffluxPenalty (1, 1) openmebius.mfa.EffluxPenalty
        MeasurementStandardDeviation (1, 1) double
        MDVPredictor (1, 1) openmebius.mfa.SteadyStateMDVPredictor
    end

    methods

        function obj = SteadyStateObjective(options)

            arguments
                options.Problem (1, 1) openmebius.mfa.MFAProblem
                options.RightHandSide (:, 1) double
                options.Model
                options.SubstrateEMUs cell
                options.ExperimentalMDV (:, :) double
                options.FragmentMask (:, :) logical
                options.EffluxPenalty (1, 1) ...
                    openmebius.mfa.EffluxPenalty = ...
                    openmebius.mfa.EffluxPenalty()
                options.MeasurementStandardDeviation (1, 1) double = 0.01
                options.MDVPredictor (1, 1) ...
                    openmebius.mfa.SteadyStateMDVPredictor = ...
                    openmebius.mfa.SteadyStateMDVPredictor()
            end

            experimentCount = numel(options.SubstrateEMUs);

            if size(options.ExperimentalMDV, 2) ~= experimentCount
                error( ...
                    "OpenMebius2:SteadyStateObjective:ExperimentCountMismatch", ...
                    "Experimental MDV columns must match substrate EMUs.");
            end

            options.FragmentMask = ...
                openmebius.mfa.MFAExperimentalData.expandMask( ...
                options.FragmentMask, ...
                size(options.ExperimentalMDV, 1), ...
                size(options.ExperimentalMDV, 2));

            if ~isequal(size(options.ExperimentalMDV), ...
                    size(options.FragmentMask))
                error( ...
                    "OpenMebius2:SteadyStateObjective:FragmentCountMismatch", ...
                    "The fragment mask must match experimental MDV rows.");
            end

            if ~isfinite(options.MeasurementStandardDeviation) || ...
                    options.MeasurementStandardDeviation <= 0
                error( ...
                    "OpenMebius2:SteadyStateObjective:" + ...
                    "InvalidMeasurementStandardDeviation", ...
                    "The MDV standard deviation must be positive and finite.");
            end

            obj.Problem = options.Problem;
            obj.RightHandSide = options.RightHandSide;
            obj.Model = options.Model;
            obj.SubstrateEMUs = options.SubstrateEMUs(:).';
            obj.ExperimentalMDV = options.ExperimentalMDV;
            obj.FragmentMask = options.FragmentMask;
            obj.EffluxPenalty = options.EffluxPenalty;
            obj.MeasurementStandardDeviation = ...
                options.MeasurementStandardDeviation;
            obj.MDVPredictor = options.MDVPredictor;

            obj.Problem.extractIndependentValues(obj.RightHandSide);

        end % constructor

        function obj = withFluxInequality(obj, row, limit)
            % Value copy for profiling an entire tail of a linear contrast.
            p = obj.Problem;
            obj.Problem = openmebius.mfa.MFAProblem( ...
                Stoichiometry=p.Stoichiometry, RightHandSide=p.RightHandSide, ...
                LowerBounds=p.LowerBounds, UpperBounds=p.UpperBounds, ...
                IndependentMask=p.IndependentMask, BoundaryReactionMask=p.BoundaryReactionMask, ...
                FluxInequalityMatrix=[p.FluxInequalityMatrix; row], ...
                FluxInequalityRightHandSide=[p.FluxInequalityRightHandSide; limit]);
        end

        function rss = evaluate(obj, independentValues)

            arguments
                obj (1, 1) openmebius.mfa.SteadyStateObjective
                independentValues (:, 1) double
            end

            flux = obj.Problem.solveFlux( ...
                independentValues, ...
                BaseRightHandSide = obj.RightHandSide);
            rss = obj.evaluateFlux(flux);

        end % evaluate

        function rss = evaluateFlux(obj, flux)

            arguments
                obj (1, 1) openmebius.mfa.SteadyStateObjective
                flux (:, 1) double
            end

            residual = obj.residuals(flux);
            rss = sum(residual .^ 2);

        end % evaluateFlux

        function [residual, predictedMDV] = residuals(obj, flux)

            predictedMDV = obj.MDVPredictor.predictByExperiment( ...
                obj.Model, flux, obj.SubstrateEMUs);

            if ~isequal(size(predictedMDV), size(obj.ExperimentalMDV))
                error( ...
                    "OpenMebius2:SteadyStateObjective:" + ...
                    "PredictedMDVDimensionMismatch", ...
                    "Predicted and experimental MDV sizes must match.");
            end

            residual = ...
                (predictedMDV(obj.FragmentMask) - ...
                obj.ExperimentalMDV(obj.FragmentMask)) ./ ...
                obj.MeasurementStandardDeviation;
            residual = [residual(:); obj.EffluxPenalty.residuals(flux)];

        end % residuals

        function mdv = predictFlux(obj, flux)

            arguments
                obj (1, 1) openmebius.mfa.SteadyStateObjective
                flux (:, 1) double
            end

            mdv = obj.MDVPredictor.predictLinearized( ...
                obj.Model, flux, obj.SubstrateEMUs);

        end % predictFlux

    end % methods

end % classdef
