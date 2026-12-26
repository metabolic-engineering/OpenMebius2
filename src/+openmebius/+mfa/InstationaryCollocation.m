classdef InstationaryCollocation
    % Simultaneous flux and state fit on a trapezoidal transcription.
    % The optimized flux is independently reintegrated by InstationarySolver.
    methods (Static)
        function [z,output] = solve(engine,objective,domain,start,settings,stop,tape)
            steps = settings.InstCollocationSteps;
            h = reshape(repelem(diff(engine.Times)/steps,steps),[],1);
            N = numel(h);
            n = numel(engine.Initial);
            p = numel(start);
            samples = 1:steps:N+1;
            map = domain.Map;
            D = kron(spdiags(h/2,0,N,N),speye(n));
            shift = kron(spdiags(ones(N,1),-1,N,N),speye(n));
            mask = objective.FragmentMask;
            sigma = objective.MeasurementStandardDeviation;
            efflux = objective.EffluxPenalty.jacobian(map);
            % Interpolate a feasible-model trajectory only for initialization.
            times = [engine.Times(1);engine.Times(1)+cumsum(h)];
            times(samples) = engine.Times;
            meshTimes = engine.Times(1)+[0;cumsum(tape.mesh.h(tape.mesh.group))];
            meshTimes(tape.mesh.samples) = engine.Times;
            X0 = interp1(meshTimes,tape.state',times,'linear')';
            initial = [start;reshape(X0(:,2:end),[],1)];
            A = [sparse(domain.A) sparse(numel(domain.B),n*N)];
            opt = optimoptions('fmincon','Algorithm','interior-point','Display','off', ...
                'SpecifyObjectiveGradient',true,'SpecifyConstraintGradient',true, ...
                'HessianApproximation','lbfgs','MaxIterations',max(1,floor(settings.MaxIterations/2)), ...
                'MaxFunctionEvaluations',max(1,floor((settings.MaxFunctionEvaluations-1)/2)), ...
                'ConstraintTolerance',domain.Tolerance,'OptimalityTolerance',settings.OptimalityTolerance, ...
                'StepTolerance',settings.StepTolerance,'OutputFcn',@(~,~,~)stop());
            [u,cost,flag,out] = fmincon(@loss,initial,A,domain.B,[],[],[],[],@constraints,opt);
            z = u(1:p);
            output = struct("funcCount",out.funcCount,"iterations",out.iterations, ...
                "exitflag",flag,"constrviolation",out.constrviolation, ...
                "gridRSS",cost,"steps",N,"states",n*N);

            function [value,g] = loss(u)
                X = [engine.Initial,reshape(u(p+1:end),n,N)];
                [pred,v] = engine.Fragment.evaluate(X(:,samples));
                r = objective.residuals(domain.Offset+map*u(1:p),pred);
                value = r'*r;
                if nargout>1
                    w = zeros(size(pred));
                    nr = nnz(mask)*numel(samples);
                    w(mask,:) = 2*reshape(r(1:nr),nnz(mask),numel(samples))/sigma;
                    d = zeros(size(X));
                    d(:,samples) = engine.Fragment.transposeAction(v,w);
                    g = [2*efflux'*r(nr+1:end);reshape(d(:,2:end),[],1)];
                end
            end

            function [c,ceq,GC,GCe] = constraints(u)
                c = [];
                GC = [];
                X = [engine.Initial,reshape(u(p+1:end),n,N)];
                flux = domain.Offset+map*u(1:p);
                F = zeros(size(X));
                Fx = cell(1,N+1);
                Fz = cell(1,N+1);
                for t = 1:N+1
                    if nargout>2
                        [F(:,t),Fx{t},Fz{t}] = openmebius.mfa.InstationaryCollocation.dynamics( ...
                            engine,X(:,t),flux,map);
                    else
                        F(:,t) = openmebius.mfa.InstationaryCollocation.dynamics(engine,X(:,t),flux,map);
                    end
                end
                ceq = reshape(diff(X,1,2),[],1) - D*reshape(F(:,1:N)+F(:,2:end),[],1);
                if nargout>2
                    % Only adjacent state blocks are coupled. Eliminate x0.
                    right = blkdiag(Fx{2:end});
                    column = -D*(vertcat(Fz{1:N})+vertcat(Fz{2:end}));
                    state = speye(n*N)-shift-D*(right+shift*right);
                    GCe = [sparse(column) state]';
                end
            end
        end

        function [F,J,G] = dynamics(engine,x,flux,map)
            nstate = numel(x);
            F = zeros(nstate,1);
            if nargout>1
                local = cell(size(engine.Blocks));
                upstream = cell(size(engine.Blocks));
                G = zeros(nstate,size(map,2));
            end
            for j = 1:numel(engine.Blocks)
                block = engine.Blocks{j};
                s = block.n;
                m = block.mass;
                ix = block.rows;
                L = reshape(block.base+block.scatter*flux,s,[]);
                [input,v] = block.input.evaluate(x);
                Z = [reshape(x(ix),s,m);reshape(input,block.b,m)];
                F(ix) = reshape(L*Z,[],1);
                if nargout>1
                    local{j} = kron(speye(m),sparse(L(:,1:s)));
                    if block.input.Dynamic
                        N = kron(speye(m),sparse(L(:,s+1:end)));
                        upstream{j} = N*block.input.jacobian(v);
                    else
                        upstream{j} = sparse(numel(ix),nstate);
                    end
                    G(ix,:) = kron(sparse(Z'),speye(s))*(block.scatter*map);
                end
            end
            if nargout>1
                J = blkdiag(local{:})+vertcat(upstream{:});
            end
        end
    end
end
