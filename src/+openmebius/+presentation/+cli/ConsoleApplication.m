classdef ConsoleApplication < handle
    % CONSOLEAPPLICATION Interactive presentation over the public project API.
    properties (SetAccess = private)
        Project = []
        Seed (1,1) double = 42
    end
    properties (Access = private)
        IO
        TemplateRoot string
        NextAction (1,1) double = 1
    end
    methods
        function obj = ConsoleApplication(io, templateRoot)
            obj.IO = io;
            obj.TemplateRoot = templateRoot;
        end

        function project = run(obj, directory)
            obj.IO.write("OpenMebius2 interactive CUI — ? for help, :back to cancel input, :quit to save and exit");
            finished = false;
            while ~finished
                try
                    if directory ~= ""
                        pending = directory;
                        directory = "";
                        obj.open(pending);
                    end
                    if isempty(obj.Project)
                        finished = obj.start();
                    else
                        info = obj.Project.getProjectInfo();
                        obj.IO.write(newline + "Project: " + info.Name);
                        obj.IO.write("Workflow: 1 Import → 2-4 Review inputs → 5 MDV → 6 Settings → 7 Run → 8 Results. 9 exports a script.");
                        action = obj.IO.choose("Select an action", [ ...
                            "Import experimental data"; "Experiment information (growth rate, OD)"; ...
                            "Substrate uptake rates"; "Label definitions and tracer mixtures"; ...
                            "Calculate and review MDVs"; "Add or edit calculation settings"; ...
                            "Run calculations"; "View results"; "Export replay script"; ...
                            "Show current inputs and batches"], ...
                            Default = obj.NextAction, ZeroLabel = "Save and exit");
                        switch action
                            case 0
                                finished = true;
                            case 1
                                obj.importData();
                            case 2
                                obj.editInformation();
                            case 3
                                obj.editUptake();
                            case 4
                                obj.editLabeling();
                            case 5
                                obj.calculateMDV();
                            case 6
                                obj.configureBatch();
                            case 7
                                obj.runBatches();
                            case 8
                                obj.results();
                            case 9
                                obj.exportScript();
                            case 10
                                obj.showInputs();
                        end
                    end
                catch exception
                    switch string(exception.identifier)
                        case "OpenMebius2:CUI:Quit"
                            finished = true;
                        case "OpenMebius2:CUI:Back"
                            obj.IO.write("Input canceled.");
                        otherwise
                            obj.IO.write("Error [" + string(exception.identifier) + "]: " + string(exception.message));
                    end
                end
            end
            if ~isempty(obj.Project)
                obj.Project.save();
                obj.IO.write("Saved: " + obj.Project.Paths.RootDirectory);
            end
            project = obj.Project;
        end
    end

    methods (Access = private)
        function done = start(obj)
            action = obj.IO.choose("Project", ["Create new project"; "Open existing project"], ZeroLabel = "Exit");
            done = action == 0;
            if action == 2
                obj.open(obj.IO.path("Project path", ""));
            elseif action == 1
                folders = dir(obj.TemplateRoot);
                folders = folders([folders.isdir] & ~startsWith(string({folders.name}), '.'));
                paths = string(fullfile({folders.folder}, {folders.name}));
                paths = paths(isfile(fullfile(paths, 'metabolic_network.xlsx')));
                labels = strings(size(paths));
                for i = 1:numel(paths)
                    [~, labels(i)] = fileparts(paths(i));
                end
                selected = obj.IO.choose("Model template", [labels(:); "Enter a path directly"]);
                obj.requireSelection(selected);
                if selected <= numel(paths)
                    template = paths(selected);
                else
                    template = obj.IO.path("Model template directory", "");
                end
                directory = obj.IO.path("New project directory (parent folder must exist)", "");
                [~, defaultName] = fileparts(directory);
                name = obj.IO.text("Project name", defaultName);
                author = obj.IO.text("Author", "", "May be left blank.", Required = false);
                organism = obj.IO.text("Organism", "", "May be left blank.", Required = false);
                method = obj.correctionMethod();
                obj.Project = openmebius.api.ProjectClient.create(directory, ...
                    TemplateDirectory = template, Name = name, Author = author, ...
                    Organism = organism, MDVCorrectionMethod = method, ...
                    MessageReporter = @(message) obj.message(message));
                obj.IO.write("Project created. Next, import the experiment workbooks.");
            end
        end

        function open(obj, directory)
            method = obj.correctionMethod();
            obj.Project = openmebius.api.ProjectClient.open(directory, ...
                MDVCorrectionMethod = method, MessageReporter = @(message) obj.message(message));
            if ~isempty(obj.Project.getResultIDs())
                obj.NextAction = 8;
            elseif ~isempty(obj.Project.getExperimentNames())
                obj.NextAction = 6;
            end
        end

        function method = correctionMethod(obj)
            methods = ["skew"; "matrix"; "least-squares"; "least-squares-with-fraction"];
            selected = obj.IO.choose("MDV natural isotope correction method (used in this session and in replay scripts)", methods);
            obj.requireSelection(selected);
            method = methods(selected);
        end

        function importData(obj)
            path = obj.IO.path("Experiment XLSX file or directory", "");
            if isfolder(path)
                files = dir(fullfile(path, '*.xlsx'));
                files = files(~startsWith(string({files.name}), '~$'));
                if isempty(files)
                    error("OpenMebius2:CUI:NoWorkbooks", "No XLSX files found.");
                end
                positions = obj.IO.select("Experiments to import", string({files.name}));
                paths = string(fullfile({files(positions).folder}, {files(positions).name}));
            else
                paths = path;
            end
            report = obj.Project.importExperiments(paths);
            obj.IO.write("Imported: " + numel(report.ImportedFiles) + " / Skipped (already exists): " + numel(report.SkippedFiles));
            obj.NextAction = 2;
        end

        function name = experiment(obj)
            names = obj.Project.getExperimentNames();
            if isempty(names)
                error("OpenMebius2:CUI:NoExperiments", "Import experimental data first.");
            end
            selected = obj.IO.choose("Select an experiment", names);
            obj.requireSelection(selected);
            name = names(selected);
        end

        function editInformation(obj)
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            info = tables.Information(name,:);
            obj.IO.write(info);
            mu = obj.IO.number("Growth rate mu (h^-1, positive)", info.mu, Min = 0, StrictMin = true);
            odi = obj.IO.number("Initial OD ODi (>= 0)", info.ODi, Min = 0);
            odf = obj.IO.number("Final OD ODf (> ODi)", info.ODf, Min = odi, StrictMin = true);
            if obj.IO.confirm("Save the experiment information and recalculate MDVs?", true)
                obj.Project.setExperimentInfo(name, Mu = mu, ODi = odi, ODf = odf);
                obj.IO.write("Saved the experiment information and recalculated MDVs.");
                obj.NextAction = 3;
            end
        end

        function editUptake(obj)
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Uptake(name,:));
            names = string(tables.Uptake.Properties.VariableNames);
            selected = obj.IO.choose("Select a substrate or exchange metabolite", names);
            obj.requireSelection(selected);
            value = obj.IO.number("Uptake rate (same sign and unit as the model, usually mmol/gDCW/h)", ...
                tables.Uptake{name, names(selected)});
            if obj.IO.confirm("Save the uptake rate?", true)
                obj.Project.setUptake(name, names(selected), value);
                obj.NextAction = 4;
            end
        end

        function editLabeling(obj)
            selected = obj.IO.choose("Labeling", ["Tracer mixture per experiment"; "Add or update label definitions and purity"]);
            obj.requireSelection(selected);
            if selected == 2
                obj.defineLabel();
                return
            end
            name = obj.experiment();
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Tracer(name,:));
            substrates = string(tables.Tracer.Properties.VariableNames);
            selected = obj.IO.choose("Select a labeled substrate", substrates);
            obj.requireSelection(selected);
            substrate = substrates(selected);
            definitions = obj.Project.getLabelDefinitions(substrate);
            labels = unique(definitions.Name, 'stable');
            if isempty(labels)
                error("OpenMebius2:CUI:NoLabels", "Add a matching label definition first.");
            end
            current = split(string(tables.Tracer{name, substrate}), ';');
            current = split(current, '~', 2);
            [known, previous] = ismember(current(:,1), labels);
            defaults = "1";
            if all(known)
                defaults = join(string(previous(:).'), ',');
            end
            selected = obj.IO.select("Tracers with a matching atom count", labels, defaults);
            ratios = ones(numel(selected),1)/numel(selected);
            if all(known) && isequal(selected(:), previous(:)) && size(current,2) == 2
                ratios = str2double(current(:,2));
            end
            ratios = obj.IO.ratios(numel(selected), ratios);
            obj.IO.write(table(labels(selected), ratios(:), VariableNames = ["Tracer","Ratio"]));
            if obj.IO.confirm("Save the tracer mixture?", true)
                obj.Project.setTracer(name, substrate, labels(selected), ratios);
                obj.NextAction = 5;
            end
        end

        function defineLabel(obj)
            definitions = obj.Project.getLabelDefinitions();
            obj.IO.write(definitions);
            name = obj.IO.text("Tracer name (an existing name is updated)", "");
            found = find(definitions.Name == name, 1);
            count = 6; patterns = "#100000,#000000"; ratios = [0.99;0.01];
            if ~isempty(found)
                count = definitions.AtomCount(found);
                patterns = join(definitions.Patterns{found}, ',');
                ratios = definitions.Ratios{found};
            end
            count = obj.IO.number("Number of labeled atoms", count, Min = 1, Integer = true);
            patterns = strip(split(obj.IO.text("Labeling patterns (# followed by 0/1, comma-separated)", ...
                patterns, "Example: for [1]Glc with 6 carbons, #100000,#000000"), ','));
            if numel(ratios) ~= numel(patterns)
                ratios = ones(numel(patterns),1)/numel(patterns);
            end
            ratios = obj.IO.ratios(numel(patterns), ratios);
            if obj.IO.confirm("Save the label definition?", true)
                obj.Project.setLabelDefinition(name, count, patterns, ratios);
                obj.IO.write("Definition saved. You can now select this tracer in tracer mixtures.");
            end
        end

        function calculateMDV(obj)
            report = obj.Project.calculateMDV();
            obj.IO.write("MDVs calculated and saved. Correction method: " + report.CorrectionMethod);
            for warning = report.Warnings(:).'
                obj.IO.write(warning);
            end
            name = obj.experiment();
            obj.IO.write(obj.Project.getMDVTable(name));
            obj.NextAction = 6;
        end

        function configureBatch(obj)
            names = obj.Project.getExperimentNames();
            if isempty(names)
                error("OpenMebius2:CUI:NoExperiments", "Import experiments first.");
            end
            batches = obj.Project.getBatches();
            choice = 1;
            if ~isempty(batches)
                choice = obj.IO.choose("Calculation settings", ["New batch"; batches.name + " [" + string({batches.config.status}).' + "]"]);
                obj.requireSelection(choice);
            end
            config = obj.Project.defaultBatchConfig();
            config.CIConf.grid.executionMode = 'serial';
            config.CIConf.grid.workerCount = min(4, config.CIConf.grid.workerCount);
            name = "baseline"; description = ""; defaultSelection = "all"; editID = "";
            if choice > 1
                row = choice - 1;
                config = batches.config(row);
                name = batches.name(row);
                description = batches.description(row);
                [~, selected] = ismember(string(batches.exp{row}), names);
                defaultSelection = join(string(selected), ',');
                if string(config.status) == "ready"
                    editID = batches.id(row);
                else
                    name = name + " repeat";
                    obj.IO.write("Existing results are kept; this will be added as a new batch.");
                end
            end
            name = obj.IO.text("Batch name", name);
            description = obj.IO.text("Description", description, "Optional description.", Required = false);
            selection = obj.IO.select("Experiments to use (multiple selections are fitted simultaneously)", names, defaultSelection);
            config.iteration = obj.IO.number("Number of optimization initial points", config.iteration, Min = 1, Integer = true);
            config.initialFlux.maxTime = obj.IO.number("Initial point search timeout (s)", config.initialFlux.maxTime, Min = 0, StrictMin = true);
            modes = ["serial"; "parallel"];
            selected = obj.IO.choose("Optimization execution mode (parallel requires Parallel Computing Toolbox)", ...
                modes, Default = find(modes == string(config.optimizationExecutionMode), 1));
            obj.requireSelection(selected);
            config.optimizationExecutionMode = char(modes(selected));
            if selected == 2
                config.CIConf.grid.workerCount = obj.IO.number("Maximum number of workers", ...
                    config.CIConf.grid.workerCount, Min = 1, Integer = true);
            end
            config.fluxLB = obj.IO.number("Flux lower bound (FVA)", config.fluxLB);
            config.fluxUB = obj.IO.number("Flux upper bound (FVA)", config.fluxUB, Min = config.fluxLB, StrictMin = true);
            config.fmincon.enforceFluxBounds = obj.IO.confirm("Also enforce flux bounds during optimization?", logical(config.fmincon.enforceFluxBounds));
            config.fmincon.finiteDifferenceStepSizeSearch.enabled = ...
                obj.IO.confirm("Search for the finite-difference step size?", logical(config.fmincon.finiteDifferenceStepSizeSearch.enabled));
            config = obj.confidenceSettings(config);
            seed = obj.IO.number("Random seed for the whole run", obj.Seed, Min = 0, Max = 2^32-1, Integer = true);
            obj.IO.write("Batch: " + name + " / Experiments: " + join(names(selection), ', ') + ...
                " / Initial points: " + config.iteration + " / " + string(config.optimizationExecutionMode) + " / seed: " + seed);
            if obj.IO.confirm("Save these calculation settings?", true)
                if editID == ""
                    obj.Project.addBatch(name, Experiments = names(selection), Config = config, Description = description);
                else
                    obj.Project.updateBatch(editID, name, Experiments = names(selection), Config = config, Description = description);
                end
                obj.Seed = seed;
                obj.NextAction = 7;
            end
        end

        function config = confidenceSettings(obj, config)
            defaultChoice = 1;
            if config.isCalcCI
                defaultChoice = 2 + (string(config.CIConf.algorithm) == "Grid search");
            end
            selected = obj.IO.choose("Confidence intervals", ["Do not calculate"; "Monte Carlo (parallel)"; "Grid search"], Default = defaultChoice);
            obj.requireSelection(selected);
            config.isCalcCI = selected ~= 1;
            if selected == 2
                config.CIConf.algorithm = 'Monte Carlo';
                config.CIConf.MC.iteration = obj.IO.number("Number of Monte Carlo trials", config.CIConf.MC.iteration, Min = 1, Integer = true);
            elseif selected == 3
                config.CIConf.algorithm = 'Grid search';
                modes = ["serial"; "parallel"];
                mode = obj.IO.choose("Grid search execution mode", modes, ...
                    Default = find(modes == string(config.CIConf.grid.executionMode), 1));
                obj.requireSelection(mode);
                config.CIConf.grid.executionMode = char(modes(mode));
                if mode == 2
                    config.CIConf.grid.workerCount = obj.IO.number("Maximum number of workers", ...
                        config.CIConf.grid.workerCount, Min = 1, Integer = true);
                end
                while true
                    points = obj.IO.number("Number of grid points (positive even number)", config.CIConf.grid.points, Min = 2, Integer = true);
                    if mod(points,2) == 0
                        break
                    end
                    obj.IO.write("Enter an even number.");
                end
                config.CIConf.grid.points = points;
                config.CIConf.grid.iteration = obj.IO.number("Optimizations per grid point", config.CIConf.grid.iteration, Min = 1, Integer = true);
            end
        end

        function runBatches(obj)
            obj.IO.write(obj.Project.getBatches());
            report = obj.Project.validate();
            if ~report.IsValid
                obj.IO.write(join(report.Errors, newline));
                obj.NextAction = 5;
                return
            end
            if isempty(report.ReadyBatchIDs)
                obj.IO.write("No batches are ready. To recalculate, add a new batch in the calculation settings.");
                obj.NextAction = 6;
                return
            end
            obj.IO.write("Ready batches: " + numel(report.ReadyBatchIDs) + " / seed: " + obj.Seed);
            if obj.IO.confirm("Start the calculation?", false)
                obj.Project.run(Seed = obj.Seed, ProgressReporter = @(progress) obj.progress(progress));
                obj.IO.write("Calculation finished.");
                obj.NextAction = 8;
            end
        end

        function results(obj)
            ids = obj.Project.getResultIDs();
            if isempty(ids)
                obj.IO.write("No saved results.");
                return
            end
            batches = obj.Project.getBatches();
            labels = ids;
            for i = 1:numel(ids)
                row = find(batches.id == ids(i),1);
                if ~isempty(row)
                    labels(i) = batches.name(row) + " / " + ids(i);
                end
            end
            selected = obj.IO.choose("Select a result (computed with the settings saved at the time)", labels);
            obj.requireSelection(selected);
            data = obj.Project.getResult(ids(selected));
            obj.IO.write(compose('RSS = %.8g / chi-square threshold = %.8g', data.RSS, data.threshold));
            obj.IO.write(obj.Project.getFluxTable(ids(selected)));
            fit = obj.Project.getFitTable(ids(selected));
            obj.IO.write("MDV comparison (first 20 rows)");
            obj.IO.write(fit(1:min(20,height(fit)),:));
            if height(fit) > 20 && obj.IO.confirm("Show all rows of the MDV comparison table?", false)
                obj.IO.write(fit);
            end
            obj.NextAction = 9;
        end

        function exportScript(obj)
            batches = obj.Project.getBatches();
            if isempty(batches)
                error("OpenMebius2:CUI:NoBatches", "Configure calculation settings first.");
            end
            selected = obj.IO.select("Batches to replay with the current inputs (finished batches are recalculated too)", batches.name);
            file = obj.IO.path("Output MATLAB script (.m)", ...
                fullfile(obj.Project.Paths.RootDirectory, 'replay_analysis.m'));
            seed = obj.IO.number("Random seed for the replay", obj.Seed, Min = 0, Max = 2^32-1, Integer = true);
            artifact = obj.Project.exportScript(file, BatchIDs = batches.id(selected), Seed = seed);
            obj.IO.write("Script: " + artifact.ScriptFile);
            obj.IO.write("Input snapshot: " + artifact.InputDirectory);
            obj.IO.write("Keep both together. Each run of the script creates a new project.");
            obj.Seed = seed;
            obj.NextAction = 0;
        end

        function showInputs(obj)
            tables = obj.Project.getExperimentTables();
            obj.IO.write(tables.Information);
            obj.IO.write(tables.Uptake);
            obj.IO.write(tables.Tracer);
            obj.IO.write(obj.Project.getBatches());
        end

        function message(obj, message)
            if ismember(message.Level, ["warning","error","fatal"])
                obj.IO.write("[" + message.Level + "] " + message.Text);
            end
        end

        function progress(obj, progress)
            obj.IO.write(progress.id + " " + progress.status + " " + compose('%.0f%%',100*progress.rate));
        end
    end

    methods (Static, Access = private)
        function requireSelection(value)
            if value == 0
                error("OpenMebius2:CUI:Back", "Form canceled.");
            end
        end
    end
end
