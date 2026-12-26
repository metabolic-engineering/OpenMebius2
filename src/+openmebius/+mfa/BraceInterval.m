classdef BraceInterval
    % Closed intervals for independent verification. Each ordinary binary64
    % operation is enclosed BEFORE the next operation. No change to the
    % process rounding mode and no BLAS reduction in a proof inequality.
    properties (SetAccess = private)
        L
        U
    end
    methods
        function a = BraceInterval(l,u)
            if nargin == 1
                u = l;
            end
            l = full(double(l));
            u = full(double(u));
            bad = isnan(l) | isnan(u) | l > u;
            l(bad) = -inf;
            u(bad) = inf;
            a.L = l;
            a.U = u;
        end

        function c = plus(a,b)
            import openmebius.mfa.BraceInterval
            l = a.L + b.L;
            u = a.U + b.U;
            exactL = a.L == 0 | b.L == 0 | a.L == -b.L;
            exactU = a.U == 0 | b.U == 0 | a.U == -b.U;
            l(~exactL) = BraceInterval.down(l(~exactL));
            u(~exactU) = BraceInterval.up(u(~exactU));
            c = BraceInterval(l,u);
        end

        function c = uminus(a)
            c = openmebius.mfa.BraceInterval(-a.U,-a.L);
        end

        function c = minus(a,b)
            c = a + (-b);
        end

        function c = times(a,b)
            import openmebius.mfa.BraceInterval
            ll = a.L .* b.L;
            lu = a.L .* b.U;
            ul = a.U .* b.L;
            uu = a.U .* b.U;
            l = min(min(ll,lu),min(ul,uu));
            u = max(max(ll,lu),max(ul,uu));
            bad = isnan(ll) | isnan(lu) | isnan(ul) | isnan(uu);
            l(bad) = -inf;
            u(bad) = inf;
            zero = (a.L == 0 & a.U == 0) | (b.L == 0 & b.U == 0);
            l(zero) = 0;
            u(zero) = 0;
            exact = zero | (a.L == a.U & abs(a.L)==1) | (b.L == b.U & abs(b.L)==1);
            l(~exact) = BraceInterval.down(l(~exact));
            u(~exact) = BraceInterval.up(u(~exact));
            c = BraceInterval(l,u);
        end

        function c = rdivide(a,b)
            import openmebius.mfa.BraceInterval
            l = BraceInterval.down(1 ./ b.U);
            u = BraceInterval.up(1 ./ b.L);
            crossing = b.L <= 0 & b.U >= 0;
            l(crossing) = -inf;
            u(crossing) = inf;
            unit = b.L == b.U & abs(b.L)==1;
            l(unit) = b.L(unit);
            u(unit) = b.U(unit);
            c = a .* BraceInterval(l,u);
        end

        function c = mtimes(a,b)
            import openmebius.mfa.BraceInterval
            c = BraceInterval(zeros(size(a.L,1), size(b.L,2)));
            for j = 1:size(a.L,2)
                c = c + a.part(':',j) .* b.part(j,':');
            end
        end

        function c = part(a,varargin)
            c = openmebius.mfa.BraceInterval(a.L(varargin{:}), a.U(varargin{:}));
        end

        function c = rowsum(a)
            % Pairwise reduction along dimension two.
            c = a;
            while size(c.L,2) > 1
                n = size(c.L,2);
                k = floor(n/2);
                t = c.part(':',1:k) + c.part(':',k+1:2*k);
                if 2*k < n
                    t.L(:,end+1) = c.L(:,end);
                    t.U(:,end+1) = c.U(:,end);
                end
                c = t;
            end
        end

        function c = convolution(a,b,n)
            import openmebius.mfa.BraceInterval
            c = BraceInterval(zeros(1,n));
            for j = 1:min(n,numel(a.L))
                k = min(n-j+1,numel(b.L));
                pos = j:j+k-1;
                d = c.part(pos) + a.part(j).*b.part(1:k);
                c.L(pos) = d.L;
                c.U(pos) = d.U;
            end
        end

        function [x,regular] = solve(a,b)
            % Verify a preconditioned residual inclusion. Floating-point
            % solves only propose P, x0 and a positive trial radius.
            import openmebius.mfa.BraceInterval
            regular = false;
            x = BraceInterval(-inf(size(b.L)),inf(size(b.L)));
            if any(~isfinite([a.L a.U b.L b.U]),'all')
                return
            end
            if isscalar(a.L)
                regular = a.L > 0 || a.U < 0;
                if regular
                    x = b ./ a;
                end
                return
            end
            M = a.L/2 + a.U/2;
            if rcond(M) < 1e-14
                return
            end
            I = eye(size(M));
            P = BraceInterval(M \ I);
            x0 = BraceInterval(P.L * (b.L/2 + b.U/2));
            R = BraceInterval(I) - P*a;
            F = P*(b-a*x0);
            E = max(abs(R.L),abs(R.U));
            g = max(abs(F.L),abs(F.U));
            if any(~isfinite([E g]),'all') || any(diag(E)>=1) || rcond(I-E)<1e-14
                return
            end
            r = (I-E) \ (g + 32*eps(1+abs(x0.L)+g));
            if isempty(r) || any(~isfinite(r) | r<=0,'all')
                return
            end
            check = BraceInterval(g) + BraceInterval(E)*BraceInterval(r);
            if all(check.U < r,'all')
                % E*r < r implies spectral radius < 1 for every A.
                x = x0 + BraceInterval(-r,r);
                regular = true;
            end
        end
    end

    methods (Static)
        function y = down(x)
            % Widen by at least one adjacent representable value, including
            % subnormals. A positive overflow still has a finite lower end.
            y = x - eps(x);
            y(x == inf) = realmax;
            y(x == -inf | isnan(x)) = -inf;
        end

        function y = up(x)
            y = -openmebius.mfa.BraceInterval.down(-x);
        end
    end
end
