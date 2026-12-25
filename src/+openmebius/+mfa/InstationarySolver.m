classdef InstationarySolver
    % Bounded local optimization of the time-course residual. The default
    % builds a small Jacobian. The adjoint variant only needs J*d and J'*w.
    methods (Static)
        function result = solve(objective,settings,options)
            started = tic;
            domain = openmebius.mfa.BraceFluxDomain(objective.Problem,objective.RightHandSide, ...
                settings.ConstraintTolerance,options.LinearEqualityMatrix,options.LinearEqualityRightHandSide);
            stop = options.CancellationRequested;
            report = options.MessageReporter;
            engine = openmebius.mfa.InstationaryEMU(objective);
            x = options.InitialIndependentValues;
            if isempty(x)
                x = objective.Problem.extractIndependentValues(objective.RightHandSide);
            elseif numel(x)~=numel(domain.Origin)
                error("OpenMebius2:INST:InitialDimension","Provide one value per independent flux.");
            end
            z = domain.Basis'*(x(:)-domain.Origin);
            if any(~isfinite(z)) || any(domain.A*z>domain.B+domain.Tolerance)
                z = domain.start();
            end
            if any(domain.A*z>domain.B+domain.Tolerance)
                error("OpenMebius2:INST:Infeasible","Could not find a feasible directional start.");
            end
            p = numel(z);
            map = domain.Map;
            mask = objective.FragmentMask;
            sigma = objective.MeasurementStandardDeviation;
            efflux = objective.EffluxPenalty.jacobian(map);
            matrixFree = settings.Algorithm=="inst-adjoint";
            if ~matrixFree
                geometry = openmebius.mfa.BraceLocalGeometry(efflux);
            end
            calls = 0;
            tangents = 0;
            adjoints = 0;
            steps = 0;
            iterations = 0;
            trace = zeros(0,6);
            status = "iteration limit";
            success = false;
            collocation = [];
            [r,mdv,tape] = evaluate(z);
            if isempty(tape)
                result = openmebius.mfa.MFAIterationResult( ...
                    IndependentValues=domain.Origin+domain.Basis*z,Flux=domain.Offset+map*z, ...
                    MDV=nan(size(objective.ExperimentalMDV)),ObjectiveValue=Inf,ExitFlag=0, ...
                    Output=struct("algorithm",settings.Algorithm,"status","canceled", ...
                    "iterations",0,"funcCount",0,"elapsed",toc(started)));
                return
            end
            startZ = z;
            startRSS = r'*r;
            report("info",compose("INST %s, %d directions, initial RSS %.8g.", ...
                settings.Algorithm,p,startRSS));
            if settings.Algorithm=="inst-collocation" && p>0 && ~limit()
                % A simultaneous state/flux fit provides a candidate. Test
                % it in the continuous model before Fisher refinement.
                [proposal,collocation] = openmebius.mfa.InstationaryCollocation.solve( ...
                    engine,objective,domain,z,settings,stop,tape);
                iterations = collocation.iterations;
                calls = calls+collocation.funcCount;
                if ~limit() && feasible(proposal)
                    [candidate,y,trial] = evaluate(proposal);
                    if ~isempty(candidate) && norm(candidate)<norm(r)
                        z = proposal;
                        r = candidate;
                        mdv = y;
                        tape = trial;
                    end
                end
            end
            damping = 1e-3;
            radius = max(1,norm(r));
            while ~limit()
                if p==0
                    status = "fixed flux";
                    success = true;
                    break
                end
                iterations = iterations+1;
                if matrixFree
                    gradient = reverse(r);
                else
                    J = zeros(numel(r),p);
                    unit = eye(p);
                    for j = 1:p
                        if stop()
                            break
                        end
                        J(:,j) = forward(unit(:,j));
                    end
                    gradient = J'*r;
                end
                if stop()
                    break
                elseif any(~isfinite(gradient))
                    status = "invalid sensitivity";
                    break
                elseif norm(gradient,inf)<=settings.OptimalityTolerance
                    status = "gradient tolerance";
                    success = true;
                    break
                end
                slack = domain.B-domain.A*z;
                if matrixFree
                    [Q,K] = krylov();
                    if stop()
                        break
                    elseif isempty(Q)
                        success = true;
                        status = "projected gradient tolerance";
                        break
                    end
                    reduced = openmebius.mfa.BraceLocalGeometry(efflux*Q);
                end
                accepted = false;
                for attempt = 1:settings.InstMaxStepAttempts
                    if limit(false)
                        break
                    end
                    if matrixFree
                        H = reduced.fisherFactor(K,damping);
                        [coeff,ok] = reduced.trustStep(H,r,domain.A*Q,slack,radius,domain.LeastSquaresOptions);
                        if ok
                            step = Q*coeff;
                            change = K*coeff;
                        end
                    else
                        H = geometry.fisherFactor(J,damping);
                        [step,ok] = geometry.trustStep(H,r,domain.A,slack,radius,domain.LeastSquaresOptions);
                        if ok
                            change = J*step;
                        end
                    end
                    if ~ok || any(~isfinite(step))
                        status = "subproblem failure";
                        break
                    end
                    if norm(step,inf)<=settings.StepTolerance
                        status = "step tolerance";
                        success = true;
                        break
                    end
                    predicted = -change'*(2*r+change);
                    if feasible(z+step) && predicted>0
                        [candidate,y,trial] = evaluate(z+step);
                    else
                        candidate = [];
                    end
                    actual = -inf;
                    if ~isempty(candidate)
                        actual = (r-candidate)'*(r+candidate);
                    end
                    distance = norm(change);
                    [next,accepted,rho] = openmebius.mfa.BraceLocalGeometry.updateRadius( ...
                        radius,actual,predicted,distance);
                    trace(end+1,:) = [iterations r'*r radius distance rho accepted]; %#ok<AGROW>
                    radius = next;
                    if accepted
                        z = z+step;
                        mdv = y;
                        tape = trial;
                        r = candidate;
                        damping = max(1e-12,damping/3);
                        if actual<=settings.FunctionTolerance
                            success = true;
                            status = "function tolerance";
                        end
                        break
                    end
                    damping = min(1e12,damping*10);
                end
                if success || ~accepted
                    if ~success && status=="iteration limit" && ~limit(false)
                        status = "rejected steps";
                    end
                    break
                end
            end
            if ~success && calls>=settings.MaxFunctionEvaluations
                status = "evaluation limit";
            end
            flux = domain.Offset+map*z;
            discrepancy = NaN;
            initialChecked = NaN;
            if ~stop()
                checked = referenceMDV(flux);
                discrepancy = max(abs(mdv-checked),[],'all');
                mdv = checked;
                r = objective.residuals(flux,mdv);
                if any(~isfinite(r)) || any(~isfinite(mdv),'all')
                    error("OpenMebius2:INST:InvalidFit","Nonfinite reference trajectory.");
                end
                if discrepancy>max(5*settings.InstTolerance,1e-7)
                    success = false;
                    status = "integration disagreement";
                end
                if settings.RejectWorseThanInitial && ...
                        r'*r > startRSS+settings.ObjectiveIncreaseTolerance && ~isequal(z,startZ)
                    initialFlux = domain.Offset+map*startZ;
                    initialMDV = referenceMDV(initialFlux);
                    initialR = objective.residuals(initialFlux,initialMDV);
                    initialChecked = initialR'*initialR;
                    if initialChecked<r'*r
                        z = startZ;
                        flux = initialFlux;
                        mdv = initialMDV;
                        r = initialR;
                        status = "initial fit retained";
                        success = false;
                    end
                end
            end
            if stop()
                success = false;
                status = "canceled";
            end
            independent = domain.Origin+domain.Basis*z;
            problem = objective.Problem;
            rhs = problem.composeRightHandSide(independent,BaseRightHandSide=objective.RightHandSide);
            violation = max([0;abs(problem.Stoichiometry*flux-rhs); ...
                domain.FluxLower-flux;flux-domain.FluxUpper; ...
                problem.FluxInequalityMatrix*flux-problem.FluxInequalityRightHandSide]);
            if ~isempty(options.LinearEqualityMatrix)
                violation = max([violation;abs(options.LinearEqualityMatrix*independent- ...
                    options.LinearEqualityRightHandSide)]);
            end
            if violation>domain.Tolerance
                error("OpenMebius2:INST:Infeasible","Final flux violates a linear constraint.");
            end
            output = struct("algorithm",settings.Algorithm,"status",status, ...
                "iterations",iterations,"funcCount",calls,"tangents",tangents, ...
                "adjoints",adjoints,"integrationSteps",steps,"trustHistory",trace, ...
                "referenceDifference",discrepancy,"initialRSS",startRSS, ...
                "checkedInitialRSS",initialChecked,"constrviolation",violation, ...
                "collocation",collocation,"elapsed",toc(started));
            report("info",compose("INST %s. RSS %.8g, %d evaluations, MDV check %.3g.", ...
                status,r'*r,calls,discrepancy));
            result = openmebius.mfa.MFAIterationResult(IndependentValues=independent, ...
                Flux=flux,MDV=mdv,ObjectiveValue=r'*r,ExitFlag=double(success),Output=output);

            function done = limit(checkIterations)
                if nargin==0
                    checkIterations = true;
                end
                done = stop() || calls>=settings.MaxFunctionEvaluations || ...
                    (checkIterations && iterations>=settings.MaxIterations);
            end

            function ok = feasible(point)
                ok = all(isfinite(point)) && all(domain.A*point<=domain.B+domain.Tolerance);
            end

            function y = referenceMDV(f)
                y = engine.reference(f, ...
                    RelativeTolerance=settings.InstReferenceRelativeTolerance, ...
                    AbsoluteTolerance=settings.InstReferenceAbsoluteTolerance);
            end

            function [res,pred,record] = evaluate(point)
                f = domain.Offset+map*point;
                calls = calls+1;
                res = [];
                pred = [];
                record = [];
                try
                    [pred,record] = engine.simulate(f,Tolerance=settings.InstTolerance, ...
                        MaxSteps=settings.InstMaxIntegrationSteps, ...
                        MaxRefinementLevels=settings.InstMaxRefinementLevels, ...
                        CancellationRequested=stop);
                    steps = steps+record.steps;
                    res = objective.residuals(f,pred);
                    if any(~isfinite(res)) || any(~isfinite(pred),'all')
                        error("OpenMebius2:INST:InvalidFit","Nonfinite residuals.");
                    end
                catch exception
                    if strcmp(exception.identifier,'OpenMebius2:INST:Canceled')
                        return
                    end
                    if calls==1 || ~ismember(string(exception.identifier), ...
                            ["OpenMebius2:INST:MeshLimit","OpenMebius2:INST:InvalidFit"])
                        rethrow(exception)
                    end
                    res = [];
                end
            end

            function dr = forward(direction)
                tangents = tangents+1;
                dy = engine.tangent(tape,map*direction);
                dr = [reshape(dy(mask,:)/sigma,[],1);efflux*direction];
            end

            function g = reverse(w)
                adjoints = adjoints+1;
                count = nnz(mask)*size(mdv,2);
                weights = zeros(size(mdv));
                weights(mask,:) = reshape(w(1:count),nnz(mask),size(mdv,2))/sigma;
                g = map'*engine.adjoint(tape,weights) + efflux'*w(count+1:end);
            end

            function [basis,images] = krylov()
                % Keep a feasible descent direction even at a corner, then
                % expand with J'*(J*q). Solve the constrained trust problem
                % in this space, retaining the original linear inequalities.
                width = min(settings.InstMaxKrylovDirections,p);
                basis = zeros(p,0);
                images = zeros(numel(r),0);
                u = -gradient/max(1,norm(gradient));
                if any(domain.A*u>slack)
                    [u,~,~,flag] = lsqlin(speye(p),u,domain.A,max(0,slack), ...
                        [],[],[],[],[],domain.LeastSquaresOptions);
                    if flag<=0
                        error("OpenMebius2:INST:ProjectionFailed","Gradient projection failed.");
                    end
                end
                if norm(u)<=settings.StepTolerance
                    return
                end
                for k = 1:width
                    if stop() || norm(u)==0
                        break
                    end
                    q = u/norm(u);
                    action = forward(q);
                    basis(:,k) = q;
                    images(:,k) = action;
                    if k==width
                        break
                    end
                    u = reverse(action);
                    original = norm(u);
                    for pass = 1:2
                        u = u-basis*(basis'*u);
                    end
                    if norm(u)<=1e-12*original
                        break
                    end
                end
            end
        end
    end
end
