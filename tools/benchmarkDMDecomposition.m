function [summary, samples] = benchmarkDMDecomposition(cycles, options)
%BENCHMARKDMDECOMPOSITION Compare the forward MDV calls in one MATLAB process.
% From the repository root, run in a fresh MATLAB session with Git on PATH.
%   addpath("tools")
%   [summary, samples] = benchmarkDMDecomposition();
% In a second process, run benchmarkDMDecomposition(2, ReverseModels = true).
% One cycle contains all six orders of the three implementations.

arguments
    cycles (1, 1) double {mustBeInteger, mustBePositive} = 2
    options.ReverseModels (1, 1) logical = false
end

root = string(fileparts(fileparts(mfilename("fullpath"))));
revision = "de36588720a6793d21b63f083c3c647fb06aac9f";
scratch = string(tempname);
mkdir(scratch);
originalPath = path;
cleanup = onCleanup(@() restoreEnvironment(originalPath, scratch));
prepareVariants(root, scratch, revision);
addpath(fullfile(root, "src"), scratch);
orders = repmat(flipud(perms(1:3)), cycles, 1);
fprintf("MATLAB %s, %s, %d threads, %d rounds\n", ...
    version, computer, maxNumCompThreads, size(orders, 1));

summary = table();
samples = table();
folders = ["ecoli", "TCA (INST-MFA)"];
if options.ReverseModels
    folders = flip(folders);
end
for folder = folders
    project = fullfile(root, "tutorial", folder);
    modelDir = fullfile(project, "model");
    document = openmebius.application.model.ModelDocument(modelDir);
    network = openmebius.application.model.StoichiometricNetworkFactory() ...
        .create(document);
    payload = load(fullfile(modelDir, "metabolic_network.mat"));
    constructors = { ...
        @() beforeDM.domain.model.EMUNetworkSnapshot(payload), ...
        @() sizeOnly.domain.model.EMUNetworkSnapshot(payload), ...
        @() openmebius.domain.model.EMUNetworkSnapshot(payload)};
    models = { ...
        beforeDM.application.model.MetabolicModel(document, network), ...
        sizeOnly.application.model.MetabolicModel(document, network), ...
        openmebius.application.model.MetabolicModel(document, network)};
    for i = 1:3
        models{i}.restoreEMUNetwork(constructors{i}());
    end
    snapshots = cellfun(@(m) m.getEMUNetworkSnapshot(), models, ...
        UniformOutput = false);
    assert(isequaln(snapshots{1}.toStruct(), snapshots{2}.toStruct(), ...
        snapshots{3}.toStruct()), "The cached network data differ.");
    assert(all(cellfun(@numel, snapshots{2}.DMBlocks) == ...
        (payload.tableEMUSizeInfo.An > 0)));
    fprintf("%s, %d EMUs, %d DM blocks\n", folder, ...
        sum(payload.tableEMUSizeInfo.An), sum(cellfun(@numel, snapshots{3}.DMBlocks)));

    [row, trials] = measure(folder, "snapshot", constructors, 50, orders);
    summary = [summary; row]; %#ok<AGROW>
    samples = [samples; trials]; %#ok<AGROW>

    % A common, deterministic load for comparing both modes on both networks.
    [flux, substrate, pools, times] = fixedInputs(payload);
    steady = @(m) m.calculateMDV(flux, substrate);
    transient = @(m) m.calculateMDVTimeCourse(flux, substrate, pools, times);
    [tutorial, mode] = tutorialInputs(project, models{3}, folder);
    jobs = {steady, transient, tutorial};
    names = ["fixed-steady", "fixed-transient", mode];
    for j = 1:numel(jobs)
        job = jobs{j};
        calls = {@() job(models{1}), @() job(models{2}), @() job(models{3})};
        count = 1;
        if endsWith(names(j), "steady")
            count = 100;
        end
        [row, trials] = measure(folder, names(j), calls, count, orders);
        summary = [summary; row]; %#ok<AGROW>
        samples = [samples; trials]; %#ok<AGROW>
    end
end
disp(summary)
end

function [summary, samples] = measure(model, scenario, calls, count, orders)
% Warm up the JIT and solvers. Do all validation outside the timed regions.
outputs = cell(1, 3);
for i = 1:3
    for warmup = 1:2
        outputs{i} = calls{i}();
    end
end
beforeError = NaN;
controlError = NaN;
if scenario ~= "snapshot"
    assert(isequal(size(outputs{1}), size(outputs{2}), size(outputs{3})));
    assert(all(cellfun(@(v) ~isempty(v) && all(isfinite(v), "all"), outputs)));
    beforeError = max(abs(outputs{1} - outputs{3}), [], "all");
    controlError = max(abs(outputs{2} - outputs{3}), [], "all");
end

rounds = size(orders, 1);
elapsed = zeros(rounds, 3);
for r = 1:rounds
    for i = orders(r, :)
        evaluate = calls{i};
        start = tic;
        for iteration = 1:count
            value = evaluate(); %#ok<NASGU>
        end
        elapsed(r, i) = 1000 * toc(start) / count;
    end
end
samples = table(repmat(model, rounds, 1), repmat(scenario, rounds, 1), ...
    (1:rounds)', join(string(orders), "-", 2), repmat(count, rounds, 1), ...
    elapsed(:, 1), elapsed(:, 2), elapsed(:, 3), VariableNames = ...
    ["Model","Scenario","Round","Order","Calls","BeforeMs","SizeOnlyMs","DmMs"]);
med = median(elapsed, 1);
summary = table(model, scenario, med(1), med(2), med(3), ...
    med(1)/med(3), med(2)/med(3), beforeError, controlError, VariableNames = ...
    ["Model","Scenario","BeforeMs","SizeOnlyMs","DmMs","Speedup", ...
    "VsSizeOnly","MaxAbsBefore","MaxAbsSizeOnly"]);
fprintf("  %-20s  before %9.4f  size-only %9.4f  DM %9.4f ms\n", ...
    scenario, med(1), med(2), med(3));
end

function [flux, substrate, pools, times] = fixedInputs(payload)
list = payload.globalYnList;
flux = 1 + mod((1:max([payload.globalAnList(:, 2); payload.globalBnList(:, 2)]))', 5)/3;
pools = 0.5 + (1:size(payload.globalCn, 2))'/5;
times = [0, 0.05, 0.25, 0.4, 1, 2, 4, 10];
substrate = zeros(max(list(:, 5)), size(payload.globalXn, 2));
for entry = list(list(:, 4) == 1, :)'
    n = entry(1);
    row = entry(5);
    p = 0.1 + mod(row, 8)/10;
    substrate(row, 1:n+1) = arrayfun( ...
        @(j) nchoosek(n, j)*p^j*(1-p)^(n-j), 0:n);
end
end

function [job, mode] = tutorialInputs(project, model, folder)
% Follow the substrate order and tracer definitions in the two tutorials.
model.substrateEMUsAll();
tr = model.getLabelStructEMU();
if folder == "ecoli"
    file = fullfile(project, "results", "bat_dd0eff6798474f24b58b6657e5dd0354.h5");
    ranking = h5read(file, "/RSSIndex");
    group = sprintf("/fluxResult/%04d", ranking(1));
    flux = h5read(file, group + "/flux");
    substrate = [tr.x12C2; tr.x12C1; tr.x_1_Glc; tr.x12C1];
    job = @(m) m.calculateMDV(flux, substrate);
    mode = "tutorial-steady";
    saved = h5read(file, group + "/MDV");
    assert(max(abs(job(model) - saved(:))) < 1e-8);
else
    file = fullfile(project, "results", "35F09236211D6C86.h5");
    % This tutorial contains initial candidates only, no fitted fluxes.
    candidates = h5read(file, "/initialFlux/flux");
    flux = candidates(:, 1);
    substrate = [tr.x12C1; tr.Glutamate; tr.Pyruvate];
    batch = jsondecode(fileread(fullfile(project, "experiments", "batch.json")));
    config = batch.config.INSTMFA;
    assert(isequal(string(model.getMetaboliteTableMetabolite()), ...
        string(config.poolMetabolite)));
    job = @(m) m.calculateMDVTimeCourse( ...
        flux, substrate, config.poolSize, config.timePoints);
    mode = "tutorial-transient";
end
assert(isequal(string(model.getModelRxnRev().Properties.RowNames), ...
    string(h5read(file, "/model/modelRevID"))));
end

function prepareVariants(root, scratch, revision)
% Only these three classes changed. Keep the working tree untouched and
% run both variants alongside the real application in isolated packages.
files = ["+domain/+model/EMUNetworkSnapshot.m", ...
    "+mfa/EMUMDVCalculator.m", "+application/+model/MetabolicModel.m"];
for file = files
    relative = "src/+openmebius/" + file;
    [status, original] = system(sprintf('git -C "%s" show %s:%s', ...
        root, revision, relative));
    assert(status == 0, "Git cannot read the pre-DM revision %s.", revision);
    current = string(fileread(fullfile(root, relative)));
    if endsWith(file, "EMUNetworkSnapshot.m")
        % Control for caching, ODE tolerances and the analytic Jacobian.
        % The identity order and two boundaries give one block per size.
        target = "[order, ~, bounds, ~] = dmperm(pattern);";
        assert(count(current, target) == 1, "Check the size-only control.");
        current = replace(current, target, "order = 1:n; bounds = [1, n+1];");
    end
    writeVariant(scratch, "beforeDM", file, string(original));
    writeVariant(scratch, "sizeOnly", file, current);
end
end

function writeVariant(scratch, package, file, source)
if endsWith(file, "EMUNetworkSnapshot.m")
    % Its own static calls span multiple lines.
    source = replace(source, "openmebius.domain.model", package + ".domain.model");
else
    source = replace(source, "openmebius.domain.model.EMUNetworkSnapshot", ...
        package + ".domain.model.EMUNetworkSnapshot");
    source = replace(source, "openmebius.mfa.EMUMDVCalculator", ...
        package + ".mfa.EMUMDVCalculator");
end
destination = fullfile(scratch, "+" + package, file);
mkdir(fileparts(destination));
writelines(source, destination, Encoding = "UTF-8");
end

function restoreEnvironment(originalPath, scratch)
path(originalPath);
rmdir(scratch, "s");
end
