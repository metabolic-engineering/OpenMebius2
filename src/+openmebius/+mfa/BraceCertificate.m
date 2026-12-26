classdef BraceCertificate
    % Independent branch-and-bound verification in the original flux box.
    % No floating-point null-space, model simplification, QP multiplier
    % or decision of the numerical search is trusted by this verifier.
    methods (Static)
        function report = verify(objective, values, options)
            arguments
                objective (1,1) openmebius.mfa.SteadyStateObjective
                values (:,1) double {mustBeFinite}
                options.LinearEqualityMatrix double {mustBeFinite} = []
                options.LinearEqualityRightHandSide (:,1) double {mustBeFinite} = []
                options.MaxNodes (1,1) double {mustBeInteger,mustBePositive,mustBeFinite} = 255
                options.MaxSeconds (1,1) double {mustBePositive} = 60
                options.AbsoluteGap (1,1) double {mustBeNonnegative,mustBeFinite} = 1e-6
                options.RelativeGap (1,1) double {mustBeNonnegative,mustBeFinite} = 1e-4
                options.CancellationRequested (1,1) function_handle = @() false
            end
            import openmebius.mfa.BraceInterval
            import openmebius.mfa.BraceCertificate
            started = tic;
            p = objective.Problem;
            S = p.Stoichiometry;
            rhs = p.composeRightHandSide(values,BaseRightHandSide=objective.RightHandSide);
            eq = options.LinearEqualityMatrix;
            target = options.LinearEqualityRightHandSide;
            if size(eq,1) ~= numel(target) || (~isempty(eq) && size(eq,2) ~= numel(values)) || ...
                    any(~isfinite([S, rhs, p.LowerBounds, p.UpperBounds]),'all')
                error("OpenMebius2:BRACE:VerificationInput","Expected finite bounds and matching equalities.");
            end
            % The proof is for the real equations defined by the stored
            % binary64 inputs. Refuse flush-to-zero or reduced precision.
            if realmin/2 == 0 || eps(0)*2 == 0 || (1+eps(1)) <= 1
                error("OpenMebius2:BRACE:Arithmetic","IEEE binary64 gradual underflow is required.");
            end
            net = objective.Model.getEMUNetworkSnapshot();
            duplicateFloor = BraceCertificate.replicates(objective,net);
            [f,feasible] = BraceCertificate.linearWitness(S,rhs);
            feasible = feasible && all(f.L >= p.LowerBounds & f.U <= p.UpperBounds);
            if feasible && ~isempty(eq)
                r = BraceInterval(eq)*BraceInterval(values) - BraceInterval(target);
                feasible = all(r.L == 0 & r.U == 0);
            end
            if feasible && ~isempty(p.FluxInequalityMatrix)
                g = BraceInterval(p.FluxInequalityMatrix)*f;
                feasible = all(g.U <= p.FluxInequalityRightHandSide);
            end
            point = [0 inf];
            if feasible
                [r,valid] = BraceCertificate.evaluate(objective,net,f);
                feasible = valid && isfinite(r.U);
                if feasible
                    point = [r.L r.U];
                end
            end
            upper = point(2);
            tol = options.AbsoluteGap;
            if feasible
                tol = max(0,BraceInterval.down(tol + ...
                    BraceInterval.down(options.RelativeGap * max(1,point(1)))));
            end
            % Non-independent rows are the original material balances.
            % Dropping any extra independent-value equality here can only
            % enlarge the search. Include it via an interval matrix product.
            rows = ~p.IndependentMask;
            A = BraceInterval([S(rows,:); -S(rows,:); p.FluxInequalityMatrix]);
            b = [rhs(rows); -rhs(rows); p.FluxInequalityRightHandSide];
            if ~isempty(eq)
                H = BraceInterval(eq)*BraceInterval(S(~rows,:));
                A = BraceInterval([A.L; H.L; -H.U],[A.U; H.U; -H.L]);
                b = [b; target; -target];
            end
            widths = max(realmin,p.UpperBounds-p.LowerBounds);
            queue = node(p.LowerBounds,p.UpperBounds,0);
            count = 1;
            status = "node limit";
            while true
                [lower,index] = min([queue.bound]);
                if isempty(lower) || ~isfinite(lower) || lower > upper
                    % Conflicting enclosures must never certify a result.
                    lower = 0;
                    status = "inconclusive";
                    break
                end
                if options.CancellationRequested()
                    status = "canceled";
                    break
                elseif feasible && BraceInterval.up(upper-lower) <= tol
                    status = "verified";
                    break
                elseif toc(started) >= options.MaxSeconds
                    status = "time limit";
                    break
                elseif count+2 > options.MaxNodes
                    break
                end
                parent = queue(index);
                lo = parent.lo;
                hi = parent.hi;
                mid = lo/2 + hi/2;
                score = (hi-lo)./widths;
                score(mid<=lo | mid>=hi) = 0;
                [largest,j] = max(score);
                if largest <= 0
                    status = "resolution limit";
                    break
                end
                left = hi;
                right = lo;
                left(j) = mid(j);
                right(j) = mid(j);
                % Both closed children cover the parent, even on timeout.
                queue(index) = node(lo,left,lower);
                queue(end+1) = node(right,hi,lower); %#ok<AGROW>
                count = count+2;
            end
            if ~feasible && status~="canceled"
                status = "unverified witness";
            end
            report = struct("status",status,"verified",status=="verified", ...
                "witnessVerified",feasible,"pointRSS",point,"lowerBound",lower, ...
                "upperBound",upper,"gap",BraceInterval.up(upper-lower), ...
                "tolerance",tol,"nodes",count,"seconds",toc(started));

            function leaf = node(lo,hi,inherited)
                leaf = struct("lo",lo,"hi",hi,"bound",inf);
                for pass = 1:3
                    if isempty(b)
                        break
                    end
                    terms = A .* BraceInterval(lo',hi');
                    total = terms.rowsum();
                    if any(total.L > b)
                        return
                    end
                    % sum of the *lower endpoints* minus term j remains
                    % a lower bound for all the other terms together.
                    slack = BraceInterval(b) - BraceInterval(total.L) + BraceInterval(terms.L);
                    limits = slack ./ A;
                    u = limits.U;
                    l = limits.L;
                    u(A.L<=0) = inf;
                    l(A.U>=0) = -inf;
                    lo = max(lo,max(l,[],1)');
                    hi = min(hi,min(u,[],1)');
                    if any(lo>hi)
                        return
                    end
                end
                bound = BraceCertificate.evaluate(objective,net,BraceInterval(lo,hi));
                leaf = struct("lo",lo,"hi",hi,"bound",max([inherited,bound.L,duplicateFloor]));
            end
        end
    end

    methods (Static,Access=private)
        function floorRSS = replicates(obj,net)
            % Index the expressions in mass order, including any previous
            % values actually consumed by a fragment convolution. Repeated
            % bins contribute at least sum_{i<j}(yi-yj)^2/(n*sigma^2).
            import openmebius.mfa.BraceInterval
            key = repmat("zero",net.GlobalMDVSize,1);
            for t = net.GlobalMDVList'
                idx = t(4):t(4)+t(1);
                expression = "x"+string(t(1))+"."+string(t(3));
                if t(2)~=0
                    idx = t(4):t(4)+t(5);
                    expression = expression+"*("+join(key(idx),",")+")";
                end
                key(idx) = expression+"."+string((1:numel(idx))');
            end
            total = BraceInterval(0);
            for e = 1:size(obj.ExperimentalMDV,2)
                mask = obj.FragmentMask(:,e);
                [~,~,groups] = unique(key(mask));
                y = obj.ExperimentalMDV(mask,e);
                for group = unique(groups)'
                    observations = y(groups==group);
                    n = numel(observations);
                    for i = 1:n-1
                        q = openmebius.mfa.BraceCertificate.cost( ...
                            BraceInterval(repmat(observations(i),n-i,1)), ...
                            observations(i+1:end),obj.MeasurementStandardDeviation);
                        total = total + q ./ BraceInterval(n);
                    end
                end
            end
            floorRSS = max(0,total.L);
        end

        function [x,ok] = linearWitness(A,b)
            % Interval Gauss-Jordan with checked pivots. Exact copies of
            % measured constants can stay on fixed flux faces.
            import openmebius.mfa.BraceInterval
            n = numel(b);
            x = BraceInterval(-inf(n,1),inf(n,1));
            ok = false;
            L = full([A b]);
            U = L;
            for j = 1:n
                [~,i] = max(max(L(j:n,j),-U(j:n,j)));
                i = i+j-1;
                if L(i,j)<=0 && U(i,j)>=0
                    [x,ok] = BraceInterval(A).solve(BraceInterval(b));
                    return
                end
                L([j i],:) = L([i j],:);
                U([j i],:) = U([i j],:);
                rest = j+1:n+1;
                row = BraceInterval(L(j,rest),U(j,rest)) ./ BraceInterval(L(j,j),U(j,j));
                others = [1:j-1 j+1:n];
                reduced = BraceInterval(L(others,rest),U(others,rest)) - ...
                    BraceInterval(L(others,j),U(others,j)) .* row;
                L(others,rest) = reduced.L;
                U(others,rest) = reduced.U;
                L(j,rest) = row.L;
                U(j,rest) = row.U;
            end
            x = BraceInterval(L(:,end),U(:,end));
            ok = all(isfinite([x.L x.U]),'all');
        end

        function [rss,valid] = evaluate(obj,net,f)
            import openmebius.mfa.BraceInterval
            import openmebius.mfa.BraceCertificate
            rss = BraceInterval(0);
            valid = true;
            penalty = obj.EffluxPenalty;
            if ~isempty(penalty.ReactionIndices)
                opposite = penalty.Profile.CounterReactionIndices;
                paired = ~isnan(opposite);
                other = zeros(size(paired));
                lo = other;
                hi = other;
                lo(paired) = f.L(opposite(paired));
                hi(paired) = f.U(opposite(paired));
                netRate = f.part(penalty.ReactionIndices) - BraceInterval(lo,hi);
                rss = BraceCertificate.cost(netRate,penalty.ExperimentalValues,penalty.StandardDeviations);
            end
            A = BraceCertificate.substitute(net.GlobalAn,net.GlobalAnList,f);
            B = BraceCertificate.substitute(net.GlobalBn,net.GlobalBnList,f);
            for e = 1:numel(obj.SubstrateEMUs)
                input = obj.SubstrateEMUs{e};
                xl = net.GlobalXn;
                xu = xl;
                yl = net.GlobalYn;
                yu = yl;
                for k = 1:height(net.TableEMUSizeInfo)
                    masses = 1:k+1;
                    n = net.TableEMUSizeInfo.An(k);
                    nb = net.TableEMUSizeInfo.Bn(k);
                    if n==0
                        continue
                    end
                    for t = net.GlobalYnList'
                        if t(1)~=k
                            continue
                        end
                        if t(4)==1
                            v = BraceInterval(input(t(5),masses));
                        else
                            v = BraceInterval(xl(t(6),masses,t(5)),xu(t(6),masses,t(5)));
                        end
                        if t(3)~=0
                            prev = BraceInterval(yl(t(2),masses,k),yu(t(2),masses,k));
                            v = v.convolution(prev,k+1);
                        end
                        yl(t(2),masses,k) = v.L;
                        yu(t(2),masses,k) = v.U;
                    end
                    Y = BraceInterval(yl(1:nb,masses,k),yu(1:nb,masses,k));
                    rhs = B.part(1:n,1:nb,k)*Y;
                    [X,regular] = A.part(1:n,1:n,k).solve(rhs);
                    valid = valid && regular;
                    xl(1:n,masses,k) = X.L;
                    xu(1:n,masses,k) = X.U;
                end
                l = zeros(1,net.GlobalMDVSize);
                h = l;
                for t = net.GlobalMDVList'
                    k = net.TableEMUSizeInfo.EMUSize == t(1);
                    bins = 1:t(1)+1;
                    v = BraceInterval(xl(t(3),bins,k),xu(t(3),bins,k));
                    idx = t(4):t(4)+t(1);
                    if t(2)~=0
                        idx = t(4):t(4)+t(5);
                        v = v.convolution(BraceInterval(l(idx),h(idx)),numel(idx));
                    end
                    l(idx) = v.L;
                    h(idx) = v.U;
                end
                valid = valid && all(l > -obj.MDVValidityTolerance & ...
                    h < BraceInterval.down(1+obj.MDVValidityTolerance));
                mask = obj.FragmentMask(:,e);
                if any(mask)
                    rss = rss + BraceCertificate.cost(BraceInterval(l(mask)',h(mask)'), ...
                        obj.ExperimentalMDV(mask,e),obj.MeasurementStandardDeviation);
                end
            end
            rss = BraceInterval(max(0,rss.L),rss.U);
        end

        function cost = cost(v,y,s)
            import openmebius.mfa.BraceInterval
            r = (v-BraceInterval(y)) ./ BraceInterval(s);
            q = r.*r;
            cost = BraceInterval(max(0,q.L(:)'),q.U(:)').rowsum();
        end

        function M = substitute(template,entries,f)
            import openmebius.mfa.BraceInterval
            lo = template;
            hi = template;
            for t = entries'
                idx = sub2ind([size(lo,1),size(lo,2),size(lo,3)],t(3),t(4),t(1));
                v = BraceInterval(lo(idx),hi(idx)) + f.part(t(2)).*BraceInterval(t(5));
                lo(idx) = v.L;
                hi(idx) = v.U;
            end
            M = BraceInterval(lo,hi);
        end
    end
end
