classdef ProjectClient < handle
    % PROJECTCLIENT Public, noninteractive API for MFA projects.
    % Use ProjectClient.create or ProjectClient.open, then importExperiments,
    % calculateMDV, addBatch, run, and getFluxTable. Commands persist changes
    % and throw identified exceptions on failure. No App Designer is started.

    properties (SetAccess = private)
        Paths openmebius.domain.project.ProjectPaths
        MDVCorrectionMethod (1, 1) string
    end

    properties (Access = private)
        Controller
        MessageReporter (1, 1) function_handle = @(~) []
        QueryService
    end

    methods (Static)
        function obj = create(projectDirectory, options)
            % CREATE Create a new project; the parent directory must exist.
            arguments
                projectDirectory (1, 1) string {mustBeNonzeroLengthText}
                options.TemplateDirectory (1, 1) string
                options.Name (1, 1) string = ""
                options.Author (1, 1) string = ""
                options.Organism (1, 1) string = ""
                options.MDVCorrectionMethod (1, 1) string = "skew"
                options.MessageReporter (1, 1) function_handle = @(~) []
            end

            directory = openmebius.api.ProjectClient.absolutePath(projectDirectory);
            [parent, name, extension] = fileparts(directory);
            directoryName = name + extension;
            if options.Name == ""
                options.Name = directoryName;
            end
            obj = openmebius.api.ProjectClient( ...
                options.MDVCorrectionMethod, options.MessageReporter);
            outcome = obj.Controller.createProject( ...
                ParentDirectory = parent, ...
                ProjectDirectoryName = directoryName, ...
                TemplateModelDirectory = ...
                openmebius.api.ProjectClient.absolutePath(options.TemplateDirectory), ...
                Name = options.Name, Author = options.Author, ...
                Organism = options.Organism);
            obj.requireSuccess(outcome);
            obj.bindProject();
        end

        function obj = open(projectInput, options)
            % OPEN Open a project directory or its setting.om2/setting.json.
            arguments
                projectInput (1, 1) string {mustBeNonzeroLengthText}
                options.MDVCorrectionMethod (1, 1) string = "skew"
                options.MessageReporter (1, 1) function_handle = @(~) []
            end

            obj = openmebius.api.ProjectClient( ...
                options.MDVCorrectionMethod, options.MessageReporter);
            outcome = obj.Controller.openProject( ...
                openmebius.api.ProjectClient.absolutePath(projectInput), ...
                AllowEmptyExperiments = true);
            obj.requireSuccess(outcome);
            obj.bindProject();
        end

        function config = defaultBatchConfig()
            % DEFAULTBATCHCONFIG GUI numerical defaults with serial optimization.
            config = openmebius.domain.batch.BatchConfig.defaultConfig();
            config.optimizationExecutionMode = 'serial';
        end
    end

    methods
        function info = getProjectInfo(obj)
            project = obj.Controller.project();
            info = struct('Name', project.Metadata.Name, ...
                'Author', project.Metadata.Author, 'Organism', project.Metadata.Organism);
        end

        function definitions = getLabelDefinitions(obj, substrate)
            % GETLABELDEFINITIONS Value copies; optionally filter by substrate atoms.
            arguments
                obj
                substrate (1, 1) string = ""
            end
            model = obj.Controller.model();
            values = model.getLabelStruct();
            fields = fieldnames(values);
            definitions = table('Size', [numel(fields),4], ...
                'VariableTypes', {'string','double','cell','cell'}, ...
                'VariableNames', {'Name','AtomCount','Patterns','Ratios'});
            for i = 1:numel(fields)
                value = values.(fields{i});
                definitions.Name(i) = string(value.name);
                definitions.AtomCount(i) = double(value.num);
                definitions.Patterns{i} = string(value.label(:));
                definitions.Ratios{i} = double(value.ratio(:));
            end
            if substrate ~= ""
                substrates = model.getSubstrateTable();
                found = find(string(substrates.Metabolite) == substrate);
                if numel(found) ~= 1
                    error("OpenMebius2:API:UnknownSubstrate", "Unknown substrate: %s", substrate);
                end
                definitions = definitions(definitions.AtomCount == substrates.Carbon{found}, :);
            end
        end

        function setLabelDefinition(obj, name, atomCount, patterns, ratios)
            arguments
                obj
                name (1, 1) string
                atomCount (1, 1) double
                patterns string
                ratios double
            end
            openmebius.domain.experiment.TracerInputValidator.validateDefinition( ...
                name, atomCount, patterns, ratios);
            model = obj.Controller.model();
            labels = model.getTableLabelView();
            ratioTables = model.getLabelStructView();
            fields = fieldnames(ratioTables);
            found = find(string(labels.Name) == name);
            if numel(found) > 1
                error("OpenMebius2:API:AmbiguousLabel", ...
                    "This name has multiple definitions; use a new unique name.");
            elseif isempty(found)
                labels = [labels; table({char(name)}, {atomCount}, ...
                    'VariableNames', {'Name','Num'})];
                field = matlab.lang.makeUniqueStrings( ...
                    matlab.lang.makeValidName(char(name)), fields);
            else
                if labels.Num{found} ~= atomCount
                    error("OpenMebius2:API:LabelAtomCountChanged", ...
                        "Use a new tracer name when changing the atom count.");
                end
                field = fields{found};
            end
            ratioTables.(field) = table(patterns(:), ratios(:), ...
                'VariableNames', {'Label','Ratio'});
            obj.requireSuccess(obj.Controller.applyLabelConfiguration(labels, ratioTables));
        end

        function report = setExperimentTables(obj, tables)
            % SETEXPERIMENTTABLES Validate, recalculate MDVs, and persist all inputs.
            arguments
                obj
                tables (1, 1) struct
            end
            mapper = openmebius.domain.experiment.ExperimentEditMapper();
            tables.Tracer = mapper.normalizeUITableInput(tables.Tracer, "Tracer");
            service = openmebius.application.experiment.ExperimentInputUpdateService();
            outcome = service.apply(obj.Controller.model(), obj.Controller.experiments(), ...
                tables, @() obj.Controller.calculateExperiment( ...
                tables.Information, tables.Uptake, tables.Tracer));
            obj.requireSuccess(outcome);
            obj.save();
            report = struct('HasCalculatedMDV', outcome.Result.HasCalculatedMDV, ...
                'Warnings', outcome.Result.Warnings);
        end

        function report = setExperimentInfo(obj, name, options)
            arguments
                obj
                name (1, 1) string
                options.Mu (1, 1) double = NaN
                options.ODi (1, 1) double = NaN
                options.ODf (1, 1) double = NaN
            end
            obj.requireExperiments(name);
            tables = obj.getExperimentTables();
            values = [options.Mu, options.ODi, options.ODf];
            columns = ["mu", "ODi", "ODf"];
            for i = 1:3
                if ~isnan(values(i))
                    tables.Information{name, columns(i)} = values(i);
                end
            end
            report = obj.setExperimentTables(tables);
        end

        function report = setUptake(obj, name, substrate, uptake)
            arguments
                obj
                name (1, 1) string
                substrate (1, 1) string
                uptake (1, 1) double {mustBeReal, mustBeFinite}
            end
            obj.requireExperiments(name);
            tables = obj.getExperimentTables();
            obj.requireSubstrate(substrate, tables.Uptake);
            tables.Uptake{name, substrate} = uptake;
            report = obj.setExperimentTables(tables);
        end

        function report = setTracer(obj, name, substrate, labels, ratios)
            arguments
                obj
                name (1, 1) string
                substrate (1, 1) string
                labels string
                ratios double
            end
            obj.requireExperiments(name);
            definitions = obj.getLabelDefinitions(substrate);
            openmebius.domain.experiment.TracerInputValidator.validateMixture( ...
                labels, ratios, definitions.Name);
            tables = obj.getExperimentTables();
            obj.requireSubstrate(substrate, tables.Tracer);
            tables.Tracer.(substrate) = string(tables.Tracer.(substrate));
            parts = labels(:) + "~" + compose('%.17g', ratios(:));
            tables.Tracer{name, substrate} = join(parts, ';');
            report = obj.setExperimentTables(tables);
        end

        function updateBatch(obj, id, name, options)
            arguments
                obj
                id (1, 1) string
                name (1, 1) string {mustBeNonzeroLengthText}
                options.Experiments string
                options.Config (1, 1) struct
                options.Description (1, 1) string = ""
            end
            table = obj.getBatches();
            row = find(table.id == id);
            if numel(row) ~= 1 || string(table.config(row).status) ~= "ready"
                error("OpenMebius2:API:BatchNotEditable", ...
                    "Only ready batches can be edited. Add a new batch to repeat an analysis.");
            end
            obj.requireExperiments(options.Experiments(:));
            config = openmebius.domain.batch.BatchConfig.normalize(options.Config);
            config = openmebius.application.project.ProjectValidationService ...
                .checkTimeCourse(config,options.Experiments);
            if string(config.inheritedFrom) ~= "" || string(table.config(row).inheritedFrom) ~= ""
                error("OpenMebius2:API:InheritedBatchNotSupported", "Inherited batches cannot be edited here.");
            end
            config.status = 'ready';
            config.numExperiments = numel(options.Experiments);
            batch = obj.Controller.batch();
            batch.editBatch(id, name, {cellstr(options.Experiments(:).')}, ...
                options.Description, config);
            batch.saveBatchFile();
        end

        function artifact = exportScript(obj, scriptPath, options)
            % EXPORTSCRIPT Snapshot inputs and write a readable, rerunnable script.
            arguments
                obj
                scriptPath (1, 1) string
                options.BatchIDs string = strings(0,1)
                options.Seed (1, 1) double {mustBeInteger,mustBeNonnegative,mustBeFinite} = 42
            end
            validateattributes(options.Seed, {'double'}, {'<=',2^32-1});
            batches = obj.getBatches();
            if ~isempty(options.BatchIDs)
                [known, positions] = ismember(options.BatchIDs(:), batches.id);
                if ~all(known) || numel(unique(positions)) ~= numel(positions)
                    error("OpenMebius2:API:UnknownBatch", "Select distinct existing batch IDs.");
                end
                batches = batches(positions,:);
            end
            if isempty(batches)
                error("OpenMebius2:API:NoBatches", "Configure at least one batch before exporting.");
            end
            for i = 1:height(batches)
                obj.requireSteadyState(batches.config(i));
                obj.requireExperiments(string(batches.exp{i}));
                if string(batches.config(i).inheritedFrom) ~= ""
                    error("OpenMebius2:API:InheritedBatchNotSupported", "Replay requires ordinary batches.");
                end
            end
            obj.save();
            repository = openmebius.infrastructure.project.ReplayScriptRepository();
            artifact = repository.export(obj.Paths, obj.getProjectInfo(), ...
                obj.getExperimentTables(), batches, obj.MDVCorrectionMethod, ...
                obj.absolutePath(scriptPath), options.Seed, ...
                string(fileparts(fileparts(fileparts(mfilename('fullpath'))))));
        end

        function report = importExperiments(obj, files)
            % IMPORTEXPERIMENTS Copy XLSX workbooks; existing names are skipped.
            % Returns ImportedFiles, SkippedFiles, and Messages (string arrays).
            arguments
                obj
                files string
            end
            files = files(:);
            if isempty(files)
                error("OpenMebius2:API:EmptyImport", ...
                    "Specify at least one experiment workbook.");
            end
            for i = 1:numel(files)
                files(i) = obj.absolutePath(files(i));
                [~, ~, extension] = fileparts(files(i));
                if ~isfile(files(i)) || ~strcmpi(extension, ".xlsx")
                    error("OpenMebius2:API:InvalidWorkbook", ...
                        "Experiment input must be an existing XLSX workbook: %s", files(i));
                end
            end
            outcome = obj.Controller.importExperimentFiles( ...
                obj.Paths.ExperimentDirectory, files);
            obj.requireSuccess(outcome);
            value = outcome.Result;
            report = struct('ImportedFiles', value.ImportedFiles, ...
                'SkippedFiles', value.SkippedFiles, 'Messages', value.Messages);
        end

        function names = getExperimentNames(obj)
            experiments = obj.Controller.experiments();
            names = string(experiments.getExpList());
            names = names(:);
        end

        function tables = getExperimentTables(obj)
            % GETEXPERIMENTTABLES Return value copies of the aggregate inputs.
            experiments = obj.Controller.experiments();
            tables = struct('Information', experiments.getInfoTable(), ...
                'Uptake', experiments.getUptakeTable(), ...
                'Tracer', experiments.getTracerTable());
        end

        function report = calculateMDV(obj)
            % CALCULATEMDV Recalculate and save derived sheets for all experiments.
            if isempty(obj.getExperimentNames())
                error("OpenMebius2:API:NoExperiments", ...
                    "Import experiment workbooks before calculating MDV.");
            end
            tables = obj.getExperimentTables();
            outcome = obj.Controller.calculateExperiment( ...
                tables.Information, tables.Uptake, tables.Tracer);
            obj.requireSuccess(outcome);
            obj.save();
            report = struct('HasCalculatedMDV', outcome.Result.HasCalculatedMDV, ...
                'CorrectionMethod', obj.MDVCorrectionMethod, ...
                'Warnings', outcome.Result.Warnings);
        end

        function value = getMDVTable(obj, experimentName)
            % GETMDVTABLE Return the biomass-corrected experimental MDV table.
            arguments
                obj
                experimentName (1, 1) string
            end
            obj.requireExperiments(experimentName);
            experiments = obj.Controller.experiments();
            value = experiments.getMDVBiomassTable(experimentName);
        end

        function id = addBatch(obj, name, options)
            % ADDBATCH Persist a new ready batch and return its stable ID.
            arguments
                obj
                name (1, 1) string {mustBeNonzeroLengthText}
                options.Experiments string
                options.Config (1, 1) struct = ...
                    openmebius.api.ProjectClient.defaultBatchConfig()
                options.Description (1, 1) string = ""
            end
            names = options.Experiments(:);
            obj.requireExperiments(names);
            config = openmebius.domain.batch.BatchConfig.normalize(options.Config);
            config = openmebius.application.project.ProjectValidationService ...
                .checkTimeCourse(config,names);
            if string(config.inheritedFrom) ~= ""
                error("OpenMebius2:API:InheritedBatchNotSupported", ...
                    "addBatch creates ordinary batches, not inherited results.");
            end
            config.status = 'ready';
            config.numExperiments = numel(names);
            batch = obj.Controller.batch();
            id = batch.addBatch(name, {cellstr(names.')}, ...
                options.Description, config);
            batch.saveBatchFile();
        end

        function value = getBatches(obj)
            batch = obj.Controller.batch();
            value = batch.getBatch();
        end

        function report = validate(obj)
            % VALIDATE Check model, pending batch references, and MDV readiness.
            % Numerical feasibility is checked by the existing MFA workflow.
            service = openmebius.application.project.ProjectValidationService();
            report = service.validate(obj.Controller.model(), ...
                obj.Controller.experiments(), obj.Controller.batch());
        end

        function save(obj)
            % SAVE Persist metadata, experiment inputs/derived sheets, and batches.
            project = obj.Controller.project();
            metadata = project.Metadata;
            obj.requireSuccess(obj.Controller.saveProject( ...
                obj.Paths.RootDirectory, metadata.Name, metadata.Author, metadata.Organism));
            experiments = obj.Controller.experiments();
            if ~isempty(obj.getExperimentNames())
                report = experiments.saveExpData();
                if ~report.IsValid
                    error("OpenMebius2:API:ExperimentSaveFailed", "%s", report.ErrorMessage);
                end
            end
            batch = obj.Controller.batch();
            batch.saveBatchFile();
        end

        function outcome = run(obj, options)
            % RUN Save and execute all ready batches; completed batches are skipped.
            % Seed sets a serial reproducible stream and restores the caller's RNG.
            % Failures/cancellation throw, including when the output is unused.
            arguments
                obj
                options.Seed double = []
                options.ProgressReporter (1, 1) function_handle = @(~) []
            end
            if ~isempty(options.Seed)
                validateattributes(options.Seed, {'double'}, ...
                    {'scalar', 'integer', 'nonnegative', 'finite', '<=', 2^32 - 1});
            end
            report = obj.validate();
            if ~report.IsValid
                error("OpenMebius2:API:InvalidProject", "%s", strjoin(report.Errors, newline));
            end
            obj.save();
            if ~isempty(options.Seed)
                previousRng = rng;
                rngCleanup = onCleanup(@() rng(previousRng));
                rng(options.Seed, 'twister');
            end
            resultCleanup = onCleanup(@() obj.QueryService.invalidate());
            outcome = obj.Controller.runBatch(obj.Paths.ResultDirectory, ...
                ProgressReporter = options.ProgressReporter, ...
                NotificationReporter = obj.MessageReporter);
            obj.requireSuccess(outcome);
        end

        function ids = getResultIDs(obj)
            location = obj.Paths.resultLocation();
            ids = string(location.resultIds());
            ids = ids(:);
        end

        function data = getResult(obj, batchID, options)
            % GETRESULT Read the best iteration, or explicitly request full history.
            arguments
                obj
                batchID (1, 1) string
                options.FullHistory (1, 1) logical = false
            end
            if ~ismember(batchID, obj.getResultIDs())
                error("OpenMebius2:API:ResultNotFound", "Result not found: %s", batchID);
            end
            if options.FullHistory
                data = obj.QueryService.read(batchID);
            else
                data = obj.QueryService.readBestFit(batchID, IncludeMDV = true);
                [summaries, available] = obj.QueryService.readSummaries(batchID);
                if ~available
                    error("OpenMebius2:API:ResultUnavailable", ...
                        "Result summary could not be read: %s", batchID);
                end
                data.RSS = summaries{1}.RSS;
                data.threshold = summaries{1}.threshold;
            end
            if isempty(data)
                error("OpenMebius2:API:ResultUnavailable", "Result could not be read: %s", batchID);
            end
        end

        function value = getFluxTable(obj, batchID)
            % GETFLUXTABLE Return reaction rows with Flux, bounds, and FVA bounds.
            data = obj.getResult(batchID);
            builder = openmebius.application.result.ResultTableBuilder();
            [value, message] = builder.fluxOverview(data);
            if message ~= "" || ~isfield(data, 'RSSIdx') || isempty(data.RSSIdx)
                error("OpenMebius2:API:FluxUnavailable", ...
                    "No fitted flux is available for %s. %s", batchID, message);
            end
        end

        function value = getFitTable(obj, batchID)
            % GETFITTABLE Return measured/estimated MDVs and chi-square contributions.
            data = obj.getResult(batchID);
            builder = openmebius.application.result.ResultTableBuilder();
            [value, message] = builder.fluxDetailed(data);
            if message ~= ""
                error("OpenMebius2:API:FitUnavailable", "%s", message);
            end
        end
    end

    methods (Access = private)
        function obj = ProjectClient(method, reporter)
            mustBeMember(method, ["matrix", "skew", ...
                "least-squares", "least-squares-with-fraction"]);
            obj.MDVCorrectionMethod = method;
            obj.MessageReporter = reporter;
            calculator = openmebius.domain.experiment.ExperimentMDVCalculator( ...
                NaturalIsotopeCorrectionMethod = method);
            shared = openmebius.bootstrap.ApplicationCompositionRoot.create( ...
                NotificationPublisher = reporter, MDVCalculator = calculator);
            obj.Controller = shared.ApplicationController;
        end

        function bindProject(obj)
            project = obj.Controller.project();
            obj.Paths = project.Paths;
            obj.QueryService = openmebius.application.result.ResultQueryService( ...
                obj.Paths.resultLocation());
        end

        function requireExperiments(obj, names)
            if isempty(names) || any(ismissing(names)) || ...
                    any(strlength(names) == 0) || numel(unique(names)) ~= numel(names)
                error("OpenMebius2:API:InvalidExperimentSelection", ...
                    "Select one or more distinct experiment names.");
            end
            missing = names(~ismember(names, obj.getExperimentNames()));
            if ~isempty(missing)
                error("OpenMebius2:API:UnknownExperiment", ...
                    "Unknown experiments: %s", strjoin(missing, ", "));
            end
        end
    end

    methods (Static, Access = private)
        function requireSubstrate(substrate, table)
            if ~ismember(substrate, string(table.Properties.VariableNames))
                error("OpenMebius2:API:UnknownSubstrate", "Unknown substrate: %s", substrate);
            end
        end
        function path = absolutePath(path)
            if ismissing(path) || strlength(strtrim(path)) == 0
                error("OpenMebius2:API:EmptyPath", "Specify a nonempty path.");
            end
            path = openmebius.infrastructure.filesystem.DirectoryStore ...
                .absolutePath(path);
        end

        function requireSuccess(outcome)
            if outcome.isSuccess()
                return
            end
            if outcome.isCanceled()
                error("OpenMebius2:API:Canceled", "The operation was canceled.");
            end
            outcome.rethrowFailure();
            error("OpenMebius2:API:OperationFailed", "%s", outcome.ErrorMessage);
        end

        function requireSteadyState(config)
            if config.isINSTMFA
                error("OpenMebius2:API:UnsupportedAnalysis", ...
                    "Script export currently supports steady-state MFA only.");
            end
        end
    end
end
