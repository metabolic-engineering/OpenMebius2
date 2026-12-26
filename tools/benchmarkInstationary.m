function [fits,checks] = benchmarkInstationary(algorithms)
%BENCHMARKINSTATIONARY Compare local fits from a common TCA start.
% Run from a fresh MATLAB process. The tutorial files are read only.
arguments
    algorithms (1,:) string = ["inst-fisher","interior-point"]
end
root = fileparts(fileparts(mfilename("fullpath")));
addpath(fullfile(root,"src"));
folder = fullfile(root,"tutorial","TCA (INST-MFA)");
modelDir = fullfile(folder,"model");
doc = openmebius.application.model.ModelDocument(modelDir);
network = openmebius.application.model.StoichiometricNetworkFactory().create(doc);
model = openmebius.application.model.MetabolicModel(doc,network);
model.restoreEMUNetwork(openmebius.domain.model.EMUNetworkSnapshot( ...
    load(fullfile(modelDir,"metabolic_network.mat"))));
model.substrateEMUsAll();
tracer = model.getLabelStructEMU();
substrate = [tracer.x12C1;tracer.Glutamate;tracer.Pyruvate];
batch = jsondecode(fileread(fullfile(folder,"experiments","batch.json")));
cfg = batch.batches(1).config;
read = @(path) h5read(fullfile(folder,"results","35F09236211D6C86.h5"),path);
rhs = read("/initialFlux/rhs");
rhs = rhs(:,1);
input = openmebius.mfa.InstationaryInputFactory().create(model, ...
    openmebius.application.analysis.InstationaryInputSpecificationMapper.fromBatchConfig(cfg));
problem = openmebius.mfa.MFAProblemFactory().create(model.getS(),model.getSType(), ...
    rhs,read("/fluxVariability/fluxLB"),read("/fluxVariability/fluxUB"));
problem = openmebius.mfa.BraceFluxDomain.directionalProblem(problem, ...
    model.getIdxRev(),[cfg.fluxLB cfg.fluxUB]);
domain = openmebius.mfa.BraceFluxDomain(problem,rhs,1e-8);
seed = domain.start();
x = domain.Origin+domain.Basis*seed;
flux = domain.Offset+domain.Map*seed;
mask = logical(read("/MDVFragMask"));
objective = openmebius.mfa.InstationaryObjective(Problem=problem,RightHandSide=rhs, ...
    Model=model,SubstrateEMU=substrate,Input=input,ExperimentalMDV=read("/MDVExp"), ...
    FragmentMask=mask(:));
engine = openmebius.mfa.InstationaryEMU(objective);
[ref,D] = engine.reference(flux,domain.Map);
[pred,tape] = engine.simulate(flux);
derivatives = zeros(size(D));
for j = 1:size(D,2)
    d = engine.tangent(tape,domain.Map(:,j));
    derivatives(:,j) = d(:);
end
w = reshape(sin(1:numel(pred)),size(pred));
adjoint = domain.Map'*engine.adjoint(tape,w);
initial = objective.residuals(flux,ref);
legacy = objective.predictFlux(flux);
checks = table(initial'*initial,max(abs(pred-ref),[],'all'), ...
    max(abs(derivatives-D),[],'all'),norm(adjoint-derivatives'*w(:),inf), ...
    max(abs(legacy-ref),[],'all'), ...
    VariableNames=["InitialRSS","MDVError","SensitivityError","AdjointError","LegacyMDVError"]);
disp(checks)
assert(checks.MDVError<1e-6 && checks.SensitivityError<1e-5 && ...
    checks.AdjointError<1e-8 && checks.LegacyMDVError<1e-4);
runner = openmebius.mfa.MFAIterationRunner();
fits = table();
for name = algorithms
    % One central difference width, no extra multistart or width trials.
    settings = openmebius.mfa.SteadyStateOptions(Algorithm=name, ...
        EnforceFluxBounds=true,StepSizeSearchEnabled=false,FiniteDifferenceType="central", ...
        FiniteDifferenceStepSize=1e-6,MaxIterations=45,MaxFunctionEvaluations=200);
    cpu = cputime;
    timer = tic;
    result = runner.run(problem,rhs,objective,settings,InitialIndependentValues=x);
    elapsed = toc(timer);
    processorTime = cputime-cpu;
    checked = engine.reference(result.Flux);
    r = objective.residuals(result.Flux,checked);
    difference = max(abs(checked-result.MDV),[],'all');
    if isfield(result.Output,'referenceDifference')
        % The INST solver returns the checked MDV. Compare the trajectory
        % actually used by the optimizer with the independent integration.
        difference = result.Output.referenceDifference;
    end
    fits = [fits;table(name,elapsed,processorTime,result.Output.funcCount,result.Output.iterations, ...
        result.ExitFlag,result.ObjectiveValue,r'*r,difference, ...
        VariableNames=["Algorithm","Seconds","CPUSeconds","Evaluations","Iterations","ExitFlag", ...
        "RSS","ReferenceRSS","MDVError"])]; %#ok<AGROW>
    disp(fits(end,:))
end
end
