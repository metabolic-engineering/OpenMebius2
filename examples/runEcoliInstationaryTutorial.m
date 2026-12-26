function output = runEcoliInstationaryTutorial(projectDirectory, options)
%RUNECOLIINSTATIONARYTUTORIAL Generate, correct and refit synthetic E. coli INST-MFA time courses.
% Add src and examples to the MATLAB path. Use a new project directory.
% The steady-state ecoli tutorial supplies the model, tracer, growth rate,
% uptake rates and a fitted flux distribution. Its exchange fluxes are
% capped and the result is the generating flux. Pool sizes and sampling
% times are assumptions set here. The measured spectra are never used.
%
% PoolSizes lists amounts in umol/gDCW for every balanced metabolite.
% Fluxes are in mmol/gDCW/h and times in seconds, so the INST-MFA pool
% size is amount/1000*3600. The defaults are illustrative magnitudes,
% not measurements. Replace them with literature values if needed.
%
% SourceBatch defaults to the first batch named Experiment in batch.json
% that has a result (the distributed sqp fit for each strain).
% GlucoseTracer replaces the Subs_Glc label, e.g. "[U]Glc"; "" keeps it.
% Every model fragment is written; the fit uses those marked Used.
% The amino-acid fragments map directly to their precursor EMUs, so the
% simulated values behave like free precursor pools, not protein.
% Fit=false only writes the project. Fitting both series with 3 starts
% each can take about 20 minutes.
arguments
    projectDirectory (1,1) string
    options.Experiment (1,1) string = "WT_ecoli"
    options.SourceBatch (1,1) string = ""
    options.GlucoseTracer (1,1) string = ""
    options.PoolSizes table = defaultPoolSizes()
    options.TimePoints (:,1) double {mustBeInteger,mustBeNonnegative} = ...
        [0;1;2;3;5;7;10;15;20;30;45;60;90;120]
    options.ExchangeCap (1,1) double {mustBeNonnegative,mustBeFinite} = 10
    options.NoiseSD (1,1) double {mustBePositive,mustBeFinite} = 0.01
    options.Fit (1,1) logical = true
    options.Iterations (1,1) double {mustBeInteger,mustBePositive} = 3
    options.Seed (1,1) double {mustBeInteger,mustBeNonnegative,mustBeLessThanOrEqual(options.Seed,4294967295)} = 42
end
times = options.TimePoints;
assert(numel(times)>=2 && times(1)==0 && all(diff(times)>0), ...
    "Time points must start at 0 and increase strictly.");
root = string(fileparts(fileparts(mfilename('fullpath'))));
source = fullfile(root,"tutorial","ecoli");
book = openmebius.infrastructure.experiment.ExperimentWorkbookStore().load( ...
    fullfile(source,"experiments",options.Experiment+".xlsx"));
if options.GlucoseTracer ~= ""
    book.Substrate{"Subs_Glc","Label"} = options.GlucoseTracer+"~1";
end
[sourceFlux,sourceID] = readSourceFlux(source,options.Experiment,options.SourceBatch);

project = openmebius.api.ProjectClient.create(projectDirectory, ...
    TemplateDirectory=fullfile(source,"model"), ...
    Name="E. coli (INST-MFA) - Synthetic MDVs from "+options.Experiment, ...
    Organism="Escherichia coli",MDVCorrectionMethod="skew");
paths = project.Paths;
doc = openmebius.application.model.ModelDocument(paths.ModelDirectory);
network = openmebius.application.model.StoichiometricNetworkFactory().create(doc);
model = openmebius.application.model.MetabolicModel(doc,network);
model.restoreEMUNetwork(openmebius.domain.model.EMUNetworkSnapshot( ...
    load(fullfile(paths.ModelDirectory,"metabolic_network.mat"))));

cfg = project.defaultBatchConfig();
cfg.isINSTMFA = true;
cfg.algorithm = 'inst-fisher';
cfg.iteration = options.Iterations;
cfg.INSTMFA.maxIterations = 100;
cfg.INSTMFA.maxFunctionEvaluations = 400;
cfg.INSTMFA.functionTolerance = 1e-12;
cfg.INSTMFA.optimalityTolerance = 1e-10;
cfg.INSTMFA.integrationTolerance = 1e-9;
pools = alignPools(model,options.PoolSizes);
cfg.INSTMFA.poolMetabolite = pools.Metabolite;
cfg.INSTMFA.poolSize = pools.PoolSize;
cfg.INSTMFA.timePoints = times;

% Generate from a known feasible flux, independently of any later fit.
[flux,capped] = generatingFlux(model,book,sourceFlux,options.ExchangeCap);
pools = addTurnover(model,pools,flux);
fprintf('Generating flux from %s (%s); %d exchange fluxes capped at %g.\n', ...
    options.Experiment,sourceID,capped,options.ExchangeCap);
disp(pools);
[truth,fragments,counts] = simulate(model,book,cfg,flux);
stream = RandStream('mt19937ar','Seed',options.Seed);
noisy = addNoise(truth,counts,options.NoiseSD,stream);
cases = ["Exact","Noisy"];
data = {truth,noisy};
names = cases+" "+compose("%03d sec",times);
fprintf('Writing synthetic MS inputs for %d time points per batch.\n',numel(times));
for j = 1:2
    writeSpectra(paths.ExperimentDirectory,book,model.getAtomTable(), ...
        fragments,counts,data{j},names(:,j));
end
used = ismember(fragments,string(model.getMSTable().Properties.RowNames( ...
    logical(model.getMSTable().Used))));
mask = repelem(used,counts);

% Run the same corrections, input checks and fitting as an ordinary project.
project = openmebius.api.ProjectClient.open(paths.RootDirectory,MDVCorrectionMethod="skew");
report = project.calculateMDV();
assert(report.HasCalculatedMDV,"MDV correction failed.");
ids = strings(2,1);
for j = 1:2
    cfg.INSTMFA.timePointsExpName = names(:,j);
    ids(j) = project.addBatch("E. coli synthetic - "+cases(j),Experiments=names(:,j), ...
        Config=cfg,Description="Simulated "+options.Experiment+" time course, fixed pools, "+ ...
        cases(j)+". Generation and fit seed "+string(options.Seed)+".");
end
ready = project.validate();
assert(ready.IsValid,"%s",strjoin(ready.Errors,newline));
project.save();
output = struct("ProjectDirectory",paths.RootDirectory,"SourceBatch",sourceID, ...
    "PoolSizes",pools,"Summary",table());
fits = {};
if options.Fit
    fprintf('Fitting both time courses with %d starts each.\n',cfg.iteration);
    project.run(Seed=options.Seed);
    project = openmebius.api.ProjectClient.open(paths.RootDirectory);
    fits = collectFits(project,ids,data,mask);
end
output = writeReference(output,paths.RootDirectory,model,sourceFlux,flux, ...
    fragments,counts,mask,times,data,cases,ids,fits);
if options.Fit
    disp(output.Summary);
end
end

function pools = defaultPoolSizes()
% Illustrative magnitudes in umol/gDCW (0.25 to 10 mM for 2 mL water/gDCW).
names = ["AKG";"AcCoA";"CO2_in";"DHAP";"E4P";"F6P";"FBP";"G3P";"G6P";"Gly"; ...
    "IsoCit";"MAL";"OAA";"PEP";"PGP";"PYR";"R5P";"Ru5P";"S7P";"Ser"; ...
    "Sym_SUC";"THF_in";"X5P";"x6PG"];
amount = [1;1.5;10;5;0.5;3;20;1;10;3;5;4;0.5;1;4;2;1;0.5;2;0.5;2;1;1;5];
pools = table(names,amount,VariableNames=["Metabolite","Amount_umol_per_gDCW"]);
end

function pools = alignPools(model,pools)
names = string(model.getMetaboliteTableMetabolite());
given = string(pools.Metabolite);
[found,ix] = ismember(names,given);
assert(all(found),"Pool sizes are missing for: %s.",strjoin(names(~found),", "));
amount = pools.Amount_umol_per_gDCW(ix);
assert(all(isfinite(amount) & amount>0),"Pool sizes must be positive.");
% mmol/gDCW per (mmol/gDCW/h) is hours; multiply by 3600 for seconds.
pools = table(names,amount,amount/1000*3600, ...
    VariableNames=["Metabolite","Amount_umol_per_gDCW","PoolSize"]);
end

function pools = addTurnover(model,pools,v)
S = model.getS();
[~,rows] = ismember(pools.Metabolite,string(S.Properties.RowNames));
out = max(-S{rows,:},0)*v;
pools.Turnover_s = pools.PoolSize./out;
end

function [v,id] = readSourceFlux(source,experiment,id)
% Read the best steady-state fit without opening (and touching) the tutorial.
location = openmebius.domain.project.ProjectPaths(source).resultLocation();
query = openmebius.application.result.ResultQueryService(location);
if id == ""
    batch = jsondecode(fileread(fullfile(source,"experiments","batch.json")));
    if isfield(batch,"batches")
        batch = batch.batches;
    end
    ids = string({batch(string({batch.name})==experiment).id});
    ids = ids(arrayfun(@(x) isfile(location.resultFile(x)),ids));
    assert(~isempty(ids),"No steady-state result was found for %s.",experiment);
    id = ids(1);
end
r = query.readBestFit(id);
v = h5read(location.resultFile(id),compose("/fluxResult/%04d/flux",r.RSSIdx(1)));
end

function [v,capped] = generatingFlux(model,book,v,cap)
% Keep every net flux, but cap each exchange (min of both directions).
% Steady-state labeling barely constrains exchanges, and the fit leaves
% some near 1e5, which would make the time course needlessly stiff.
S = model.getS();
pairs = model.getIdxRev();
capped = 0;
for k = 1:height(pairs)
    d = max(min(v(pairs(k,:)))-cap,0);
    v(pairs(k,:)) = v(pairs(k,:))-d;
    capped = capped+(d>0);
end
types = string(model.getSType());
rows = string(S.Properties.RowNames);
rhs = zeros(height(S),1);
rhs(types=="biomass") = book.Info.mu;
for k = find(types=="efflux")'
    substrate = string(model.getSubstrateNameFromRxnID(rows(k)));
    rhs(k) = book.Substrate{substrate,"Uptake"};
end
measured = types=="biomass" | types=="efflux";
assert(norm(S{measured,:}*v-rhs(measured),inf)<1e-6*max(1,norm(rhs,inf)), ...
    "The source fit does not match the growth and uptake rates.");
rhs(types=="independent") = S{types=="independent",:}*v;
v = S{:,:}\rhs;
assert(all(v>=-1e-9) && norm(S{:,:}*v-rhs,inf)<1e-9,"Invalid generating flux.");
v = max(v,0);
end

function [mdv,fragments,counts] = simulate(model,book,cfg,v)
S = model.getS();
rhs = S{:,:}*v;
problem = openmebius.mfa.MFAProblemFactory().create(S,model.getSType(),rhs, ...
    zeros(size(v)),cfg.fluxUB*ones(size(v)));
input = openmebius.mfa.InstationaryInputFactory().create(model, ...
    openmebius.application.analysis.InstationaryInputSpecificationMapper.fromBatchConfig(cfg));
net = model.getEMUNetworkSnapshot();
fragments = string(model.getTargetMetaboliteList());
fragments = fragments(:);
counts = net.GlobalMDVInfo(:,1)+1;
assert(isequal(net.GlobalMDVInfo(:,2),cumsum(counts)-counts+1));
obj = openmebius.mfa.InstationaryObjective(Problem=problem,RightHandSide=rhs, ...
    Model=model,SubstrateEMU=substrateEMU(model,book.Substrate), ...
    Input=input,ExperimentalMDV=zeros(sum(counts),numel(input.TimePoints)), ...
    FragmentMask=true(sum(counts),1));
engine = openmebius.mfa.InstationaryEMU(obj);
mdv = engine.reference(v,zeros(numel(v),0),RelativeTolerance=1e-11,AbsoluteTolerance=1e-14);
assert(all(isfinite(mdv),'all') && min(mdv,[],'all')>=-1e-12);
assert(max(abs(mdv-obj.predictFlux(v)),[],'all')<1e-5,"Independent ODE check failed.");
for i = 1:numel(counts)
    ix = net.GlobalMDVInfo(i,2)+(0:counts(i)-1);
    assert(max(abs(sum(mdv(ix,:),1)-1))<1e-9);
    mdv(ix,:) = max(mdv(ix,:),0);
    mdv(ix,:) = mdv(ix,:)./sum(mdv(ix,:),1);
end
end

function emu = substrateEMU(model,substrate)
% Same rule as SubstrateEMUFactory: substrates in name order, one label each.
model.substrateEMUsAll();
[~,order] = sort(string(substrate.Properties.RowNames));
labels = regexprep(string(substrate.Label(order)),"~.*","");
definitions = string(model.getTableLabelView().Name);
template = model.getLabelStructEMU();
fields = fieldnames(template);
parts = cell(numel(labels),1);
for i = 1:numel(labels)
    k = find(definitions==labels(i));
    assert(isscalar(k),"Tracer '%s' must match exactly one label definition.",labels(i));
    parts{i} = template.(fields{k});
end
emu = vertcat(parts{:});
end

function y = addNoise(y,counts,sd,stream)
% Keep the initial distribution fixed. Project each perturbed MDV onto
% the probability simplex. Boundary values are no longer Gaussian.
offset = 0;
for n = counts'
    ix = offset+(1:n);
    for j = 2:size(y,2)
        z = y(ix,j)+sd*randn(stream,n,1);
        u = sort(z,'descend');
        cut = (cumsum(u)-1)./(1:n)';
        y(ix,j) = max(z-cut(find(u>cut,1,'last')),0);
    end
    offset = offset+n;
end
end

function writeSpectra(folder,book,atoms,fragments,counts,mdv,names)
% Reapply the initial biomass mixture and the forward skew isotope
% matrix so a standard recalculation from MS recovers the target MDVs.
fraction = book.Info.ODi/book.Info.ODf;
correction = MDVCorrection();
spectra = zeros(height(book.MS),numel(fragments),numel(names));
offset = 0;
for i = 1:numel(fragments)
    n = counts(i);
    a = atoms(fragments(i),:);
    C = correction.getCorrectedMatrixSkew(a.C,a.H,a.O,a.N,a.S,a.Si, ...
        numObservedMDV=height(book.MS),numTracerCarbon=n-1);
    mixed = (1-fraction)*mdv(offset+(1:n),:);
    mixed(1,:) = mixed(1,:)+fraction;
    spectra(:,i,:) = reshape(1e5*(C*mixed),height(book.MS),1,[]);
    offset = offset+n;
end
for j = 1:numel(names)
    file = fullfile(folder,names(j)+".xlsx");
    ms = array2table(spectra(:,:,j),RowNames=book.MS.Properties.RowNames,VariableNames=fragments);
    writetable(book.Info,file,Sheet="info");
    writetable(book.Substrate,file,Sheet="substrate",WriteRowNames=true);
    writetable(ms,file,Sheet="MS",WriteRowNames=true);
end
end

function fits = collectFits(project,ids,data,mask)
fits = cell(2,1);
for j = 1:2
    r = project.getResult(ids(j));
    file = fullfile(project.Paths.ResultDirectory,ids(j)+".h5");
    fit.Flux = h5read(file,compose("/fluxResult/%04d/flux",r.RSSIdx(1)));
    fit.MDV = r.(compose("fluxResult%04d",r.RSSIdx(1))).MDV;
    fit.RSS = r.RSS;
    fit.Threshold = r.threshold;
    fitted = logical(r.MDVFragMask);
    assert(isequal(fitted(:,1),mask),"Unexpected fragment mask.");
    fit.RoundTrip = max(abs(r.MDVExp-data{j}),[],'all');
    assert(fit.RoundTrip<1e-9,"MS to MDV round trip failed.");
    check = sum(((fit.MDV(mask,:)-r.MDVExp(mask,:))/0.01).^2,'all');
    assert(isfinite(check) && abs(check-fit.RSS)<1e-6*max(1,fit.RSS),"Inconsistent saved RSS.");
    fits{j} = fit;
end
end

function output = writeReference(output,rootDirectory,model,sourceFlux,v, ...
    fragments,counts,mask,times,data,cases,ids,fits)
folder = fullfile(rootDirectory,"reference");
mkdir(folder);
S = model.getS();
rev = model.getIdxRev();
directions = table(string(S.Properties.VariableNames(:)),sourceFlux,v, ...
    VariableNames=["Direction","SourceFit","Truth"]);
net = openmebius.mfa.ReversibleFluxMapper.mapFlux(v,rev);
reactions = string(S.Properties.VariableNames(:));
reactions(rev(:,2)) = [];
fluxes = table(reactions,net,VariableNames=["Reaction","Truth"]);
labels = repelem(fragments,counts);
mass = (1:sum(counts))'-repelem(cumsum(counts)-counts,counts)-1;
nt = numel(times);
mdvs = table(repelem(times,sum(counts)),repmat(labels,nt,1),repmat(mass,nt,1), ...
    repmat(mask,nt,1),data{1}(:),data{2}(:), ...
    VariableNames=["Time_s","Fragment","MassShift","Used","Truth","Noisy"]);
if ~isempty(fits)
    names = cases+"Fit";
    rss = zeros(2,1);
    limit = zeros(2,1);
    trip = zeros(2,1);
    errors = zeros(2,1);
    for j = 1:2
        directions.(names(j)) = fits{j}.Flux;
        fitted = openmebius.mfa.ReversibleFluxMapper.mapFlux(fits{j}.Flux,rev);
        fluxes.(names(j)) = fitted;
        mdvs.(names(j)) = fits{j}.MDV(:);
        rss(j) = fits{j}.RSS;
        limit(j) = fits{j}.Threshold;
        trip(j) = fits{j}.RoundTrip;
        errors(j) = max(abs(fitted-net));
    end
    output.Summary = table(cases',ids,rss,limit,trip,errors, ...
        VariableNames=["Case","BatchID","RSS","Threshold95","MaxMDVRoundTripError","MaxNetFluxError"]);
    writetable(output.Summary,fullfile(folder,"summary.csv"));
end
writetable(directions,fullfile(folder,"directional-fluxes.csv"));
writetable(fluxes,fullfile(folder,"fluxes.csv"));
writetable(mdvs,fullfile(folder,"mdv.csv"));
writetable(output.PoolSizes,fullfile(folder,"pool-sizes.csv"));
output.Fluxes = fluxes;
output.DirectionalFluxes = directions;
output.MDV = mdvs;
end
