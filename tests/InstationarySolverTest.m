classdef InstationarySolverTest < matlab.unittest.TestCase
    methods (TestClassSetup)
        function paths(~)
            root = fileparts(fileparts(mfilename('fullpath')));
            addpath(fullfile(root,'src'),fullfile(root,'tests'));
        end
    end

    methods (Test)
        function ranksConstrainedTimeCourseStarts(tc)
            obj = tc.objective([0;1;2]);
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            cfg.iteration = 5;
            cfg.isINSTMFA = true;
            cfg.algorithm = 'inst-fisher';
            cfg.INSTMFA.poolMetabolite = "x";
            cfg.INSTMFA.poolSize = 1;
            cfg.INSTMFA.timePoints = obj.Input.TimePoints;
            cfg.fluxLB = -1;
            cfg.fluxUB = 1;
            settings = openmebius.application.analysis.InitialFluxSettingsMapper.fromBatchConfig(cfg);
            data = openmebius.mfa.MFAExperimentalData(ExperimentalMDV=obj.ExperimentalMDV, ...
                FragmentLabels=["m0";"m1";"m2"],FragmentMask=obj.FragmentMask);
            padded = [obj.SubstrateEMU nan(2,1)];
            input = openmebius.mfa.InitialFluxWorkflowInput(Model=obj.Model,Settings=settings, ...
                RightHandSide=obj.RightHandSide,LowerBounds=[-0.5;-0.5],UpperBounds=[0.5;0.5], ...
                ReversibleReactionIndices=[1 2],SubstrateEMUs={padded,padded,padded}, ...
                ExperimentalData=data,EffluxPenalty=obj.EffluxPenalty,EffluxProfile=obj.EffluxPenalty.Profile);
            workflow = openmebius.mfa.InitialFluxWorkflow();
            starts = workflow.run(input,Seed=53);
            tc.assertFalse(starts.IsError,starts.ErrorMessage);
            tc.verifySize(starts.Fluxes,[2 5]);
            tc.verifyGreaterThanOrEqual(min(starts.Fluxes,[],'all'),0);
            tc.verifyTrue(issorted(starts.ObjectiveValues));
            tc.verifyEqual(starts.Problem.Stoichiometry*starts.Fluxes,starts.RightHandSides,AbsTol=1e-10);
            tc.verifyEqual(starts.Problem.FluxInequalityRightHandSide,[1;1]);
            net = [1 -1]*starts.Fluxes;
            tc.verifyLessThanOrEqual(max(abs(net+0.36)),0.30+1e-8);
            tc.verifyGreaterThan(max(net)-min(net),1e-3);
            engine = openmebius.mfa.InstationaryEMU(obj);
            for j=1:5
                flux = starts.Fluxes(:,j);
                residual = obj.residuals(flux,engine.simulate(flux));
                tc.verifyEqual(starts.ObjectiveValues(j),residual'*residual,AbsTol=1e-9);
            end
            canceled = workflow.run(input,CancellationRequested=@()true);
            tc.verifyTrue(canceled.IsCanceled);
        end

        function exponentialAndSensitivityMatchClosedForm(tc)
            obj = tc.objective([0;0.1;0.6;2]);
            engine = openmebius.mfa.InstationaryEMU(obj);
            flux = [0.4;0.6];
            [y,tape] = engine.simulate(flux);
            t = engine.Times';
            x = 0.4+0.6*exp(-t);
            tc.verifyEqual(y,[x.^2;2*x.*(1-x);(1-x).^2],AbsTol=1e-13);
            d = engine.tangent(tape,[1;-1]);
            tc.verifyEqual(d,[2*x;2-4*x;-2*(1-x)].*(1-exp(-t)),AbsTol=1e-13);
            [ref,J] = engine.reference(flux,[1;-1]);
            tc.verifyEqual(ref,y,AbsTol=2e-8);
            tc.verifyEqual(J,d(:),AbsTol=2e-8);
            tc.verifySize(obj.residuals(flux,y),[9,1]);
        end

        function dynamicPrecursorAndAdjoint(tc)
            obj = tc.objective([0;0.03;0.2;1;5],true);
            engine = openmebius.mfa.InstationaryEMU(obj);
            flux = [0.32;0.68];
            [y,tape] = engine.simulate(flux,Tolerance=1e-9);
            [ref,J] = engine.reference(flux,eye(2));
            tc.verifyEqual(y,ref,AbsTol=2e-8);
            tc.verifyEqual(sum(y),ones(1,5),AbsTol=1e-12);
            tc.verifyGreaterThan(tape.levels,2);
            v = [0.6;-0.2];
            d = engine.tangent(tape,v);
            tc.verifyEqual(d(:),J*v,AbsTol=5e-8);
            w = reshape(sin(1:numel(y)),size(y));
            tc.verifyEqual(w(:)'*d(:),v'*engine.adjoint(tape,w),AbsTol=1e-12);
        end

        function sparseCollocationJacobian(tc)
            engine = openmebius.mfa.InstationaryEMU(tc.objective([0;1],true));
            x = [0.55;0.45;0.25;0.5;0.25];
            v = [0.2;0.8];
            u = [1;-1];
            dx = [1;2;0;3;4];
            f = @openmebius.mfa.InstationaryCollocation.dynamics;
            [~,J,G] = f(engine,x,v,u);
            tc.verifyTrue(issparse(J));
            h = 1e-5;
            difference = (f(engine,x+h*dx,v+h*u,u)-f(engine,x-h*dx,v-h*u,u))/(2*h);
            tc.verifyEqual(J*dx+G,difference,AbsTol=1e-9);
        end

        function threeAlgorithmsRecoverFlux(tc)
            obj = tc.objective([0;0.2;1;2]);
            for name = ["inst-fisher","inst-adjoint","inst-collocation"]
                opt = openmebius.mfa.SteadyStateOptions(Algorithm=name,MaxIterations=50);
                fit = tc.runFit(obj,opt);
                tc.verifyEqual(fit.ExitFlag,1);
                tc.verifyEqual(fit.Flux,[0.32;0.68],AbsTol=1e-6);
                tc.verifyLessThan(fit.ObjectiveValue,1e-7);
                tc.verifyGreaterThan(fit.Output.initialRSS,100);
                tc.verifyLessThan(fit.Output.referenceDifference,1e-7);
                tc.verifyLessThan(fit.Output.constrviolation,1e-9);
                tc.verifyGreaterThan(fit.Output.tangents,0);
                if name=="inst-adjoint"
                    tc.verifyGreaterThan(fit.Output.adjoints,0);
                elseif name=="inst-collocation"
                    tc.verifyEqual(fit.Output.collocation.steps,12);
                    tc.verifyLessThan(fit.Output.collocation.constrviolation,1e-5);
                end
            end
        end

        function solversSkipFragmentsPerTimePoint(tc)
            obj = tc.objective([0;0.2;1;2]);
            mask = logical([1 1 0 1;0 0 0 0;1 0 1 1]);
            y = obj.ExperimentalMDV;
            y(~mask) = NaN;
            obj = openmebius.mfa.InstationaryObjective(Problem=obj.Problem, ...
                RightHandSide=obj.RightHandSide,Model=obj.Model,SubstrateEMU=obj.SubstrateEMU, ...
                Input=obj.Input,FragmentMask=mask,ExperimentalMDV=y,EffluxPenalty=obj.EffluxPenalty);
            for name = ["inst-fisher","inst-adjoint","inst-collocation"]
                fit = tc.runFit(obj,openmebius.mfa.SteadyStateOptions(Algorithm=name,MaxIterations=50));
                tc.verifyEqual(fit.ExitFlag,1);
                tc.verifyEqual(fit.Flux,[0.32;0.68],AbsTol=1e-6);
            end
        end

        function singleIntervalZeroTurnoverAndEqualities(tc)
            obj = tc.objective([0;2]);
            engine = openmebius.mfa.InstationaryEMU(obj);
            [y,tape] = engine.simulate([0;0]);
            tc.verifyEqual(y,[1 1;0 0;0 0],AbsTol=1e-14);
            tc.verifyEqual(engine.tangent(tape,[0;1]),[0 -4;0 4;0 0],AbsTol=1e-13);
            opt = openmebius.mfa.SteadyStateOptions(Algorithm="inst-fisher");
            fit = tc.runFit(obj,opt,LinearEqualityMatrix=1,LinearEqualityRightHandSide=0.5);
            tc.verifyEqual(fit.Output.status,"fixed flux");
            tc.verifyEqual(fit.Flux,[0.5;0.5],AbsTol=1e-12);
            tc.verifyEqual(fit.Output.funcCount,1);
        end

        function respectsLimitsAndCancellation(tc)
            obj = tc.objective([0;1]);
            engine = openmebius.mfa.InstationaryEMU(obj);
            tc.verifyError(@() engine.simulate([1;0],MaxSteps=4),"OpenMebius2:INST:MeshLimit");
            tc.verifyError(@() openmebius.mfa.InstationaryEMU(tc.objective([0;1;1])), ...
                "OpenMebius2:INST:TimeOrder");
            opt = openmebius.mfa.SteadyStateOptions(Algorithm="inst-adjoint",MaxFunctionEvaluations=1);
            fit = tc.runFit(obj,opt);
            tc.verifyEqual(fit.Output.status,"evaluation limit");
            tc.verifyEqual(fit.Output.funcCount,1);
            tc.verifyEqual(fit.ExitFlag,0);
            fit = tc.runFit(obj,opt,CancellationRequested=@()true);
            tc.verifyEqual(fit.Output.status,"canceled");
            tc.verifyEqual(fit.ExitFlag,0);
            tc.verifyEqual(fit.Output.funcCount,0);
        end

        function batchLimitsReachIntegratorForAllSolvers(tc)
            obj = tc.objective([0;0.2;1;2],true);
            cfg = openmebius.domain.batch.BatchConfig.defaultConfig();
            cfg.isINSTMFA = true;
            cfg.INSTMFA.poolMetabolite = "x";
            cfg.INSTMFA.poolSize = 1;
            cfg.INSTMFA.timePoints = obj.Input.TimePoints;
            cfg.INSTMFA.maxIntegrationSteps = 8;
            cfg.INSTMFA.maxRefinementLevels = 9;
            cfg.INSTMFA.maxStepAttempts = 5;
            cfg.INSTMFA.maxKrylovDirections = 3;
            cfg.INSTMFA.referenceRelativeTolerance = 2e-10;
            cfg.INSTMFA.referenceAbsoluteTolerance = 2e-13;
            cfg.INSTMFA.constraintTolerance = 4e-7;
            cfg.INSTMFA.maxIterations = 36;
            for name = ["inst-fisher","inst-adjoint","inst-collocation"]
                cfg.algorithm = char(name);
                initial = openmebius.application.analysis.InitialFluxSettingsMapper.fromBatchConfig(cfg);
                tc.verifyEqual(initial.InstMaxIntegrationSteps,8);
                tc.verifyEqual(initial.InstMaxRefinementLevels,9);
                tc.verifyEqual(initial.InstConstraintTolerance,4e-7);
                opt = openmebius.application.analysis.SteadyStateOptionsMapper.fromBatchConfig(cfg);
                tc.verifyEqual(opt.MaxIterations,36);
                tc.verifyEqual(opt.InstMaxStepAttempts,5);
                tc.verifyEqual(opt.InstMaxKrylovDirections,3);
                tc.verifyEqual(opt.InstReferenceRelativeTolerance,2e-10);
                tc.verifyEqual(opt.InstReferenceAbsoluteTolerance,2e-13);
                tc.verifyError(@() tc.runFit(obj,opt),"OpenMebius2:INST:MeshLimit");
            end
            cfg.INSTMFA.maxIntegrationSteps = 65536;
            cfg.INSTMFA.maxRefinementLevels = 2;
            opt = openmebius.application.analysis.SteadyStateOptionsMapper.fromBatchConfig(cfg);
            tc.verifyError(@() tc.runFit(obj,opt),"OpenMebius2:INST:MeshLimit");
        end
    end

    methods (Static)
        function fit = runFit(obj,opt,varargin)
            runner = openmebius.mfa.MFAIterationRunner();
            fit = runner.run(obj.Problem,obj.RightHandSide,obj,opt,varargin{:});
        end

        function obj = objective(t,dynamic)
            if nargin<2
                dynamic = false;
            end
            model = helpers.InstationaryNetworkModel();
            p = model.Snapshot.toStruct();
            p.globalAnList(:,5) = -1;
            p.globalBnList(:,5) = -1;
            p.globalCn = true;
            p.globalCnDiag = 0;
            p.globalXn = [1 0];
            if dynamic
                p.tableEMUSizeInfo = table([1;2],[1;1],[2;1],VariableNames=["EMUSize","An","Bn"]);
                p.globalAn = zeros(1,1,2);
                p.globalBn = zeros(1,2,2);
                p.globalAn(1,1,2) = -1.3;
                p.globalBn(1,1,2) = -1.3;
                p.globalXn = zeros(1,3,2);
                p.globalXn(1,1,:) = 1;
                p.globalYn = zeros(2,3,2);
                p.globalYnList = [1 1 0 1 1 0;1 2 0 1 2 0;2 1 0 0 1 1;2 1 1 0 1 1];
                p.globalMDVList = [2 0 1 1 2];
                p.globalCn = true(1,1,2);
                p.globalCnDiag = zeros(1,2);
            end
            model.Snapshot = openmebius.domain.model.EMUNetworkSnapshot(p);
            problem = MFABraceSolverTest.problem([1;1]);
            profile = openmebius.mfa.EffluxPerturbationProfile(ReactionIndices=1, ...
                CounterReactionIndices=2,ExperimentalValues=-0.36,StandardDeviations=0.1);
            x = 0.32+0.68*exp(-t(:)');
            obj = openmebius.mfa.InstationaryObjective(Problem=problem, ...
                RightHandSide=problem.RightHandSide,Model=model,SubstrateEMU=eye(2), ...
                Input=openmebius.mfa.InstationaryInput(PoolSizes=1,TimePoints=t), ...
                FragmentMask=logical([1;0;1]),ExperimentalMDV=[x.^2;nan(size(x));(1-x).^2], ...
                EffluxPenalty=openmebius.mfa.EffluxPenalty(Profile=profile));
        end
    end
end
