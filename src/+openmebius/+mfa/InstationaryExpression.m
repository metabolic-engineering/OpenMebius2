classdef InstationaryExpression
    % A mass-vector expression evaluated across every time column at once.
    % Rows refer to packed EMU states, convolution results, then constants.
    properties (SetAccess=private)
        Inputs
        Constants
        Products = {}
        Output
        Count
        Dynamic
    end
    methods
        function obj = InstationaryExpression(net, indices, substrate, k)
            n = max(indices(:));
            obj.Inputs = n;
            constants = zeros(0,1);
            operations = {};
            dynamic = false;
            if k == 0
                % Fragment expressions can contain successive convolutions.
                output = repmat(literal(0),net.GlobalMDVSize,1);
                for t = net.GlobalMDVList'
                    sizeId = find(net.TableEMUSizeInfo.EMUSize == t(1),1);
                    bins = 1:t(1)+1;
                    v = indices(t(3),bins,sizeId);
                    dest = t(4):t(4)+t(1);
                    if t(2) ~= 0
                        dest = t(4):t(4)+t(5);
                        v = product(v,output(dest));
                    end
                    output(dest) = v;
                end
            else
                bins = 1:k+1;
                nb = net.TableEMUSizeInfo.Bn(k);
                output = zeros(0,k+1);
                if nb>0
                    output = literal(net.GlobalYn(1:nb,bins,k));
                end
                for t = net.GlobalYnList'
                    if t(1) ~= k
                        continue
                    end
                    if t(4) == 1
                        v = literal(substrate(t(5),bins));
                    else
                        if t(5) >= k
                            error("OpenMebius2:INST:Dependency","Expected a smaller precursor EMU.");
                        end
                        dynamic = true;
                        v = indices(t(6),bins,t(5));
                        pad = v==0;
                        v(pad) = literal(net.GlobalXn(t(6),bins(pad),t(5)));
                    end
                    if t(3) ~= 0
                        v = product(v,output(t(2),:));
                    end
                    output(t(2),:) = v;
                end
            end
            obj.Output = output(:);
            obj.Dynamic = dynamic;
            obj.Constants = constants;
            obj.Products = operations;
            % Number convolutions as they occur. Resolve constants last.
            function ids = literal(values)
                ids = -reshape(numel(constants)+(1:numel(values)),size(values));
                constants = [constants; values(:)];
            end
            function ids = product(a,b)
                m = numel(b);
                [i,j] = ndgrid(1:numel(a),1:m);
                use = i+j <= m+1;
                i = i(use);
                j = j(use);
                ids = n+(1:m);
                n = n+m;
                ops = struct("a",reshape(a(i),[],1),"b",reshape(b(j),[],1), ...
                    "sum",sparse(i(:)+j(:)-1,1:numel(i),1,m,numel(i)),"ids",ids);
                operations{end+1} = ops;
            end
            % Negative indices designate literals, stored last.
            obj.Count = n+numel(constants);
            obj.Output = resolve(obj.Output);
            for q = 1:numel(operations)
                op = operations{q};
                op.a = resolve(op.a);
                op.b = resolve(op.b);
                op.left = sparse(op.a,1:numel(op.a),1,obj.Count,numel(op.a));
                op.right = sparse(op.b,1:numel(op.b),1,obj.Count,numel(op.b));
                obj.Products{q} = op;
            end
            function ids = resolve(ids)
                ids(ids<0) = n-ids(ids<0);
            end
        end

        function [y,v] = evaluate(obj,x)
            n = size(x,2);
            v = zeros(obj.Count,n);
            v(1:obj.Inputs,:) = x;
            v(end-numel(obj.Constants)+1:end,:) = repmat(obj.Constants,1,n);
            for k = 1:numel(obj.Products)
                op = obj.Products{k};
                v(op.ids,:) = op.sum*(v(op.a,:).*v(op.b,:));
            end
            y = v(obj.Output,:);
        end

        function y = tangent(obj,v,dx)
            % Columns of dx can contain multiple directions in time order.
            d = zeros(obj.Count,size(dx,2));
            d(1:obj.Inputs,:) = dx;
            copies = size(dx,2)/size(v,2);
            for k = 1:numel(obj.Products)
                op = obj.Products{k};
                d(op.ids,:) = op.sum*(d(op.a,:).*repmat(v(op.b,:),1,copies) + ...
                    d(op.b,:).*repmat(v(op.a,:),1,copies));
            end
            y = d(obj.Output,:);
        end

        function x = transposeAction(obj,v,w)
            % Repeated source rows must accumulate, including self-products.
            d = sparse(obj.Output,1:numel(obj.Output),1,obj.Count,numel(obj.Output))*w;
            for k = numel(obj.Products):-1:1
                op = obj.Products{k};
                a = op.sum'*d(op.ids,:);
                d = d + op.left*(a.*v(op.b,:)) + op.right*(a.*v(op.a,:));
            end
            x = d(1:obj.Inputs,:);
        end

        function J = jacobian(obj,v)
            % Work column-wise in sparse storage at a collocation node.
            JT = speye(obj.Inputs,obj.Count);
            for k = 1:numel(obj.Products)
                op = obj.Products{k};
                n = numel(op.a);
                JT(:,op.ids) = (JT(:,op.a)*spdiags(v(op.b),0,n,n) + ...
                    JT(:,op.b)*spdiags(v(op.a),0,n,n))*op.sum';
            end
            J = JT(:,obj.Output)';
        end
    end
end
