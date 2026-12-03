function output = runSteadyStateTutorial(projectDirectory, options)
%RUNSTEADYSTATETUTORIAL Create and run the ecoli tutorial through the public API.
% Add src and examples to the MATLAB path before calling this function.
% The output directory must not exist. Tutorial sources are only read/copied.
% The default three optimization starts demonstrate the workflow; use more
% starts and assess fit quality for an actual analysis.
arguments
    projectDirectory (1, 1) string
    options.Experiments (1, :) string = "WT_ecoli"
    options.Iterations (1, 1) double {mustBeInteger, mustBePositive} = 3
    options.Seed (1, 1) double = 42
    options.StepSizeSearch (1, 1) logical = false
end

root = string(fileparts(fileparts(mfilename('fullpath'))));
tutorialDirectory = fullfile(root, 'tutorial', 'ecoli');
project = openmebius.api.ProjectClient.create(projectDirectory, ...
    TemplateDirectory = fullfile(tutorialDirectory, 'model'), ...
    Name = "Ecoli public API tutorial", Organism = "Escherichia coli");
files = fullfile(tutorialDirectory, 'experiments', options.Experiments + ".xlsx");
project.importExperiments(files);
project.calculateMDV();

config = project.defaultBatchConfig();
config.iteration = options.Iterations;
config.optimizationExecutionMode = 'serial';
config.fmincon.finiteDifferenceStepSizeSearch.enabled = options.StepSizeSearch;
ids = strings(numel(options.Experiments), 1);
for i = 1:numel(options.Experiments)
    ids(i) = project.addBatch(options.Experiments(i), ...
        Experiments = options.Experiments(i), Config = config);
end
report = project.validate();
assert(report.IsValid, '%s', strjoin(report.Errors, newline));
outcome = project.run(Seed = options.Seed, ProgressReporter = @printProgress);

fluxes = cell(numel(ids), 1);
fits = cell(numel(ids), 1);
rss = zeros(numel(ids), 1);
for i = 1:numel(ids)
    fluxes{i} = project.getFluxTable(ids(i));
    fits{i} = project.getFitTable(ids(i));
    result = project.getResult(ids(i));
    rss(i) = min(result.RSS);
    writetable(fluxes{i}, fullfile(project.Paths.ResultDirectory, ids(i) + "-flux.csv"), ...
        WriteRowNames = true);
    writetable(fits{i}, fullfile(project.Paths.ResultDirectory, ids(i) + "-fit.csv"));
end
output = struct('ProjectDirectory', project.Paths.RootDirectory, ...
    'BatchIDs', ids, 'RSS', rss, 'FluxTables', {fluxes}, ...
    'FitTables', {fits}, 'Outcome', outcome);
disp(table(options.Experiments(:), ids, rss, ...
    VariableNames = ["Experiment", "BatchID", "RSS"]));
end

function printProgress(progress)
fprintf('%s: %.0f%%\n', string(progress.status), 100 * progress.rate);
end
