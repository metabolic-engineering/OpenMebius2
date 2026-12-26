classdef MFAIterationRunner
    % MFAITERATIONRUNNER
    % Runs one MFA objective and assembles its flux and MDV result.

    properties (SetAccess = private)
        Solver
    end

    methods

        function obj = MFAIterationRunner(options)

            arguments
                options.Solver = openmebius.mfa.SteadyStateSolver()
            end

            obj.Solver = options.Solver;

        end % constructor

        function result = run( ...
                obj, problem, rightHandSide, objective, solverOptions, ...
                options)

            arguments
                obj (1, 1) openmebius.mfa.MFAIterationRunner
                problem (1, 1) openmebius.mfa.MFAProblem
                rightHandSide (:, 1) double
                objective
                solverOptions (1, 1) openmebius.mfa.SteadyStateOptions
                options.LinearEqualityMatrix double = zeros(0, 0)
                options.LinearEqualityRightHandSide (:, 1) double = zeros(0, 1)
                options.InitialIndependentValues double = []
                options.CancellationRequested (1, 1) function_handle = @() false
                options.MessageReporter (1, 1) function_handle = ...
                    @(~, ~) []
            end

            if ~ismethod(objective, 'evaluate') || ...
                    ~ismethod(objective, 'predictFlux')
                error( ...
                    "OpenMebius2:MFAIterationRunner:InvalidObjective", ...
                    "An MFA objective must implement evaluate and " + ...
                    "predictFlux methods.");
            end

            if startsWith(solverOptions.Algorithm,"inst-")
                if ~isa(objective,'openmebius.mfa.InstationaryObjective')
                    error("OpenMebius2:INST:UnsupportedMode","This solver requires an INST-MFA objective.");
                end
                result = openmebius.mfa.InstationarySolver.solve(objective,solverOptions,options);
                return
            elseif solverOptions.Algorithm == "brace"
                if ~isa(objective, 'openmebius.mfa.SteadyStateObjective')
                    error("OpenMebius2:BRACE:UnsupportedMode", ...
                        "BRACE requires a steady-state EMU objective.");
                end
                solverResult = openmebius.mfa.BraceSolver.solve( ...
                    objective, solverOptions, options);
            else
                solverResult = obj.Solver.solve( ...
                    problem, rightHandSide, @(values) objective.evaluate(values), ...
                    solverOptions, InitialIndependentValues = options.InitialIndependentValues, ...
                    LinearEqualityMatrix = options.LinearEqualityMatrix, ...
                    LinearEqualityRightHandSide = options.LinearEqualityRightHandSide, ...
                    MessageReporter = options.MessageReporter);
            end
            mdv = objective.predictFlux(solverResult.Flux);
            result = openmebius.mfa.MFAIterationResult( ...
                IndependentValues = solverResult.IndependentValues, ...
                Flux = solverResult.Flux, ...
                MDV = mdv, ...
                ObjectiveValue = solverResult.ObjectiveValue, ...
                ExitFlag = solverResult.ExitFlag, ...
                Output = solverResult.Output, ...
                ErrorMessage = solverResult.ErrorMessage);

        end % run

    end % methods

end % classdef
