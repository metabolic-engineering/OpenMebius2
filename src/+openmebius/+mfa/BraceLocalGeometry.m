classdef BraceLocalGeometry
    % Geometry of the weighted residual in equality-reduced coordinates.
    % These projections affect only candidate generation, never pruning.
    properties (SetAccess = private)
        EffluxDirections
        InternalDirections
    end

    methods
        function obj = BraceLocalGeometry(effluxJacobian)
            % An internal step leaves every measured net efflux unchanged.
            % Even dependent measurements define just one row space.
            obj.EffluxDirections = orth(effluxJacobian');
            if ~isempty(obj.EffluxDirections)
                obj.InternalDirections = null(obj.EffluxDirections');
            end
        end

        function [step, ok, eliminated] = step(obj, H, rhs, A, slack, options)
            eliminated = false;
            U = obj.EffluxDirections;
            V = obj.InternalDirections;
            if ~isempty(U) && ~isempty(V)
                % Square-root Schur complement. Eliminate the local efflux
                % components by QR, without forming H'*H or its inverse.
                [Q, R] = qr(H * U, 0);
                if rcond(R) > 1e-12
                    B = H * V;
                    internal = (B - Q * (Q' * B)) \ (rhs - Q * (Q' * rhs));
                    external = R \ (Q' * (rhs - B * internal));
                    step = V * internal + U * external;
                    if all(isfinite(step)) && all(A * step <= slack)
                        ok = true;
                        eliminated = true;
                        return
                    end
                end
            end
            % If a bound binds, solve the original coupled constrained
            % problem. Clipping a Schur step would violate other constraints.
            [step, ~, ~, flag] = lsqlin(H, rhs, A, slack, [], [], [], [], [], options);
            ok = flag > 0 && all(isfinite(step));
        end

        function [d, ok, schur, lengthF] = trustStep(obj, H, residual, A, slack, radius, options)
            % For Gaussian observations the Fisher matrix is J'*J, since
            % the residuals are already whitened. H also resolves null modes.
            % min ||r+Jd||^2 + ||Rd||^2  s.t. A*d<=slack, ||Jd||<=radius.
            % H=[J;R]. Stabilization affects only the quadratic model.
            % With multiplier lambda this is a linearly constrained least
            % squares problem with target -r/(1+lambda). Its Fisher length
            % increases monotonically with t=1/(1+lambda).
            rhs = [-residual; zeros(size(H,1)-numel(residual),1)];
            J = H(1:numel(residual),:);
            R = H(numel(residual)+1:end,:);
            slack = max(slack, 0);
            t = min(1, radius / max(realmin, norm(rhs)));
            [d, ok, schur] = obj.step(H, rhs, A, slack, options);
            if ~ok
                lengthF = inf;
                return
            end
            lengthF = norm(J*d);
            if lengthF <= radius
                return
            end
            lo = 0;
            hi = 1;
            % Always retain a feasible fallback, including at a corner.
            d = d * (radius / lengthF);
            lengthF = norm(J*d);
            for k = 1:12
                [p, solved] = obj.step([J; sqrt(t)*R], rhs*t, A, slack, options);
                if ~solved
                    break
                end
                len = norm(J*p);
                if len <= radius
                    d = p;
                    lengthF = len;
                    lo = t;
                    if len >= 0.995 * radius
                        break
                    end
                else
                    hi = t;
                end
                t = (lo+hi)/2;
            end
        end
    end

    methods (Static)
        function [H, deficient] = fisherFactor(J, damping)
            % Factor for the model only. Trust lengths always use J.
            % In the undamped case regularize only unresolved directions.
            n = size(J, 2);
            if nargin == 1
                damping = 0;
            end
            scale = max(1e-8, vecnorm(J));
            sigma = svd(J ./ scale);
            floorValue = 1e-6 * max([1; sigma]);
            rankJ = nnz(sigma >= floorValue);
            deficient = n-rankJ;
            if damping > 0
                H = [J; sqrt(damping) * diag(scale)];
            elseif deficient == 0
                H = J;
            else
                nullBasis = null(J ./ scale,floorValue);
                H = [J; floorValue * (nullBasis' .* scale)];
            end
        end

        function [next, accepted, rho] = updateRadius(radius, actual, predicted, distance)
            rho = -inf;
            if predicted > 0 && isfinite(actual)
                rho = actual / predicted;
            end
            accepted = rho >= 0.1;
            next = radius;
            if rho < 0.25
                next = max(realmin, 0.25 * radius);
            elseif rho > 0.75 && distance >= 0.9 * radius
                next = 2 * radius;
            end
        end

        function correction = acceleration(H, curvature, step, A, slack, tolerance)
            % Stay on the active face reached by the linearized step.
            % Minimize ||H*a + [r'';0]|| and use half the acceleration.
            correction = zeros(size(step));
            if any(~isfinite(curvature)) || ~any(curvature)
                return
            end
            remaining = slack - A * step;
            active = remaining <= tolerance;
            if any(active)
                tangent = null(A(active, :));
            else
                tangent = eye(numel(step));
            end
            if isempty(tangent)
                return
            end
            rhs = [curvature; zeros(size(H,1)-numel(curvature), 1)];
            delta = -0.5 * tangent * lsqminnorm(H * tangent, rhs);
            % Reject corrections outside the local model's useful range.
            if any(~isfinite(delta)) || norm(H * delta) > 0.5 * norm(H * step)
                return
            end
            change = A * delta;
            toward = ~active & change > 0;
            fraction = min([1; remaining(toward) ./ change(toward)]);
            correction = fraction * delta;
        end
    end
end
