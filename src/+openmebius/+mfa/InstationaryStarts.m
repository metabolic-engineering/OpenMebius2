classdef InstationaryStarts
    % Feasible one-way flux starts ranked by the actual time-course RSS.
    methods (Static)
        function result = generate(problem,input,policy,options)
            timer = tic;
            stop = options.CancellationRequested;
            settings = input.Settings;
            % The substrate template pads unused mass channels with NaN.
            if any(cellfun(@(emu) ~isequaln(emu,input.SubstrateEMUs{1}),input.SubstrateEMUs))
                error("OpenMebius2:INST:ChangingInput", ...
                    "Use the same substrate labeling at every time point of a time course.");
            end
            seed = problem;
            if settings.RestrictFreeEffluxSeeds && input.EffluxProfile.MeasurementCount>0
                % Measurement windows apply only to the initial points.
                [lo,hi,G,b] = policy.apply(problem.LowerBounds,problem.UpperBounds, ...
                    input.EffluxProfile,SigmaMultiplier=settings.FreeEffluxSeedSigmaMultiplier, ...
                    ReversibleReactionIndices=input.ReversibleReactionIndices);
                seed = openmebius.mfa.MFAProblem(Stoichiometry=problem.Stoichiometry, ...
                    RightHandSide=problem.RightHandSide,IndependentMask=problem.IndependentMask, ...
                    LowerBounds=lo,UpperBounds=hi,BoundaryReactionMask=problem.BoundaryReactionMask, ...
                    FluxInequalityMatrix=[problem.FluxInequalityMatrix;G], ...
                    FluxInequalityRightHandSide=[problem.FluxInequalityRightHandSide;b]);
            end
            domain = openmebius.mfa.BraceFluxDomain(seed,input.RightHandSide,settings.InstConstraintTolerance);
            inst = openmebius.mfa.InstationaryInputFactory().create(input.Model,settings.InstSpecification);
            objective = openmebius.mfa.InstationaryObjective(Problem=problem, ...
                RightHandSide=input.RightHandSide,Model=input.Model,Input=inst, ...
                SubstrateEMU=input.SubstrateEMUs{1},ExperimentalMDV=input.ExperimentalData.ExperimentalMDV, ...
                FragmentMask=input.ExperimentalData.FragmentMask,EffluxPenalty=input.EffluxPenalty);
            engine = openmebius.mfa.InstationaryEMU(objective);
            stream = RandStream.getGlobalStream();
            if options.Seed~=0
                stream = RandStream('mt19937ar','Seed',options.Seed);
            end
            count = input.IterationCount;
            n = numel(domain.Offset);
            flux = zeros(n,count);
            rhs = zeros(numel(input.RightHandSide),count);
            scores = zeros(1,count);
            scale = max(1,max(domain.FluxLower));
            for j = 1:count
                if stop()
                    result = openmebius.mfa.InitialFluxWorkflowResult.canceled(Problem=problem);
                    return
                end
                if toc(timer)>options.MaxTime
                    result = openmebius.mfa.InitialFluxWorkflowResult.failure( ...
                        "Time limit for generating INST initial fluxes exceeded.",Problem=problem);
                    return
                end
                if j==1 || isempty(domain.Lower)
                    z = domain.start();
                else
                    % Moderate targets avoid concentrating starts near a
                    % large, otherwise arbitrary exchange-rate cap.
                    target = min(domain.FluxUpper,domain.FluxLower+scale*10.^(2*rand(stream,n,1)-1.5));
                    [z,~,~,flag] = lsqlin(domain.Map,target-domain.Offset,domain.A,domain.B, ...
                        [],[],domain.Lower,domain.Upper,[],domain.LeastSquaresOptions);
                    if flag<=0
                        error("OpenMebius2:INST:ProjectionFailed","Failed to project a starting flux.");
                    end
                    % Projections can coincide on a tight measurement bound.
                    % Draw inside a feasible chord to diversify those starts.
                    slack = max(0,domain.B-domain.A*z);
                    for attempt = 1:10
                        direction = randn(stream,size(z));
                        slope = domain.A*direction;
                        cap = scale/max(realmin,norm(domain.Map*direction,inf));
                        loStep = max([-cap;slack(slope<0)./slope(slope<0)]);
                        hiStep = min([cap;slack(slope>0)./slope(slope>0)]);
                        if hiStep-loStep>domain.Tolerance
                            z = z+(loStep+(hiStep-loStep)*rand(stream))*direction;
                            break
                        end
                    end
                end
                if any(~isfinite(z)) || any(domain.A*z>domain.B+domain.Tolerance)
                    error("OpenMebius2:INST:Infeasible","Infeasible INST starting point.");
                end
                flux(:,j) = domain.Offset+domain.Map*z;
                rhs(:,j) = problem.composeRightHandSide(domain.Origin+domain.Basis*z, ...
                    BaseRightHandSide=input.RightHandSide);
                try
                    y = engine.simulate(flux(:,j),Tolerance=settings.InstTolerance, ...
                        MaxSteps=settings.InstMaxIntegrationSteps, ...
                        MaxRefinementLevels=settings.InstMaxRefinementLevels,CancellationRequested=stop);
                catch exception
                    if ~strcmp(exception.identifier,'OpenMebius2:INST:Canceled')
                        rethrow(exception)
                    end
                    result = openmebius.mfa.InitialFluxWorkflowResult.canceled(Problem=problem);
                    return
                end
                r = objective.residuals(flux(:,j),y);
                scores(j) = r'*r;
                if ~isfinite(scores(j))
                    error("OpenMebius2:INST:InvalidFit","Invalid starting time-course RSS.");
                end
            end
            [scores,order] = sort(scores);
            result = openmebius.mfa.InitialFluxWorkflowResult.success(Problem=problem, ...
                Fluxes=flux(:,order),RightHandSides=rhs(:,order),ObjectiveValues=scores);
            options.MessageReporter("info",compose("INST ranked %d starts. Best RSS %.8g.",count,scores(1)));
        end
    end
end
