classdef InitialFluxSettings
    % INITIALFLUXSETTINGS
    % Validated settings for initial flux candidate generation.

    properties (SetAccess = private)
        IterationCount (1, 1) double
        BraceFluxLimits double
        InstFluxLimits double
        InstSpecification
        InstTolerance (1,1) double
        InstMaxIntegrationSteps (1,1) double
        InstMaxRefinementLevels (1,1) double
        InstConstraintTolerance (1,1) double
        MaxTime (1, 1) double
        RestrictFreeEffluxSeeds (1, 1) logical
        FreeEffluxSeedSigmaMultiplier (1, 1) double
    end

    methods

        function obj = InitialFluxSettings(options)

            arguments
                options.IterationCount (1, 1) double = 30
                options.BraceFluxLimits double = []
                options.InstFluxLimits double = []
                options.InstSpecification = []
                options.InstTolerance (1,1) double {mustBePositive,mustBeFinite} = 1e-6
                options.InstMaxIntegrationSteps (1,1) double {mustBeFinite,mustBePositive,mustBeInteger} = 16384
                options.InstMaxRefinementLevels (1,1) double {mustBeFinite,mustBeInteger,mustBeGreaterThanOrEqual(options.InstMaxRefinementLevels,2)} = 24
                options.InstConstraintTolerance (1,1) double {mustBeFinite,mustBeNonnegative} = 1e-8
                options.MaxTime (1, 1) double = 600
                options.RestrictFreeEffluxSeeds (1, 1) logical = true
                options.FreeEffluxSeedSigmaMultiplier ...
                    (1, 1) double = 3
            end

            if ~isfinite(options.IterationCount) || ...
                    options.IterationCount <= 0 || ...
                    fix(options.IterationCount) ~= options.IterationCount
                error( ...
                    "OpenMebius2:InitialFluxSettings:" + ...
                    "InvalidIterationCount", ...
                    "The initial-flux iteration count must be a " + ...
                    "positive integer.");
            end

            if ~isreal(options.MaxTime) || ...
                    ~isfinite(options.MaxTime) || options.MaxTime <= 0
                error( ...
                    "OpenMebius2:InitialFluxSettings:InvalidMaxTime", ...
                    "The initial-flux timeout must be positive and " + ...
                    "finite, in seconds.");
            end

            if ~isfinite(options.FreeEffluxSeedSigmaMultiplier) || ...
                    options.FreeEffluxSeedSigmaMultiplier <= 0
                error( ...
                    "OpenMebius2:InitialFluxSettings:" + ...
                    "InvalidFreeEffluxSeedSigmaMultiplier", ...
                    "The free-efflux seed sigma multiplier must be " + ...
                    "positive and finite.");
            end

            obj.IterationCount = options.IterationCount;
            obj.BraceFluxLimits = options.BraceFluxLimits;
            obj.InstFluxLimits = options.InstFluxLimits;
            obj.InstSpecification = options.InstSpecification;
            obj.InstTolerance = options.InstTolerance;
            obj.InstMaxIntegrationSteps = options.InstMaxIntegrationSteps;
            obj.InstMaxRefinementLevels = options.InstMaxRefinementLevels;
            obj.InstConstraintTolerance = options.InstConstraintTolerance;
            obj.MaxTime = options.MaxTime;
            obj.RestrictFreeEffluxSeeds = ...
                options.RestrictFreeEffluxSeeds;
            obj.FreeEffluxSeedSigmaMultiplier = ...
                options.FreeEffluxSeedSigmaMultiplier;

        end

    end

end
