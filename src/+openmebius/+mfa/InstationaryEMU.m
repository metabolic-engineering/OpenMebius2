classdef InstationaryEMU
    % Size-ordered transient EMU model. Fixed pool sizes and input labeling.
    % The forward, tangent and discrete adjoint use exactly the same mesh.
    properties (SetAccess=private)
        Blocks = {}
        Fragment
        Initial
        Times
        NFlux
    end
    methods
        function obj = InstationaryEMU(objective)
            net = objective.Model.getEMUNetworkSnapshot();
            if net.GlobalMDVSize~=size(objective.ExperimentalMDV,1)
                error("OpenMebius2:InstationaryObjective:PredictedMDVDimensionMismatch", ...
                    "The EMU fragment count must match the experimental MDV rows.");
            end
            obj.Times = objective.Input.TimePoints;
            if any(diff(obj.Times)<=0)
                error("OpenMebius2:INST:TimeOrder","Measurement times must increase strictly.");
            end
            obj.NFlux = numel(objective.Problem.LowerBounds);
            calc = openmebius.mfa.EMUMDVCalculator();
            C = calc.substituteCn(net,objective.Input.PoolSizes);
            index = zeros(size(net.GlobalXn));
            nstate = 0;
            for k = 1:height(net.TableEMUSizeInfo)
                n = net.TableEMUSizeInfo.An(k);
                index(1:n,1:k+1,k) = reshape(nstate+(1:n*(k+1)),n,k+1);
                nstate = nstate+n*(k+1);
            end
            obj.Initial = zeros(nstate,1);
            obj.Initial(index(index>0)) = net.GlobalXn(index>0);
            for k = 1:height(net.TableEMUSizeInfo)
                n = net.TableEMUSizeInfo.An(k);
                if n==0
                    continue
                end
                b = net.TableEMUSizeInfo.Bn(k);
                rate = C(1:n,k);
                block.n = n;
                block.b = b;
                block.mass = k+1;
                block.rows = reshape(index(1:n,1:k+1,k),[],1);
                block.input = openmebius.mfa.InstationaryExpression(net,index,objective.SubstrateEMU,k);
                % [M N] = diag(1/pool) [A -B]. Keep all structural terms
                % even at zero flux, since their derivatives may be nonzero.
                fixed = rate.*net.GlobalAn(1:n,1:n,k);
                if b>0
                    fixed = [fixed,-rate.*net.GlobalBn(1:n,1:b,k)]; %#ok<AGROW>
                end
                block.base = fixed(:);
                a = net.GlobalAnList;
                y = net.GlobalBnList;
                if isempty(a), a = zeros(0,5); end
                if isempty(y), y = zeros(0,5); end
                a = a(a(:,1)==k,:);
                y = y(y(:,1)==k,:);
                y(:,4) = y(:,4)+n;
                y(:,5) = -y(:,5);
                list = [a;y];
                ix = list(:,3) + n*(list(:,4)-1);
                block.scatter = sparse(ix,list(:,2),list(:,5).*rate(list(:,3)), ...
                    n*(n+b),obj.NFlux);
                obj.Blocks{end+1} = block;
            end
            obj.Fragment = openmebius.mfa.InstationaryExpression(net,index,[],0);
        end

        function [mdv,tape] = simulate(obj,flux,options)
            arguments
                obj
                flux (:,1) double {mustBeFinite}
                options.Tolerance (1,1) double {mustBePositive,mustBeFinite} = 1e-6
                options.MaxSteps (1,1) double {mustBeFinite,mustBeInteger,mustBePositive} = 16384
                options.MaxRefinementLevels (1,1) double ...
                    {mustBeFinite,mustBeInteger,mustBeGreaterThanOrEqual(options.MaxRefinementLevels,2)} = 24
                options.CancellationRequested (1,1) function_handle = @()false
            end
            % Refine intervals where the coarse and bisected trajectories
            % disagree at common nodes. Each panel has four equal steps.
            edges = obj.Times;
            sample = (1:numel(edges))';
            previous = [];
            cache = cell(numel(obj.Blocks),1);
            for level = 1:options.MaxRefinementLevels
                if options.CancellationRequested()
                    error("OpenMebius2:INST:Canceled","INST integration canceled.");
                end
                steps = 4*(numel(edges)-1);
                if steps>options.MaxSteps
                    error("OpenMebius2:INST:MeshLimit", ...
                        "INST integration needs %d steps for the next mesh (limit %d, tolerance %.3g). " + ...
                        "Increase Max integration steps or relax Integration tolerance.", ...
                        steps,options.MaxSteps,options.Tolerance);
                end
                if any(diff(edges)<=0)
                    break
                end
                mesh = obj.grid(edges,sample);
                [X,cache,operators] = obj.sweep(flux,mesh,cache);
                if any(~isfinite(X),'all')
                    break
                end
                if ~isempty(previous)
                    diffAtNodes = max(abs(X(:,common)-previous),[],1);
                    err = max(reshape(diffAtNodes(2:end),4,[]),[],1)';
                    if max(err)<=options.Tolerance
                        mdv = obj.Fragment.evaluate(X(:,mesh.samples));
                        tape = struct('state',X,'mesh',mesh,'transitions',{operators}, ...
                            'errorEstimate',max(err),'steps',numel(mesh.group),'levels',level);
                        return
                    end
                    refine = reshape(repelem(err>options.Tolerance,diff(old)),[],1);
                else
                    refine = true(numel(edges)-1,1);
                end
                previous = X;
                old = [1;1+cumsum(1+refine)];
                next = zeros(old(end),1);
                next(old) = edges;
                ids = find(refine);
                next(old(ids)+1) = (edges(ids)+edges(ids+1))/2;
                edges = next;
                sample = old(sample);
                common = [1; 1+cumsum(reshape(repelem(1+refine,4),[],1))];
            end
            error("OpenMebius2:INST:MeshLimit", ...
                "Exponential integration did not meet tolerance %.3g at refinement level %d (limit %d).", ...
                options.Tolerance,level,options.MaxRefinementLevels);
        end


        function [mdv,J] = reference(obj,flux,map,options)
            % Independent size-by-size stiff integration. Integrate the
            % continuous variational equations if directions are supplied.
            arguments
                obj
                flux (:,1) double
                map double = zeros(numel(flux),0)
                options.RelativeTolerance (1,1) double {mustBePositive} = 1e-9
                options.AbsoluteTolerance (1,1) double {mustBePositive} = 1e-12
            end
            p = size(map,2);
            nt = numel(obj.Times);
            X = zeros(numel(obj.Initial),nt,p+1);
            trajectories = cell(size(obj.Blocks));
            for k = 1:numel(obj.Blocks)
                block = obj.Blocks{k};
                n = block.n;
                m = block.mass;
                nb = block.b;
                ix = block.rows;
                L = reshape(block.base+block.scatter*flux,n,[]);
                A = kron(speye(p+1),kron(speye(m),sparse(L(:,1:n))));
                B = kron(speye(p+1),kron(speye(m),sparse(L(:,n+1:end))));
                directions = block.scatter*map;
                for j = 1:p
                    dL = reshape(directions(:,j),n,[]);
                    rows = j*n*m+(1:n*m);
                    A(rows,1:n*m) = kron(speye(m),sparse(dL(:,1:n)));
                    B(rows,1:nb*m) = kron(speye(m),sparse(dL(:,n+1:end)));
                end
                start = [obj.Initial(ix);zeros(p*n*m,1)];
                if block.input.Dynamic
                    fun = @(t,x) A*x + forcing(t);
                else
                    b0 = forcing(obj.Times(1));
                    fun = @(~,x) A*x + b0;
                end
                opt = odeset('Jacobian',A,'RelTol',options.RelativeTolerance, ...
                    'AbsTol',options.AbsoluteTolerance);
                curve = ode15s(fun,obj.Times,start,opt);
                trajectories{k} = curve;
                X(ix,:,:) = permute(reshape(deval(curve,obj.Times),n*m,p+1,nt),[1 3 2]);
            end
            [mdv,val] = obj.Fragment.evaluate(X(:,:,1));
            J = zeros(numel(mdv),p);
            if p>0
                d = obj.Fragment.tangent(val,reshape(X(:,:,2:end),numel(obj.Initial),[]));
                J = reshape(d,[],p);
            end

            function value = forcing(t)
                state = zeros(numel(obj.Initial),p+1);
                if block.input.Dynamic
                    for previous = 1:k-1
                        ids = obj.Blocks{previous}.rows;
                        state(ids,:) = reshape(deval(trajectories{previous},t),[],p+1);
                    end
                end
                [Y,v] = block.input.evaluate(state(:,1));
                if p>0
                    Y = [Y block.input.tangent(v,state(:,2:end))];
                end
                value = B*Y(:);
            end
        end

        function output = tangent(obj,tape,direction)
            % Frechet derivatives of the exact step for its polynomial
            % forcing. No perturbations of fluxes or numerical differences.
            mesh = tape.mesh;
            dx = zeros(size(tape.state));
            for k = 1:numel(obj.Blocks)
                block = obj.Blocks{k};
                s = block.n;
                m = block.mass;
                op = tape.transitions{k};
                [Y,values] = block.input.evaluate(tape.state);
                if block.input.Dynamic
                    dY = block.input.tangent(values,dx);
                else
                    dY = zeros(size(Y));
                end
                V = obj.inputs(Y,mesh,block);
                dV = obj.inputs(dY,mesh,block);
                X = reshape(tape.state(block.rows,1:end-1),s,[]);
                F = zeros(size(X));
                dL = reshape(block.scatter*direction,s,[]);
                for j = 1:numel(op)
                    cols = (1:m)'+m*(mesh.steps{j}-1);
                    cols = cols(:);
                    E = op(j).E;
                    F(:,cols) = E(:,s+1:end)*dV(:,cols);
                    if any(dL,'all')
                        D = zeros(size(op(j).H));
                        D(1:s,1:s+block.b) = mesh.h(j)*dL;
                        L = obj.frechet(op(j).H,D);
                        F(:,cols) = F(:,cols)+L(1:s,:)*[X(:,cols);V(:,cols)];
                    end
                end
                dx(block.rows,:) = obj.advance(zeros(s,m),F,mesh,op);
            end
            [~,vals] = obj.Fragment.evaluate(tape.state(:,mesh.samples));
            output = obj.Fragment.tangent(vals,dx(:,mesh.samples));
        end

        function gradient = adjoint(obj,tape,weight)
            % Transpose of tangent on the frozen grid. Accumulate all
            % time points and mass bins before applying L_exp(H', W).
            mesh = tape.mesh;
            [~,vals] = obj.Fragment.evaluate(tape.state(:,mesh.samples));
            lambda = zeros(size(tape.state));
            lambda(:,mesh.samples) = obj.Fragment.transposeAction(vals,weight);
            gradient = zeros(obj.NFlux,1);
            for k = numel(obj.Blocks):-1:1
                block = obj.Blocks{k};
                s = block.n;
                m = block.mass;
                op = tape.transitions{k};
                [Y,values] = block.input.evaluate(tape.state);
                V = obj.inputs(Y,mesh,block);
                X = reshape(tape.state(block.rows,1:end-1),s,[]);
                W = reshape(lambda(block.rows,:),s,m,[]);
                for t = numel(mesh.group):-1:1
                    W(:,:,t) = W(:,:,t)+op(mesh.group(t)).E(:,1:s)'*W(:,:,t+1);
                end
                W = reshape(W(:,:,2:end),s,[]);
                dV = zeros(size(V));
                for j = 1:numel(op)
                    cols = (1:m)'+m*(mesh.steps{j}-1);
                    cols = cols(:);
                    dV(:,cols) = op(j).E(:,s+1:end)'*W(:,cols);
                    dE = zeros(size(op(j).H));
                    dE(1:s,:) = W(:,cols)*[X(:,cols);V(:,cols)]';
                    L = obj.frechet(op(j).H',dE);
                    dL = mesh.h(j)*L(1:s,1:s+block.b);
                    gradient = gradient + block.scatter'*dL(:);
                end
                if block.input.Dynamic
                    dv = reshape(dV,block.b,5,m,[]);
                    dy = reshape(permute(dv,[1 3 2 4]),block.b*m,[])*mesh.weights';
                    lambda = lambda + block.input.transposeAction(values,dy);
                end
            end
        end
    end

    methods (Access=private)
        function [X,cache,operators] = sweep(obj,flux,mesh,cache)
            X = zeros(numel(obj.Initial),numel(mesh.group)+1);
            operators = cell(size(obj.Blocks));
            for k = 1:numel(obj.Blocks)
                block = obj.Blocks{k};
                s = block.n;
                m = block.mass;
                b = block.b;
                coef = reshape(block.base+block.scatter*flux,s,s+b);
                order = 1 + 4*block.input.Dynamic;
                V = obj.inputs(block.input.evaluate(X),mesh,block);
                F = zeros(s,numel(mesh.group)*m);
                list = cache{k};
                op = repmat(struct('H',[],'E',[],'h',[]),1,numel(mesh.h));
                for j = 1:numel(mesh.h)
                    h = mesh.h(j);
                    hit = [];
                    if ~isempty(list)
                        hit = find([list.h]==h,1);
                    end
                    if isempty(hit)
                        % The augmented exponential integrates a polynomial
                        % input in scaled time. No inverse of M is needed.
                        H = zeros(s+order*b);
                        H(1:s,1:s+b) = h*coef;
                        H(s+1:end-b,s+b+1:end) = eye((order-1)*b);
                        transition = expm(H);
                        op(j) = struct('H',H,'E',transition(1:s,:),'h',h);
                        list = [list op(j)]; %#ok<AGROW>
                    else
                        op(j) = list(hit);
                    end
                    cols = (1:m)'+m*(mesh.steps{j}-1);
                    cols = cols(:);
                    F(:,cols) = op(j).E(:,s+1:end)*V(:,cols);
                end
                cache{k} = list;
                operators{k} = op;
                X(block.rows,:) = obj.advance(reshape(obj.Initial(block.rows),s,m),F,mesh,op);
            end
        end
    end

    methods (Static,Access=private)
        function out = advance(initial,F,mesh,op)
            [n,m] = size(initial);
            N = numel(mesh.group);
            F = reshape(F,n,m,N);
            out = zeros(n,m,N+1);
            out(:,:,1) = initial;
            for t = 1:N
                out(:,:,t+1) = op(mesh.group(t)).E(:,1:n)*out(:,:,t)+F(:,:,t);
            end
            out = reshape(out,n*m,N+1);
        end

        function V = inputs(Y,mesh,block)
            if block.input.Dynamic
                d = reshape(Y*mesh.weights,block.b,block.mass,5,[]);
                V = reshape(permute(d,[1 3 2 4]),5*block.b,[]);
            else
                V = reshape(Y(:,1:end-1),block.b,block.mass*numel(mesh.group));
            end
        end

        function L = frechet(H,D)
            % Upper right block equals the Frechet derivative in direction D.
            n = size(H,1);
            U = expm([H D;zeros(n) H]);
            L = U(1:n,n+1:end);
        end

        function mesh = grid(edges,sample)
            persistent W
            if isempty(W)
                % For each of the four steps map the five panel samples
                % to derivatives of their degree-four interpolant at its
                % left endpoint, in units of one step.
                W = zeros(5,20);
                for j = 0:3
                    V = ((0:4)'-j).^(0:4)./factorial(0:4);
                    W(:,5*j+(1:5)) = V' \ eye(5);
                end
            end
            panels = numel(edges)-1;
            [mesh.h,~,groups] = unique(diff(edges)/4);
            mesh.group = reshape(repelem(groups,4),[],1);
            mesh.steps = cell(numel(mesh.h),1);
            for j = 1:numel(mesh.h)
                mesh.steps{j} = reshape(find(mesh.group==j),1,[]);
            end
            mesh.samples = 1+(sample-1)*4;
            [row,col,value] = find(W);
            i = row+4*(0:panels-1);
            j = col+20*(0:panels-1);
            mesh.weights = sparse(i(:),j(:),repmat(value,panels,1),4*panels+1,20*panels);
        end
    end
end
