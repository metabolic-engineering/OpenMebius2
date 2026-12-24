function output = runInstationaryTutorial(projectDirectory, options)
%RUNINSTATIONARYTUTORIAL Generate, correct and refit two synthetic TCA time courses.
% Add src and examples to the MATLAB path. Use a new project directory.
% The original tutorial supplies the model, pool sizes and input settings.
% Its experimental mass spectra and optimization results are never used.
arguments
    projectDirectory (1,1) string
    options.Iterations (1,1) double {mustBeInteger,mustBePositive} = 3
    options.Seed (1,1) double {mustBeInteger,mustBeNonnegative,mustBeLessThanOrEqual(options.Seed,4294967295)} = 42
end
root = string(fileparts(fileparts(mfilename('fullpath'))));
source = fullfile(root,"tutorial","TCA (INST-MFA)");
batch = jsondecode(fileread(fullfile(source,"experiments","batch.json")));
if isfield(batch,"batches")
    batch = batch.batches;
end
template = batch(1).config.INSTMFA;
book = openmebius.infrastructure.experiment.ExperimentWorkbookStore().load( ...
    fullfile(source,"experiments","00 sec.xlsx"));
project = openmebius.api.ProjectClient.create(projectDirectory, ...
    TemplateDirectory=fullfile(source,"model"),Name="TCA (INST-MFA2) - Synthetic MDVs", ...
    Organism="Artificial",MDVCorrectionMethod="skew");
paths = project.Paths;
cfg = project.defaultBatchConfig();
cfg.isINSTMFA = true;
cfg.algorithm = 'inst-fisher';
cfg.iteration = options.Iterations;
cfg.INSTMFA.maxIterations = 60;
cfg.INSTMFA.maxFunctionEvaluations = 200;
cfg.INSTMFA.functionTolerance = 1e-12;
cfg.INSTMFA.optimalityTolerance = 1e-10;
cfg.INSTMFA.poolMetabolite = string(template.poolMetabolite(:));
cfg.INSTMFA.poolSize = template.poolSize(:);
cfg.INSTMFA.timePoints = template.timePoints(:);
cfg.INSTMFA.integrationTolerance = 1e-9;
times = cfg.INSTMFA.timePoints;

% Generate from known feasible fluxes, independently of any previous fit.
doc = openmebius.application.model.ModelDocument(paths.ModelDirectory);
network = openmebius.application.model.StoichiometricNetworkFactory().create(doc);
model = openmebius.application.model.MetabolicModel(doc,network);
model.restoreEMUNetwork(openmebius.domain.model.EMUNetworkSnapshot( ...
    load(fullfile(paths.ModelDirectory,"metabolic_network.mat"))));
[truth,flux,fragments,counts] = simulateTCA(model,book,cfg);
stream = RandStream('mt19937ar','Seed',options.Seed);
noisy = addNoise(truth,counts,stream);
cases = ["Exact","Noisy"];
data = {truth,noisy};
names = cases+" "+compose("%02d sec",times);
fprintf('Writing synthetic MS inputs for %d time points per batch.\n',numel(times));
for j = 1:2
    writeSpectra(paths.ExperimentDirectory,book,model.getAtomTable(), ...
        fragments,counts,data{j},names(:,j));
end

% Run the same corrections, input checks and fitting as an ordinary project.
project = openmebius.api.ProjectClient.open(paths.RootDirectory,MDVCorrectionMethod="skew");
report = project.calculateMDV();
assert(report.HasCalculatedMDV,"MDV correction failed.");
ids = strings(2,1);
for j = 1:2
    cfg.INSTMFA.timePointsExpName = names(:,j);
    ids(j) = project.addBatch("TCA synthetic - "+cases(j),Experiments=names(:,j), ...
        Config=cfg,Description="Simulated time course, fixed pools, "+cases(j)+ ...
        ". Generation and fit seed "+string(options.Seed)+".");
end
ready = project.validate();
assert(ready.IsValid,"%s",strjoin(ready.Errors,newline));
fprintf('Fitting both time courses with %d starts each.\n',cfg.iteration);
project.run(Seed=options.Seed);
project = openmebius.api.ProjectClient.open(paths.RootDirectory);
output = compareFits(project,ids,cases,model,flux,fragments,counts,times,data);
disp(output.Summary);
end

function [mdv,v,fragments,counts] = simulateTCA(model,book,cfg)
S = model.getS();
rhs = zeros(height(S),1);
[found,rows] = ismember(["biomass","r1","r8","r9","r10","r11_rev"],string(S.Properties.RowNames));
assert(all(found) && isnan(book.Substrate{"Subs_Glu","Uptake"}) && ...
    isnan(book.Substrate{"Subs_CO2","Uptake"}),"Unexpected TCA constraints.");
rhs(rows) = [book.Info.mu;book.Substrate{"Subs_Pyr","Uptake"};0.20;0.40;0.10;2.00];
v = S{:,:}\rhs;
assert(all(v>=0) && norm(S{:,:}*v-rhs,inf)<1e-12,"Invalid generating flux.");
problem = openmebius.mfa.MFAProblemFactory().create(S,model.getSType(),rhs, ...
    zeros(size(v)),cfg.fluxUB*ones(size(v)));
input = openmebius.mfa.InstationaryInputFactory().create(model, ...
    openmebius.application.analysis.InstationaryInputSpecificationMapper.fromBatchConfig(cfg));
model.substrateEMUsAll();
tracer = model.getLabelStructEMU();
labels = book.Substrate{["Subs_CO2","Subs_Glu","Subs_Pyr"],"Label"};
assert(isequal(string(labels(:)),["12C1~1";"Glutamate~1";"Pyruvate~1"]), ...
    "Unexpected TCA labeling inputs.");
net = model.getEMUNetworkSnapshot();
fragments = string(model.getTargetMetaboliteList());
fragments = fragments(:);
counts = net.GlobalMDVInfo(:,1)+1;
assert(isequal(net.GlobalMDVInfo(:,2),cumsum(counts)-counts+1));
obj = openmebius.mfa.InstationaryObjective(Problem=problem,RightHandSide=rhs, ...
    Model=model,SubstrateEMU=[tracer.x12C1;tracer.Glutamate;tracer.Pyruvate], ...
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

function y = addNoise(y,counts,stream)
% Keep the initial distribution fixed. Project each perturbed MDV onto
% the probability simplex. Boundary values are no longer Gaussian.
offset = 0;
for n = counts'
    ix = offset+(1:n);
    for j = 2:size(y,2)
        z = y(ix,j)+0.01*randn(stream,n,1);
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

function output = compareFits(project,ids,cases,model,v,fragments,counts,times,data)
folder = fullfile(project.Paths.RootDirectory,"reference");
mkdir(folder);
S = model.getS();
net = openmebius.mfa.ReversibleFluxMapper.mapFlux(v,model.getIdxRev());
fit = zeros(numel(v),2);
prediction = cell(2,1);
rss = zeros(2,1);
limit = zeros(2,1);
errors = zeros(2,1);
for j = 1:2
    r = project.getResult(ids(j));
    file = fullfile(project.Paths.ResultDirectory,ids(j)+".h5");
    fit(:,j) = h5read(file,compose("/fluxResult/%04d/flux",r.RSSIdx(1)));
    prediction{j} = r.(compose("fluxResult%04d",r.RSSIdx(1))).MDV;
    rss(j) = r.RSS;
    limit(j) = r.threshold;
    errors(j) = max(abs(r.MDVExp-data{j}),[],'all');
    assert(errors(j)<1e-9 && all(r.MDVFragMask(:)),"MS to MDV round trip failed.");
    check = sum(((prediction{j}-r.MDVExp)/0.01).^2,'all');
    assert(isfinite(check) && abs(check-rss(j))<1e-8,"Inconsistent saved RSS.");
end
fittedNet = openmebius.mfa.ReversibleFluxMapper.mapFlux(fit,model.getIdxRev());
result = project.getFluxTable(ids(1));
directions = table(string(S.Properties.VariableNames(:)),v,fit(:,1),fit(:,2), ...
    VariableNames=["Direction","Truth","ExactFit","NoisyFit"]);
fluxes = table(string(result.Properties.RowNames(:)),net,fittedNet(:,1),fittedNet(:,2), ...
    VariableNames=["Reaction","Truth","ExactFit","NoisyFit"]);
labels = repelem(fragments,counts);
mass = (1:sum(counts))'-repelem(cumsum(counts)-counts,counts)-1;
mdvs = table(repelem(times,sum(counts)),repmat(labels,numel(times),1), ...
    repmat(mass,numel(times),1),data{1}(:),data{2}(:),prediction{1}(:),prediction{2}(:), ...
    VariableNames=["Time_s","Fragment","MassShift","Truth","Noisy","ExactFit","NoisyFit"]);
summary = table(cases',ids,rss,limit,errors,max(abs(fittedNet-net),[],1)', ...
    VariableNames=["Case","BatchID","RSS","Threshold95","MaxMDVRoundTripError","MaxNetFluxError"]);
writetable(directions,fullfile(folder,"directional-fluxes.csv"));
writetable(fluxes,fullfile(folder,"fluxes.csv"));
writetable(mdvs,fullfile(folder,"mdv.csv"));
writetable(summary,fullfile(folder,"summary.csv"));
output = struct("ProjectDirectory",project.Paths.RootDirectory,"Summary",summary, ...
    "Fluxes",fluxes,"DirectionalFluxes",directions,"MDV",mdvs);
end
