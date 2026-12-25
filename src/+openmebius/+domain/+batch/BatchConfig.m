classdef BatchConfig
    % BATCHCONFIG
    % Defines and normalizes the canonical batch configuration struct.

    methods (Static)

        function config = defaultConfig()

            % Flux calculation configuration
            config = struct;
            config.iteration = 30;
            config.initialFlux.maxTime = 600;
            config.initialFlux.restrictFreeEffluxSeeds = true;
            config.initialFlux.freeEffluxSeedSigmaMultiplier = 3;
            config.perturbateEfflux = false;
            config.algorithm = 'sqp';
            config.brace.maxNodes = 255;
            config.brace.verificationNodes = 0;
            config.brace.maxSeconds = 60;
            config.brace.absoluteGap = 1e-6;
            config.brace.relativeGap = 1e-4;
            config.largeScale = false;
            config.fluxLB = -1000;
            config.fluxUB = 1000;
            config.numExperiments = 1;
            config.suggestNextFlux = false;
            config.isParallel = false;

            % Status
            % ready: ready to run
            % finished: finished
            % error: failed
            % warning: warning
            config.status = 'ready';
            config.deleteResultFile = true;
            config.inheritedFrom = '';

            config.optimizationMethod = 'gradient-only';
            config.optimizationExecutionMode = 'parallel';

            config.fmincon.maxFunctionEvaluations = 1000000;
            config.fmincon.maxIterations = 2000;
            config.fmincon.functionTolerance = 1e-6;
            config.fmincon.stepTolerance = 1e-10;
            config.fmincon.optimalityTolerance = 1e-8;
            config.fmincon.constraintTolerance = 1e-8;
            config.fmincon.finiteDifferenceType = 'central';
            config.fmincon.finiteDifferenceStepSize = 1e-6;
            config.fmincon.finiteDifferenceStepSizeSearch.enabled = true;
            config.fmincon.finiteDifferenceStepSizeSearch.candidates = ...
                [1e-5, 1e-6, 1e-7, 1e-8, 1e-9];
            config.fmincon.finiteDifferenceStepSizeSearch.includeConfiguredStep = true;
            config.fmincon.finiteDifferenceStepSizeSearch.maxCandidates = 6;
            config.fmincon.scaleProblem = 'obj-and-constr';
            config.fmincon.enforceFluxBounds = false;
            config.fmincon.rejectWorseThanInitial = true;
            config.fmincon.objectiveIncreaseTolerance = 1e-6;
            config.fmincon.initialFeasibilityTolerance = 1e-7;

            config.GA.populationSize = 50;
            config.GA.generations = 40;
            config.GA.eliteCount = 2;
            config.GA.tournamentSize = 3;
            config.GA.crossoverFraction = 0.8;
            config.GA.mutationRate = 0.2;
            config.GA.mutationScale = 0.10;
            config.GA.penaltyScale = 1e6;
            config.GA.feasibilityTolerance = 1e-8;
            config.GA.functionTolerance = 1e-9;
            config.GA.stallGenerations = 10;
            config.GA.seed = 0;
            config.GA.maxInitialSeeds = 50;

            % MS fragment selection configuration
            config.isSelectMSFragment = false;
            % all: all fragments
            % custom: custom fragments
            config.MS.fragment = 'all';
            config.MS.fragmentList = string([]);
            config.MS.expList = string([]);
            config.MS.customFragment = [];

            config.efflux = struct;
            config.efflux.selection = logical([]);
            config.efflux.substrate = string([]);
            config.efflux.substrateSD = [];
            config.efflux.muSelection = false;
            config.efflux.muSD = NaN;

            % Confidence interval configuration
            config.isCalcCI = false;
            config.CIConf.algorithm = 'Monte Carlo';
            config.CIConf.grid.delta = 1;
            config.CIConf.grid.threshold = 'chi-sq';
            config.CIConf.grid.points = 10;
            config.CIConf.grid.iteration = config.iteration;
            config.CIConf.grid.workerCount = 58;
            config.CIConf.grid.maximumTrial = 15;
            config.CIConf.grid.minimumFluxRange = 1e-6;
            config.CIConf.grid.alpha = 0.05;
            config.CIConf.grid.intervalMode = 'automatic';
            config.CIConf.grid.executionMode = 'parallel';
            config.CIConf.grid.parallelIterations = false;
            config.CIConf.grid.reactions.select = logical([]);
            config.CIConf.grid.reactions.id = string([]);
            config.CIConf.grid.reactions.reaction = string([]);
            config.CIConf.MC.iteration = 500;
            config.CIConf.MC.fixMID = true;
            config.CIConf.MC.MIDSD = 0.01;
            config.CIConf.MC.optimizationProcedure = 'multiple';
            config.CIConf.MC.terminationTolerance = 1e-4;
            config.CIConf.MC.proximityThreshold = 1e-4;
            config.CIConf.MC.certainThreshold = 3;
            config.CIConf.MC.theNumberOfRuns = 50;
            config.CIConf.MC.calculationMethod = 'discarding';

            config.suggestionTable = string([]);
            config.suggestionTableRowNames = string([]);
            config.suggestionTableVarNames = string([]);

            config.isINSTMFA = false;
            config.INSTMFA = openmebius.domain.batch.BatchConfig.instSolverDefaults();
            config.INSTMFA.poolMetabolite = string([]);
            config.INSTMFA.poolSize = [];
            config.INSTMFA.timePointsExpName = string([]);
            config.INSTMFA.timePoints = [];
        end % defaultConfig

        function values = instSolverDefaults()
            values = struct( ...
                'maxFunctionEvaluations', 1000000, 'maxIterations', 2000, ...
                'functionTolerance', 1e-6, 'stepTolerance', 1e-10, ...
                'optimalityTolerance', 1e-8, 'constraintTolerance', 1e-8, ...
                'rejectWorseThanInitial', true, 'objectiveIncreaseTolerance', 1e-6, ...
                'integrationTolerance', 1e-6, 'maxIntegrationSteps', 16384, ...
                'maxRefinementLevels', 24, 'referenceRelativeTolerance', 1e-9, ...
                'referenceAbsoluteTolerance', 1e-12, 'maxStepAttempts', 12, ...
                'maxKrylovDirections', 20, 'collocationSteps', 4);
        end

        function values = instSolverOptions(config, forGrid)
            % Only solver fields can be overridden, never pools or measurements.
            import openmebius.domain.batch.BatchConfig
            values = BatchConfig.legacyInstDefaults(config,BatchConfig.instSolverDefaults());
            overrides = struct();
            if nargin > 1 && forGrid && isfield(config,'CIConf') && ...
                    isfield(config.CIConf,'grid') && isfield(config.CIConf.grid,'instOptions')
                overrides = config.CIConf.grid.instOptions;
            end
            for name = string(fieldnames(values))'
                if isfield(overrides,name)
                    values.(name) = overrides.(name);
                elseif isfield(config,'INSTMFA') && isfield(config.INSTMFA,name)
                    values.(name) = config.INSTMFA.(name);
                end
            end
            reject = values.rejectWorseThanInitial;
            if ischar(reject) || isstring(reject)
                values.rejectWorseThanInitial = ismember(lower(string(reject)),["true","1","yes","on"]);
            end
        end

        function config = normalize(config, baseConfig)

            if nargin < 1 || isempty(config)
                config = struct;
            end

            if nargin < 2 || isempty(baseConfig)
                baseConfig = openmebius.domain.batch.BatchConfig.defaultConfig();
            end

            config = openmebius.domain.batch.BatchConfig.migrateBrace(config);
            config = ...
                openmebius.domain.batch.BatchConfig.migrateGridModes(config);
            baseConfig = ...
                openmebius.domain.batch.BatchConfig ...
                .migrateGridModes(baseConfig);
            if isfield(baseConfig,'INSTMFA')
                baseConfig.INSTMFA = openmebius.domain.batch.BatchConfig ...
                    .legacyInstDefaults(config,baseConfig.INSTMFA);
            end
            config = openmebius.domain.batch.BatchConfig.fillMissingFields( ...
                config, ...
                baseConfig);

            % jsondecode restores a scalar JSON string as a character
            % vector. Convert before reshaping so a single fragment or
            % experiment name is not split into one entry per character.
            config.MS.fragmentList = string(config.MS.fragmentList);
            config.MS.fragmentList = config.MS.fragmentList(:);
            config.MS.expList = string(config.MS.expList);
            config.MS.expList = reshape(config.MS.expList, 1, []);

            % JSON encodes NaN as null, which jsondecode restores as an
            % empty value. Canonicalize the unset scalar before validation.
            if isempty(config.efflux.muSD)
                config.efflux.muSD = NaN;
            end

            % Legacy batch IDs used this non-semantic field as random salt.
            if isfield(config, 'random')
                config = rmfield(config, 'random');
            end

            openmebius.domain.batch.BatchConfig.validate(config);

        end % normalize

        function validate(config)

            import openmebius.domain.batch.BatchConfig

            if ~isstruct(config) || ~isscalar(config)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidStruct", ...
                    "Batch config must be a scalar struct.");
            end

            BatchConfig.mustBePositiveInteger(config, 'iteration');
            if ~(ischar(config.inheritedFrom) || isstring(config.inheritedFrom)) || ...
                    ~isscalar(string(config.inheritedFrom)) || ...
                    (~isempty(char(config.inheritedFrom)) && ...
                    isempty(regexp(char(config.inheritedFrom), '^[A-Za-z0-9_-]+$', 'once')))
                error('OpenMebius2:BatchConfig:InvalidInheritance', ...
                    'The inherited batch ID must be a safe, scalar identifier.');
            end
            BatchConfig.validateInitialFlux(config);
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'algorithm', ...
                ["sqp", "sqp-legacy", "ipms", "interior-point", "interior point", "brace", ...
                "inst-fisher", "inst-adjoint", "inst-collocation"]);
            if isfield(config, 'brace')
                BatchConfig.mustBePositiveInteger(config, 'brace.maxNodes');
                if isfield(config.brace,'verificationNodes')
                    BatchConfig.mustBeNonnegativeInteger(config, 'brace.verificationNodes');
                end
                BatchConfig.mustBePositiveNumber(config, 'brace.maxSeconds');
                BatchConfig.mustBeNonnegativeNumber(config, 'brace.absoluteGap');
                BatchConfig.mustBeNonnegativeNumber(config, 'brace.relativeGap');
                if isfield(config.brace,'localStarts')
                    BatchConfig.mustBeNonnegativeInteger(config, 'brace.localStarts');
                end
            end
            BatchConfig.mustBeFiniteNumber(config, 'fluxLB');
            BatchConfig.mustBeFiniteNumber(config, 'fluxUB');

            if double(config.fluxLB) > double(config.fluxUB)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidFluxBounds", ...
                    "Batch config fluxLB must be less than or equal to fluxUB.");
            end

            BatchConfig.mustBePositiveInteger(config, 'numExperiments');
            BatchConfig.mustBeLogical(config, 'perturbateEfflux');
            BatchConfig.mustBeLogical(config, 'largeScale');
            BatchConfig.mustBeLogical(config, 'suggestNextFlux');
            BatchConfig.mustBeLogical(config, 'isParallel');
            if isfield(config, 'optimizationExecutionMode')
                mode = string(config.optimizationExecutionMode);
                if ~isscalar(mode) || ~ismember(mode, ["serial", "parallel"])
                    error("OpenMebius2:BatchConfig:InvalidOptimizationExecutionMode", ...
                        "optimizationExecutionMode must be serial or parallel.");
                end
            end
            BatchConfig.mustBeLogical(config, 'deleteResultFile');
            BatchConfig.mustBeLogical(config, 'isSelectMSFragment');
            BatchConfig.mustBeLogical(config, 'isCalcCI');
            BatchConfig.mustBeLogical(config, 'isINSTMFA');
            if startsWith(lower(string(config.algorithm)), "inst-") && ...
                    (~config.isINSTMFA || config.suggestNextFlux || ...
                    (config.isCalcCI && ~strcmpi(config.CIConf.algorithm, 'Grid search')))
                error("OpenMebius2:INST:UnsupportedMode", ...
                    "Enable INST-MFA and disable tracer suggestions. " + ...
                    "For confidence intervals, select Grid search.");
            end
            if strcmpi(config.algorithm, 'brace') && (config.isINSTMFA || config.suggestNextFlux)
                error("OpenMebius2:BatchConfig:UnsupportedBRACEMode", ...
                    "BRACE supports steady-state fitting with Grid search or " + ...
                    "Monte Carlo intervals. Disable INST-MFA and tracer suggestions.");
            end
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'status', ...
                ["ready", "finished", "error", "warning", "canceled"]);
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'optimizationMethod', ...
                ["gradient-only", "fmincon", "local", ...
                "hybrid-ga-gradient", "hybrid", "ga-gradient"]);

            BatchConfig.validateFmincon(config);
            BatchConfig.validateGA(config);
            BatchConfig.validateMS(config);
            BatchConfig.validateCI(config);
            BatchConfig.validateEfflux(config);
            BatchConfig.validateINSTMFA(config);

        end % validate

        function tf = isTerminalStatus(status)

            status = lower(strtrim(string(status)));
            tf = ismember(status, ["finished", "error", "failed"]);

        end % isTerminalStatus

        function config = fillMissingFields(config, defaultConfig)

            fields = fieldnames(defaultConfig);

            for i = 1:numel(fields)
                fname = fields{i};

                if ~isfield(config, fname)
                    config.(fname) = defaultConfig.(fname);
                    continue
                end

                if isstruct(config.(fname)) && isstruct(defaultConfig.(fname))
                    config.(fname) = ...
                        openmebius.domain.batch.BatchConfig.fillMissingFields( ...
                        config.(fname), ...
                        defaultConfig.(fname));
                end

            end

        end % fillMissingFields

    end % methods

    methods (Static, Access = private)

        function values = legacyInstDefaults(config,values)
            % Old batches shared these eight options with fmincon. Fill only
            % missing INST fields so subsequent edits remain independent.
            if ~isfield(config,'fmincon') || ~isstruct(config.fmincon) || ~isscalar(config.fmincon)
                return
            end
            for name = ["maxFunctionEvaluations","maxIterations","functionTolerance", ...
                    "stepTolerance","optimalityTolerance","constraintTolerance", ...
                    "rejectWorseThanInitial","objectiveIncreaseTolerance"]
                if isfield(config.fmincon,name) && ...
                        (~isfield(config,'INSTMFA') || ~isfield(config.INSTMFA,name))
                    values.(name) = config.fmincon.(name);
                end
            end
        end

        function validateInitialFlux(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'initialFlux');
            BatchConfig.mustBePositiveNumber(config, 'initialFlux.maxTime');
            BatchConfig.mustBeLogical( ...
                config, ...
                'initialFlux.restrictFreeEffluxSeeds');
            BatchConfig.mustBePositiveNumber( ...
                config, ...
                'initialFlux.freeEffluxSeedSigmaMultiplier');

        end % validateInitialFlux

        function config = migrateBrace(config)
            % BRACE was stored as beta before it was named. Old scripts add
            % beta to a new default config, so its values take precedence.
            if ~isstruct(config) || ~isscalar(config)
                return
            end
            if isfield(config, 'algorithm') && strcmpi(config.algorithm, 'beta')
                config.algorithm = 'brace';
            end
            if isfield(config, 'beta')
                if isfield(config, 'brace') && isstruct(config.beta)
                    config.beta = openmebius.domain.batch.BatchConfig ...
                        .fillMissingFields(config.beta, config.brace);
                end
                config.brace = config.beta;
                config = rmfield(config, 'beta');
            end
        end % migrateBrace

        function config = migrateGridModes(config)

            if ~isstruct(config) || ~isscalar(config) || ...
                    ~isfield(config, 'CIConf') || ...
                    ~isstruct(config.CIConf) || ...
                    ~isscalar(config.CIConf) || ...
                    ~isfield(config.CIConf, 'grid') || ...
                    ~isstruct(config.CIConf.grid) || ...
                    ~isscalar(config.CIConf.grid)
                return
            end

            grid = config.CIConf.grid;
            hasLegacyMode = isfield(grid, 'isParallel');
            hasIntervalMode = isfield(grid, 'intervalMode');

            if ~hasIntervalMode && hasLegacyMode
                automatic = openmebius.domain.batch.BatchConfig ...
                    .legacyGridLogical( ...
                    grid.isParallel, 'CIConf.grid.isParallel');

                if automatic
                    grid.intervalMode = 'automatic';
                else
                    grid.intervalMode = 'fixed-delta';
                end

            end

            if ~isfield(grid, 'executionMode')

                if hasIntervalMode && hasLegacyMode
                    useParallel = openmebius.domain.batch.BatchConfig ...
                        .legacyGridLogical( ...
                        grid.isParallel, 'CIConf.grid.isParallel');

                    if useParallel
                        grid.executionMode = 'parallel';
                    else
                        grid.executionMode = 'serial';
                    end

                else
                    grid.executionMode = 'parallel';
                end

            end

            if hasLegacyMode
                grid = rmfield(grid, 'isParallel');
            end

            config.CIConf.grid = grid;

        end % migrateGridModes

        function value = legacyGridLogical(rawValue, fieldPath)

            if ischar(rawValue) || isstring(rawValue)
                candidate = lower(strtrim(string(rawValue)));

                if isscalar(candidate) && ...
                        ismember(candidate, ["true", "1", "yes", "on"])
                    value = true;
                    return
                end

                if isscalar(candidate) && ...
                        ismember(candidate, ["false", "0", "no", "off"])
                    value = false;
                    return
                end

            elseif isscalar(rawValue) && ...
                    (islogical(rawValue) || isnumeric(rawValue)) && ...
                    isfinite(double(rawValue)) && ...
                    ismember(double(rawValue), [0, 1])
                value = logical(rawValue);
                return
            end

            error( ...
                "OpenMebius2:BatchConfig:InvalidLogical", ...
                "Batch config field %s must be a scalar logical value.", ...
                fieldPath);

        end % legacyGridLogical

        function validateFmincon(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'fmincon');
            BatchConfig.mustBePositiveInteger(config, 'fmincon.maxFunctionEvaluations');
            BatchConfig.mustBePositiveInteger(config, 'fmincon.maxIterations');
            BatchConfig.mustBeNonnegativeNumber(config, 'fmincon.functionTolerance');
            BatchConfig.mustBeNonnegativeNumber(config, 'fmincon.stepTolerance');
            BatchConfig.mustBeNonnegativeNumber(config, 'fmincon.optimalityTolerance');
            BatchConfig.mustBeNonnegativeNumber(config, 'fmincon.constraintTolerance');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'fmincon.finiteDifferenceType', ...
                ["forward", "central"]);
            BatchConfig.mustBePositiveNumber(config, 'fmincon.finiteDifferenceStepSize');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'fmincon.scaleProblem', ...
                ["none", "obj-and-constr"]);
            BatchConfig.mustBeLogical( ...
                config, 'fmincon.enforceFluxBounds');
            BatchConfig.mustBeLogical(config, 'fmincon.rejectWorseThanInitial');
            BatchConfig.mustBeNonnegativeNumber( ...
                config, ...
                'fmincon.objectiveIncreaseTolerance');
            BatchConfig.mustBeNonnegativeNumber( ...
                config, ...
                'fmincon.initialFeasibilityTolerance');

            BatchConfig.mustBeStruct( ...
                config, ...
                'fmincon.finiteDifferenceStepSizeSearch');
            BatchConfig.mustBeLogical( ...
                config, ...
                'fmincon.finiteDifferenceStepSizeSearch.enabled');
            BatchConfig.mustBePositiveNumericVector( ...
                config, ...
                'fmincon.finiteDifferenceStepSizeSearch.candidates');
            BatchConfig.mustBeLogical( ...
                config, ...
                'fmincon.finiteDifferenceStepSizeSearch.includeConfiguredStep');
            BatchConfig.mustBePositiveInteger( ...
                config, ...
                'fmincon.finiteDifferenceStepSizeSearch.maxCandidates');

        end % validateFmincon

        function validateGA(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'GA');
            BatchConfig.mustBePositiveInteger(config, 'GA.populationSize');
            BatchConfig.mustBePositiveInteger(config, 'GA.generations');
            BatchConfig.mustBePositiveInteger(config, 'GA.eliteCount');
            BatchConfig.mustBePositiveInteger(config, 'GA.tournamentSize');
            BatchConfig.mustBeProbability(config, 'GA.crossoverFraction');
            BatchConfig.mustBeProbability(config, 'GA.mutationRate');
            BatchConfig.mustBeNonnegativeNumber(config, 'GA.mutationScale');
            BatchConfig.mustBeNonnegativeNumber(config, 'GA.penaltyScale');
            BatchConfig.mustBeNonnegativeNumber(config, 'GA.feasibilityTolerance');
            BatchConfig.mustBeNonnegativeNumber(config, 'GA.functionTolerance');
            BatchConfig.mustBePositiveInteger(config, 'GA.stallGenerations');
            BatchConfig.mustBeNonnegativeInteger(config, 'GA.seed');
            BatchConfig.mustBePositiveInteger(config, 'GA.maxInitialSeeds');

        end % validateGA

        function validateMS(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'MS');
            BatchConfig.mustBeKnownMember(config, 'MS.fragment', ["all", "custom"]);

        end % validateMS

        function validateCI(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'CIConf');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.algorithm', ...
                ["monte carlo", "grid search"]);

            BatchConfig.mustBeStruct(config, 'CIConf.grid');
            BatchConfig.mustBeLogical(config, 'CIConf.grid.parallelIterations');
            BatchConfig.mustBePositiveNumber(config, 'CIConf.grid.delta');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.grid.threshold', ...
                ["chi-sq", "chi-squared", "f-distribution", "f distribution"]);
            BatchConfig.mustBePositiveInteger(config, 'CIConf.grid.points');
            BatchConfig.mustBePositiveInteger(config, 'CIConf.grid.iteration');
            BatchConfig.mustBePositiveInteger( ...
                config, 'CIConf.grid.workerCount');
            BatchConfig.mustBePositiveInteger( ...
                config, 'CIConf.grid.maximumTrial');
            BatchConfig.mustBeNonnegativeNumber( ...
                config, 'CIConf.grid.minimumFluxRange');
            BatchConfig.mustBeProbability(config, 'CIConf.grid.alpha');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.grid.intervalMode', ...
                ["automatic", "fixed-delta"]);

            if strcmpi( ...
                    string(config.CIConf.grid.intervalMode), ...
                    "automatic") && ...
                    mod(double(config.CIConf.grid.points), 2) ~= 0
                error( ...
                    "OpenMebius2:BatchConfig:" + ...
                    "AutomaticGridPointCountMustBeEven", ...
                    "Batch config field CIConf.grid.points must be " + ...
                    "even in automatic interval mode.");
            end

            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.grid.executionMode', ...
                ["serial", "parallel"]);
            BatchConfig.validateGridReactions(config.CIConf.grid);

            BatchConfig.mustBeStruct(config, 'CIConf.MC');
            BatchConfig.mustBePositiveInteger(config, 'CIConf.MC.iteration');
            BatchConfig.mustBeLogical(config, 'CIConf.MC.fixMID');
            BatchConfig.mustBeNonnegativeNumber(config, 'CIConf.MC.MIDSD');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.MC.optimizationProcedure', ...
                ["single", "multiple"]);
            BatchConfig.mustBeNonnegativeNumber( ...
                config, ...
                'CIConf.MC.terminationTolerance');
            BatchConfig.mustBeNonnegativeNumber( ...
                config, ...
                'CIConf.MC.proximityThreshold');
            BatchConfig.mustBePositiveInteger(config, 'CIConf.MC.certainThreshold');
            BatchConfig.mustBePositiveInteger(config, 'CIConf.MC.theNumberOfRuns');
            BatchConfig.mustBeKnownMember( ...
                config, ...
                'CIConf.MC.calculationMethod', ...
                ["discarding", "mean-varianced"]);

        end % validateCI

        function validateGridReactions(gridConfig)

            if ~isfield(gridConfig, 'reactions') || ...
                    ~isstruct(gridConfig.reactions) || ...
                    ~isscalar(gridConfig.reactions)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidStruct", ...
                    "Batch config field CIConf.grid.reactions must be " + ...
                    "a scalar struct.");
            end

            reactions = gridConfig.reactions;
            requiredFields = ["select", "id", "reaction"];

            if ~all(isfield(reactions, cellstr(requiredFields)))
                error( ...
                    "OpenMebius2:BatchConfig:MissingField", ...
                    "Batch config field CIConf.grid.reactions must " + ...
                    "contain select, id, and reaction.");
            end

            selection = reactions.select;

            if ~(islogical(selection) || isnumeric(selection)) || ...
                    any(~isfinite(double(selection(:)))) || ...
                    any(~ismember(double(selection(:)), [0, 1]))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidLogical", ...
                    "Grid reaction selections must be logical values.");
            end

            try
                reactionIDs = string(reactions.id(:));
                reactionNames = string(reactions.reaction(:));
            catch
                error( ...
                    "OpenMebius2:BatchConfig:InvalidString", ...
                    "Grid reaction IDs and reactions must be strings.");
            end

            rowCount = numel(selection);

            if numel(reactionIDs) ~= rowCount || ...
                    numel(reactionNames) ~= rowCount
                error( ...
                    "OpenMebius2:BatchConfig:GridReactionSizeMismatch", ...
                    "Grid reaction selections, IDs, and reactions " + ...
                    "must have the same length.");
            end

            if any(ismissing(reactionIDs)) || ...
                    any(strlength(strtrim(reactionIDs)) == 0) || ...
                    numel(unique(reactionIDs)) ~= rowCount
                error( ...
                    "OpenMebius2:BatchConfig:InvalidGridReactionID", ...
                    "Grid reaction IDs must be nonempty and unique.");
            end

            if any(ismissing(reactionNames)) || ...
                    any(strlength(strtrim(reactionNames)) == 0)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidGridReaction", ...
                    "Grid reaction descriptions must be nonempty.");
            end

        end % validateGridReactions

        function validateEfflux(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'efflux');

            effluxConfig = config.efflux;

            if ~isempty(effluxConfig.selection) && ...
                    ~(islogical(effluxConfig.selection) || ...
                    isnumeric(effluxConfig.selection))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidLogical", ...
                    "Batch config field efflux.selection must be logical or numeric.");
            end

            if ~isempty(effluxConfig.substrateSD) && ...
                    ~(isnumeric(effluxConfig.substrateSD) && ...
                    all(~isinf(double(effluxConfig.substrateSD(:)))))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidFiniteNumber", ...
                    "Batch config field efflux.substrateSD must contain " + ...
                    "finite numbers or NaN for unset values.");
            end

            BatchConfig.mustBeLogical(config, 'efflux.muSelection');

            if ~(isnumeric(effluxConfig.muSD) && ...
                    isscalar(effluxConfig.muSD) && ...
                    ~isinf(double(effluxConfig.muSD)))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidFiniteNumber", ...
                    "Batch config field efflux.muSD must be a finite " + ...
                    "number or NaN when unset.");
            end

        end % validateEfflux

        function validateINSTMFA(config)

            import openmebius.domain.batch.BatchConfig

            BatchConfig.mustBeStruct(config, 'INSTMFA');

            instMFAConfig = config.INSTMFA;
            BatchConfig.validateInstSolverOptions(instMFAConfig);
            if isfield(config.CIConf.grid,'instOptions')
                BatchConfig.mustBeStruct(config,'CIConf.grid.instOptions');
                overrides = config.CIConf.grid.instOptions;
                if ~all(ismember(fieldnames(overrides),fieldnames(BatchConfig.instSolverDefaults())))
                    error("OpenMebius2:BatchConfig:InvalidInstGridOption", ...
                        "Grid search overrides can only contain INST solver options.");
                end
                BatchConfig.validateInstSolverOptions(overrides);
            end

            if ~isempty(instMFAConfig.poolSize) && ...
                    ~(isnumeric(instMFAConfig.poolSize) && ...
                    all(isfinite(double(instMFAConfig.poolSize(:)))) && ...
                    all(double(instMFAConfig.poolSize(:)) >= 0))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidNonnegativeNumber", ...
                    "Batch config field INSTMFA.poolSize must contain nonnegative numbers.");
            end

            if ~isempty(instMFAConfig.timePoints) && ...
                    ~(isnumeric(instMFAConfig.timePoints) && ...
                    all(isfinite(double(instMFAConfig.timePoints(:)))) && ...
                    all(double(instMFAConfig.timePoints(:)) >= 0))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidNonnegativeNumber", ...
                    "Batch config field INSTMFA.timePoints must contain nonnegative numbers.");
            end

        end % validateINSTMFA

        function validateInstSolverOptions(values)
            import openmebius.domain.batch.BatchConfig
            for name = ["maxFunctionEvaluations","maxIterations","maxIntegrationSteps", ...
                    "maxRefinementLevels","maxStepAttempts","maxKrylovDirections","collocationSteps"]
                if isfield(values,name)
                    BatchConfig.mustBePositiveInteger(values,name);
                end
            end
            if isfield(values,'maxRefinementLevels') && values.maxRefinementLevels < 2
                error("OpenMebius2:BatchConfig:InvalidRefinementLevels", ...
                    "INST integration needs at least two refinement levels to compare trajectories.");
            end
            for name = ["integrationTolerance","referenceRelativeTolerance","referenceAbsoluteTolerance"]
                if isfield(values,name)
                    BatchConfig.mustBePositiveNumber(values,name);
                end
            end
            for name = ["functionTolerance","stepTolerance","optimalityTolerance", ...
                    "constraintTolerance","objectiveIncreaseTolerance"]
                if isfield(values,name)
                    BatchConfig.mustBeNonnegativeNumber(values,name);
                end
            end
            if isfield(values,'rejectWorseThanInitial')
                BatchConfig.mustBeLogical(values,'rejectWorseThanInitial');
            end
        end

        function mustBeStruct(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~isstruct(value) || ~isscalar(value)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidStruct", ...
                    "Batch config field %s must be a scalar struct.", ...
                    fieldPath);
            end

        end % mustBeStruct

        function mustBeLogical(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ischar(value) || isstring(value)
                valueString = lower(string(value));

                if ~isscalar(valueString) || ...
                        ~ismember(valueString, ...
                        ["true", "false", "1", "0", "yes", "no", "on", "off"])
                    error( ...
                        "OpenMebius2:BatchConfig:InvalidLogical", ...
                        "Batch config field %s must be a scalar logical value.", ...
                        fieldPath);
                end

                return
            end

            if ~(isscalar(value) && (islogical(value) || isnumeric(value)))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidLogical", ...
                    "Batch config field %s must be a scalar logical value.", ...
                    fieldPath);
            end

            if ~isfinite(double(value))
                error( ...
                    "OpenMebius2:BatchConfig:InvalidLogical", ...
                    "Batch config field %s must be a scalar logical value.", ...
                    fieldPath);
            end

            if ~ismember(double(value), [0, 1])
                error( ...
                    "OpenMebius2:BatchConfig:InvalidLogical", ...
                    "Batch config field %s must be a scalar logical value.", ...
                    fieldPath);
            end

        end % mustBeLogical

        function mustBePositiveInteger(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarInteger(value) || ...
                    double(value) <= 0
                error( ...
                    "OpenMebius2:BatchConfig:InvalidPositiveInteger", ...
                    "Batch config field %s must be a positive integer.", ...
                    fieldPath);
            end

        end % mustBePositiveInteger

        function mustBeNonnegativeInteger(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarInteger(value) || ...
                    double(value) < 0
                error( ...
                    "OpenMebius2:BatchConfig:InvalidNonnegativeInteger", ...
                    "Batch config field %s must be a nonnegative integer.", ...
                    fieldPath);
            end

        end % mustBeNonnegativeInteger

        function mustBeFiniteNumber(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarFiniteNumber(value)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidFiniteNumber", ...
                    "Batch config field %s must be a finite number.", ...
                    fieldPath);
            end

        end % mustBeFiniteNumber

        function mustBePositiveNumber(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarFiniteNumber(value) || ...
                    double(value) <= 0
                error( ...
                    "OpenMebius2:BatchConfig:InvalidPositiveNumber", ...
                    "Batch config field %s must be a positive finite number.", ...
                    fieldPath);
            end

        end % mustBePositiveNumber

        function mustBeNonnegativeNumber(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarFiniteNumber(value) || ...
                    double(value) < 0
                error( ...
                    "OpenMebius2:BatchConfig:InvalidNonnegativeNumber", ...
                    "Batch config field %s must be a nonnegative finite number.", ...
                    fieldPath);
            end

        end % mustBeNonnegativeNumber

        function mustBeProbability(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~openmebius.domain.batch.BatchConfig.isScalarFiniteNumber(value) || ...
                    double(value) < 0 || ...
                    double(value) > 1
                error( ...
                    "OpenMebius2:BatchConfig:InvalidProbability", ...
                    "Batch config field %s must be a number between 0 and 1.", ...
                    fieldPath);
            end

        end % mustBeProbability

        function mustBePositiveNumericVector(config, fieldPath)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~(isnumeric(value) || islogical(value)) || ...
                    isempty(value) || ...
                    any(~isfinite(double(value(:)))) || ...
                    any(double(value(:)) <= 0)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidPositiveNumber", ...
                    "Batch config field %s must contain positive finite numbers.", ...
                    fieldPath);
            end

        end % mustBePositiveNumericVector

        function mustBeKnownMember(config, fieldPath, allowedValues)

            value = openmebius.domain.batch.BatchConfig.getFieldValue( ...
                config, ...
                fieldPath);

            if ~(ischar(value) || isstring(value)) || isempty(value)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidString", ...
                    "Batch config field %s must be a string.", ...
                    fieldPath);
            end

            valueString = lower(string(value));

            if ~isscalar(valueString) || ~ismember(valueString, allowedValues)
                error( ...
                    "OpenMebius2:BatchConfig:InvalidMember", ...
                    "Batch config field %s has an unsupported value: %s.", ...
                    fieldPath, ...
                    string(value));
            end

        end % mustBeKnownMember

        function value = getFieldValue(config, fieldPath)

            parts = split(string(fieldPath), ".");
            value = config;

            for i = 1:numel(parts)
                fieldName = char(parts(i));

                if ~isstruct(value) || ~isfield(value, fieldName)
                    error( ...
                        "OpenMebius2:BatchConfig:MissingField", ...
                        "Batch config field %s is missing.", ...
                        fieldPath);
                end

                value = value.(fieldName);
            end

        end % getFieldValue

        function tf = isScalarInteger(value)

            tf = openmebius.domain.batch.BatchConfig.isScalarFiniteNumber(value) && ...
                fix(double(value)) == double(value);

        end % isScalarInteger

        function tf = isScalarFiniteNumber(value)

            tf = (isnumeric(value) || islogical(value)) && ...
                isscalar(value) && ...
                isfinite(double(value));

        end % isScalarFiniteNumber

    end % methods

end % classdef
